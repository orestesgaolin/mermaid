"""Run generated label phases in upstream's full layouts, with upstream assertions."""

from pathlib import Path
import os, re, shutil, subprocess, sys, zipfile

here = Path(__file__).resolve().parent
release = Path(sys.argv[1]).resolve()
work = release / "edge-labels"
work.mkdir(exist_ok=True)
classes = work / "classes"
classes.mkdir(exist_ok=True)
repo = here.parents[3]
modelroot = Path(
    os.environ.get("ELK_MODELS_DIR", release / "upstream-model-order/models")
)
tests = (
    Path(os.environ["ELK_UPSTREAM_DIR"])
    / "test/org.eclipse.elk.alg.layered.test/src/org/eclipse/elk/alg/layered/intermediate"
)
pkg = "org/eclipse/elk/alg/layered/intermediate/"
cp = (
    (release / "upstream-forster/text-classpath.txt").read_text().strip()
    + os.pathsep
    + (release / "classpath.txt").read_text().strip()
)
jsonpath = release / "public-layout/json-classpath.txt"
if not jsonpath.exists():
    jsonpath = work / "json-classpath.txt"
    subprocess.run(
        [
            os.environ.get("MVN", "mvn"),
            "-B",
            "-ntp",
            "-q",
            "-f",
            here.parent / "public_layout/pom.xml",
            f"-Dmdep.outputFile={jsonpath}",
            "org.apache.maven.plugins:maven-dependency-plugin:3.11.0:build-classpath",
        ],
        check=True,
    )
cp += os.pathsep + jsonpath.read_text().strip()
binary = next(
    Path(j)
    for j in cp.split(os.pathsep)
    if Path(j).name == "org.eclipse.elk.alg.layered-0.12.2.jar"
)
with zipfile.ZipFile(binary) as jar:
    for name in jar.namelist():
        if name.rpartition("/")[0] == pkg[:-1] and name.endswith(".class"):
            jar.extract(name, classes)
sources = [here / "State.java", here / "Probe.java"]
with zipfile.ZipFile(release / "org.eclipse.elk.alg.layered-0.12.2-sources.jar") as jar:
    for phase, cls in enumerate(
        [
            "LabelDummyInserter",
            "LabelDummySwitcher",
            "LabelSideSelector",
            "LabelDummyRemover",
            "EndLabelPreprocessor",
            "EndLabelSorter",
            "EndLabelPostprocessor",
        ]
    ):
        src = jar.read(pkg + cls + ".java").decode()
        match = re.search(
            r"public void process\(final LGraph (\w+), final IElkProgressMonitor (\w+)\)\s*\{",
            src,
        )
        g, mon = match.groups()
        src = (
            src[: match.end()]
            + f"comparison.Probe.run({phase},{g},()->original({g},{mon}));}}\n"
            + match[0].replace("public void process", "private void original")
            + src[match.end() :]
        )
        f = work / (cls + ".java")
        f.write_text(src)
        sources.append(f)


def body(src, start):
    a = src.index(start)
    i = src.index("{", a)
    depth = 1
    for j in range(i + 1, len(src)):
        depth += (src[j] == "{") - (src[j] == "}")
        if not depth:
            return src[a : j + 1]
    raise ValueError(start)


original = (release / "upstream-model-order/OfficialRun.java").read_text()
methods = [
    body(original, m)
    for m in [
        "private void applyDefaultConfiguration(",
        "private void ensureSensibleLabelSize(",
        "private void computeLabelSize(",
    ]
]
side = (tests / "LabelSideSelectorTest.java").read_text()
remover = (tests / "LabelDummyRemoverTest.java").read_text()
methods += [
    body(side, "public void configurator("),
    body(side, "public void testRemovedNodes(").replace(
        "testRemovedNodes", "checkSides"
    ),
    body(remover, "public void testRemovedNodes(").replace(
        "testRemovedNodes", "checkRemoval"
    ),
]
sorter = (tests / "EndLabelSorterTest.java").read_text()
methods += [
    body(sorter, n)
    for n in (
        "public void testCorrectOrder(",
        "private void testNode(",
        "private void failIfUnsorted(",
    )
]
f = work / "LabelCases.java"
f.write_text(
    (here / "LabelCases.java.in").read_text().replace("// UPSTREAM", "\n".join(methods))
)
sources.append(f)
subprocess.run(["javac", "-cp", cp, "-d", classes, *sources], check=True)
rev = "ac5af2ba511c0037e4f347e8bd91f013950951c7"
files = subprocess.check_output(
    [
        "git",
        "-C",
        modelroot,
        "ls-tree",
        "-r",
        "--name-only",
        rev,
        "tests/layered/edge_label_placement",
        "tests/layered/labels",
        "tests/layered/labels_ordering",
        "tickets/layered/599_unimportantPortIndex.elkt",
    ],
    text=True,
).splitlines()
fixtures = []
for f in files:
    if not f.endswith(".elkt"):
        continue
    dest = work / f.replace("/", "_")
    dest.write_bytes(
        subprocess.check_output(["git", "-C", modelroot, "show", f"{rev}:{f}"])
    )
    fixtures.append(dest)
shutil.copytree(repo / "packages/elk/lib", work / "lib", dirs_exist_ok=True)
shutil.copyfile(here / "worker.dart.in", work / "worker.dart")
exe = work / "worker"
subprocess.run(["dart", "compile", "exe", work / "worker.dart", "-o", exe], check=True)
subprocess.run(
    [
        "java",
        "-Djava.awt.headless=true",
        "-Xmx1g",
        f"-Dlabel.worker={exe}",
        f"-Dlabel.mismatch={work / 'mismatch.json'}",
        "-cp",
        str(classes) + os.pathsep + cp,
        "comparison.LabelCases",
        modelroot / "realworld/ptolemy",
        *fixtures,
    ],
    check=True,
    timeout=900,
)

# Check the public importer, phase order and exporter together.
sys.dont_write_bytecode = True
from public import compare

compare(here, work, cp)
