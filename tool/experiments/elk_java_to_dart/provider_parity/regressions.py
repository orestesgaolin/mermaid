"""Capture checked-in public geometry from a compiled Java ParityProbe."""

import argparse
import importlib.util
import json
import os
from pathlib import Path
import subprocess

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("registry_probe", HERE / "run.py")
audit = importlib.util.module_from_spec(spec)
spec.loader.exec_module(audit)


def samples():
    for provider in ("box", "random"):
        for name, g in audit.mixed_provider_cases(provider):
            if provider == "random" or name.startswith("nested-random-"):
                yield provider + "-" + name, g
    for provider in (
        "fixed",
        "random",
        "layered",
        "disco",
        "sporeCompaction",
        "mrtree",
    ):
        for name, g in (
            *audit.topology_cases(provider),
            *audit.interaction_cases(provider),
        ):
            if name.startswith(
                (
                    "fan-",
                    "multiple-roots",
                    "compound-with-port",
                    "reverse-partition",
                    "feedback-cycle",
                    "weighted-",
                    "ports-without-sides",
                )
            ):
                yield provider + "-" + name, g
    for option in ("interactiveLayout", "layered.generatePositionAndLayerIds"):
        g = audit.graph("layered")
        g["layoutOptions"]["elk." + option] = "true"
        yield option, g
    for target in ("node", "edge", "port", "label"):
        g = audit.graph("layered", True)
        n = g["children"][2]
        element = {
            "node": n,
            "edge": g["edges"][1],
            "port": n["ports"][0],
            "label": n["labels"][0],
        }[target]
        element.setdefault("layoutOptions", {})["elk.noLayout"] = "true"
        yield "excluded-" + target, g
    g = audit.graph("layered", True)
    g["children"][1]["individualSpacings"] = {"elk.spacing.nodeNode": "73"}
    yield "individual-spacing", g
    g = audit.graph("layered")
    g["layoutOptions"]["elk.nodeSize.fixedGraphSize"] = "true"
    yield "fixed-root-size", g


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "reference", type=Path, help="directory with compiled ParityProbe"
    )
    parser.add_argument("classpath", type=Path)
    args = parser.parse_args()
    cp = os.pathsep.join([str(args.reference), args.classpath.read_text().strip()])
    java = (
        Path(os.environ["JAVA_HOME"]) / "bin/java"
        if "JAVA_HOME" in os.environ
        else "java"
    )
    cases = list(samples())
    output = subprocess.run(
        [java, "-cp", cp, "comparison.ParityProbe"],
        input="".join(json.dumps(g) + "\n" for _, g in cases),
        text=True,
        capture_output=True,
        check=True,
    ).stdout.splitlines()
    path = HERE.parents[3] / "packages/elk/test/fixtures/public_options_jvm.jsonl"
    with path.open("w") as f:
        for (name, graph), line in zip(cases, output, strict=True):
            result = json.loads(line)
            expected = (
                {"error": result["error"]}
                if "error" in result
                else {"geometry": audit.canonical(result, computed_options=True)}
            )
            f.write(
                json.dumps(
                    dict(name=name, input=graph, **expected), separators=(",", ":")
                )
                + "\n"
            )


if __name__ == "__main__":
    main()
