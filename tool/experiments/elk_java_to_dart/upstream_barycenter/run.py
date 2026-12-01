"""Run unchanged upstream JUnit assertions against stock Java and native Dart barycenters."""
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import sys
import zipfile

here = Path(__file__).resolve().parent
release = Path(sys.argv[1]).resolve()
upstream = Path(os.environ["ELK_UPSTREAM_DIR"])
prefix = "org/eclipse/elk/alg/layered/"
test_root = upstream / "test/org.eclipse.elk.alg.layered.test/src" / prefix
p3 = "org.eclipse.elk.alg.layered.p3order."
bary_test = p3 + "BarycenterHeuristicTest"
tree_test = p3 + "counting.BinaryIndexedTreeTest"
sources = {
    "p3order/BarycenterHeuristicTest.java": "9b90489a0c3138b66e4d62205f1bcb6e32a1726f0ff145460c3b261db81bc728",
    "p3order/counting/BinaryIndexedTreeTest.java": "ad1c131b6c5880f4e339ef953bf602b7ab6f522a369b6ba5a65ed7f2c2c0dd38",
    "intermediate/greedyswitch/TestGraphCreator.java": "bdd54023b4b83a317b8184c29e4c07dd9926ed5b50366b255e4cdff439d12752",
}
for path, digest in sources.items():
    if hashlib.sha256((test_root / path).read_bytes()).hexdigest() != digest:
        raise ValueError(f"{path} differs from ELK v0.12.2")
deps = (release / "classpath.txt").read_text().strip()
binary = next(Path(j) for j in deps.split(os.pathsep)
              if Path(j).name == "org.eclipse.elk.alg.layered-0.12.2.jar")
work = release / "upstream-barycenter"
work.mkdir(exist_ok=True)
stock = work / "stock"
stock.mkdir(exist_ok=True)
# Tests share Java packages with the signed release. Keep all layered classes
# on the same local code source while exercising the published class bytes.
with zipfile.ZipFile(binary) as jar:
    for name in jar.namelist():
        if name.startswith(prefix) and name.endswith(".class"):
            jar.extract(name, stock)
classpath = str(stock) + os.pathsep + deps
subprocess.run(["javac", "-cp", classpath, "-d", stock,
                *(test_root / name for name in sources)], check=True)


def junit(label, cp, classes, options=()):
    result = subprocess.run(["java", *options, "-cp", cp, "org.junit.runner.JUnitCore", *classes],
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    (work / f"{label}.log").write_text(result.stdout)
    print(result.stdout, flush=True)
    result.check_returncode()
    return result.stdout


junit("stock", classpath, [tree_test, bary_test])
shutil.copytree(here.parents[3] / "packages/elk/lib", work / "lib", dirs_exist_ok=True)
shutil.copyfile(here / "bridge.dart.in", work / "bridge.dart")
exe = work / "barycenter"
subprocess.run(["dart", "compile", "exe", "bridge.dart", "-o", exe], cwd=work, check=True)

# Replace the exact method dispatch, leaving the fixture, subsequent sorting, constraint resolver and JUnit assertions intact.
source_path = prefix + "p3order/BarycenterHeuristic.java"
with zipfile.ZipFile(release / "org.eclipse.elk.alg.layered-0.12.2-sources.jar") as jar:
    original = jar.read(source_path).decode()
dispatch = "calculateBarycenters(layer, forward);\n            fillInUnknownBarycenters(layer, preOrdered);"
if original.count(dispatch) != 1:
    raise ValueError("Unexpected upstream barycenter method dispatch")
overlay = work / "bridge-classes"
overlay.mkdir(exist_ok=True)
source = work / "BarycenterHeuristic.java"
randomize = "randomizeBarycenters(layer);"
if original.count(randomize) != 1:
    raise ValueError("Unexpected upstream randomization dispatch")
source.write_text(original.replace(dispatch, "DartBarycenter.run(this, layer, preOrdered, forward, false);")
                  .replace(randomize, "DartBarycenter.run(this, layer, preOrdered, forward, true);"))
subprocess.run(["javac", "-cp", classpath, "-d", overlay, source, here / "DartBarycenter.java"], check=True)
log = junit("dart", str(overlay) + os.pathsep + classpath, [bary_test],
            [f"-Delk.dart.exe={exe}"])
# Every original JUnit case must call the matching Dart operation.
exercised = {line.split()[-1] for line in log.splitlines() if "Native barycenter calculate " in line}
expected = {
    "minimizeCrossings_removesCrossingInSimpleCross", "fillingInUnknownBarycenters",
    "assumingFixedPortOrder_givenSimplePortOrderCross_removesCrossingIndependentOfRandom",
    "assumingFixedPortOrder_givenSimplePortOrderCross_removesCrossingBackwards",
    "inLayerEdges", "northSouthEdges",
}
if exercised != expected:
    raise RuntimeError(f"Mismatch in native Dart participation: {exercised ^ expected}")
if log.count("Native barycenter randomize mockRandomizeFirstLayer") != 2:
    raise RuntimeError("Expected both randomized first-layer orders to exercise native Dart")
print("All 7 original barycenter JUnit cases exercised native Dart, including both first-layer orders.")
