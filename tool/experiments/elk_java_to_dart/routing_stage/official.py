"""Run BasicEdgeRouterTest on Java and with the full routing phase replaced by native Dart."""
import os
from pathlib import Path
import subprocess
import sys
import zipfile

here=Path(__file__).resolve().parent
release=Path(sys.argv[1]).resolve()
work=release/"routing-stage"
classes=work/"official"
classes.mkdir(exist_ok=True)
cp=(release/"classpath.txt").read_text().strip()
up=Path(os.environ["ELK_UPSTREAM_DIR"])
models=Path(os.environ.get("ELK_MODELS_DIR",release/"upstream-model-order/models"))
test=(up/"test/org.eclipse.elk.alg.layered.test/src/org/eclipse/elk/alg/layered/p5edges/BasicEdgeRouterTest.java").read_text()
framework=(up/"test/org.eclipse.elk.alg.test/src/org/eclipse/elk/alg/test/framework/config/TestConfiguration.java").read_text()

def method(code,name):
    start=code.index(name)
    i=code.index("{",start)
    depth=1
    for end in range(i+1,len(code)):
        depth+=(code[end]=="{")-(code[end]=="}")
        if depth==0: return code[start:end+1]
    raise ValueError(name)

methods=[method(test,"public LayoutConfigurator orthogonalConfigurator("),method(test,"private LayoutConfigurator configuratorFor("),
         test[test.index("public void testOrthogonalEdges("):test.rindex("}")],
         method(framework,"private void applyDefaultConfiguration("),method(framework,"private void ensureSensibleLabelSize("),
         method(framework,"private void computeLabelSize(").replace("SWT.NORMAL","java.awt.Font.PLAIN")]
runner=work/"OfficialRouting.java"
runner.write_text((here/"OfficialRouting.java.in").read_text().replace("// UPSTREAM_METHODS","\n".join(methods)))
package="org/eclipse/elk/alg/layered/p5edges/"
name="org.eclipse.elk.alg.layered-0.12.2"
binary=next(Path(j) for j in cp.split(os.pathsep) if Path(j).name==name+".jar")
with zipfile.ZipFile(binary) as jar:
    for entry in jar.namelist():
        if entry.rpartition("/")[0]==package[:-1] and entry.endswith(".class"): jar.extract(entry,classes)
with zipfile.ZipFile(release/(name+"-sources.jar")) as jar:
    text=jar.read(package+"OrthogonalEdgeRouter.java").decode()
entry='monitor.begin("Orthogonal edge routing", 1);'
if text.count(entry)!=1: raise ValueError("Unexpected routing method")
router=work/"OrthogonalEdgeRouter.java"
router.write_text(text.replace(entry,entry+'\n        if (System.getProperty("native.routing")!=null) { comparison.NativeRouting.run(layeredGraph); monitor.done(); return; }'))
subprocess.run(["javac","-cp",cp,"-d",classes,here/"Snapshot.java",here/"NativeRouting.java",runner,router],check=True)
args=["java","-Xmx1g","-Djava.awt.headless=true","--add-opens","java.base/java.util=ALL-UNNAMED","-cp",str(classes)+os.pathsep+cp]
tail=["comparison.OfficialRouting",models/"realworld/ptolemy"]
worker=f"-Dnative.routing={work/'layout'}"
for options in ([],[worker]):
    subprocess.run([*args,*options,*tail],check=True)
bad=subprocess.run([*args,worker,"-Ddamage.bends=true",*tail],capture_output=True,text=True,timeout=120)
if not bad.returncode or "horizontal = " not in bad.stderr:
    raise RuntimeError("Damaged routes did not fail the original assertion: "+bad.stderr)
print("Moving native bend points failed the original orthogonality test.")
