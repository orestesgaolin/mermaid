"""Replace only the Java layer-order method with native Dart during a complete layout."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import zipfile

src = Path(__file__).resolve().parent
release = Path(sys.argv[1]).resolve() / "0.12.2"
work = release / "integration"
work.mkdir(exist_ok=True)
data = work / "calls.txt"
data.write_text("")
deps = (release / "classpath.txt").read_text().strip()
artifact = "org.eclipse.elk.alg.layered-0.12.2"
binary = next(Path(j) for j in deps.split(os.pathsep) if Path(j).name == artifact + ".jar")
java_package = "org/eclipse/elk/alg/layered/p3order/"
name = "ModelOrderBarycenterHeuristic"
with zipfile.ZipFile(release / (artifact + "-sources.jar")) as source:
    original = source.read(java_package + name + ".java").decode()
start = original.index("{", original.index("public static void insertionSort")) + 1
end = original.index("}", original.index("barycenterHeuristic.clearTransitiveOrdering();", start))
patched = original[:start] + "\n" + (src / "substitute.txt").read_text() + original[end:]
(work / (name + ".java")).write_text(patched)

# The modified class and its package peers must share a local code source when
# overriding a class from a signed release. Keep the published JAR untouched.
overlay = work / "overlay"
overlay.mkdir(exist_ok=True)
with zipfile.ZipFile(binary) as jar:
    for member in jar.namelist():
        if member.rpartition("/")[0] == java_package.rstrip("/") and member.endswith(".class"):
            jar.extract(member,overlay)
subprocess.run(["javac", "-cp", deps, "-d", work, src / "Layout.java"], check=True)
subprocess.run(["javac", "-cp", deps, "-d", overlay, work / (name + ".java")],check=True)
for variant in ["stock", "native"]:
    cp = str(work) + os.pathsep + deps
    if variant == "native":
        cp = str(overlay) + os.pathsep + cp
    with (work / f"{variant}.geometry").open("wb") as out:
        subprocess.run(["java",f"-DphaseDir={work}",f"-DphaseExe={release / 'phase'}","-cp",cp,"Layout"],stdout=out,check=True)
reference=(work/"stock.geometry").read_bytes()
if (work/"native.geometry").read_bytes()!=reference:
    raise RuntimeError("The complete layout geometry differs")
permutations=[json.loads(line.split()[-1]) for line in data.read_text().splitlines()]
changed=sum(p!=list(range(len(p))) for p in permutations)
if not changed:
    raise RuntimeError("The layout did not exercise a reordering")
report=f"{len(permutations)} native Dart calls, {changed} nonidentity permutations\n19 nodes, 27 edges, complete geometry identical\nSHA-256 {hashlib.sha256(reference).hexdigest()}\n"
(work/"results.txt").write_text(report)
print(report)
