"""Replay stock ELK cycle-breaking or layer-assignment inputs on the pinned models."""
import argparse
import collections
import gzip
import json
import os
from pathlib import Path
import subprocess
import sys
import zipfile

here = Path(__file__).resolve().parent
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("release", type=Path)
parser.add_argument("executable", type=Path)
parser.add_argument("--layering", action="store_true")
args = parser.parse_args()
release = args.release.resolve()
exe = args.executable.resolve(strict=True)
work = release / ("layer-models" if args.layering else "cycle-models")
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
package = "org/eclipse/elk/alg/layered/" + ("p2layers/" if args.layering else "p1cycles/")
with zipfile.ZipFile(binary) as jar:
    for entry in jar.namelist():
        if entry.startswith(package) and entry.endswith(".class"):
            jar.extract(entry, classes)

# Observe the unmodified phase body on entry and every return. Greedy model
# order inherits its process() implementation from the greedy cycle breaker.
sources = [here / "Models.java"]
if args.layering:
    fixtures = here.parent / "layer_tests"
    processors = [("NetworkSimplexLayerer", "theLayeredGraph")]
    before = ("System.out.println(comparison.Models.currentCase); "
              "var snapshot = new comparison.StageSnapshot(GRAPH); "
              "System.out.println(snapshot.input());")
    after = "System.out.println(snapshot.output());"
else:
    fixtures = here.parent / "cycle_stage_tests"
    sources.append(here / "Capture.java")
    processors = [(name + "CycleBreaker", "graph" if name == "DepthFirst" else "layeredGraph")
                  for name in ("DepthFirst", "Greedy", "Interactive", "ModelOrder")]
    before = "var snapshot = comparison.Capture.before(GRAPH);"
    after = "comparison.Capture.after(snapshot, GRAPH);"
with zipfile.ZipFile(release / (name + "-sources.jar")) as jar:
    for processor, graph in processors:
        filename = processor + ".java"
        source = jar.read(package + filename).decode()
        if source.count("monitor.begin(") != 1 or source.count("monitor.done();") != (2 if args.layering else 1):
            raise ValueError(f"Unexpected phase observation sites in {filename}")
        source = source.replace("monitor.begin(", before.replace("GRAPH", graph) + "\n        monitor.begin(")
        source = source.replace("monitor.done();", after.replace("GRAPH", graph) + "\n        monitor.done();")
        path = work / filename
        path.write_text(source)
        sources.append(path)
snapshot = work / "StageSnapshot.java"
snapshot.write_text("package comparison;\n" + (fixtures / "StageSnapshot.java").read_text())
subprocess.run(["javac", "-cp", classpath, "-d", classes, *sources, snapshot], check=True)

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
    layer_counts = collections.Counter()
    if args.layering:
        sys.path.insert(0, str(here.parent / "layer_tests"))
        from original_assertions import topology
        native_topologies = []
    with gzip.open(capture, "rt") as pairs, subprocess.Popen(
            [exe], text=True, stdin=subprocess.PIPE, stdout=subprocess.PIPE) as dart:
        for header in pairs:
            strategy, model = header.rstrip().split("\t", 1)
            incoming = next(pairs)
            expected = json.loads(next(pairs))
            data = json.loads(incoming)
            dart.stdin.write(incoming)
            dart.stdin.flush()
            actual = json.loads(dart.stdout.readline())
            if actual != expected:
                (work / "mismatch.json").write_text(json.dumps(
                    dict(model=model.strip(), input=data, expected=expected, actual=actual), indent=2))
                raise AssertionError(f"{strategy}, {model.strip()}: phase differs; see {work / 'mismatch.json'}")
            counts[strategy] += 1
            covered[strategy].add(model.strip())
            if args.layering:
                layer_counts[strategy] += len(expected["layers"])
                native_topologies.append(topology(actual))
            else:
                flips = sum(a[3] != b[2] for a, b in zip(data["edges"], expected["edges"]))
                reversed_edges[strategy] += flips
                changed_graphs[strategy] += int(flips > 0)
        dart.stdin.close()
        if dart.wait():
            raise RuntimeError("Dart stage replay failed")
    if len(counts) != 5 or any(len(m) != 550 for m in covered.values()):
        raise AssertionError(f"Incomplete phase coverage: {[(s,len(m)) for s,m in covered.items()]}")
    if args.layering:
        assertion_cp = str(release / "layer-tests") + os.pathsep + classpath
        subprocess.run(["java", "-cp", assertion_cp, "OriginalAssertions"],
                       input="\n".join(native_topologies) + "\n", text=True, check=True)
    for strategy in counts:
        detail = (f"{layer_counts[strategy]} ordered layers" if args.layering else
                  f"{reversed_edges[strategy]} edge direction changes in {changed_graphs[strategy]} calls")
        print(f"{strategy}: {counts[strategy]} phase outputs match Java across 550 models, {detail}")

compare()
