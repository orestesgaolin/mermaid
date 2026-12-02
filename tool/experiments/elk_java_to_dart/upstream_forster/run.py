"""Run ELK's original Forster assertions with its two official ticket models."""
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
models = Path(os.environ.get("ELK_MODELS_DIR", release / "upstream-model-order/models"))
work = release / "upstream-forster"
work.mkdir(exist_ok=True)
package = "org/eclipse/elk/alg/layered/p3order/"
test = upstream / "test/org.eclipse.elk.alg.layered.test/src" / package / "ForsterConstraintResolverTest.java"
if hashlib.sha256(test.read_bytes()).hexdigest() != "bf9ae053f7e4218ae9bc573606d7f123cd31f3b270bbe1478174f1c9aac3c79d":
    raise ValueError("Unexpected upstream Forster test")
source = test.read_text()
fixtures = []
for name in re.findall(r'new ModelResourcePath\("([^"]+)"\)', source):
    path = work / Path(name).name
    revision = "ac5af2ba511c0037e4f347e8bd91f013950951c7"
    path.write_bytes(subprocess.check_output(["git", "-C", models, "show", f"{revision}:{name}"]))
    fixtures.append(path)
if len(fixtures) != 2:
    raise ValueError("Expected both original issue 528 fixtures")

# Resolve the official textual graph parser separately from the other JVM tests.
text_cp = work / "text-classpath.txt"
subprocess.run([os.environ.get("MVN", "mvn"), "-B", "-ntp", "-q", "-f", here / "pom.xml",
                "-Dmdep.outputFile=" + str(text_cp),
                "org.apache.maven.plugins:maven-dependency-plugin:3.11.0:build-classpath"], check=True)
deps = text_cp.read_text().strip() + os.pathsep + (release / "classpath.txt").read_text().strip()
binary = next(Path(j) for j in deps.split(os.pathsep) if Path(j).name == "org.eclipse.elk.alg.layered-0.12.2.jar")
resolver, classes = work / "resolver", work / "classes"
resolver.mkdir(exist_ok=True)
classes.mkdir(exist_ok=True)
with zipfile.ZipFile(binary) as jar:
    for name in jar.namelist():
        if name.rpartition("/")[0] == package[:-1] and name.endswith(".class"):
            jar.extract(name, resolver)

def method(code, signature):
    start = code.index(signature)
    body = code.index("{", start)
    depth = 1
    for end in range(body + 1, len(code)):
        depth += (code[end] == "{") - (code[end] == "}")
        if depth == 0:
            return code[start:end + 1]
    raise ValueError(signature)

def replace_once(code, old, new):
    if code.count(old) != 1:
        raise ValueError(old)
    return code.replace(old, new)

framework = (upstream / "test/org.eclipse.elk.alg.test/src/org/eclipse/elk/alg/test/framework/config/TestConfiguration.java").read_text()
methods = [method(source, "public void testSuccessorConstraints("), method(source, "public void testNonOverlappingLayoutUnits("),
           method(framework, "private void applyDefaultConfiguration("), method(framework, "private void ensureSensibleLabelSize("),
           method(framework, "private void computeLabelSize(").replace("SWT.NORMAL", "java.awt.Font.PLAIN")]
runner = work / "OfficialForster.java"
runner.write_text((here / "OfficialForster.java.in").read_text().replace("// UPSTREAM_METHODS", "\n".join(methods)))

src = upstream / "plugins/org.eclipse.elk.alg.layered/src" / package
stage = (src / "ForsterConstraintResolver.java").read_text()
stage = replace_once(stage, "private boolean constraintsBetweenNonDummies", """
    private final java.util.Map<LNode, Integer> initialPositions = new java.util.IdentityHashMap<>();
    private boolean constraintsBetweenNonDummies""")
stage = replace_once(stage, "initAtNodeLevel(nodeOrder[l][n], true);",
                     "initialPositions.put(nodeOrder[l][n], n);\n        initAtNodeLevel(nodeOrder[l][n], true);")
entry = "public void processConstraints(final List<LNode> nodes) {"
stage = replace_once(stage, entry, entry + """
        if (Boolean.getBoolean("forster.skip")) return;
        ForsterBridge.resolve(nodes, barycenterStates, constraintsBetweenNonDummies, initialPositions,
                () -> processStock(nodes));
    }

    private void processStock(final List<LNode> nodes) {""")
(work / "ForsterConstraintResolver.java").write_text(stage)
sweep = (src / "LayerSweepCrossingMinimizer.java").read_text()
original = method(sweep, "public void process(final LGraph")
if original.count("progressMonitor.done();") != 2:
    raise ValueError("Unexpected post-sweep observation sites")
observed = original.replace("progressMonitor.done();", "OfficialForster.check(layeredGraph); progressMonitor.done();")
(work / "LayerSweepCrossingMinimizer.java").write_text(sweep.replace(original, observed))
subprocess.run(["javac", "-cp", deps, "-d", resolver, work / "ForsterConstraintResolver.java", here / "ForsterBridge.java"], check=True)
subprocess.run(["javac", "-cp", str(resolver) + os.pathsep + deps, "-d", classes, runner, work / "LayerSweepCrossingMinimizer.java"], check=True)
def run(options, required=True):
    result = subprocess.run(["java", *options, "-Djava.awt.headless=true", "-cp", os.pathsep.join(map(str, [classes, resolver, deps])),
                             "org.eclipse.elk.alg.layered.p3order.OfficialForster", *fixtures], capture_output=True, text=True)
    if required:
        print(result.stdout, flush=True)
        if result.returncode:
            raise RuntimeError(result.stderr)
    return result

run([])
bad = run(["-Dforster.skip=true"], required=False)
failure = next((line for line in bad.stderr.splitlines() if "java.lang.AssertionError" in line
                and ("Successor constraints are not respected" in line or "is overlapping with the current layout unit" in line)), None)
if bad.returncode == 0 or failure is None:
    raise AssertionError("Skipping constraints did not fail the original assertion: " + bad.stderr)
print("Bypassing the resolver failed the upstream test:", failure, flush=True)
shutil.copytree(here.parents[3] / "packages/elk/lib", work / "lib", dirs_exist_ok=True)
shutil.copyfile(here / "bridge.dart.in", work / "worker.dart")
exe = work / "worker"
subprocess.run(["dart", "compile", "exe", work / "worker.dart", "-o", exe], cwd=work, check=True)
run([f"-Dforster.worker={exe}"])

# Exercise additional combinations of constraints with the same Java reference.
subprocess.run(["javac", "-cp", str(resolver) + os.pathsep + deps, "-d", classes, here / "SeededCases.java"], check=True)
subprocess.run(["java", f"-Dforster.worker={exe}", "-cp", os.pathsep.join(map(str, [classes, resolver, deps])),
                "org.eclipse.elk.alg.layered.p3order.SeededCases"], check=True)
