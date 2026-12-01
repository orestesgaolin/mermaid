"""Generate native Dart and compare it with two published ELK releases."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile

here = Path(__file__).resolve().parent
output = Path(tempfile.mkdtemp(prefix="elk-dart-"))
print(f"Writing experiment to {output}", flush=True)

def run(script, *args):
    subprocess.run([sys.executable, here / script, *args], check=True)

run("ordering/run.py", output / "ordering")
current = output / "ordering/0.12.2"
name = "org.eclipse.elk.alg.layered-0.12.2"
classpath = (current / "classpath.txt").read_text().strip().split(os.pathsep)
binary = next(Path(item) for item in classpath if Path(item).name == name + ".jar")
run("ordering/generate_typed.py", current / (name + "-sources.jar"), "--check")
run("barycenter/generate.py", current / (name + "-sources.jar"), "--check")
run("barycenter/refresh_fixture.py", current / "classpath.txt", "--check")
run("tree/run.py", current / (name + "-sources.jar"), binary, output / "pipeline")
run("verify_pipeline.py", output / "pipeline")
run("live-repro/run.py", output / "ordering")
