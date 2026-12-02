"""Exercise the three alternate native placers inside full Java ELK layouts."""

import os
from pathlib import Path
import shutil
import subprocess
import sys
import zipfile

here = Path(__file__).resolve().parent
release = Path(sys.argv[1]).resolve()
models = Path(os.environ.get("ELK_MODELS_DIR", release / "upstream-model-order/models"))
upstream = release / "node-placement"
work = release / "alternative-placement"
classes = work / "classes"
classes.mkdir(parents=True, exist_ok=True)
deps = (
    (release / "upstream-forster/text-classpath.txt").read_text().strip()
    + os.pathsep
    + (release / "classpath.txt").read_text().strip()
)
name = "org.eclipse.elk.alg.layered-0.12.2"
binary = next(Path(j) for j in deps.split(os.pathsep) if Path(j).name == name + ".jar")
pkg = "org/eclipse/elk/alg/layered/p4nodes/"
with zipfile.ZipFile(binary) as jar:
    for entry in jar.namelist():
        if entry.rpartition("/")[0] == pkg[:-1] and entry.endswith(".class"):
            jar.extract(entry, classes)
sources = []
with zipfile.ZipFile(release / (name + "-sources.jar")) as jar:
    for phase in [
        "SimpleNodePlacer",
        "LinearSegmentsNodePlacer",
        "NetworkSimplexPlacer",
    ]:
        java = jar.read(pkg + phase + ".java").decode()
        monitor = "progressMonitor" if phase.startswith("Network") else "monitor"
        entry = f"public void process(final LGraph layeredGraph, final IElkProgressMonitor {monitor}) {{"
        if java.count(entry) != 1:
            raise ValueError(phase)
        path = work / (phase + ".java")
        path.write_text(
            java.replace(
                entry,
                entry
                + f"\n        Compare.run(layeredGraph, () -> original(layeredGraph, {monitor}));\n    }}\n"
                + entry.replace("public void process", "private void original"),
            )
        )
        sources.append(path)
runner = (
    (upstream / "PlacementCases.java")
    .read_text()
    .replace(
        "package org.eclipse.elk.alg.layered.p4nodes.bk;",
        "package org.eclipse.elk.alg.layered.p4nodes;",
    )
    .replace(
        "NodePlacementStrategy.BRANDES_KOEPF",
        'NodePlacementStrategy.valueOf(System.getProperty("placement.strategy"))',
    )
)
(work / "PlacementCases.java").write_text(runner)
subprocess.run(
    [
        "javac",
        "-cp",
        deps,
        "-d",
        classes,
        *sources,
        here / "Compare.java",
        work / "PlacementCases.java",
    ],
    check=True,
)
shutil.copytree(here.parents[3] / "packages/elk/lib", work / "lib", dirs_exist_ok=True)
shutil.copyfile(here / "worker.dart.in", work / "worker.dart")
exe = work / "worker"
subprocess.run(["dart", "compile", "exe", work / "worker.dart", "-o", exe], check=True)
for strategy in ["SIMPLE", "LINEAR_SEGMENTS", "NETWORK_SIMPLEX"]:
    command = [
        "java",
        "-Xmx1g",
        "-Djava.awt.headless=true",
        f"-Dplacement.strategy={strategy}",
        f"-Dplacement.worker={exe}",
        "-cp",
        str(classes) + os.pathsep + deps,
        "org.eclipse.elk.alg.layered.p4nodes.PlacementCases",
    ]
    print(strategy, flush=True)
    subprocess.run(
        [*command, upstream / "fixtures", models / "realworld/ptolemy"],
        check=True,
        timeout=600,
    )
