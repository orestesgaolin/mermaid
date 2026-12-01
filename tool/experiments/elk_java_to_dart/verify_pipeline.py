"""Compare the shipping layout against geometry captured before migration."""
import json
from pathlib import Path
import shutil
import subprocess
import sys

here = Path(__file__).resolve().parent
repo = here.parents[2]
out = Path(sys.argv[1]).resolve()
shutil.copytree(repo / "packages/elk/lib", out / "lib")
shutil.copyfile(here / "tree/layout.dart.in", out / "layout.dart")
subprocess.run(["dart", "compile", "exe", "layout.dart", "-o", "layout"], cwd=out, check=True)
cases = json.loads((repo / "packages/elk/tool/validation/graphs.json").read_text())
for mode in ("default", "forced"):
    if mode == "forced":
        for case in cases:
            case["graph"]["layoutOptions"].update({
                "elk.layered.considerModelOrder.strategy": "NODES_AND_EDGES",
                "elk.layered.crossingMinimization.forceNodeModelOrder": "true",
            })
    inputs = out / f"{mode}.json"
    inputs.write_text(json.dumps(cases))
    actual = out / f"{mode}.ndjson"
    with actual.open("w") as stream:
        subprocess.run([out / "layout", inputs], stdout=stream, check=True)
    expected = here / "fixtures" / actual.name
    results = [json.loads(line) for line in actual.read_text().splitlines()]
    references = [json.loads(line) for line in expected.read_text().splitlines()]
    if len(results) != len(references) or len(results) != len(cases):
        raise ValueError(f"{mode}: expected {len(cases)} complete results")
    changed = [r["name"] for r, ref in zip(results, references) if r != ref]
    if changed:
        raise ValueError(f"{mode} geometry changed: {changed}")
    print(f"{mode}: {len(cases)} layouts matched pre-migration geometry")
