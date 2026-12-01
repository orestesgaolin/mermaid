"""Compare complete P1 output between published ELK 0.12.2 and native Dart."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

here = Path(__file__).resolve().parent
release = Path(sys.argv[1]).resolve()
work = release / "cycle-stage"
work.mkdir(exist_ok=True)
jars = (release / "classpath.txt").read_text().strip()
classpath = str(work) + os.pathsep + jars

# BasicCycleBreakerTest uses the Eclipse-only LayoutTestRunner. Keep its exact
# executable assertion, DFS fields and helpers, and supply our post-P1 graph.
test = Path(os.environ["ELK_UPSTREAM_DIR"]) / (
    "test/org.eclipse.elk.alg.layered.test/src/org/eclipse/elk/alg/layered/"
    "p1cycles/BasicCycleBreakerTest.java"
)
if hashlib.sha256(test.read_bytes()).hexdigest() != "88787fc56a4ab951155d9e92a16966fba77eacf2504e9edd193550e0de1e8402":
    raise ValueError("Unexpected upstream BasicCycleBreakerTest source")
source = test.read_text()
assertion = source[source.index("    private static final int DFS_UNVISITED"):source.rindex("}")]
assertion = "\n".join(line for line in assertion.splitlines() if not line.strip().startswith("@TestAfterProcessor"))
test_class = work / "OfficialAcyclic.java"
test_class.write_text((here / "OfficialAcyclic.java.in").read_text().replace("// UPSTREAM_ASSERTION", assertion))
subprocess.run(["javac", "-cp", jars, "-d", work, here / "StageSnapshot.java",
                here / "PhaseCases.java", test_class], check=True)

def java(main):
    return ["java", "-cp", classpath, main]

reference = work / "java.ndjson"
with reference.open("w") as stream:
    subprocess.run(java("PhaseCases"), stdout=stream, check=True, timeout=90)
cases = [json.loads(line) for line in reference.read_text().splitlines()]
modes = ["greedy", "depthFirst", "interactive", "modelOrder", "greedyModelOrder"]
for mode in modes:
    if sum(graph["strategy"] == mode for graph, expected in cases) != 128:
        raise ValueError(f"{mode}: incomplete Java test corpus")

shutil.copytree(here.parents[3] / "packages/elk/lib", work / "lib", dirs_exist_ok=True)
shutil.copyfile(here / "bridge.dart.in", work / "bridge.dart")
subprocess.run(["dart", "compile", "exe", "bridge.dart", "-o", "cycle"], cwd=work, check=True)
inputs = work / "inputs.ndjson"
inputs.write_text("".join(json.dumps(graph) + "\n" for graph, _ in cases))
output = work / "dart.ndjson"
with inputs.open() as stream, output.open("w") as result:
    subprocess.run([work / "cycle"], stdin=stream, stdout=result, check=True, timeout=90)
actual = [json.loads(line) for line in output.read_text().splitlines()]
if len(actual) != len(cases):
    raise ValueError(f"Incomplete native output: {len(actual)}/{len(cases)}")
for idx, ((graph, expected), measured) in enumerate(zip(cases, actual)):
    if measured != expected:
        differing = [field for field in measured if measured[field] != expected[field]]
        raise ValueError(f"{graph['strategy']}, line {idx + 1}: {differing} differ. See {work}")
print(f"{len(actual)} exact phase outputs, 128 per strategy, including post-phase RNG state.")

def topology(output):
    nodes = output["nodes"]
    ports = output["ports"]
    return " ".join(map(str, [len(nodes), *(ports[endpoint][0] for edge in output["edges"] for endpoint in edge[:2])]))

# The first 32 inputs per strategy have unique model indices and no retained
# self loops, as supplied by the normal graph importer and pre-phase processors.
topologies = [topology(graph) for idx, graph in enumerate(actual) if idx % 128 < 32]
subprocess.run(java("OfficialAcyclic"), input="\n".join(topologies) + "\n", text=True, check=True)

# Remove the actual phase call, then replay an input containing a source feeding
# a directed cycle. Both the exact-state comparison and the original assertion
# must reject this output.
hook = "generatedCycleStage(strategy).process(graph);"
bridge = (work / "bridge.dart").read_text()
if bridge.count(hook) != 1:
    raise ValueError("Expected exactly one cycle breaker invocation")
(work / "skip.dart").write_text(bridge.replace(hook, ""))
subprocess.run(["dart", "compile", "exe", "skip.dart", "-o", "skip"], cwd=work, check=True)
skipped = json.loads(subprocess.check_output([work / "skip"], input=json.dumps(cases[0][0]) + "\n", text=True))
if skipped["edges"] == cases[0][1]["edges"]:
    raise ValueError("Skipping phase preserved expected edge directions on the directed cycle")
bad = subprocess.run(java("OfficialAcyclic"), input=topology(skipped) + "\n", text=True, capture_output=True)
if not bad.returncode or "AssertionError: Cycle detected!" not in bad.stderr:
    raise ValueError(f"Original cycle assertion did not reject skipped P1: {bad.stderr}")
print("Skipping P1 disagreed with stock Java on edge directions and failed the original acyclicity assertion.")
