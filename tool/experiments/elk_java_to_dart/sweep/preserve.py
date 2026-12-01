"""Run original SortByInputModelProcessorTest on native sort and sweep output."""
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import sys
import zipfile

release=Path(sys.argv[1]).resolve(); here=Path(__file__).resolve().parent
models=Path(os.environ.get("ELK_MODELS_DIR",release/"upstream-model-order/models"))
up=Path(os.environ["ELK_UPSTREAM_DIR"])
prefix="org/eclipse/elk/alg/layered/"
test=up/"test/org.eclipse.elk.alg.layered.test/src"/prefix/"intermediate/SortByInputModelProcessorTest.java"
if hashlib.sha256(test.read_bytes()).hexdigest()!="49092752743fd3fdd752406cb744798fbf0f5554df9aef62406dc87685301597": raise ValueError(test)
work=release/"sweep/preserve-order"; classes=work/"classes";classes.mkdir(parents=True,exist_ok=True)
def method(s,start):
    p=s.index(start);i=s.index("{",p);depth=1
    for j in range(i+1,len(s)):
        depth+=(s[j]=="{")-(s[j]=="}")
        if not depth:return s[p:j+1]
    raise ValueError(start)
methods=[method(test.read_text(),key) for key in ["public LayoutConfigurator preserveOrderConfigurator","public void preserveNodeAndEdgeOrder"]]
original=(release/"upstream-model-order/OfficialRun.java").read_text()
methods += [method(original,key) for key in ["private void applyDefaultConfiguration","private void ensureSensibleLabelSize","private void computeLabelSize"]]
(work/"PreserveOrder.java").write_text((here/"PreserveOrder.java.in").read_text().replace("// UPSTREAM_METHODS","\n".join(methods)))
cp=(release/"upstream-forster/text-classpath.txt").read_text().strip()+os.pathsep+(release/"classpath.txt").read_text().strip()
binary=next(Path(j) for j in cp.split(os.pathsep) if Path(j).name=="org.eclipse.elk.alg.layered-0.12.2.jar")
with zipfile.ZipFile(binary) as jar:
    for file in jar.namelist():
        if file.endswith(".class") and file.rpartition("/")[0] in [prefix+"intermediate",prefix+"p3order"]:jar.extract(file,classes)
files=[]
for typ,before,after,request in [
    ("intermediate/SortByInputModelProcessor",'progressMonitor.begin("Sort By Input Model "',"progressMonitor.done();","comparison.PreserveOrder.calculate(graph,true)"),
    ("p3order/LayerSweepCrossingMinimizer",'progressMonitor.begin("Minimize Crossings "',"progressMonitor.done();","crossMinType == CrossMinType.BARYCENTER ? comparison.PreserveOrder.calculate(layeredGraph,false) : null"),
]:
    name=typ.split("/")[-1]+".java"
    s=(up/"plugins/org.eclipse.elk.alg.layered/src"/prefix/(typ+".java")).read_text()
    if s.count(before)!=1:raise ValueError(name)
    (work/name).write_text(s.replace(before,"Runnable nativeOrder="+request+";\n        "+before).replace(after,"if(nativeOrder!=null)nativeOrder.run();\n        "+after))
    files.append(work/name)
subprocess.run(["javac","-cp",cp,"-d",classes,here/"Phase.java",here.parent/"cycle_models/Models.java",work/"PreserveOrder.java",*files],check=True)
rev="ac5af2ba511c0037e4f347e8bd91f013950951c7"
paths=subprocess.check_output(["git","-C",models,"ls-tree","-r","--name-only",rev,"tests/layered/preserve_order"],text=True).splitlines()
if len(paths)!=15:raise AssertionError(paths)
inputs=[]
for name in paths:
    f=work/Path(name).name
    f.write_bytes(subprocess.check_output(["git","-C",models,"show",f"{rev}:{name}"]));inputs.append(f)
shutil.copytree(here.parents[3]/"packages/elk/lib",work/"lib",dirs_exist_ok=True)
shutil.copyfile(here/"bridge.dart.in",work/"bridge.dart")
subprocess.run(["dart","compile","exe",work/"bridge.dart","-o",work/"native"],check=True)
java=["java","--add-opens","java.base/java.util=ALL-UNNAMED","-cp",str(classes)+os.pathsep+cp]
main=["comparison.PreserveOrder",work/"native",*inputs]
subprocess.run(java+main,check=True)
mutated=subprocess.run(java+["-Dmutate=true"]+main,capture_output=True,text=True)
if not mutated.returncode or "A node is on an unexpected position." not in mutated.stderr:raise AssertionError("mutation did not fail the original assertion")
print("Official assertion rejected a swapped native node pair.")
