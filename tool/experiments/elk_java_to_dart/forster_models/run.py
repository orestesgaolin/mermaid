"""Compare the native Forster resolver during complete Java layouts of the 550 Ptolemy models."""
import os
from pathlib import Path
import subprocess
import sys

here = Path(__file__).resolve().parent
release = Path(sys.argv[1]).resolve()
models = Path(os.environ.get("ELK_MODELS_DIR", release / "upstream-model-order/models"))
revision = subprocess.check_output(["git", "-C", models, "rev-parse", "HEAD"], text=True).strip()
if revision != "ac5af2ba511c0037e4f347e8bd91f013950951c7":
    raise ValueError(f"Unexpected model revision {revision}")
subprocess.run(["git", "-C", models, "diff", "--quiet", "HEAD", "--", "realworld/ptolemy"], check=True)

# upstream_forster/run.py has already built this worker and its differential Java wrapper.
oracle = release / "upstream-forster"
classes = release / "forster-models"
classes.mkdir(exist_ok=True)
deps = (release / "classpath.txt").read_text().strip()
classpath = os.pathsep.join([str(classes), str(oracle / "resolver"), deps])
subprocess.run(["javac", "-cp", classpath, "-d", classes, here / "CompareModels.java",
                here.parent / "cycle_models/Models.java"], check=True)
subprocess.run(["java", "-Xmx1g", f"-Dforster.worker={oracle / 'worker'}", "-cp", classpath,
                "org.eclipse.elk.alg.layered.p3order.CompareModels", models / "realworld/ptolemy"],
               check=True, timeout=600)
