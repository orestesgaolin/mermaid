"""Verify the default and generated port distributors through the public layout API."""
import json
from pathlib import Path
import shutil
import subprocess
import sys


def read_records(path):
    return [json.loads(line) for line in path.read_text().splitlines()]


def read_port_changes(path):
    changes = {}
    for record in read_records(path):
        key = (record.pop("mode"), record.pop("name"))
        if key in changes:
            raise ValueError(f"duplicate port migration record: {key}")
        changes[key] = record
    return changes


def apply_port_changes(references, changes, mode):
    migrated = 0
    for reference in references:
        delta = changes.pop((mode, reference["name"]), {})
        migrated += bool(delta)
        for field, values in delta.items():
            previous = reference[field]
            if field == "bounds":
                reference[field] = values
            else:
                for element, value in values.items():
                    if previous[element] == value:
                        raise ValueError(
                            f"redundant change: {mode} {reference['name']} {field} {element}"
                        )
                    previous[element] = value
    return migrated


here = Path(__file__).resolve().parent
repo = here.parents[2]
out = Path(sys.argv[1]).resolve()
shutil.copytree(repo / "packages/elk/lib", out / "lib")
shutil.copyfile(here / "tree/layout.dart.in", out / "layout.dart")
cases = json.loads((repo / "packages/elk/tool/validation/graphs.json").read_text())
(out / "default.json").write_text(json.dumps(cases))
for case in cases:
    case["graph"]["layoutOptions"].update({
        "elk.layered.considerModelOrder.strategy": "NODES_AND_EDGES",
        "elk.layered.crossingMinimization.forceNodeModelOrder": "true",
    })
(out / "forced.json").write_text(json.dumps(cases))

changes = read_port_changes(here / "fixtures/port-distribution.ndjson")
for backend, flags in (
    ("shipping", []),
    ("generated", ["-Delk.experimental.portDistribution=true"]),
):
    directory = out / backend
    directory.mkdir()
    executable = directory / "layout"
    subprocess.run(
        ["dart", "compile", "exe", *flags, "layout.dart", "-o", executable],
        cwd=out, check=True,
    )
    for mode in ("default", "forced"):
        actual = directory / f"{mode}.ndjson"
        with actual.open("w") as stream:
            subprocess.run([executable, out / f"{mode}.json"], stdout=stream, check=True)
        results = read_records(actual)
        references = read_records(here / "fixtures" / actual.name)
        if len(results) != len(references) or len(results) != len(cases):
            raise ValueError(f"{backend}/{mode}: expected {len(cases)} complete results")
        migrated = apply_port_changes(references, changes, mode) if backend == "generated" else 0
        changed = [r["name"] for r, ref in zip(results, references) if r != ref]
        if changed:
            raise ValueError(f"{backend}/{mode} geometry changed: {changed}")
        print(f"{backend}/{mode}: {len(cases)} exact layouts "
              f"({migrated} with reviewed port distribution changes)")
if changes:
    raise ValueError(f"unknown port migration records: {list(changes)}")
