"""Run stock ComponentGroup against native Dart and its original JUnit tests with Dart decisions."""

import os
from pathlib import Path
import shutil
import subprocess
import sys
import zipfile

here = Path(__file__).resolve().parent
release = Path(sys.argv[1]).resolve()
upstream = Path(os.environ["ELK_UPSTREAM_DIR"])
work = release / "component-packing"
classes = work / "stock"
classes.mkdir(parents=True, exist_ok=True)
package = "org/eclipse/elk/alg/layered/components/"
name = "org.eclipse.elk.alg.layered-0.12.2"
deps = (release / "classpath.txt").read_text().strip()
binary = next(Path(j) for j in deps.split(os.pathsep) if Path(j).name == name + ".jar")
with zipfile.ZipFile(binary) as jar:
    for entry in jar.namelist():
        if entry.startswith(package) and entry.endswith(".class"):
            jar.extract(entry, classes)

shutil.copytree(here.parents[3] / "packages/elk/lib", work / "lib", dirs_exist_ok=True)
shutil.copyfile(here / "bridge.dart.in", work / "bridge.dart")
results = work / "decisions.bin"
subprocess.run(["dart", work / "bridge.dart", results], check=True)

cp = os.pathsep.join([str(classes), deps])
test = (
    upstream
    / "test/org.eclipse.elk.alg.layered.test/src"
    / package
    / "ComponentGroupTest.java"
)
subprocess.run(
    ["javac", "-cp", cp, "-d", classes, here / "PackingOracle.java", test], check=True
)
java = ["java", "-Dpacking.results=" + str(results)]
subprocess.run(
    [*java, "-cp", cp, "org.eclipse.elk.alg.layered.components.PackingOracle"],
    check=True,
)

with zipfile.ZipFile(release / (name + "-sources.jar")) as jar:
    source = jar.read(package + "ComponentGroup.java").decode()
entry = "protected boolean canAdd(final LGraph component) {"
if source.count(entry) != 1:
    raise ValueError("Unexpected ComponentGroup.canAdd entry")
source = source.replace(
    entry,
    entry
    + "\nreturn PackingOracle.dartCanAdd(this, component);\n}\nprivate boolean stockCanAdd(final LGraph component) {",
)
bridge = work / "ComponentGroup.java"
bridge.write_text(source)
patched = work / "patched"
patched.mkdir(exist_ok=True)
subprocess.run(["javac", "-cp", cp, "-d", patched, bridge], check=True)
junit = [
    *java,
    "-cp",
    os.pathsep.join([str(patched), cp]),
    "org.junit.runner.JUnitCore",
    "org.eclipse.elk.alg.layered.components.ComponentGroupTest",
]
subprocess.run(junit, check=True)
negative = work / "incorrect.bin"
negative.write_bytes(bytes(results.stat().st_size))
fault = subprocess.run(
    [arg.replace(str(results), str(negative)) for arg in junit],
    capture_output=True,
    text=True,
)
if fault.returncode == 0 or "java.lang.AssertionError" not in fault.stdout:
    raise AssertionError(
        "The original JUnit tests did not catch rejected valid components"
    )
print(
    "Negative control: original JUnit assertions rejected the deliberately incorrect Dart decisions."
)
