"""Replay full Java orthogonal routing inputs and compare native node positions and every bend."""
import gzip
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import zipfile

here = Path(__file__).resolve().parent
release = Path(sys.argv[1]).resolve()
work = release / "routing-stage"
classes = work / "classes"
classes.mkdir(parents=True, exist_ok=True)
cp = (release / "classpath.txt").read_text().strip()
name = "org.eclipse.elk.alg.layered-0.12.2"
binary = next(Path(j) for j in cp.split(os.pathsep) if Path(j).name == name + ".jar")
package = "org/eclipse/elk/alg/layered/p5edges/"
pairs = work / "pairs.gz"
if "--replay" not in sys.argv:
    with zipfile.ZipFile(binary) as jar:
        for entry in jar.namelist():
            if entry.rpartition("/")[0] == package[:-1] and entry.endswith(".class"):
                jar.extract(entry, classes)
    with zipfile.ZipFile(release / (name+"-sources.jar")) as jar:
        text = jar.read(package+"OrthogonalEdgeRouter.java").decode()
    for old,new in [("monitor.begin(", "System.out.println(comparison.Models.currentCase); var snap = new comparison.Snapshot(layeredGraph); System.out.println(snap.input()); monitor.begin("),
                    ("monitor.done();", "System.out.println(snap.output()); monitor.done();")]:
        if text.count(old)!=1:
            raise ValueError("Unexpected routing phase observation site")
        text=text.replace(old,new)
    java = work / "OrthogonalEdgeRouter.java"
    java.write_text(text)
    subprocess.run(["javac","-cp",cp,"-d",classes,java,here/"Snapshot.java",here.parent/"cycle_models/Models.java"],check=True)
    models = Path(os.environ.get("ELK_MODELS_DIR",release/"upstream-model-order/models"))
    if subprocess.check_output(["git","-C",models,"rev-parse","HEAD"],text=True).strip() != "ac5af2ba511c0037e4f347e8bd91f013950951c7":
        raise ValueError("Unexpected model checkout")
    subprocess.run(["git","-C",models,"diff","--quiet","HEAD","--","realworld/ptolemy"],check=True)
    with subprocess.Popen(["java","--add-opens","java.base/java.util=ALL-UNNAMED","-Xmx1g","-cp",
                           str(classes)+os.pathsep+cp,"comparison.Models",models/"realworld/ptolemy","greedy"],
                          stdout=subprocess.PIPE) as java, gzip.open(pairs,"wb",compresslevel=1) as stream:
        shutil.copyfileobj(java.stdout,stream)
        if java.wait(): raise RuntimeError("Java model routing failed")
shutil.copytree(here.parents[3]/"packages/elk/lib",work/"lib",dirs_exist_ok=True)
shutil.copyfile(here/"bridge.dart.in",work/"main.dart")
exe=work/"layout"
subprocess.run(["dart","compile","exe",work/"main.dart","-o",exe],cwd=work,check=True)
counts=[0]*4
total=0
phase_count=0
mismatch = work / 'mismatch.json'
mismatch.unlink(missing_ok=True)
models=set()
with gzip.open(pairs,"rt") as stream, subprocess.Popen([exe],stdin=subprocess.PIPE,stdout=subprocess.PIPE,text=True) as dart:
    for label in stream:
        data=next(stream); expected=json.loads(next(stream))
        dart.stdin.write(data); dart.stdin.flush()
        actual=json.loads(dart.stdout.readline())
        phase_count += 1
        if len(actual) != 4 or len(expected) != 4:
            raise AssertionError(f'Incomplete routing output for {label.strip()}')
        equal=[a==b for a,b in zip(actual,expected)]
        if all(equal): total+=1
        elif not mismatch.exists():
            mismatch.write_text(json.dumps(dict(model=label.strip(),input=json.loads(data),expected=expected,actual=actual)))
        counts=[a+int(b) for a,b in zip(counts,equal)]
        models.add(label.strip())
    dart.stdin.close()
    if dart.wait(): raise RuntimeError("Native routing failed")
print(f"{len(models)} models, {total}/{phase_count} complete phase matches; rng, dimensions, positions, bends/junctions: {counts}")
if len(models)!=550 or total!=phase_count or phase_count!=2538: raise AssertionError("Incomplete Java routing parity")
