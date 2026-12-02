"""Compare complete public layouts (size, port positions, labels and every route point)."""

import json
from pathlib import Path
import shutil
import subprocess


def compare(release, here, work, cp):
    inputs = work / "public-input"
    native = work / "public-output"
    inputs.mkdir(exist_ok=True)
    cases = {}
    for direction in ["RIGHT", "DOWN", "LEFT", "UP"]:
        for kind in [
            "node",
            "nodeLabels",
            "fixedCorner",
            "fixedOpposing",
            "shared",
            "freeEqually",
            "sequenced",
        ]:
            root = {
                "id": "root",
                "layoutOptions": {
                    "elk.algorithm": "layered",
                    "elk.direction": direction,
                    "elk.padding": "[top=0,left=0,bottom=0,right=0]",
                },
            }
            n = {"id": "n", "width": 80, "height": 40}
            edges = []

            def edge(id, src, dst, label=False):
                e = {"id": id, "sources": [src], "targets": [dst]}
                if label:
                    e["labels"] = [
                        {"id": id + "Label", "text": "label", "width": 16, "height": 7}
                    ]
                edges.append(e)

            if kind == "node" or kind == "nodeLabels":
                edge("e", "n", "n", kind == "nodeLabels")
            else:
                sides = ["NORTH", "EAST", "SOUTH", "WEST", "NORTH", "WEST"]
                n["ports"] = [
                    {
                        "id": f"p{i}",
                        "width": 4,
                        "height": 3,
                        "layoutOptions": {"elk.port.side": s},
                    }
                    for i, s in enumerate(sides)
                ]
                fixed = kind in ["fixedCorner", "fixedOpposing", "shared"]
                n["layoutOptions"] = {
                    "elk.portConstraints": "FIXED_SIDE" if fixed else "FREE"
                }
                if kind == "fixedCorner":
                    edge("e", "p0", "p1", True)
                if kind == "fixedOpposing":
                    edge("e", "p0", "p2")
                if kind == "shared":
                    edge("e0", "p0", "p1")
                    edge("e1", "p1", "p2", True)
                    edge("e2", "p3", "p4")
                if kind in ["freeEqually", "sequenced"]:
                    n["layoutOptions"].update(
                        {
                            "elk.layered.edgeRouting.selfLoopDistribution": "EQUALLY"
                            if kind == "freeEqually"
                            else "NORTH",
                            "elk.layered.edgeRouting.selfLoopOrdering": "SEQUENCED"
                            if kind == "sequenced"
                            else "STACKED",
                        }
                    )
                    for i in range(3):
                        edge("e" + str(i), "p" + str(2 * i), "p" + str(2 * i + 1), True)
            root.update(children=[n], edges=edges)
            name = f"{direction.lower()}-{kind}.json"
            cases[name] = root
            (inputs / name).write_text(json.dumps(root))
    java_classes = work / "public-classes"
    java_classes.mkdir(exist_ok=True)
    subprocess.run(
        [
            "javac",
            "-cp",
            cp,
            "-d",
            java_classes,
            here.parent / "public_layout/JsonLayout.java",
        ],
        check=True,
    )
    oracle = subprocess.check_output(
        ["java", "-cp", str(java_classes) + ":" + cp, "comparison.JsonLayout"],
        input="".join(json.dumps(value) + "\n" for value in cases.values()),
        text=True,
    )
    shutil.copyfile(here.parent / "public_layout/bridge.dart.in", work / "public.dart")
    subprocess.run(["dart", work / "public.dart", inputs, native], check=True)

    def rect(o):
        return [o.get(k, 0) for k in ["x", "y", "width", "height"]]

    def pt(v):
        return [v.get("x", 0), v.get("y", 0)]

    def near(a, b):
        if type(a) == list and type(b) == list:
            return len(a) == len(b) and all(near(x, y) for x, y in zip(a, b))
        if type(a) == dict and type(b) == dict:
            return a.keys() == b.keys() and all(near(a[k], b[k]) for k in a)
        return abs(a - b) < 1e-8

    failures = []
    for name, line in zip(cases, oracle.splitlines(), strict=True):
        graph = json.loads(line)
        children = graph["children"]
        edges = graph["edges"]
        java = {
            "bounds": rect(graph)[2:],
            "nodes": {n["id"]: rect(n) for n in children},
            "ports": {p["id"]: rect(p) for n in children for p in n.get("ports", [])},
            "nodeLabels": {},
            "portLabels": {},
            "junctions": {},
            "edges": {
                e["id"]: [
                    [
                        pt(p)
                        for p in [
                            s["startPoint"],
                            *s.get("bendPoints", []),
                            s["endPoint"],
                        ]
                    ]
                    for s in e["sections"]
                ]
                for e in edges
            },
            "edgeLabels": {
                e["id"]: [rect(l) for l in e["labels"]]
                for e in edges
                if e.get("labels")
            },
        }
        observed = json.loads((native / name).read_text())
        if not near(java, observed):
            failures.append(
                (
                    name,
                    {
                        k: (java[k], observed[k])
                        for k in java
                        if not near(java[k], observed[k])
                    },
                )
            )
    if failures:
        (work / "public-mismatch.json").write_text(json.dumps(failures, indent=2))
        raise AssertionError(
            f"{len(failures)}/{len(cases)} complete self-loop layouts differed, see {work / 'public-mismatch.json'}"
        )
    print(
        f"{len(cases)} complete public self-loop layouts agree with Java in all four directions"
    )
