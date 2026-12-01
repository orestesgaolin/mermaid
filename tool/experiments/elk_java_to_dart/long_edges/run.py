"""Replay full splitter and joiner states, then run original assertions on the native topology."""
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
work = release / "long-edges"
work.mkdir(exist_ok=True)
cp = (release/"classpath.txt").read_text().strip()
name = "org.eclipse.elk.alg.layered-0.12.2"
binary = next(Path(j) for j in cp.split(os.pathsep) if Path(j).name == name+".jar")
pkg = "org/eclipse/elk/alg/layered/intermediate/"
classes = ["LongEdgeSplitter", "LongEdgeJoiner"]
with zipfile.ZipFile(binary) as jar:
    for path in jar.namelist():
        if path.rpartition("/")[0] == pkg[:-1] and path.endswith(".class"): jar.extract(path,work)
with zipfile.ZipFile(release/(name+"-sources.jar")) as jar:
    for index, cls in enumerate(classes):
        java = jar.read(pkg+cls+".java").decode()
        snapshot = f"System.out.println(comparison.Snapshot.state(layeredGraph,{index}));"
        if java.count("monitor.begin(")!=1: raise ValueError(cls)
        java = java.replace("monitor.begin(", "System.out.println(comparison.Models.currentCase);"+snapshot+"monitor.begin(")
        (work/(cls+".java")).write_text(java.replace("monitor.done();",snapshot+"monitor.done();"))
up = Path(os.environ["ELK_UPSTREAM_DIR"])/"test/org.eclipse.elk.alg.layered.test/src"/pkg
original=[]
for cls in classes:
    java=(up/(cls+"Test.java")).read_text()
    original.append(java[java.index("public void test"):java.rindex("}")].replace("Assert.assertTrue(","assertTrue("))
(work/"Assertions.java").write_text((here/"Assertions.java.in").read_text().replace("// ORIGINAL_ASSERTIONS","\n".join(original)))
subprocess.run(["javac","-cp",cp,"-d",work,here/"Snapshot.java",here.parent/"cycle_models/Models.java",work/"Assertions.java",
                *[work/(c+".java") for c in classes]],check=True)
shutil.copytree(here.parents[3]/"packages/elk/lib",work/"lib",dirs_exist_ok=True)
shutil.copyfile(here/"bridge.dart.in",work/"bridge.dart")
exe=work/"native"
subprocess.run(["dart","compile","exe",work/"bridge.dart","-o",exe],check=True)
models=Path(os.environ.get("ELK_MODELS_DIR",release/"upstream-model-order/models"))
counts=Counter()
changed=Counter()
java=["java","-Xmx1g","-cp",str(work)+os.pathsep+cp]
def topology(record):
    stage,_,sizes,nodes,_,edges=record
    fields=[stage,len(sizes)]
    start=0
    for size in sizes:
        fields.extend([size,*[n[0] for n in nodes[start:start+size]]])
        start+=size
    owners=[i for i,n in enumerate(nodes) for _ in range(n[7])]
    for edge in edges:fields.extend([owners[edge[0]],owners[edge[1]]])
    return " ".join(map(str,fields))+"\n"
with subprocess.Popen([*java,"comparison.Models",models/"realworld/ptolemy","greedy"],text=True,stdout=subprocess.PIPE) as oracle, subprocess.Popen([exe],text=True,stdin=subprocess.PIPE,stdout=subprocess.PIPE) as dart, (work/"native-topology.txt").open("w") as topology_file:
    for label in oracle.stdout:
        request=next(oracle.stdout);expected=json.loads(next(oracle.stdout))
        dart.stdin.write(request);dart.stdin.flush()
        actual=json.loads(dart.stdout.readline())
        if actual!=expected:
            (work/"mismatch.json").write_text(json.dumps(dict(model=label.strip(),input=json.loads(request),expected=expected,actual=actual)))
            raise AssertionError(f"{label.strip()} phase {expected[0]} differs; see {work}")
        topology_file.write(topology(actual))
        counts[expected[0]]+=1
        changed[expected[0]]+=json.loads(request)!=expected
    dart.stdin.close()
    if oracle.wait() or dart.wait():raise RuntimeError("Stage capture failed")
print(f"Long edge stages: matched {dict(counts)}, nontrivial changes {dict(changed)}",flush=True)
if counts!={0:2538,1:2538} or min(changed.values())==0:raise ValueError("Incomplete comparison")
with (work/"native-topology.txt").open() as stream: subprocess.run([*java,"comparison.Assertions"],stdin=stream,check=True)
