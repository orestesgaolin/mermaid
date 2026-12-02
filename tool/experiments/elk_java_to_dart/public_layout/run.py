"""Compare complete native Dart layouts with Java ELK on all official Ptolemy models."""

from geometry import canonical, same

import argparse
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
import json
import math
import os
import re
from pathlib import Path
import shutil
import subprocess

here = Path(__file__).resolve().parent
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("release", type=Path)
parser.add_argument(
    "--require-match",
    action="store_true",
    help="Require exact geometry on all 550 models.",
)
parser.add_argument("--routing-test", action="store_true", help="Run the original orthogonal route assertions on complete public Dart layouts.")
args = parser.parse_args()
release = args.release.resolve()
work = release / ("public-routing" if args.routing_test else "public-layout")
work.mkdir(exist_ok=True)
models = Path(os.environ.get("ELK_MODELS_DIR", release / "upstream-model-order/models"))
json_cp = work / "json-classpath.txt"
subprocess.run(
    [
        os.environ.get("MVN", "mvn"),
        "-B",
        "-ntp",
        "-q",
        "-f",
        here / "pom.xml",
        "-Dmdep.outputFile=" + str(json_cp),
        "org.apache.maven.plugins:maven-dependency-plugin:3.11.0:build-classpath",
    ],
    check=True,
)
cp = os.pathsep.join(
    [
        str(work),
        (release / "classpath.txt").read_text().strip(),
        json_cp.read_text().strip(),
    ]
)


def method(source, start):
    pos = source.index(start)
    brace = source.index("{", pos)
    depth = 1
    for end in range(brace + 1, len(source)):
        depth += (source[end] == "{") - (source[end] == "}")
        if depth == 0:
            return source[pos : end + 1]
    raise ValueError(start)


official = (release / "upstream-model-order/OfficialRun.java").read_text()
setup = "\n".join(
    method(official, m)
    for m in [
        "public LayoutConfigurator preferEdgesWeightedConfigurator(",
        "private void applyDefaultConfiguration(",
        "private void ensureSensibleLabelSize(",
        "private void computeLabelSize(",
    ]
)
template = (here / "Export.java.in").read_text()
if args.routing_test:
    routing = (Path(os.environ["ELK_UPSTREAM_DIR"]) / "test/org.eclipse.elk.alg.layered.test/src/org/eclipse/elk/alg/layered/p5edges/BasicEdgeRouterTest.java").read_text()
    setup += "\n" + method(routing, "public LayoutConfigurator orthogonalConfigurator(")
    setup += "\n" + method(routing, "private LayoutConfigurator configuratorFor(")
    template = template.replace("official.preferEdgesWeightedConfigurator()", "official.orthogonalConfigurator()").replace("import org.eclipse.elk.core.options.CoreOptions;", "import org.eclipse.elk.core.options.*;")
    check = (here / "PublicRouteAssertions.java.in").read_text().replace("// ORIGINAL_ASSERTIONS", routing[routing.index("private static final double TOLERANCE"):routing.rindex("}")])
    (work / "PublicRouteAssertions.java").write_text(check)
    subprocess.run(["javac", "-cp", cp, "-d", work, work / "PublicRouteAssertions.java"], check=True)
(work / "Export.java").write_text(
    template.replace("// OFFICIAL_CONFIGURATION", setup)
)
subprocess.run(["javac", "-cp", cp, "-d", work, work / "Export.java"], check=True)
subprocess.run(
    [
        "java",
        "-Xmx1g",
        "-Djava.awt.headless=true",
        "-cp",
        cp,
        "comparison.Export",
        models / "realworld/ptolemy",
        work,
    ],
    check=True,
)
shutil.copytree(here.parents[3] / "packages/elk/lib", work / "lib", dirs_exist_ok=True)
shutil.copyfile(here / "bridge.dart.in", work / "bridge.dart")
worker = work / "native-layout"
subprocess.run(
    ["dart", "compile", "exe", work / "bridge.dart", "-o", worker], check=True
)
def layout_file(path):
    try:
        job = subprocess.run([worker, path, work / "dart"], capture_output=True, text=True, timeout=25)
        if job.returncode:
            return path.name, job.stderr
    except subprocess.TimeoutExpired:
        return path.name, "Layout exceeded 25 seconds"
    return path.name, None


with ThreadPoolExecutor(max_workers=4) as pool:
    failures = {name: message for name, message in pool.map(layout_file, sorted((work / "in").glob("*.json"))) if message}
(work / "failures.json").write_text(json.dumps(failures, indent=2))



matches = Counter()
records = []
for graph in sorted((work / "in").glob("*.json")):
    expected = canonical(json.loads((work / "java" / graph.name).read_text()))
    if graph.name in failures:
        records.append({"model": graph.name, "error": failures[graph.name]})
        continue
    actual = json.loads((work / "dart" / graph.name).read_text())
    fields = {field: same(actual[field], value) for field, value in expected.items()}
    for field, matched in fields.items():
        matches[field] += int(matched)
    matches["complete"] += int(all(fields.values()))
    records.append({"model": graph.name, **fields})
if len(records) != 550:
    raise RuntimeError(f"Expected 550 public layouts, found {len(records)}")
(work / "comparison.ndjson").write_text("".join(json.dumps(r) + "\n" for r in records))
(work / "summary.json").write_text(json.dumps(matches) + "\n")
print("Full public Dart geometry matches out of 550:", dict(matches), flush=True)
if args.require_match and matches["complete"] != 550:
    raise AssertionError(f"Public layout differences: see {work / 'comparison.ndjson'}")

if args.routing_test:
    # Pass only files that completed in this run. An old output cannot mask a crash.
    manifest = work / "successful-models.txt"
    manifest.write_text("".join(path.name+"\n" for path in sorted((work/"in").glob("*.json")) if path.name not in failures))
    subprocess.run(["java", "-cp", cp, "comparison.PublicRouteAssertions", work, manifest], check=True)
