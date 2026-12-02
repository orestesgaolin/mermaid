"""Compare the native package with released Java ELK on public JSON examples."""
from copy import deepcopy
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

here = Path(__file__).resolve().parent
sys.path.insert(0,str(here/"public_layout"))
from geometry import canonical, same

repo = here.parents[2]
out = Path(sys.argv[1]).resolve()
release = Path(sys.argv[2]).resolve()
out.mkdir(parents=True,exist_ok=True)
json_cp = out / "json-classpath.txt"
subprocess.run([os.environ.get("MVN","mvn"),"-B","-ntp","-q","-f",here/"public_layout/pom.xml",
                "-Dmdep.outputFile="+str(json_cp),"org.apache.maven.plugins:maven-dependency-plugin:3.11.0:build-classpath"],check=True)
cp=os.pathsep.join([str(out),(release/"classpath.txt").read_text().strip(),json_cp.read_text().strip()])
subprocess.run(["javac","-cp",cp,"-d",out,here/"public_layout/JsonLayout.java"],check=True)
shutil.copytree(repo/"packages/elk/lib",out/"lib",dirs_exist_ok=True)
shutil.copyfile(here/"public_layout/bridge.dart.in",out/"layout.dart")
exe=out/"layout"
subprocess.run(["dart","compile","exe",out/"layout.dart","-o",exe],cwd=out,check=True)
cases=json.loads((repo/"packages/elk/tool/validation/graphs.json").read_text())
mermaid = json.loads((here / "fixtures/mermaid_compound_fan_in.json").read_text())
cases.append({"name": "Mermaid compound fan-in", "graph": mermaid})
for direction in ("RIGHT", "LEFT", "DOWN", "UP"):
    graph = deepcopy(mermaid)
    graph["layoutOptions"]["elk.direction"] = direction
    graph["children"][0]["layoutOptions"]["elk.padding"] = "[top=7,left=13,bottom=19,right=23]"
    graph["edges"][0]["labels"] = [{"text": "route", "width": 33, "height": 14}]
    cases.append({"name": f"Compound insets and labelled boundary edge ({direction})", "graph": graph})
# These two graphs distinguish the one-sided and two-sided passes from OFF.
for edges in ("ab ac ae af ai be bf bg bh bi cg dg dh ef eg fg gh gi",
              "af ah ai bc bd bf de df dg dh eg eh fg fh gh gi"):
    for hierarchy, option in (("SEPARATE_CHILDREN", "greedySwitch"),
                              ("INCLUDE_CHILDREN", "greedySwitchHierarchical")):
        for greedy in ("OFF", "ONE_SIDED", "TWO_SIDED"):
            cases.append({"name": f"{edges[:2]} {hierarchy} {greedy}", "graph": {
                "id": "root",
                "layoutOptions": {"elk.direction": "RIGHT", "elk.hierarchyHandling": hierarchy,
                    f"elk.layered.crossingMinimization.{option}.type": greedy},
                "children": [{"id": n, "width": 20, "height": 20} for n in "abcdefghi"],
                "edges": [{"id": e, "sources": [e[0]], "targets": [e[1]]} for e in edges.split()],
            }})
failures=[]
for mode in ("default","forced"):
    inputs = out / mode / "input"
    actual = out / mode / "dart"
    inputs.mkdir(parents=True,exist_ok=True)
    for i,case in enumerate(cases):
        graph=case["graph"]
        if mode=="forced":
            graph["layoutOptions"].update({"elk.layered.considerModelOrder.strategy":"NODES_AND_EDGES",
                                          "elk.layered.crossingMinimization.forceNodeModelOrder":"true"})
        (inputs/f"{i}.json").write_text(json.dumps(graph))
    java=subprocess.run(["java","-cp",cp,"comparison.JsonLayout"],
        input="".join(json.dumps(c["graph"])+"\n" for c in cases),text=True,stdout=subprocess.PIPE,check=True)
    references=java.stdout.splitlines()
    if len(references)!=len(cases):raise AssertionError("Incomplete Java output")
    subprocess.run([exe,inputs,actual],check=True)
    for i,case in enumerate(cases):
        expected=canonical(json.loads(references[i]))
        (out/mode/f"{i}.java.json").write_text(json.dumps(expected))
        native=json.loads((actual/f"{i}.json").read_text())
        differences=[name for name in expected if not same(expected[name],native[name])]
        if differences:failures.append((mode,case["name"],differences))
    print(mode, len(cases),"public layouts compared with the released Java binary",flush=True)
if failures:raise AssertionError(f"Public geometry differs: {failures}")
