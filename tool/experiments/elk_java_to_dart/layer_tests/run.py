"""Replay the network simplex layering phase and upstream layer assertions."""
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys

from original_assertions import topology

here = Path(__file__).resolve().parent
release = Path(sys.argv[1]).resolve()
work = release / "layer-tests"
work.mkdir(exist_ok=True)
jars = (release / "classpath.txt").read_text().strip()
classpath = str(work) + os.pathsep + jars
test = Path(os.environ["ELK_UPSTREAM_DIR"]) / (
    "test/org.eclipse.elk.alg.layered.test/src/org/eclipse/elk/alg/layered/"
    "p2layers/BasicLayerAssignmentTest.java"
)
if hashlib.sha256(test.read_bytes()).hexdigest() != "8d353177b644c2f9bb1da57881de31fdbd9d594ce8aaf89717dd844fa47af323":
    raise ValueError("Unexpected upstream BasicLayerAssignmentTest source")
source = test.read_text()
methods = source[source.index("    public void testNoLayerlessNodes"):source.rindex("}")]
methods = re.sub(r"^\s*@TestAfterProcessor\([^\n]*\)\s*$", "", methods, flags=re.MULTILINE)
assertion = work / "OriginalAssertions.java"
assertion.write_text((here / "OriginalAssertions.java.in").read_text().replace("// ORIGINAL_METHODS", methods))
subprocess.run(["javac", "-cp", jars, "-d", work, here / "StageSnapshot.java",
                here / "PhaseCases.java", assertion], check=True)

def java(main):
    return ["java", "-cp", classpath, main]

reference = work / "java.ndjson"
with reference.open("w") as stream:
    subprocess.run(java("PhaseCases"), stdout=stream, check=True, timeout=90)
cases = [json.loads(line) for line in reference.read_text().splitlines()]
if len(cases) != 512:
    raise ValueError(f"Incomplete Java corpus: {len(cases)}")

shutil.copytree(here.parents[3] / "packages/elk/lib", work / "lib", dirs_exist_ok=True)
shutil.copyfile(here / "bridge.dart.in", work / "bridge.dart")
subprocess.run(["dart", "compile", "exe", "bridge.dart", "-o", "layer"], cwd=work, check=True)
inputs = work / "inputs.ndjson"
inputs.write_text("".join(json.dumps(graph) + "\n" for graph, expected in cases))
result = work / "dart.ndjson"
with inputs.open() as stream, result.open("w") as output:
    subprocess.run([work / "layer"], stdin=stream, stdout=output, check=True, timeout=90)
actual = [json.loads(line) for line in result.read_text().splitlines()]
if len(actual) != len(cases):
    raise ValueError(f"Incomplete native output: {len(actual)}/{len(cases)}")
for idx, ((graph, expected), measured) in enumerate(zip(cases, actual)):
    if measured != expected:
        differing = [field for field in expected if measured.get(field) != expected[field]]
        raise ValueError(f"Case {idx}: {differing} differ. See {work}")
print(f"{len(actual)} complete native layering outputs match stock Java.")

# The final 64 cases deliberately retain self loops, which P2 normally never
# receives. Java ignores them inside the optimizer. Its official *pipeline*
# check assumes pre-phase self-loop removal and hence applies to the first 448.
topologies = [topology(graph) for graph in actual[:448]]
subprocess.run(java("OriginalAssertions"), input="\n".join(topologies) + "\n", text=True, check=True)
bridge = (work / "bridge.dart").read_text()
call = "GeneratedNetworkSimplexLayerer().process(graph);"
if bridge.count(call) != 1:
    raise ValueError("Unexpected stage invocation")
(work / "skip.dart").write_text(bridge.replace(call, ""))
subprocess.run(["dart", "compile", "exe", "skip.dart", "-o", "skip"], cwd=work, check=True)
skipped = json.loads(subprocess.check_output([work / "skip"], input=json.dumps(cases[0][0])+"\n", text=True))
if skipped["layers"] == cases[0][1]["layers"]:
    raise ValueError("Skipping phase preserved expected layers on diamond graph")
bad = subprocess.run(java("OriginalAssertions"), input=topology(skipped)+"\n", text=True, capture_output=True)
if not bad.returncode or "OriginalAssertions.testNoLayerlessNodes(" not in bad.stderr:
    raise ValueError(f"Original test did not reject skipped P2: {bad.stderr}")
print("Skipping P2 disagreed with stock Java and failed its original no-layerless-nodes assertion.")
