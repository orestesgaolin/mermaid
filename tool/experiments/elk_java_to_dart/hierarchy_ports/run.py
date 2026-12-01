"""Compare the released boundary processors with Dart on real and seeded graphs."""
from collections import Counter
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import zipfile

here = Path(__file__).resolve().parent
release = Path(sys.argv[1]).resolve()
work = release / "hierarchy-ports"
work.mkdir(exist_ok=True)
cp = (release/"classpath.txt").read_text().strip()
name = "org.eclipse.elk.alg.layered-0.12.2"
binary = next(Path(j) for j in cp.split(os.pathsep) if Path(j).name == name+".jar")
pkg = "org/eclipse/elk/alg/layered/intermediate/"
classes = ["HierarchicalPortDummySizeProcessor", "HierarchicalPortPositionProcessor"]
with zipfile.ZipFile(binary) as jar:
    for path in jar.namelist():
        if path.rpartition("/")[0] == pkg[:-1] and path.endswith(".class"): jar.extract(path,work)
with zipfile.ZipFile(release/(name+"-sources.jar")) as jar:
    for index, cls in enumerate(classes):
        java = jar.read(pkg+cls+".java").decode()
        if java.count("monitor.begin(")!=1 or java.count("monitor.done();")!=1: raise ValueError(cls)
        snapshot = f"System.out.println(comparison.Snapshot.state(layeredGraph,{index}));"
        java = java.replace("monitor.begin(", "System.out.println(comparison.Models.currentCase);"+snapshot+"monitor.begin(")
        (work/(cls+".java")).write_text(java.replace("monitor.done();",snapshot+"monitor.done();"))
subprocess.run(["javac","-cp",cp,"-d",work,here/"Snapshot.java",here.parent/"cycle_models/Models.java",
                *[work/(c+".java") for c in classes]],check=True)
shutil.copytree(here.parents[3]/"packages/elk/lib",work/"lib",dirs_exist_ok=True)
shutil.copyfile(here/"bridge.dart.in",work/"bridge.dart")
exe=work/"native"
subprocess.run(["dart","compile","exe",work/"bridge.dart","-o",exe],check=True)
models=Path(os.environ.get("ELK_MODELS_DIR",release/"upstream-model-order/models"))
for label,classpath,command,expected in [
    ("official",str(work)+os.pathsep+cp,["comparison.Models",models/"realworld/ptolemy","greedy"],1227),
    ("seeded",cp+os.pathsep+str(work),["comparison.Snapshot"],256),
]:
    counts=Counter()
    changed=Counter()
    with subprocess.Popen(["java","-Xmx1g","-cp",classpath,*command],text=True,stdout=subprocess.PIPE) as java, subprocess.Popen([exe],text=True,stdin=subprocess.PIPE,stdout=subprocess.PIPE) as dart:
        for case in java.stdout:
            request=next(java.stdout); reference=json.loads(next(java.stdout))
            dart.stdin.write(request);dart.stdin.flush()
            actual=json.loads(dart.stdout.readline())
            if actual!=reference: raise AssertionError(f"{label} {case.strip()} processor {reference[0]} differs")
            counts[reference[0]]+=1
            changed[reference[0]]+=json.loads(request)!=reference
        dart.stdin.close()
        if dart.wait() or java.wait(): raise RuntimeError(label)
    print(f"{label}: matched {dict(counts)}, nontrivial changes {dict(changed)}",flush=True)
    if counts!={0:expected,1:expected} or label=="seeded" and not all(changed.values()): raise AssertionError("Incomplete comparison")
