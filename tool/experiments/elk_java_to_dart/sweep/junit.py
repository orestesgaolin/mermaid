"""Run upstream parameterized sweep tests and replay each barycenter phase in Dart."""
import gzip
import hashlib
import os
from pathlib import Path
import subprocess
import sys
import zipfile

here = Path(__file__).resolve().parent
release = Path(sys.argv[1]).resolve()
work = release/"sweep"
classes = work/"classes"
cp = (release/"classpath.txt").read_text().strip()
up = Path(os.environ["ELK_UPSTREAM_DIR"])
testdir = up/"test/org.eclipse.elk.alg.layered.test/src/org/eclipse/elk/alg/layered"
one_sided = "--one-sided" in sys.argv
greedy = "--greedy" in sys.argv or one_sided and "--hierarchy" not in sys.argv
test = testdir/"p3order/LayerSweepCrossingMinimizerTest.java"
if greedy:
    test = testdir/"intermediate/greedyswitch/GreedySwitchProcessorTest.java"
digest = "59717a7fbab0c54e2377a03c4b6b393b45a5351870d918b2b7d1a2a55a321190" if greedy else "e9c9afa798c67834d2a3394ac387890d54afc0bc9a3f03f5e1fea5567e0845fe"
if hashlib.sha256(test.read_bytes()).hexdigest() != digest:
    raise ValueError("Unexpected upstream sweep JUnit source")
# The original test uses only the core and layered layout providers. Register
# these in the plain-Java harness without Eclipse's unrelated font/UI modules.
init = work/"PlainJavaInitialization.java"
init.write_text("""package org.eclipse.elk.alg.test;
import org.eclipse.elk.core.data.LayoutMetaDataService;
import org.eclipse.elk.alg.layered.options.LayeredMetaDataProvider;
public class PlainJavaInitialization {
    public static void initializePlainJavaLayout() {
        LayoutMetaDataService.getInstance().registerLayoutMetaDataProviders(new LayeredMetaDataProvider());
    }
}""")
subprocess.run(["javac","-cp",cp,"-d",classes,init,testdir/"intermediate/greedyswitch/TestGraphCreator.java",testdir/"intermediate/greedyswitch/NorthSouthEdgeTestGraphCreator.java",test],check=True)
binary=next(Path(j) for j in cp.split(os.pathsep) if Path(j).name=="org.eclipse.elk.alg.layered-0.12.2.jar")
with zipfile.ZipFile(binary) as jar:
    for entry in jar.namelist():
        if entry.startswith("org/eclipse/elk/alg/layered/intermediate/greedyswitch/") and entry.endswith(".class"):
            jar.extract(entry,classes)
junit=subprocess.run(["java","--add-opens","java.base/java.util=ALL-UNNAMED","-Dsweep.fixtures=true","-cp",str(classes)+os.pathsep+cp,
                      "org.junit.runner.JUnitCore","org.eclipse.elk.alg.layered."+str(test.relative_to(testdir)).removesuffix(".java").replace("/",".")],
                     capture_output=True,text=True)
(work/"junit.log").write_text(junit.stdout+junit.stderr)
if junit.returncode:
    raise RuntimeError("Java reference failed; see "+str(work/"junit.log"))
calls=0
lines=iter(junit.stdout.splitlines())
corpus = "greedy-one-hierarchy-fixtures" if "--hierarchy" in sys.argv else "greedy-one-fixtures" if one_sided else "greedy-fixtures" if greedy else "fixtures"
with gzip.open(work/(corpus+".gz"),"wt") as out:
    for line in lines:
        if "SWEEP " in line:
            out.write(line.split("SWEEP ",1)[1]+"\n"+next(lines)+"\n"+next(lines)+"\n")
            calls+=1
print(junit.stdout.splitlines()[-2],calls,"captured "+corpus+" invocations",flush=True)
subprocess.run([sys.executable,here/"compare.py",release,corpus],check=True)

if greedy and not one_sided:
    # The published greedy JUnit suite covers single graphs. Exercise both
    # directions at compound boundaries using its upstream graph builder.
    subprocess.run(["javac", "-cp", str(classes)+os.pathsep+cp, "-d", classes,
                    here/"HierarchicalGreedyCases.java"], check=True)
    with gzip.open(work/"greedy-boundary.gz", "wb") as out:
        run = subprocess.run(["java", "--add-opens", "java.base/java.util=ALL-UNNAMED", "-cp",
                              str(classes)+os.pathsep+cp, "comparison.HierarchicalGreedyCases"],
                             stdout=subprocess.PIPE, check=True)
        if len(run.stdout.splitlines()) != 3 * 72:
            raise AssertionError("Expected 72 complete hierarchical switch cases")
        out.write(run.stdout)
    subprocess.run([sys.executable, here/"compare.py", release, "greedy-boundary"], check=True)
