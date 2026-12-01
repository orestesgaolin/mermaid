"""Replay both orthogonal processors on ELK's original north/south test graphs."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import zipfile

HERE = Path(__file__).resolve().parent
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("release", type=Path)
args = parser.parse_args()
release = args.release.resolve()
upstream = Path(os.environ["ELK_UPSTREAM_DIR"])
models = Path(os.environ.get("ELK_MODELS_DIR", release / "upstream-model-order/models"))
rev = "ac5af2ba511c0037e4f347e8bd91f013950951c7"
work = release / "north-south"
work.mkdir(exist_ok=True)
classes = work / "classes"
classes.mkdir(exist_ok=True)
dep = (release / "classpath.txt").read_text().strip()
# Reuse the official parser resolved for the original Forster ticket tests.
cp = (
    (release / "upstream-forster/text-classpath.txt").read_text().strip()
    + os.pathsep
    + dep
)
jar = next(
    Path(j)
    for j in dep.split(os.pathsep)
    if Path(j).name == "org.eclipse.elk.alg.layered-0.12.2.jar"
)
pkg = "org/eclipse/elk/alg/layered/intermediate/"
with zipfile.ZipFile(jar) as artifact:
    for name in artifact.namelist():
        if name.rpartition("/")[0] == pkg[:-1] and name.endswith(".class"):
            artifact.extract(name, classes)
names = ["NorthSouthPortPreprocessor", "NorthSouthPortPostprocessor"]
digests = [
    "5d208a1862e876209e601bb7cf5b2307b0b5c87bf9ce42728583fdc6eaa6dbd1",
    "0a1e4fcb144edc80def4669b578b8e1ba2d43c52b97b54011fac93bc870a0e8c",
]
methods = []
for index, (name, digest) in enumerate(zip(names, digests)):
    src = (
        upstream / "plugins/org.eclipse.elk.alg.layered/src" / pkg / (name + ".java")
    ).read_text()
    start = 'monitor.begin("Odd port side processing", 1);'
    end = "monitor.done();"
    if src.count(start) != 1 or src.count(end) != 1:
        raise ValueError(name)
    (work / (name + ".java")).write_text(
        src.replace(
            start,
            start
            + f'\n        if (comparison.Models.currentCase != null) System.out.println("model " + comparison.Models.currentCase.split("\\t")[1]); var snapshot = new comparison.Snapshot(layeredGraph,{index}); System.out.println(snapshot.record());',
        ).replace(end, "System.out.println(snapshot.record()); " + end)
    )
    test = (
        upstream
        / "test/org.eclipse.elk.alg.layered.test/src"
        / pkg
        / (name + "Test.java")
    )
    if hashlib.sha256(test.read_bytes()).hexdigest() != digest:
        raise ValueError(test)
    raw = test.read_text()
    methods.append(raw[raw.index("    public void test") : raw.rindex("}")])
main = work / "OfficialNorthSouth.java"
main.write_text(
    (HERE / "OfficialNorthSouth.java.in")
    .read_text()
    .replace("// UPSTREAM_ASSERTIONS", "\n".join(methods))
)
subprocess.run(
    [
        "javac",
        "-cp",
        cp,
        "-d",
        classes,
        main,
        HERE.parent / "cycle_models/Models.java",
        HERE / "Snapshot.java",
        HERE / "SeededNorthSouth.java",
        *(work / (n + ".java") for n in names),
    ],
    check=True,
)
paths = subprocess.check_output(
    [
        "git",
        "-C",
        models,
        "ls-tree",
        "-r",
        "--name-only",
        rev,
        "tests/layered/north_south_ports",
    ],
    text=True,
).splitlines()
if len(paths) != 7:
    raise AssertionError(paths)
fixtures = []
for path in paths:
    f = work / Path(path).name
    f.write_bytes(
        subprocess.check_output(["git", "-C", models, "show", f"{rev}:{path}"])
    )
    fixtures.append(f)
shutil.copytree(HERE.parents[3] / "packages/elk/lib", work / "lib", dirs_exist_ok=True)
shutil.copyfile(HERE / "worker.dart.in", work / "worker.dart")
exe = work / "worker"
subprocess.run(["dart", "compile", "exe", work / "worker.dart", "-o", exe], check=True)
java = ["java", "-cp", str(classes) + os.pathsep + cp, "comparison.OfficialNorthSouth"]
phases = [0, 0]
mutation_inputs = {}


def assertion_input(state):
    phase, _, layers, nodes, ports, _ = state
    ordered = [nodes[j] for layer in layers for j in layer]
    values = [phase, len(ordered)]
    for n in ordered:
        values.extend([n[0], n[1], len(n[2])])
        for p in (ports[k] for k in n[2]):
            values.extend([p[1], int(bool(p[8] or p[9]))])
    return " ".join(map(str, values)) + "\n"


def replay(inputs):
    coverage = {}
    with (
        subprocess.Popen([*java, *inputs], stdout=subprocess.PIPE, text=True) as stock,
        subprocess.Popen(
            [exe], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True
        ) as native,
        subprocess.Popen(
            [*java, "--assert"], stdin=subprocess.PIPE, text=True
        ) as asserts,
    ):
        for line in stock.stdout:
            if line.startswith("model "):
                model = line.split()[1]
                coverage.setdefault(model, set())
                continue
            data = json.loads(line)
            expected = json.loads(next(stock.stdout))
            if (
                inputs == fixtures
                and data != expected
                and data[0] not in mutation_inputs
            ):
                mutation_inputs[data[0]] = assertion_input(data)
            native.stdin.write(line)
            native.stdin.flush()
            actual = json.loads(native.stdout.readline())
            if actual != expected:
                (work / "mismatch.json").write_text(
                    json.dumps(
                        dict(model=model, input=data, actual=actual, expected=expected),
                        indent=2,
                    )
                )
                raise AssertionError(
                    f"{model}, {names[data[0]]}: see {work / 'mismatch.json'}"
                )
            asserts.stdin.write(assertion_input(actual))
            phases[data[0]] += 1
            coverage[model].add(data[0])
        asserts.stdin.close()
        native.stdin.close()
        if any(p.wait() != 0 for p in (asserts, native, stock)):
            raise RuntimeError("Stage replay failed")
    return coverage


coverage = replay(fixtures)
if len(coverage) != 7 or any(c != {0, 1} for c in coverage.values()):
    raise AssertionError(coverage)
print(
    f"7 official diagrams: {phases[0]} preprocessing and {phases[1]} postprocessing outputs match Java"
)

for phase in (0, 1):
    mutation = subprocess.run(
        [*java, "--assert"],
        input=mutation_inputs[phase],
        text=True,
        capture_output=True,
    )
    if mutation.returncode == 0 or "java.lang.AssertionError" not in mutation.stderr:
        raise AssertionError(f"Bypassing {names[phase]} did not fail its original test")
print("Bypassing either processor failed its original upstream assertion")

initial = phases.copy()
coverage = replay(["--seeded"])
if len(coverage) != 128 or any(c != {0, 1} for c in coverage.values()):
    raise AssertionError(coverage)
print(
    f"{phases[0] - initial[0]} seeded processor pairs match Java, including self-loops and junctions"
)

initial = phases.copy()
coverage = replay(["--corpus", models / "realworld/ptolemy"])
if (
    len(coverage) != 330
    or phases != [n + 1110 for n in initial]
    or any(c != {0, 1} for c in coverage.values())
):
    raise AssertionError(coverage)
print(
    f"550 Ptolemy layouts: {len(coverage)} used north/south processors, "
    f"{phases[0] - initial[0]} preprocessing and {phases[1] - initial[1]} postprocessing outputs matched Java"
)
