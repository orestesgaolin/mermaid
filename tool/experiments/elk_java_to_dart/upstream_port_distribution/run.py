"""Run unmodified ELK 0.12.2 JUnit port-distribution tests against native Dart."""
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
upstream = Path(os.environ["ELK_UPSTREAM_DIR"])
prefix = "org/eclipse/elk/alg/layered/"
test_root = upstream / "test/org.eclipse.elk.alg.layered.test/src" / prefix
test_name = "AbstractBarycenterPortDistributorTest"
sources = {
    f"p3order/{test_name}.java": "e28799a7348097af8116dfd668778dc972e1a269d1655893c1a968086a7bc9db",
    "intermediate/greedyswitch/TestGraphCreator.java": "bdd54023b4b83a317b8184c29e4c07dd9926ed5b50366b255e4cdff439d12752",
}
for path, digest in sources.items():
    if hashlib.sha256((test_root / path).read_bytes()).hexdigest() != digest:
        raise ValueError(f"{path} differs from ELK v0.12.2")

upstream_tests = (test_root / next(iter(sources))).read_text()
methods = set(re.findall(r"@Test\s+public void (\w+)\(", upstream_tests))
if len(methods) != 6:
    raise ValueError(f"Expected six upstream test methods, found {methods}")

work = release / "upstream-port-distribution"
stock = work / "stock"
stock.mkdir(parents=True, exist_ok=True)
deps = (release / "classpath.txt").read_text().strip()
binary = next(Path(j) for j in deps.split(os.pathsep)
              if Path(j).name == "org.eclipse.elk.alg.layered-0.12.2.jar")
# Upstream JUnit fixtures and signed production classes share Java packages.
with zipfile.ZipFile(binary) as jar:
    for name in jar.namelist():
        if name.startswith(prefix) and name.endswith(".class"):
            jar.extract(name, stock)
classpath = str(stock) + os.pathsep + deps
subprocess.run(["javac", "-cp", classpath, "-d", stock,
                *(test_root / path for path in sources)], check=True)


def junit(label, cp, *options, expect_failure=False):
    result = subprocess.run(["java", *options, "-cp", cp, "org.junit.runner.JUnitCore",
                             f"org.eclipse.elk.alg.layered.p3order.{test_name}"],
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=60)
    (work / f"{label}.log").write_text(result.stdout)
    if expect_failure:
        if result.returncode == 0 or "java.lang.AssertionError" not in result.stdout:
            raise RuntimeError(f"Disabled port sorting did not fail the original assertion:\n{result.stdout}")
    else:
        print(result.stdout, flush=True)
        result.check_returncode()
        if f"OK ({len(methods)} tests)" not in result.stdout:
            raise ValueError(f"Incomplete {label} JUnit result")
    return result.stdout


junit("stock", classpath)
shutil.copytree(here.parents[3] / "packages/elk/lib", work / "lib", dirs_exist_ok=True)
shutil.copyfile(here / "bridge.dart.in", work / "bridge.dart")
exe = work / "ports"
subprocess.run(["dart", "compile", "exe", "bridge.dart", "-o", exe], cwd=work, check=True)

# Replace the sweep dispatch only. The original JUnit fixtures keep their Java
# graph objects, including the actual expected LPort object identities.
with zipfile.ZipFile(release / "org.eclipse.elk.alg.layered-0.12.2-sources.jar") as jar:
    original = jar.read(prefix + "p3order/AbstractBarycenterPortDistributor.java").decode()
method = original.index("public boolean distributePortsWhileSweeping(")
start = original.index("{", method)
end = original.index("}", original.index("return false;", start))
patched = original[:start] + "{ return DartPortDistributor.distribute(this, nodeOrder, currentIndex, isForwardSweep); }" + original[end + 1:]
source = work / "AbstractBarycenterPortDistributor.java"
source.write_text(patched)
overlay = work / "bridge-classes"
overlay.mkdir(exist_ok=True)
subprocess.run(["javac", "-cp", classpath, "-d", overlay, source, here / "DartPortDistributor.java"], check=True)
cp = str(overlay) + os.pathsep + classpath
log = junit("dart", cp, f"-Delk.dart.exe={exe}")
calls = re.findall(r"Dart port sweep: (\w+)", log)
if set(calls) != methods:
    raise ValueError(f"Missing native test participation: {methods - set(calls)}")
print(f"{len(methods)} original port distribution JUnit cases exercised {len(calls)} native Dart sweep calls.")

# A worker returning the current order must fail the original order checks.
marker = "distributor.distributePortsWhileSweeping(order, step[0], step[1]);"
bridge = (work / "bridge.dart").read_text()
if bridge.count(marker) != 1:
    raise ValueError("Unexpected bridge call site for the negative control")
mutant = work / "unchanged_order.dart"
mutant.write_text(bridge.replace(marker, ""))
bad_exe = work / "unchanged_order"
subprocess.run(["dart", "compile", "exe", mutant, "-o", bad_exe], cwd=work, check=True)
bad = junit("unchanged-order", cp, f"-Delk.dart.exe={bad_exe}", expect_failure=True)
failures = set(re.findall(
    rf"^\d+\) (\w+)\(org\.eclipse\.elk\.alg\.layered\.p3order\.{test_name}\)\n"
    r"java\.lang\.AssertionError:\s*Expected: is <\[", bad, re.MULTILINE))
if failures != methods:
    raise AssertionError(f"Expected all official order assertions to catch unchanged ports; caught {failures}")
print(f"Unchanged-order negative control failed all {len(failures)} upstream JUnit assertions as expected.")
