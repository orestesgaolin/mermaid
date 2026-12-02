"""Replay all twelve supported BK configurations against native Dart on official placement models."""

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
models = Path(os.environ.get("ELK_MODELS_DIR", release / "upstream-model-order/models"))
work = release / "node-placement"
classes = work / "classes"
classes.mkdir(parents=True, exist_ok=True)
package = "org/eclipse/elk/alg/layered/p4nodes/bk/"
jarname = "org.eclipse.elk.alg.layered-0.12.2"
deps = (
    (release / "upstream-forster/text-classpath.txt").read_text().strip()
    + os.pathsep
    + (release / "classpath.txt").read_text().strip()
)
binary = next(
    Path(j) for j in deps.split(os.pathsep) if Path(j).name == jarname + ".jar"
)
with zipfile.ZipFile(binary) as jar:
    for entry in jar.namelist():
        if entry.startswith(package) and entry.endswith(".class"):
            jar.extract(entry, classes)

with zipfile.ZipFile(release / (jarname + "-sources.jar")) as jar:
    src = jar.read(package + "BKNodePlacer.java").decode()
start = 'monitor.begin("Brandes & Koepf node placement", 1);'
if src.count(start) != 1:
    raise ValueError("Unexpected BK entry")
src = src.replace(
    start,
    """monitor.begin("Compare native node placement", 1);
        Compare.run(layeredGraph, () -> original(layeredGraph, new org.eclipse.elk.core.util.BasicProgressMonitor()));
        monitor.done();
    }
    private void original(final LGraph layeredGraph, final IElkProgressMonitor monitor) {
        """
    + start,
)
(work / "BKNodePlacer.java").write_text(src)


def method(code, signature):
    start = code.index(signature)
    brace = code.index("{", start)
    depth = 1
    for end in range(brace + 1, len(code)):
        depth += (code[end] == "{") - (code[end] == "}")
        if depth == 0:
            return code[start : end + 1]
    raise ValueError(signature)


test = (
    upstream
    / "test/org.eclipse.elk.alg.layered.test/src/org/eclipse/elk/alg/layered/p4nodes/BasicNodePlacementTest.java"
)
if (
    hashlib.sha256(test.read_bytes()).hexdigest()
    != "45d88391adbaf9aa3bfb7f83f59473050624e5fe4fffcc8ecf02deb242de6a9d"
):
    raise ValueError("Unexpected BasicNodePlacementTest source")
original = method(test.read_text(), "public void testProperCoordinates(").replace(
    "public void", "public static void", 1
)
framework = (
    upstream
    / "test/org.eclipse.elk.alg.test/src/org/eclipse/elk/alg/test/framework/config/TestConfiguration.java"
).read_text()
defaults = "\n".join(
    method(framework, "private void " + s + "(")
    for s in (
        "applyDefaultConfiguration",
        "ensureSensibleLabelSize",
        "computeLabelSize",
    )
)
runner = (
    (here / "PlacementCases.java.in")
    .read_text()
    .replace("// ORIGINAL_ASSERTION", original)
    .replace(
        "// ORIGINAL_DEFAULTS", defaults.replace("SWT.NORMAL", "java.awt.Font.PLAIN")
    )
)
(work / "PlacementCases.java").write_text(runner)
subprocess.run(
    [
        "javac",
        "-cp",
        deps,
        "-d",
        classes,
        work / "BKNodePlacer.java",
        work / "PlacementCases.java",
        here / "Compare.java",
    ],
    check=True,
)
shutil.copytree(here.parents[3] / "packages/elk/lib", work / "lib", dirs_exist_ok=True)
shutil.copyfile(here / "bridge.dart.in", work / "bridge.dart")
worker = work / "worker"
subprocess.run(
    ["dart", "compile", "exe", work / "bridge.dart", "-o", worker], check=True
)
fixtures = work / "fixtures"
fixtures.mkdir(exist_ok=True)
revision = "ac5af2ba511c0037e4f347e8bd91f013950951c7"
for name in subprocess.check_output(
    [
        "git",
        "-C",
        models,
        "ls-tree",
        "-r",
        "--name-only",
        revision,
        "tests/layered/node_placement",
    ],
    text=True,
).splitlines():
    (fixtures / Path(name).name).write_bytes(
        subprocess.check_output(["git", "-C", models, "show", revision + ":" + name])
    )
if len(list(fixtures.glob("*.elkt"))) != 22:
    raise ValueError("Expected 22 official node-placement fixtures")
java = [
    "java",
    "-Xmx1g",
    "-Djava.awt.headless=true",
    f"-Dplacement.worker={worker}",
    "-cp",
    str(classes) + os.pathsep + deps,
    "org.eclipse.elk.alg.layered.p4nodes.bk.PlacementCases",
]
subprocess.run([*java, fixtures, models / "realworld/ptolemy"], check=True, timeout=600)
negative = subprocess.run(
    [java[0], "-Dplacement.drop=true", *java[1:], fixtures],
    capture_output=True,
    text=True,
    timeout=60,
)
if (
    not negative.returncode
    or "PlacementCases.testProperCoordinates" not in negative.stderr
):
    raise AssertionError(
        "Replacing native y coordinates with zero did not fail the upstream test"
    )
print(
    "Collapsing the native coordinates to zero failed BasicNodePlacementTest.testProperCoordinates."
)
