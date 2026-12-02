"""Compare crossing counts from the published Java API with the native Dart kernels."""
import json
from pathlib import Path
import shutil
import subprocess
import sys

here = Path(__file__).resolve().parent
release = Path(sys.argv[1]).resolve()
work = release / "crossing-count-corpus"
work.mkdir(exist_ok=True)
classpath = (release / "classpath.txt").read_text().strip()
with (work / "java.ndjson").open("w") as stream:
    subprocess.run(["java", "-cp", classpath, here / "CrossingCountCorpus.java"],
                   stdout=stream, check=True)
rows = [json.loads(line) for line in (work / "java.ndjson").read_text().splitlines()]
if len(rows) != 3 * 258:
    raise ValueError(f"Incomplete Java corpus: {len(rows)} results")
inputs = work / "inputs.ndjson"
inputs.write_text("".join(json.dumps(graph) + "\n" for _, graph in rows))
shutil.copytree(here.parents[3] / "packages/elk/lib", work / "lib", dirs_exist_ok=True)
shutil.copyfile(here.parent / "upstream_crossing_count/bridge.dart.in", work / "bridge.dart")
subprocess.run(["dart", "compile", "exe", "bridge.dart", "-o", "count"], cwd=work, check=True)
with inputs.open() as stream, (work / "dart.ndjson").open("w") as output:
    subprocess.run([work / "count"], stdin=stream, stdout=output, check=True)
counts = [int(line) for line in (work / "dart.ndjson").read_text().splitlines()]
if len(counts) != len(rows):
    raise ValueError(f"Native Dart returned {len(counts)} counts for {len(rows)} inputs")
for i, ((expected, graph), actual) in enumerate(zip(rows, counts)):
    if expected != actual:
        raise AssertionError(f"Case {i}: Java counted {expected}, Dart counted {actual}. Input: {inputs}, line {i + 1}")
print(f"{len(counts)} crossing counts match stock Java on {len(rows) // 3} graphs "
      f"({sum(count != 0 for count in counts)} nonzero results, including "
      f"{sum(count < 0 for count in counts)} signed overflow results).")
