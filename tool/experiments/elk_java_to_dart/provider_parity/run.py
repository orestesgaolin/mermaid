"""Enumerate the pinned Java registry and compare geometry for individual options."""

import argparse
import json
import os
from pathlib import Path
import random
import selectors
import subprocess
import sys

sys.dont_write_bytecode = True

from compaction_cases import compaction_cases

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "public_layout"))
from geometry import canonical, same

sys.path.insert(0, str(HERE.parent / "provider_layout"))
from java_reference import PROVIDERS, resolve_classpath

PREFIX = "org.eclipse.elk."
IDS = sorted(PROVIDERS | {"layered"})
SPECIAL = {
    "nodeLabels.padding": "[top=3,left=7,bottom=11,right=13]",
    "spacing.portsSurrounding": "[top=3,left=7,bottom=11,right=13]",
    "spacing.individual": "41",
    "port.anchor": "(2,4)",
    "layered.crossingMinimization.inLayerPredOf": "c",
    "layered.crossingMinimization.inLayerSuccOf": "c",
    "layered.wrapping.validify.forbiddenIndices": "[2,4]",
    "layered.wrapping.cutting.cuts": "[2,4]",
    "layered.considerModelOrder.groupModelOrder.cmEnforcedGroupOrders": "[1,2]",
    "nodeSize.minimum": "(90,72)",
    "position": "(43,72)",
    "padding": "[top=3,left=7,bottom=11,right=13]",
    "margins": "[top=3,left=7,bottom=11,right=13]",
    "junctionPoints": "(20,30);(84,98)",
    "bendPoints": "(20,30);(84,98);(50,60)",
    "processingOrder.preferredRoot": "c",
    "underlyingLayoutAlgorithm": "box",
    "disco.componentCompaction.componentLayoutAlgorithm": "fixed",
}


def graph(provider, decorated=False):
    sizes = [
        (28, 39, 12, 17),
        (72, 32, 89, 44),
        (40, 25, 36, 77),
        (47, 51, 46, 16),
        (33, 29, 148, 91),
    ]
    nodes = [
        dict(id=chr(97 + i), width=w, height=h, x=x, y=y)
        for i, (w, h, x, y) in enumerate(sizes)
    ]
    pairs = [("a", "b"), ("a", "c"), ("b", "d"), ("b", "e")]
    if provider == "disco":
        pairs = []
    edges = [dict(id=a + b, sources=[a], targets=[b]) for a, b in pairs]
    if decorated:
        for n in nodes:
            n["layoutOptions"] = {"elk.portConstraints": "FIXED_SIDE"}
            n["labels"] = [
                dict(id="l" + n["id"], text=n["id"], x=2, y=3, width=16, height=10)
            ]
            n["ports"] = [
                dict(
                    id="p" + n["id"],
                    layoutOptions={"elk.port.side": "EAST"},
                    x=5,
                    y=2,
                    width=7,
                    height=5,
                    labels=[dict(id="pl" + n["id"], text="P", width=13, height=7)],
                )
            ]
        if edges:
            edges[0]["labels"] = [dict(id="el", text="edge", width=31, height=11)]
    return dict(
        id="root",
        width=220,
        height=170,
        children=nodes,
        edges=edges,
        layoutOptions={"elk.algorithm": provider, "elk.randomSeed": "7"},
    )


def topology_cases(provider):
    """Check graph structure separately from the one-option-at-a-time probes."""
    for name, pairs in [
        ("diamond", ["ab", "ac", "bd", "cd", "de"]),
        ("cycle", ["ab", "bc", "ca", "bd", "de"]),
        ("parallel-and-loop", ["ab", "ab", "ac", "bb", "bd", "be"]),
        ("disconnected", ["ab", "bc", "de"]),
    ]:
        g = graph(provider)
        g["edges"] = [
            dict(id=f"e{i}", sources=[a], targets=[b]) for i, (a, b) in enumerate(pairs)
        ]
        yield name, g
    g = graph(provider, True)
    g["edges"] = [dict(id="ab", sources=["pa"], targets=["pb"])]
    yield "port-endpoints", g
    g = graph(provider, True)
    for n in g["children"]:
        del n["ports"][0]["layoutOptions"]
        del n["layoutOptions"]
    yield "ports-without-sides", g
    if provider == "layered":
        for style in [
            "LONGEST_PATH",
            "LONGEST_PATH_SOURCE",
            "INTERACTIVE",
            "BF_MODEL_ORDER",
            "DF_MODEL_ORDER",
        ]:
            g = graph(provider)
            g["edges"] = [
                dict(id=pair, sources=[pair[0]], targets=[pair[1]])
                for pair in ("ac", "ad", "bd", "ce", "de")
            ]
            g["layoutOptions"]["elk.layered.layering.strategy"] = style
            yield "multiple-roots-" + style, g


def interaction_cases(provider):
    # These settings need a particular topology or a second option to take effect.
    for name, sources, targets in [
        ("fan-out", ["a"], ["b", "c"]),
        ("fan-in", ["b", "c"], ["d"]),
    ]:
        g = graph(provider)
        g["edges"] = [dict(id="branch", sources=sources, targets=targets)]
        yield name, g
    g = graph(provider, True)
    g["children"][0]["ports"][0]["layoutOptions"]["elk.port.anchor"] = "(2,4)"
    g["edges"] = [dict(id="anchored", sources=["pa"], targets=["pb"])]
    yield "explicit-port-anchor", g
    g = graph(provider)
    g["children"][0]["children"] = [
        dict(id="i", width=24, height=18),
        dict(id="j", width=29, height=21),
    ]
    g["children"][0]["edges"] = [dict(id="inner", sources=["i"], targets=["j"])]
    g["children"][0]["layoutOptions"] = {"elk.algorithm": "layered"}
    yield "compound-inner-layout", g
    if provider != "layered":
        return
    g = graph(provider)
    for i, n in enumerate(g["children"]):
        n["layoutOptions"] = {"elk.partitioning.partition": [2, 1, 1, 3, 4][i]}
    g["layoutOptions"]["elk.partitioning.activate"] = "true"
    yield "reverse-partition-edges", g
    g = graph(provider)
    g["edges"] = [
        dict(id=p, sources=[p[0]], targets=[p[1]])
        for p in ("ab", "bc", "ca", "bd", "de")
    ]
    g["layoutOptions"]["elk.layered.feedbackEdges"] = "true"
    yield "feedback-cycle", g
    yield from weighted_order_cases(0)
    for style in ["SINGLE_EDGE", "MULTI_EDGE"]:
        g = graph(provider)
        g["children"] = [
            dict(id=str(i), width=36 + i % 3 * 9, height=28) for i in range(20)
        ]
        g["edges"] = [
            dict(id=f"e{i}", sources=[str(i)], targets=[str(i + 1)]) for i in range(19)
        ]
        g["layoutOptions"]["elk.layered.wrapping.strategy"] = style
        yield "wrap-20-" + style, g
    for style in ["LAYER_SWEEP", "MEDIAN_LAYER_SWEEP", "INTERACTIVE", "NONE"]:
        g = graph(provider)
        g["edges"] = [
            dict(id=p, sources=[p[0]], targets=[p[1]])
            for p in ("ad", "ae", "bd", "be", "ac", "ce")
        ]
        g["layoutOptions"]["elk.layered.crossingMinimization.strategy"] = style
        yield "crossing-order-" + style, g
    for style in ["SEPARATE_CHILDREN", "INCLUDE_CHILDREN"]:
        g = graph(provider, True)
        g["children"][1]["children"] = [dict(id="inner", width=42, height=21)]
        g["layoutOptions"]["elk.hierarchyHandling"] = style
        yield "compound-with-port-" + style, g


def seeded_cases(provider, count):
    for seed in range(count):
        rng = random.Random(seed)
        size = rng.randrange(4, 12)
        nodes = [
            dict(
                id=str(i),
                width=rng.randrange(12, 75),
                height=rng.randrange(12, 50),
                x=rng.randrange(9, 99),
                y=rng.randrange(7, 84),
            )
            for i in range(size)
        ]
        edges = [(rng.randrange(i), i) for i in range(1, size)]
        if provider not in ("radial", "vertiflex", "mrtree") and seed % 2:
            edges.extend(
                (rng.randrange(size), rng.randrange(size)) for _ in range(size // 2)
            )
        yield (
            f"random-topology-{seed}",
            dict(
                id="r",
                children=nodes,
                edges=[
                    dict(id=f"e{i}", sources=[str(a)], targets=[str(b)])
                    for i, (a, b) in enumerate(edges)
                ],
                layoutOptions={"elk.algorithm": provider, "elk.randomSeed": "7"},
            ),
        )
        if provider == "layered":
            yield from weighted_order_cases(seed + 1)


def mixed_provider_cases(provider):
    """Edges can start outside a child, terminate on its parent, or cross it."""
    templates = {
        "parent-to-child": ("group", "d"),
        "child-to-parent": ("c", "group"),
        "outside-to-child": ("outer", "c"),
        "child-to-outside": ("c", "outer"),
        "sibling": ("outer", "group"),
    }

    def edge(a, b):
        return dict(id=a + "-" + b, sources=[a], targets=[b])

    def leaf(key):
        return dict(id=key, width=32, height=26)

    for nested in IDS if provider == "box" else ["box"]:
        for name, pair in templates.items():
            yield (
                f"nested-{nested}-{name}",
                dict(
                    id="r",
                    layoutOptions={"elk.algorithm": provider, "elk.randomSeed": "7"},
                    children=[
                        dict(
                            id="group",
                            layoutOptions={
                                "elk.algorithm": nested,
                                "elk.randomSeed": "7",
                            },
                            children=[leaf("c"), leaf("d")],
                            edges=[edge("c", "d")],
                        ),
                        leaf("outer"),
                    ],
                    edges=[edge(*pair)],
                ),
            )


def weighted_order_cases(seed):
    rng = random.Random(seed)
    edges = [
        (a, b)
        for a in range(8)
        for b in range(4, 12)
        if a // 4 + 1 == b // 4 and rng.random() < 0.57
    ]
    rng.shuffle(edges)
    for mode in ("Node", "Port", "Both"):
        options = {
            "elk.algorithm": "layered",
            "elk.randomSeed": "7",
            "elk.layered.considerModelOrder.strategy": [
                "PREFER_EDGES",
                "NODES_AND_EDGES",
                "PREFER_NODES",
            ][seed % 3],
        }
        for element in ["Node", "Port"] if mode == "Both" else [mode]:
            options[
                f"elk.layered.considerModelOrder.crossingCounter{element}Influence"
            ] = "3.5"
        yield (
            f"weighted-{mode}-{seed}",
            dict(
                id="r",
                children=[dict(id=str(i), width=28, height=29) for i in range(12)],
                edges=[
                    dict(id=f"e{i}", sources=[str(a)], targets=[str(b)])
                    for i, (a, b) in enumerate(edges)
                ],
                layoutOptions=options,
            ),
        )


def inputs(meta, key):
    if key in SPECIAL:
        return [SPECIAL[key]]
    choices = meta["choices"]
    if choices:
        return [("[" + v + "]" if meta["type"] == "ENUMSET" else v) for v in choices]
    if meta["type"] in ("INT", "DOUBLE"):
        return [
            "2"
            if meta["type"] == "INT"
            else "0.68"
            if any(
                k in key.lower()
                for k in ("ratio", "factor", "epsilon", "temperature", "dampen")
            )
            else "31"
        ]
    return []


class Worker:
    def __init__(self, command, timeout):
        self.command, self.timeout, self.proc = command, timeout, None

    def close(self):
        if self.proc:
            self.proc.kill()
            self.proc.wait()
            self.proc.stdin.close()
            self.proc.stdout.close()
            self.proc = None

    def query(self, item):
        if self.proc is None:
            self.proc = subprocess.Popen(
                self.command, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True
            )
        try:
            self.proc.stdin.write(json.dumps(item) + "\n")
            self.proc.stdin.flush()
            with selectors.DefaultSelector() as selector:
                selector.register(self.proc.stdout, selectors.EVENT_READ)
                if not selector.select(self.timeout):
                    raise TimeoutError("layout timed out")
            line = self.proc.stdout.readline()
            if not line:
                raise RuntimeError("layout worker exited")
            return json.loads(line)
        except (BrokenPipeError, ValueError, RuntimeError, TimeoutError) as error:
            self.close()
            return {"probeError": str(error)}


def classify(ref, result, baseline=None):
    if "probeError" in ref or "probeError" in result:
        return "probe-error"
    if "error" in ref:
        return "both-rejected" if "error" in result else "acceptance-difference"
    if "error" in result:
        return "dart-rejected"
    if not same(ref, result):
        return "geometry-difference"
    if baseline is not None and same(ref, baseline):
        return "no-observed-effect"
    return "matched"


def targets(g, key):
    edge = next(iter(g["edges"]), {})
    node = g["children"][1]
    label_owner = edge if "edgeLabels" in key else node
    return {
        "PARENTS": g,
        "NODES": g["children"][1],
        "EDGES": edge,
        "LABELS": label_owner.get("labels", [None])[0],
        "PORTS": g["children"][1].get("ports", [{}])[0],
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out", type=Path)
    parser.add_argument(
        "--compaction-seeds",
        type=int,
        default=0,
        help="Compare this many seeded SPOrE and DisCo graph variants for each registered layout option.",
    )
    parser.add_argument("--classpath-file", type=Path)
    parser.add_argument(
        "--section-metadata",
        action="store_true",
        help="Compare section identifiers and endpoint shape references.",
    )
    parser.add_argument(
        "--topology-seeds",
        type=int,
        default=0,
        help="Random graph shapes per provider and weighted model-order cases.",
    )
    parser.add_argument("--provider", action="append", choices=IDS)
    parser.add_argument(
        "--check",
        action="store_true",
        help="Exit unsuccessfully if the probes find different geometry or acceptance.",
    )
    args = parser.parse_args()
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=True)
    cpfile = args.classpath_file or resolve_classpath(out)
    cp = os.pathsep.join([str(out), cpfile.read_text().strip()])
    java = (
        Path(os.environ["JAVA_HOME"]) / "bin" if "JAVA_HOME" in os.environ else Path("")
    )
    subprocess.run(
        [str(java / "javac"), "-cp", cp, "-d", out, HERE / "ParityProbe.java"],
        check=True,
    )
    # Debug options can write diagnostic files. Isolate their output from the checkout.
    diagnostics = out / "diagnostics"
    diagnostics.mkdir(exist_ok=True)
    cmd = [
        str(java / "java"),
        f"-Duser.home={diagnostics}",
        f"-Djava.io.tmpdir={diagnostics}",
        "-cp",
        cp,
        "comparison.ParityProbe",
    ]
    registry = json.loads(subprocess.check_output([*cmd, "--inventory"]))
    expected = {PREFIX + name for name in IDS}
    if set(registry) != expected:
        raise ValueError(
            f"Unexpected provider registry: {sorted(set(registry) ^ expected)}"
        )
    (out / "inventory.json").write_text(json.dumps(registry, indent=2) + "\n")
    binary = out / "dart-probe"
    subprocess.run(
        [
            os.environ.get("DART", "dart"),
            "compile",
            "exe",
            HERE / "probe.dart",
            "-o",
            binary,
        ],
        check=True,
    )
    jvm, dart = (
        Worker(cmd, 8),
        Worker([binary, *(["--section-metadata"] if args.section_metadata else [])], 8),
    )

    def reference(g):
        r = jvm.query(g)
        return (
            r
            if "error" in r or "probeError" in r
            else canonical(
                r, computed_options=True, section_metadata=args.section_metadata
            )
        )

    def evaluate(g):
        return reference(g), dart.query(g)

    rows = []

    def record(provider, key, target, value, status, case=None):
        rows.append([provider, key, target, value, status])
        if case is not None:
            with (out / "differences.jsonl").open("a") as f:
                f.write(json.dumps(case) + "\n")

    (out / "differences.jsonl").write_text("")
    try:
        for provider in args.provider or IDS:
            bases = {}
            for decorated in [False, True]:
                g = graph(provider, decorated)
                ref, actual = evaluate(g)
                bases[decorated, False] = ref
                status = classify(ref, actual)
                record(
                    provider,
                    "(baseline)",
                    "decorated" if decorated else "plain",
                    "",
                    status,
                    None if status == "matched" else [g, ref, actual],
                )
            for name, g in (
                *topology_cases(provider),
                *interaction_cases(provider),
                *mixed_provider_cases(provider),
                *seeded_cases(provider, args.topology_seeds),
                *compaction_cases(
                    provider,
                    args.compaction_seeds,
                    registry[PREFIX + provider]["options"],
                ),
            ):
                ref, actual = evaluate(g)
                status = classify(ref, actual)
                record(
                    provider,
                    "(topology)",
                    name,
                    "",
                    status,
                    None
                    if status in ("matched", "both-rejected")
                    else [g, ref, actual],
                )
            for full, meta in registry[PREFIX + provider]["options"].items():
                key = full.removeprefix(PREFIX)
                values = inputs(meta, key)
                if not values:
                    record(provider, key, "", "", "unexercised")
                for target in meta["targets"]:
                    decorated = target in ("PORTS", "LABELS") or any(
                        t in key for t in ("nodeLabels", "portLabels", "nodeSize")
                    )
                    for value in values:
                        g = graph(provider, decorated)
                        with_edge = provider == "disco" and target == "EDGES"
                        if with_edge:
                            g["edges"] = [dict(id="ab", sources=["a"], targets=["b"])]
                        baseline_key = (decorated, with_edge)
                        if baseline_key not in bases:
                            bases[baseline_key] = reference(g)
                        element = targets(g, key)[target]
                        if not element:
                            record(provider, key, target, value, "unexercised")
                            continue
                        if key == "spacing.individual":
                            element["individualSpacings"] = {
                                "elk.spacing.nodeNode": value
                            }
                        else:
                            element.setdefault("layoutOptions", {})[full] = value
                        ref, actual = evaluate(g)
                        status = classify(ref, actual, bases[baseline_key])
                        record(
                            provider,
                            key,
                            target,
                            value,
                            status,
                            [g, ref, actual]
                            if "difference" in status
                            or status in ("dart-rejected", "probe-error")
                            else None,
                        )
            print(f"{provider} complete ({len(rows)} total cases)", flush=True)
    finally:
        jvm.close()
        dart.close()
        (out / "results.tsv").write_text(
            "provider\toption\ttarget\tvalue\tstatus\n"
            + "".join("\t".join(r) + "\n" for r in rows)
        )

    if args.check and any(
        r[-1]
        in {
            "geometry-difference",
            "acceptance-difference",
            "dart-rejected",
            "probe-error",
        }
        for r in rows
    ):
        raise SystemExit(f"Provider comparison failed. Inputs and outputs are in {out / 'differences.jsonl'}")


if __name__ == "__main__":
    main()
