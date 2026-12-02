"""Measure public native Dart and Java layout on the same official graph corpus."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

here = Path(__file__).resolve().parent
repo = here.parents[2]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("release", type=Path, help="ordering/0.12.2 from the upstream verification run")
args = parser.parse_args()
release = args.release.resolve()
corpus = release / "public-routing"
if json.loads((corpus / "summary.json").read_text())["complete"] != 550:
    raise ValueError("The benchmark requires the verified public-routing inputs")
with tempfile.TemporaryDirectory(prefix="mermaid-corpus-bench-") as directory:
    work = Path(directory)
    shutil.copytree(repo / "packages/elk/lib", work / "lib")
    shutil.copyfile(here / "corpus.dart.in", work / "corpus.dart")
    cp = os.pathsep.join([str(work), (release / "classpath.txt").read_text().strip(),
                          (corpus / "json-classpath.txt").read_text().strip()])
    subprocess.run(["dart", "compile", "exe", work / "corpus.dart", "-o", work / "corpus"], check=True, stdout=subprocess.DEVNULL)
    subprocess.run(["javac", "-cp", cp, "-d", work, here / "Corpus.java"], check=True)
    commands = {"dart": [work / "corpus", corpus], "java": ["java", "-Xmx1g", "-cp", cp, "Corpus", corpus]}
    for index, engine in enumerate(("dart", "java", "java", "dart")):
        lines = subprocess.check_output(commands[engine], text=True).splitlines()
        if len(lines) != 5:
            raise ValueError(f"{engine} returned {len(lines)} passes")
        for line in lines:
            number, flat, nested = map(int, line.split())
            print(json.dumps({"engine": engine, "process": index, "pass": number,
                              "flat_ns": flat, "nested_ns": nested}), flush=True)
