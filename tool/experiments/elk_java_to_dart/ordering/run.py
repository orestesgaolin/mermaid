"""Reproduce the two-release Java-to-Dart sorting experiment in a scratch directory."""

import hashlib
import itertools
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
from urllib.request import urlretrieve

source = Path(__file__).resolve().parent
scratch = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else Path(tempfile.mkdtemp())
scratch.mkdir(parents=True, exist_ok=True)
print(f"Results: {scratch}", flush=True)

pins = {
    # ELK Layered source JAR, then compiled JAR.
    "0.9.1": (
        "a37b7bb1af79f4a66e8015b63d1a5448ce6734e64c54add2b20845dd45d8e893",
        "a1122376d8dc2665c7232e59c3e8000bf5326db95b8547bb0bc5a3a523b7a2e2",
    ),
    "0.12.2": (
        "717516e34cbdb76a9d8723b2c0fc4fe1637ada7b5f4f2f8fb07d06aecbd20e88",
        "d6a0b1420a9af9fe332c56af4eb4a58adcd99b0abea0c67cc7147e98ead3e408",
    ),
}


def verify(path, expected):
    digest = hashlib.sha256(path.read_bytes()).hexdigest()
    if digest != expected:
        raise ValueError(f"{path}: expected {expected}, got {digest}")


def run(command, cwd, output=None):
    if output is None:
        subprocess.run(command, cwd=cwd, check=True)
    else:
        with output.open("wb") as stream:
            subprocess.run(command, cwd=cwd, stdout=stream, check=True)


def differences(first, second):
    return sum(a != b for a, b in itertools.zip_longest(first, second))


dart = os.environ.get("DART", "dart")
cases = scratch / "cases.txt"
run([sys.executable, source / "fixtures.py"], scratch, cases)
results = []
reports = []
for release, (source_hash, binary_hash) in pins.items():
    work = scratch / release
    work.mkdir(exist_ok=True)
    artifact = "org.eclipse.elk.alg.layered"
    prefix = f"{artifact}-{release}"
    jar = work / f"{prefix}-sources.jar"
    if not jar.exists():
        urlretrieve(
            f"https://repo.maven.apache.org/maven2/org/eclipse/elk/{artifact}/{release}/{jar.name}",
            jar,
        )
    verify(jar, source_hash)

    classpath = work / "classpath.txt"
    run(
        [
            os.environ.get("MVN", "mvn"),
            "-B",
            "-ntp",
            "-q",
            "-f",
            source / "pom.xml",
            "-Delk.version=" + release,
            "-Dmdep.outputFile=" + str(classpath),
            "org.apache.maven.plugins:maven-dependency-plugin:3.11.0:build-classpath",
        ],
        work,
    )
    deps = classpath.read_text().strip()
    binary = next(
        Path(j) for j in deps.split(os.pathsep) if Path(j).name == prefix + ".jar"
    )
    verify(binary, binary_hash)
    run(["javac", "-cp", deps, "-d", work, source / "Oracle.java"], work)
    run(
        ["java", "-cp", str(work) + os.pathsep + deps, "Oracle", cases],
        work,
        work / "jvm.out",
    )

    shutil.copyfile(source / "harness.dart.in", work / "harness.dart")
    run([sys.executable, source / "generate.py", jar, work / "generated.dart"], work)
    run([dart, "format", "generated.dart"], work)
    exe = work / "phase"
    run([dart, "compile", "exe", "harness.dart", "-o", exe], work)
    run([exe, cases], work, work / "dart.out")
    java = (work / "jvm.out").read_text().splitlines()
    native = (work / "dart.out").read_text().splitlines()
    if native != java or len(java) != len(cases.read_text().splitlines()):
        raise RuntimeError(f"{release}: {differences(native, java)} output differences")
    reports.append(
        f"{release}: {len(java)}/{len(java)} Dart native permutations matched JVM"
    )
    results.append(native)
# The shipping Dart API currently supports plain model indices. Compare that
# mode directly with the corresponding published JVM results, retaining ties,
# missing scores, separate-layer constraints and Java's double edge cases.
typed = scratch / "typed"
typed.mkdir(exist_ok=True)
shutil.copytree(source.parents[3] / "packages/elk/lib", typed / "lib", dirs_exist_ok=True)
shutil.copyfile(source / "typed_harness.dart.in", typed / "typed_harness.dart")
current_jvm = (scratch / "0.12.2/jvm.out").read_text().splitlines()
supported = [
    (item, expected)
    for item, expected in zip(cases.read_text().splitlines(), current_jvm, strict=True)
    if item.split("|")[1] == "MODEL_ORDER"
]
inputs = typed / "inputs.txt"
inputs.write_text("\n".join(item for item, _ in supported) + "\n")
exe = typed / "sort"
run([dart, "compile", "exe", "typed_harness.dart", "-o", exe], typed)
run([exe, inputs], typed, typed / "dart.out")
expected = [output for _, output in supported]
actual = (typed / "dart.out").read_text().splitlines()
if not expected or actual != expected:
    raise RuntimeError(f"Shipping typed sorter: {differences(actual, expected)} differences")
reports.append(f"Shipping typed sorter: {len(expected)} model-order permutations matched ELK 0.12.2")
reports.append(f"{differences(*results)} permutations changed across releases")
summary = "\n".join(reports) + "\n"
(scratch / "results.txt").write_text(summary)
print(summary)
