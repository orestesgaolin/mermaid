"""Compare native Dart ranks with both upstream Java distributors."""
from pathlib import Path
import shutil
import subprocess
import sys

here = Path(__file__).resolve().parent
release = Path(sys.argv[1]).resolve()
work = release / "port-ranks"
work.mkdir(exist_ok=True)
library = here.parents[3] / "packages/elk/lib"
shutil.copytree(library, work / "lib", dirs_exist_ok=True)
shutil.copyfile(here / "verify.dart.in", work / "verify.dart")
classpath = (release / "classpath.txt").read_text().strip()
with (work / "ranks.ndjson").open("w") as stream:
    subprocess.run(["java", "-cp", classpath, here / "RankOracle.java"], check=True, stdout=stream)
subprocess.run(["dart", "compile", "exe", "verify.dart", "-o", "verify"], cwd=work, check=True)
subprocess.run([work / "verify", work / "ranks.ndjson"], check=True)
