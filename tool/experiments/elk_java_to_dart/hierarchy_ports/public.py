"""Compare complete public layouts across nested directions and boundary port constraints."""

import itertools
import json
import os
from pathlib import Path
import subprocess
import sys

here = Path(__file__).resolve().parent
sys.path.insert(0, str(here.parent / "public_layout"))
from geometry import canonical, same

directions = ("RIGHT", "LEFT", "DOWN", "UP")
sides = ("NORTH", "SOUTH", "EAST", "WEST")
constraints = ("FREE", "FIXED_SIDE", "FIXED_ORDER", "FIXED_POS", "FIXED_RATIO")


def graphs():
    for parent, child, side, constraint, sizing, source in itertools.product(
        directions,
        directions,
        sides,
        constraints,
        ("[]", "[PORT_LABELS]"),
        (False, True),
    ):
        mode = "port-labels" if sizing == "[PORT_LABELS]" else "fixed-size"
        endpoint = "source" if source else "target"
        key = f"{parent}-{child}-{side}-{constraint}-{mode}-{endpoint}"
        port = {
            "id": "p",
            "width": 10,
            "height": 6,
            "x": 20,
            "y": 30,
            "layoutOptions": {
                "elk.port.side": side,
                "elk.port.borderOffset": 0,
                "elk.port.index": 3,
            },
            "labels": [{"text": "pin", "width": 12, "height": 8}],
        }
        edge = {
            "id": "e",
            "sources": ["p" if source else "n"],
            "targets": ["n" if source else "p"],
        }
        group = {
            "id": "group",
            "width": 100,
            "height": 100,
            "layoutOptions": {
                "elk.direction": child,
                "elk.portConstraints": constraint,
                "org.eclipse.elk.nodeSize.constraints": sizing,
            },
            "ports": [port],
            "children": [{"id": "n", "width": 80, "height": 44}],
            "edges": [edge],
        }
        yield (
            key,
            {
                "id": "root",
                "layoutOptions": {"elk.direction": parent},
                "children": [group],
            },
        )
    for direction in directions:
        ports = [
            {
                "id": side.lower(),
                "width": 10,
                "height": 8,
                "layoutOptions": {"elk.port.side": side},
                "labels": [{"text": "port", "width": 24, "height": 10}],
            }
            for side in sides
        ]
        node = {
            "id": "n",
            "width": 100,
            "height": 80,
            "ports": ports,
            "layoutOptions": {"elk.portConstraints": "FIXED_SIDE"},
        }
        yield (
            "label-corners-" + direction,
            {
                "id": "root",
                "layoutOptions": {"elk.direction": direction},
                "children": [node],
            },
        )


def main():
    release = Path(sys.argv[1]).resolve()
    public = release / "public-layout"
    work = release / "hierarchy-ports-public"
    inputs = work / "inputs"
    inputs.mkdir(parents=True, exist_ok=True)
    actual = work / "dart"
    cp = os.pathsep.join(
        [
            str(work),
            (release / "classpath.txt").read_text().strip(),
            (public / "json-classpath.txt").read_text().strip(),
        ]
    )
    subprocess.run(
        ["javac", "-cp", cp, "-d", work, here.parent / "public_layout/JsonLayout.java"],
        check=True,
    )
    cases = dict(graphs())
    records = []
    for name, graph in cases.items():
        data = json.dumps(graph)
        (inputs / (name + ".json")).write_text(data)
        records.append(data)
    java = subprocess.check_output(
        ["java", "-cp", cp, "comparison.JsonLayout"],
        text=True,
        input="\n".join(records) + "\n",
    )
    (work / "java.ndjson").write_text(java)
    # This binary is compiled from the package under test by public_layout/run.py.
    subprocess.run([public / "native-layout", inputs, actual], check=True)
    errors = {}
    for name, line in zip(cases, java.splitlines(), strict=True):
        expected = canonical(json.loads(line))
        provided = json.loads((actual / (name + ".json")).read_text())
        if not same(expected, provided):
            errors[name] = {
                field: {"java": value, "dart": provided[field]}
                for field, value in expected.items()
                if not same(value, provided[field])
            }
    (work / "differences.json").write_text(json.dumps(errors, indent=2))
    print(
        f"{len(cases) - len(errors)}/{len(cases)} complete boundary and port-label layouts match Java.",
        flush=True,
    )
    if errors:
        raise AssertionError(
            f"Geometry differs in {list(errors)[:5]}. See {work / 'differences.json'}"
        )


if __name__ == "__main__":
    main()
