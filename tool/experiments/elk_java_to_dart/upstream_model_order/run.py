"""Replay the official forced-model-order test with the shipping Dart sorter.

Use ordering/run.py's output, the ELK v0.12.2 git checkout and the pinned
elk-models checkout. Java supplies the surrounding processors and test data.
"""
import argparse
import os
from pathlib import Path
import subprocess
import zipfile

ELK = "cd287dc28adc79628ebaaee93d4e47b9e54f4622"
MODELS = "ac5af2ba511c0037e4f347e8bd91f013950951c7"
PACKAGE = "org/eclipse/elk/alg/layered/p3order/"
here = Path(__file__).resolve().parent
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("ordering", type=Path)
parser.add_argument("elk", type=Path)
parser.add_argument("models", type=Path, nargs="?", help="local pinned elk-models checkout")
args = parser.parse_args()
release = args.ordering.resolve() / "0.12.2"
work = release / "upstream-model-order"
work.mkdir(exist_ok=True)
if args.models is None:
    if "ELK_MODELS_DIR" in os.environ:
        args.models = Path(os.environ["ELK_MODELS_DIR"])
    else:
        args.models = work / "models"
        if not (args.models / ".git").exists():
            args.models.mkdir(exist_ok=True)
            def git(*options):
                subprocess.run(["git", "-C", args.models, *options], check=True)
            git("init", "--quiet")
            git("remote", "add", "origin", "https://github.com/eclipse-elk/elk-models.git")
            git("sparse-checkout", "set", "realworld/ptolemy")
            git("fetch", "--quiet", "--depth=1", "--filter=blob:none", "origin", MODELS)
            git("checkout", "--quiet", "--detach", "FETCH_HEAD")
for path, pin, tracked in [(args.elk, ELK, ["test", "plugins/org.eclipse.elk.alg.layered/src"]),
                           (args.models, MODELS, ["realworld/ptolemy"])]:
    revision = subprocess.check_output(["git", "-C", path, "rev-parse", "HEAD"], text=True).strip()
    if revision != pin:
        raise ValueError(f"{path}: expected {pin}, got {revision}")
    subprocess.run(["git", "-C", path, "diff", "--quiet", "HEAD", "--", *tracked], check=True)
models = args.models.resolve() / "realworld/ptolemy"
if len(list(models.rglob("*.elkg"))) != 550:
    raise ValueError("Expected the complete pinned Ptolemy corpus (550 .elkg files)")
classpath = (release / "classpath.txt").read_text().strip()
binary = next(Path(j) for j in classpath.split(os.pathsep) if Path(j).name == "org.eclipse.elk.alg.layered-0.12.2.jar")
overlay = work / "overlay"
overlay.mkdir(exist_ok=True)
with zipfile.ZipFile(binary) as jar:
    for name in jar.namelist():
        if name.rpartition("/")[0] == PACKAGE[:-1] and name.endswith(".class"):
            jar.extract(name, overlay)

def method(code, signature):
    start = code.index(signature)
    i = code.index("{", start)
    depth = 1
    for end in range(i + 1, len(code)):
        depth += (code[end] == "{") - (code[end] == "}")
        if depth == 0:
            return code[start:end + 1]
    raise ValueError(signature)

up_test = (args.elk / "test/org.eclipse.elk.alg.layered.test/src" / PACKAGE /
           "ModelOrderBarycenterHeuristicTest.java").read_text()
framework = (args.elk / "test/org.eclipse.elk.alg.test/src/org/eclipse/elk/alg/test/framework/config/TestConfiguration.java").read_text()
methods = [
    method(up_test, "public void testModelOrderRespected("),
    method(up_test, "public LayoutConfigurator preferEdgesWeightedConfigurator("),
    method(framework, "private void applyDefaultConfiguration("),
    method(framework, "private void ensureSensibleLabelSize("),
    method(framework, "private void computeLabelSize(").replace("SWT.NORMAL", "java.awt.Font.PLAIN"),
]
runner = (here / "OfficialRun.java.in").read_text()
(work / "OfficialRun.java").write_text(runner.replace("// UPSTREAM_METHODS", "\n".join(methods)))

src = args.elk / "plugins/org.eclipse.elk.alg.layered/src" / PACKAGE
sorter = (src / "ModelOrderBarycenterHeuristic.java").read_text()
original = method(sorter, "public static void insertionSort(")
sorter = sorter.replace(original, original.split("{", 1)[0] + "{ OfficialSortBridge.sort(layer, barycenterHeuristic); }")
(work / "ModelOrderBarycenterHeuristic.java").write_text(sorter)
sweep = (src / "LayerSweepCrossingMinimizer.java").read_text()
original = method(sweep, "public void process(final LGraph")
observed = original.replace("progressMonitor.done();", "OfficialRun.check(layeredGraph); progressMonitor.done();")
if observed == original:
    raise ValueError("No post-phase hook")
(work / "LayerSweepCrossingMinimizer.java").write_text(sweep.replace(original, observed))
subprocess.run(["javac", "-cp", classpath, "-d", overlay, here / "OfficialSortBridge.java",
                work / "OfficialRun.java", work / "ModelOrderBarycenterHeuristic.java",
                work / "LayerSweepCrossingMinimizer.java"], check=True)

# Reuse the same native binary that passed the typed comparator differential.
worker = args.ordering.resolve() / "typed/sort"
command = ["java", "-Xmx1g", "-Djava.awt.headless=true", f"-Ddart.sort={worker}",
           "-cp", str(overlay) + os.pathsep + classpath, "org.eclipse.elk.alg.layered.p3order.OfficialRun", models]
subprocess.run(command, check=True)

# Exercise the official assertion's failure path by reversing native permutations.
bad = subprocess.run([command[0], "-Dreverse.sort.result=true", *command[1:]], capture_output=True, text=True)
failure = next((line for line in bad.stderr.splitlines() if "java.lang.AssertionError:" in line
                and "which is smaller than the previous model order" in line), None)
if bad.returncode == 0 or failure is None:
    raise RuntimeError(f"Reversed sorter did not fail the upstream ordering assertion: {bad.stderr}")
print("Reversed-permutation negative control:", failure, flush=True)
