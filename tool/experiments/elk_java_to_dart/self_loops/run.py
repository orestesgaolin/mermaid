"""Verify every node's self-loop state against ELK 0.12.2 during full Java layouts."""

import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import zipfile

sys.dont_write_bytecode = True
from public import compare

here = Path(__file__).resolve().parent
release = Path(sys.argv[1]).resolve()
work = release / "self-loops"
work.mkdir(exist_ok=True)
classes = work / "classes"
classes.mkdir(exist_ok=True)
upstream = Path(os.environ["ELK_UPSTREAM_DIR"])
models = Path(os.environ.get("ELK_MODELS_DIR", release / "upstream-model-order/models"))
pkg = "org/eclipse/elk/alg/layered/intermediate/"
cp = (
    (release / "upstream-forster/text-classpath.txt").read_text().strip()
    + os.pathsep
    + (release / "classpath.txt").read_text().strip()
)
json_cp = release / "public-layout/json-classpath.txt"
if not json_cp.exists():
    json_cp = work / "json-classpath.txt"
    subprocess.run(
        [
            os.environ.get("MVN", "mvn"),
            "-B",
            "-ntp",
            "-q",
            "-f",
            here.parent / "public_layout/pom.xml",
            f"-Dmdep.outputFile={json_cp}",
            "org.apache.maven.plugins:maven-dependency-plugin:3.11.0:build-classpath",
        ],
        check=True,
    )
cp += os.pathsep + json_cp.read_text().strip()
binary = next(
    Path(j)
    for j in cp.split(os.pathsep)
    if Path(j).name == "org.eclipse.elk.alg.layered-0.12.2.jar"
)
with zipfile.ZipFile(binary) as jar:
    for name in jar.namelist():
        if name.startswith(pkg) and name.endswith(".class"):
            jar.extract(name, classes)
with zipfile.ZipFile(release / "org.eclipse.elk.alg.layered-0.12.2-sources.jar") as jar:
    phases = []
    for phase, cls in enumerate(
        [
            "SelfLoopPreProcessor",
            "SelfLoopPortRestorer",
            "SelfLoopRouter",
            "SelfLoopPostProcessor",
        ]
    ):
        src = jar.read(pkg + cls + ".java").decode()
        if phase == 0:
            src = src.replace(
                "SelfLoopHolder slHolder = SelfLoopHolder.install(lnode);",
                "comparison.Probe.before(lnode,0); SelfLoopHolder slHolder = SelfLoopHolder.install(lnode);",
            ).replace(
                "hidePorts(slHolder);",
                "hidePorts(slHolder); comparison.Probe.after(lnode);",
            )
        else:
            expression = re.search(r"private void processNode\(([^)]*)\)\s*\{", src)
            args = re.findall(r"final [\w<>]+ (\w+)", expression[1])
            n = "lNode" if phase == 3 else "slHolder.getLNode()"
            wrap = f"comparison.Probe.before({n},{phase}); original({', '.join(args)}); comparison.Probe.after({n}); }}\n private void original({expression[1]}) {{"
            if phase == 2:
                wrap = wrap.replace(
                    " original(slHolder, labelManager, slRouter, monitor);",
                    " try { original(slHolder, labelManager, slRouter, monitor); } catch(IndexOutOfBoundsException ex) { comparison.Probe.checkBoundsFailure(slHolder.getLNode()); throw ex; }",
                )
            src = src[: expression.end()] + wrap + src[expression.end() :]
        f = work / (cls + ".java")
        f.write_text(src)
        phases.append(f)
tests = upstream / "test/org.eclipse.elk.alg.layered.test/src" / pkg
sources = [
    here / "Probe.java",
    here / "Run.java",
    here / "Seeded.java",
    here.parent / "cycle_models/Models.java",
    tests / "SelfLoopPreprocessorTest.java",
    tests / "loops/SelfLoopTestGraphCreator.java",
    *phases,
]
official = {
    "loops/SelfLoopHolderTest": {"SelfLoopHolder.install(": "comparison.Probe.holder("},
    "loops/ordering/PortRestorerTest": {
        "new PortRestorer().restorePorts(": "comparison.Probe.restore("
    },
    "loops/routing/RoutingDirectorTest": {
        "SelfLoopHolder.install(": "comparison.Probe.holder(",
        "new RoutingDirector().determineLoopRoutes(": "comparison.Probe.direct(",
    },
    "loops/routing/LabelPlacerTest": {
        "SelfLoopHolder.install(": "comparison.Probe.holder(",
        "new RoutingDirector().determineLoopRoutes(": "comparison.Probe.direct(",
        "new LabelPlacer().placeLabels(": "comparison.Probe.place(",
    },
}
for path, changes in official.items():
    text = (tests / (path + ".java")).read_text()
    for old, new in changes.items():
        if old not in text:
            raise ValueError((path, old))
        text = text.replace(old, new)
    dest = work / (Path(path).name + ".java")
    dest.write_text(text)
    sources.append(dest)
subprocess.run(["javac", "-cp", cp, "-d", classes, *sources], check=True)
rev = "ac5af2ba511c0037e4f347e8bd91f013950951c7"
files = subprocess.check_output(
    [
        "git",
        "-C",
        models,
        "ls-tree",
        "-r",
        "--name-only",
        rev,
        "tests/layered/self_loops",
    ],
    text=True,
).splitlines()
if len(files) != 6:
    raise AssertionError(files)
fixtures = []
for f in files:
    dest = work / Path(f).name
    dest.write_bytes(
        subprocess.check_output(["git", "-C", models, "show", f"{rev}:{f}"])
    )
    fixtures.append(dest)
shutil.copytree(here.parents[3] / "packages/elk/lib", work / "lib", dirs_exist_ok=True)
shutil.copyfile(here / "worker.dart.in", work / "worker.dart")
exe = work / "worker"
subprocess.run(["dart", "compile", "exe", work / "worker.dart", "-o", exe], check=True)
subprocess.run(
    [
        "java",
        "-ea:org.eclipse.elk.alg.layered.intermediate.loops.SelfLoopHolder",
        "--add-opens",
        "java.base/java.util=ALL-UNNAMED",
        "-Xmx1g",
        f"-Dselfloop.worker={exe}",
        f"-Dselfloop.mismatch={work / 'mismatch.json'}",
        "-cp",
        str(classes) + os.pathsep + cp,
        "comparison.Run",
        models / "realworld/ptolemy",
        *fixtures,
    ],
    check=True,
    timeout=600,
)

compare(release, here, work, cp)
