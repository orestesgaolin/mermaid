"""Replay observed P1 inputs from stock ELK on all pinned Ptolemy models."""
import collections
import gzip
import json
import os
from pathlib import Path
import subprocess
import sys
import zipfile

here = Path(__file__).resolve().parent
release = Path(sys.argv[1]).resolve()
exe = Path(sys.argv[2]).resolve(strict=True)
work = release / "cycle-models"
classes = work / "classes"
classes.mkdir(parents=True, exist_ok=True)
models = Path(os.environ.get("ELK_MODELS_DIR", release / "upstream-model-order/models"))
revision = subprocess.check_output(["git", "-C", models, "rev-parse", "HEAD"], text=True).strip()
if revision != "ac5af2ba511c0037e4f347e8bd91f013950951c7":
    raise ValueError(f"Unexpected model revision {revision}")
subprocess.run(["git", "-C", models, "diff", "--quiet", "HEAD", "--", "realworld/ptolemy"], check=True)
classpath = (release / "classpath.txt").read_text().strip()
name = "org.eclipse.elk.alg.layered-0.12.2"
binary = next(Path(j) for j in classpath.split(os.pathsep) if Path(j).name == name + ".jar")
package = "org/eclipse/elk/alg/layered/p1cycles/"
with zipfile.ZipFile(binary) as jar:
    for entry in jar.namelist():
        if entry.startswith(package) and entry.endswith(".class"):
            jar.extract(entry, classes)

# The Java phase bodies run verbatim between the two observations. Greedy model
# order inherits process() from GreedyCycleBreaker.
sources = []
with zipfile.ZipFile(release / (name + "-sources.jar")) as jar:
    for prefix in ("DepthFirst", "Greedy", "Interactive", "ModelOrder"):
        filename = prefix + "CycleBreaker.java"
        s = jar.read(package + filename).decode()
        graph = "graph" if prefix == "DepthFirst" else "layeredGraph"
        assert s.count("monitor.begin(") == s.count("monitor.done();") == 1
        s = s.replace("monitor.begin(", f"var snapshot = comparison.Capture.before({graph});\n        monitor.begin(")
        s = s.replace("monitor.done();", f"comparison.Capture.after(snapshot, {graph});\n        monitor.done();")
        path = work / filename
        path.write_text(s)
        sources.append(path)
snapshot = work / "StageSnapshot.java"
snapshot.write_text("package comparison;\n" + (here.parent / "cycle_stage_tests/StageSnapshot.java").read_text())
subprocess.run(["javac", "-cp", classpath, "-d", classes, *sources, snapshot,
                here / "Models.java", here / "Capture.java"], check=True)

capture = work / "pairs.gz"
cmd = ["java", "-Xmx1g", "--add-opens", "java.base/java.util=ALL-UNNAMED", "-cp",
       str(classes) + os.pathsep + classpath, "comparison.Models", models / "realworld/ptolemy"]
with subprocess.Popen(cmd, stdout=subprocess.PIPE) as java, gzip.open(capture, "wb", compresslevel=1) as out:
    for line in java.stdout:
        out.write(line)
    if java.wait():
        raise RuntimeError("Java model replay failed")

def compare():
    counts = collections.Counter()
    covered = collections.defaultdict(set)
    reversed_edges = collections.Counter()
    changed_graphs = collections.Counter()
    with gzip.open(capture, "rt") as pairs, subprocess.Popen(
            [exe], text=True, stdin=subprocess.PIPE, stdout=subprocess.PIPE) as dart:
        for model in pairs:
            incoming = next(pairs)
            expected = json.loads(next(pairs))
            data = json.loads(incoming)
            strategy = data["strategy"]
            dart.stdin.write(incoming)
            dart.stdin.flush()
            actual = json.loads(dart.stdout.readline())
            if actual != expected:
                (work / "mismatch.json").write_text(json.dumps(
                    dict(model=model.strip(), input=data, expected=expected, actual=actual), indent=2))
                raise AssertionError(f"{strategy}, {model.strip()}: phase differs; see {work / 'mismatch.json'}")
            counts[strategy] += 1
            covered[strategy].add(model.strip())
            flips = sum(a[3] != b[2] for a, b in zip(data["edges"], expected["edges"]))
            reversed_edges[strategy] += flips
            changed_graphs[strategy] += int(flips > 0)
        dart.stdin.close()
        if dart.wait():
            raise RuntimeError("Dart stage replay failed")
    if len(counts) != 5 or any(len(m) != 550 for m in covered.values()):
        raise AssertionError(f"Incomplete phase coverage: {[(s,len(m)) for s,m in covered.items()]}")
    for strategy in counts:
        print(f"{strategy}: {counts[strategy]} phase outputs match Java across 550 models, "
              f"{reversed_edges[strategy]} edge direction changes in {changed_graphs[strategy]} calls")

compare()
