"""Capture input and output of the published ELK barycenter phase."""
import gzip
import os
from pathlib import Path
import subprocess
import sys
import zipfile

release = Path(sys.argv[1]).resolve()
here = Path(__file__).resolve().parent
models = Path(os.environ.get("ELK_MODELS_DIR", release / "upstream-model-order/models"))
work = release / "sweep"
sort = "--sort" in sys.argv
classes = work / ("sort-classes" if sort else "classes")
classes.mkdir(parents=True, exist_ok=True)
cp = (release / "classpath.txt").read_text().strip()
name = "org.eclipse.elk.alg.layered-0.12.2"
binary = next(Path(j) for j in cp.split(os.pathsep) if Path(j).name == name + ".jar")
pkg = "org/eclipse/elk/alg/layered/intermediate/" if sort else "org/eclipse/elk/alg/layered/p3order/"
with zipfile.ZipFile(binary) as jar:
    for entry in jar.namelist():
        if entry.startswith(pkg) and entry.endswith(".class"):
            jar.extract(entry, classes)
file = "LayerSweepCrossingMinimizer.java"
if sort:
    pkg = "org/eclipse/elk/alg/layered/intermediate/"
    file = "SortByInputModelProcessor.java"
with zipfile.ZipFile(release / (name+"-sources.jar")) as jar:
    code = jar.read(pkg+file).decode()
one_sided = "--one-sided" in sys.argv
hierarchical = "--hierarchical" in sys.argv
greedy = "--greedy" in sys.argv or one_sided or hierarchical
greedy_corpus = "greedy" + ("-one" if one_sided else "") + ("-hierarchy" if hierarchical else "")
phase_type = ("ONE_SIDED_GREEDY_SWITCH" if one_sided else "TWO_SIDED_GREEDY_SWITCH") if greedy else "BARYCENTER"
before = 'progressMonitor.begin("Minimize Crossings "'
after = "progressMonitor.done();"
if sort:
    before = 'progressMonitor.begin("Sort By Input Model "'
    assert code.count(before) == 1 and code.count(after) == 1
    (work/file).write_text(code.replace(before, "var snapshot=comparison.Phase.before(graph);\n        " + before)
                          .replace(after, "snapshot.finish(null);\n        " + after))
else:
    assert code.count(before) == 1 and code.count(after) == 2
    (work/file).write_text(code.replace(before, f"var snapshot = crossMinType == CrossMinType.{phase_type} ? comparison.Phase.before(layeredGraph) : null;\n        " + before)
                           .replace(after, "if (snapshot != null) snapshot.finish(graphInfoHolders);\n            " + after))
# Use the common reader and set the options on every node, as the upstream
# model-order configurator does. The original filenames identify each input.
model_source = (here.parent/"cycle_models/Models.java").read_text()
site = "ElkUtil.applyVisitors(graph, config);"
assert model_source.count(site) == 1
model_source = model_source.replace(site, """
        config.configure(ElkNode.class)
            .setProperty(LayeredOptions.CONSIDER_MODEL_ORDER_STRATEGY, OrderingStrategy.valueOf(System.getProperty("sweep.order", "NONE")))
            .setProperty(LayeredOptions.CROSSING_MINIMIZATION_FORCE_NODE_MODEL_ORDER, Boolean.getBoolean("sweep.force"));
        if (Boolean.getBoolean("sweep.greedy")) {
            var type=GreedySwitchType.valueOf(System.getProperty("sweep.greedyType"));
            if (Boolean.getBoolean("sweep.hierarchy")) {
                config.configure(ElkNode.class)
                    .setProperty(CoreOptions.HIERARCHY_HANDLING, org.eclipse.elk.core.options.HierarchyHandling.INCLUDE_CHILDREN)
                    .setProperty(LayeredOptions.CROSSING_MINIMIZATION_GREEDY_SWITCH_HIERARCHICAL_TYPE, type);
            } else {
                config.configure(ElkNode.class).setProperty(LayeredOptions.CROSSING_MINIMIZATION_GREEDY_SWITCH_TYPE,type);
            }
        }
        """ + site)
(work/"Models.java").write_text(model_source)
subprocess.run(["javac", "-cp", cp, "-d", classes, work/file, here/"Phase.java", work/"Models.java"], check=True)
matrix = len(sys.argv)>2 and sys.argv[2]=="--matrix"
with gzip.open(work/("sort.gz" if sort else "matrix.gz" if matrix else greedy_corpus+".gz" if greedy else "pairs.gz"),"wb",compresslevel=1) as out:
    for order in (["NONE", "PREFER_NODES", "PREFER_EDGES", "NODES_AND_EDGES"] if matrix else ["PREFER_EDGES","PREFER_NODES","NODES_AND_EDGES"] if sort else ["NONE"]):
        for force in ([True, False] if matrix else [False]):
            command=["java","-Xmx1g","--add-opens","java.base/java.util=ALL-UNNAMED",f"-Dsweep.order={order}",
                     f"-Dsweep.force={str(force).lower()}",f"-Dsweep.greedy={str(greedy).lower()}",f"-Dsweep.greedyType={'ONE_SIDED' if one_sided else 'TWO_SIDED'}",f"-Dsweep.hierarchy={str(hierarchical).lower()}","-cp",str(classes)+os.pathsep+cp,
                     "comparison.Models",models/"realworld/ptolemy","greedy"]
            with subprocess.Popen(command,stdout=subprocess.PIPE) as java:
                for line in java.stdout: out.write(line)
                if java.wait(): raise ValueError(f"Java reference failed for {order} force={force}")
