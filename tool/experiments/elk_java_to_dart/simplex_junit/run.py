"""Run the original 25 large NetworkSimplexTest graphs on Java and native Dart."""
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import sys
import zipfile

here = Path(__file__).resolve().parent
release = Path(sys.argv[1]).resolve()
work = release / "simplex-junit"
classes = work / "classes"
classes.mkdir(parents=True, exist_ok=True)
package = "org/eclipse/elk/alg/common/networksimplex/"
upstream = Path(os.environ["ELK_UPSTREAM_DIR"])
test = upstream / "test/org.eclipse.elk.alg.common.test/src" / package / "NetworkSimplexTest.java"
if hashlib.sha256(test.read_bytes()).hexdigest() != "a37ea76850675d8131142a2ae660c12143d34a57bad8673a1d865d7fbabef5b7":
    raise ValueError("Unexpected upstream NetworkSimplexTest source")
classpath = (release / "classpath.txt").read_text().strip()
binary = next(Path(j) for j in classpath.split(os.pathsep) if Path(j).name == "org.eclipse.elk.alg.common-0.12.2.jar")
with zipfile.ZipFile(binary) as jar:
    for entry in jar.namelist():
        if entry.startswith(package) and entry.endswith(".class"):
            jar.extract(entry, classes)

# Instrument the solver only. JUnit creates the input, checks the initial DAG,
# and checks minimum edge lengths on the native answer with its original code.
source = (upstream / "plugins/org.eclipse.elk.alg.common/src" / package / "NetworkSimplex.java").read_text()
start = 'monitor.begin("Network simplex", 1);'
end = "dispose();\n        monitor.done();"
if source.count(start) != 1 or source.count(end) != 1:
    raise ValueError("Unexpected solver observation sites")
observed = work / "NetworkSimplex.java"
observed.write_text(source.replace(start, start + "\n        var snapshot = new Comparison(graph);")
                    .replace(end, "snapshot.verify();\n        " + end))
subprocess.run(["javac", "-cp", classpath, "-d", classes, here / "Comparison.java", observed, test], check=True)
shutil.copytree(here.parents[3] / "packages/elk/lib", work / "lib", dirs_exist_ok=True)
shutil.copyfile(here / "bridge.dart.in", work / "bridge.dart")
exe = work / "solver"
subprocess.run(["dart", "compile", "exe", "bridge.dart", "-o", exe], cwd=work, check=True)
result = subprocess.run(["java", "-Xmx1g", "-Xss16m", f"-Delk.dart.exe={exe}",
                         "-cp", str(classes) + os.pathsep + classpath, "org.junit.runner.JUnitCore",
                         "org.eclipse.elk.alg.common.networksimplex.NetworkSimplexTest"],
                        capture_output=True, text=True, timeout=600)
print(result.stdout, flush=True)
if result.stderr:
    print(result.stderr, file=sys.stderr)
result.check_returncode()
if result.stdout.count("matched 4000 Java node layers") != 25 or "OK (1 test)" not in result.stdout:
    raise AssertionError("Incomplete upstream network simplex suite")
