"""Run unmodified ELK 0.12.2 crossing-count assertions against Java and native Dart."""
import hashlib
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import zipfile

here = Path(__file__).resolve().parent
release = Path(sys.argv[1]).resolve()
prefix = "org/eclipse/elk/alg/layered/"
test_root = Path(os.environ["ELK_UPSTREAM_DIR"]) / "test/org.eclipse.elk.alg.layered.test/src" / prefix
sources = {
    "p3order/counting/CrossingsCounterTest.java": "78c1afa3c5d30825ec6eae08cca64bcd18df9edb21c3cbbc6f47804665dab4b7",
    "intermediate/greedyswitch/InLayerEdgeTwoNodeCrossingCounterTest.java": "b848f577b6f51cdf4fce7d58548c9b2ac0d355a0a7a6bd884d919d7ff6d2d35e",
    "intermediate/greedyswitch/InLayerEdgeTestGraphCreator.java": "0c0ad4a852edcbae52b436f6115ed97ee362ee6462bcc2271afb815a38846fb8",
    "intermediate/greedyswitch/TestGraphCreator.java": "bdd54023b4b83a317b8184c29e4c07dd9926ed5b50366b255e4cdff439d12752",
}
for path, digest in sources.items():
    if hashlib.sha256((test_root / path).read_bytes()).hexdigest() != digest:
        raise ValueError(f"{path} differs from ELK v0.12.2")
tests = [path for path in sources if path.endswith("Test.java")]
methods = {method for path in tests for method in re.findall(
    r"^\s*@Test\s+public void (\w+)\(", (test_root / path).read_text(), re.M)}
if len(methods) != 34:
    raise ValueError(f"Expected 34 active test methods, found {methods}")

work = release / "upstream-crossing-count"
stock = work / "stock"
stock.mkdir(parents=True, exist_ok=True)
deps = (release / "classpath.txt").read_text().strip()
binary = next(Path(j) for j in deps.split(os.pathsep) if Path(j).name == "org.eclipse.elk.alg.layered-0.12.2.jar")
# Unsigned original tests and original signed classes share Java packages.
with zipfile.ZipFile(binary) as jar:
    for name in jar.namelist():
        if name.startswith(prefix) and name.endswith(".class"):
            jar.extract(name, stock)
classpath = str(stock) + os.pathsep + deps
subprocess.run(["javac", "-cp", classpath, "-d", stock, *(test_root / path for path in sources)], check=True)
junit_classes = ["org.eclipse.elk.alg.layered." + path.removesuffix(".java").replace("/", ".") for path in tests]


def junit(label, cp, *options, negative=False):
    result = subprocess.run(["java", *options, "-cp", cp, "org.junit.runner.JUnitCore", *junit_classes],
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=90)
    (work / f"{label}.log").write_text(result.stdout)
    if negative:
        failed = set(re.findall(
            r"^\d+\) (\w+)\([\w.]+Test\)\njava\.lang\.AssertionError:[^\n]*\s*Expected: is <\d+>",
            result.stdout, re.M))
        if not result.returncode or failed != methods:
            raise RuntimeError(f"Off-by-one control should fail the original assertions:\n{result.stdout}")
    else:
        print(result.stdout)
        result.check_returncode()
        if f"OK ({len(methods)} tests)" not in result.stdout:
            raise ValueError(f"Incomplete {label} JUnit result")
    return result.stdout


junit("stock", classpath)
with zipfile.ZipFile(release / "org.eclipse.elk.alg.layered-0.12.2-sources.jar") as jar:
    original = jar.read(prefix + "p3order/counting/CrossingsCounter.java").decode()
for method, in_layer in [("countCrossingsOnPorts", "false"), ("countInLayerCrossingsOnPorts", "true")]:
    # Only redirect the kernel. Port positions, order swaps and official assertions run on the JVM.
    start = original.index(" {", original.index(f"private int {method}(final Iterable<LPort> ports)"))
    end = original.index("return crossings;", start) + len("return crossings;")
    original = original[:start] + f" {{ return DartCrossingCount.count(ports, portPositions, indexTree, {in_layer});" + original[end:]
source = work / "CrossingsCounter.java"
source.write_text(original)
overlay = work / "bridged"
overlay.mkdir(exist_ok=True)
subprocess.run(["javac", "-cp", classpath, "-d", overlay, source, here / "DartCrossingCount.java"], check=True)
cp = str(overlay) + os.pathsep + classpath

shutil.copytree(here.parents[3] / "packages/elk/lib", work / "lib", dirs_exist_ok=True)
shutil.copyfile(here / "bridge.dart.in", work / "bridge.dart")
exe = work / "count"
subprocess.run(["dart", "compile", "exe", "bridge.dart", "-o", exe], cwd=work, check=True)
log = junit("dart", cp, f"-Delk.dart.exe={exe}")
calls = re.findall(r"Dart count (\w+) (between|inLayer)", log)
if {method for method, _ in calls} != methods or {kind for _, kind in calls} != {"between", "inLayer"}:
    raise AssertionError(f"Incomplete native participation: {calls}")
print(f"{len(methods)} official JUnit tests, {len(calls)} native crossing-count calls.")

# A one-crossing error must be rejected by the upstream numerical assertions,
# including the tests whose correct fixtures have zero crossings.
control = work / "off_by_one.dart"
bridge = (work / "bridge.dart").read_text()
if bridge.count("final result = crossings;") != 1:
    raise ValueError("Unexpected bridge output")
control.write_text(bridge.replace("final result = crossings;", "final result = crossings + 1;"))
mutant = work / "off_by_one"
subprocess.run(["dart", "compile", "exe", control, "-o", mutant], cwd=work, check=True)
junit("off-by-one", cp, f"-Delk.dart.exe={mutant}", negative=True)
print(f"Off-by-one negative control failed all {len(methods)} original JUnit tests as expected.")
