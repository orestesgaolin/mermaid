"""Replay both external-port processors on the published models and check the whole phase state."""
from collections import Counter
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import zipfile

here=Path(__file__).resolve().parent
release=Path(sys.argv[1]).resolve(); work=release/"hierarchy-port-routing";work.mkdir(exist_ok=True)
text=(release/"upstream-forster/text-classpath.txt").read_text().strip()
cp=text+os.pathsep+(release/"classpath.txt").read_text().strip()
name="org.eclipse.elk.alg.layered-0.12.2"
binary=next(Path(j) for j in cp.split(os.pathsep) if Path(j).name==name+".jar")
pkg="org/eclipse/elk/alg/layered/intermediate/"
classes=["HierarchicalPortConstraintProcessor","HierarchicalPortOrthogonalEdgeRouter"]
with zipfile.ZipFile(binary) as jar:
    for path in jar.namelist():
        if path.rpartition("/")[0]==pkg[:-1] and path.endswith(".class"):jar.extract(path,work)
with zipfile.ZipFile(release/(name+"-sources.jar")) as jar:
    for i,cls in enumerate(classes):
        code=jar.read(pkg+cls+".java").decode()
        if code.count("monitor.begin(")!=1 or code.count("monitor.done();")!=1:raise ValueError(cls)
        (work/(cls+".java")).write_text(code.replace("monitor.begin(",f"var snapshot=comparison.HierarchyState.before(layeredGraph,{i});\nmonitor.begin(").replace("monitor.done();","System.out.println(snapshot.state());monitor.done();"))
subprocess.run(["javac","-cp",cp,"-d",work,here/"HierarchyState.java",here.parent/"sweep/Phase.java",here.parent/"cycle_models/Models.java",*(work/(c+".java") for c in classes)],check=True)
shutil.copytree(here.parents[3]/"packages/elk/lib",work/"lib",dirs_exist_ok=True)
shutil.copyfile(here/"routing_bridge.dart.in",work/"bridge.dart")
exe=work/"native";subprocess.run(["dart","compile","exe",work/"bridge.dart","-o",exe],check=True)
models=Path(os.environ.get("ELK_MODELS_DIR",release/"upstream-model-order/models"))
rev="ac5af2ba511c0037e4f347e8bd91f013950951c7"
paths=subprocess.check_output(["git","-C",models,"ls-tree","-r","--name-only",rev,"tests/layered/hierarchical_ports"],text=True).splitlines()
if len(paths)!=9:raise ValueError(paths)
fixtures=[]
for path in paths:
    f=work/Path(path).name;f.write_bytes(subprocess.check_output(["git","-C",models,"show",f"{rev}:{path}"]));fixtures.append(f)
for label,cmd in [("official-hierarchy",["comparison.HierarchyState",*fixtures]),("ptolemy",["comparison.Models",models/"realworld/ptolemy","greedy"])]:
    counts=Counter();diff=Counter();changed=Counter()
    with subprocess.Popen(["java","--add-opens","java.base/java.util=ALL-UNNAMED","-Xmx1g","-cp",str(work)+os.pathsep+cp,*cmd],text=True,stdout=subprocess.PIPE) as java,subprocess.Popen([exe],text=True,stdin=subprocess.PIPE,stdout=subprocess.PIPE) as dart,(work/(label+"-mismatches.ndjson")).open("w") as log:
        for case in java.stdout:
            request=next(java.stdout).replace("NaN",'"NaN"');reference=json.loads(next(java.stdout).replace("NaN",'"NaN"'));phase=reference[0];counts[phase]+=1
            dart.stdin.write(request);dart.stdin.flush(); actual=json.loads(dart.stdout.readline())
            if actual!=reference:
                diff[phase]+=1
                log.write(json.dumps([case.strip(),json.loads(request),reference,actual])+"\n")
            if json.loads(request)!=reference:changed[phase]+=1
        dart.stdin.close()
        if dart.wait() or java.wait():raise ValueError(label)
    print(label,"calls",dict(counts),"changed",dict(changed),"mismatches",dict(diff),flush=True)
    if diff or not counts[0] or counts[0]!=counts[1]:raise AssertionError(label)
