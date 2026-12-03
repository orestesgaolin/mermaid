"""Compare complete public Dart gallery layouts with stock Java ELK 0.12.2.

Usage: python3 run.py OUTPUT_DIRECTORY [--inputs GALLERY_SNAPSHOT_JSON]
Requires a JDK 17+, Maven and Dart. JAVA_HOME, MVN and DART can override tools.
"""
import argparse
import json
import os
from pathlib import Path
import subprocess
import xml.etree.ElementTree as ET

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
VERSION = "0.12.2"
ARTIFACTS = ["graph.json", "alg.layered", "alg.common", "alg.force", "alg.mrtree",
             "alg.radial", "alg.rectpacking", "alg.disco", "alg.spore", "alg.vertiflex", "alg.topdownpacking"]
PROVIDERS = {"box", "random", "fixed", "mrtree", "radial", "force", "stress",
             "rectpacking", "disco", "sporeOverlap", "sporeCompaction", "vertiflex", "topdownpacking"}


def pom(path):
    project = ET.Element("project", xmlns="http://maven.apache.org/POM/4.0.0")
    for tag, text in [("modelVersion","4.0.0"), ("groupId","local.elk"),
                      ("artifactId","provider-layout-comparison"), ("version","1")]:
        ET.SubElement(project, tag).text = text
    deps = ET.SubElement(project,"dependencies")
    for artifact in ARTIFACTS:
        dep = ET.SubElement(deps,"dependency")
        for tag,text in [("groupId","org.eclipse.elk"),("artifactId","org.eclipse.elk."+artifact),
                         ("version",VERSION)]:
            ET.SubElement(dep,tag).text = text
    ET.ElementTree(project).write(path)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--inputs", type=Path)
    parser.add_argument("--reference-inputs", type=Path, help="Generate JVM snapshots from an array of title/input records")
    parser.add_argument("--reference-output", type=Path, help="Destination for generated JSON snapshots")
    parser.add_argument("--typed-topdown-approximators", action="store_true", help="Set Java enum objects for programmatic top-down sizing options")
    args = parser.parse_args()
    if bool(args.reference_inputs) != bool(args.reference_output) or (args.reference_inputs and args.inputs):
        parser.error("--reference-inputs and --reference-output must be supplied together, without --inputs")
    work = args.output.resolve()
    work.mkdir(parents=True,exist_ok=True)
    dart = os.environ.get("DART","dart")
    if args.reference_inputs:
        records = json.loads(args.reference_inputs.read_text())
        cases = {record["title"]:record for record in records}
        if len(cases) != len(records):
            raise ValueError("Reference titles must be unique")
    elif args.inputs:
        cases = json.loads(args.inputs.read_text())
    else:
        generated = ROOT / "apps/website/lib/generated/elk_reference_data.g.dart"
        cases = json.loads(generated.read_text().split("r'''",1)[1].split("'''",1)[0])
    cases = {title:case["input"] for title,case in cases.items()
             if args.reference_inputs or case["input"]["layoutOptions"]["elk.algorithm"] != "layered"}
    providers = {g["layoutOptions"]["elk.algorithm"] for g in cases.values()}
    if not args.reference_inputs and providers != PROVIDERS:
        raise ValueError(f"Expected {sorted(PROVIDERS)}, found {sorted(providers)}")

    pom(work/"pom.xml")
    cpfile = work/"classpath.txt"
    subprocess.run([os.environ.get("MVN","mvn"), "-B","-ntp","-q","-f",work/"pom.xml",
                    f"-Dmdep.outputFile={cpfile}",
                    "org.apache.maven.plugins:maven-dependency-plugin:3.11.0:build-classpath"], check=True)
    java_bin = Path(os.environ["JAVA_HOME"])/"bin" if "JAVA_HOME" in os.environ else Path("")
    cp = os.pathsep.join([str(work),cpfile.read_text().strip()])
    driver = (HERE / "TopdownApproximators.java" if args.typed_topdown_approximators
              else HERE.parent / "public_layout/JsonLayout.java")
    subprocess.run([str(java_bin/"javac"),"-cp",cp,"-d",work,driver],check=True)
    data = "".join(json.dumps(g)+"\n" for g in cases.values())
    (work/"inputs.jsonl").write_text(data)
    run = subprocess.run([str(java_bin/"java"),"-cp",cp,"comparison."+driver.stem],
                         input=data,text=True,stdout=subprocess.PIPE,check=True)
    (work/"outputs.jsonl").write_text(run.stdout)
    results = [json.loads(line) for line in run.stdout.splitlines()]
    if len(cases) != len(results):
        raise ValueError(f"Received {len(results)} graphs from JVM for {len(cases)} inputs")
    snapshot = {}
    for (title,graph),result in zip(cases.items(),results):
        # The Java serializer omits an empty edge list. Canonicalize it for
        # comparison with the elkjs-style public JSON representation.
        result.setdefault("edges",[])
        snapshot[title] = {"version":"Java ELK "+VERSION,"input":graph,"output":result}
    snapshot_path = work/"jvm-gallery.json"
    snapshot_path.write_text(json.dumps(snapshot,indent=2)+"\n")
    if args.reference_output:
        args.reference_output.write_bytes(snapshot_path.read_bytes())
        return
    compare = subprocess.run([dart, ROOT/"packages/elk/tool/validation/compare_algorithms.dart",
                              "--precise",snapshot_path],cwd=ROOT,text=True,stdout=subprocess.PIPE)
    table = compare.stdout.replace("provider\telkjs\t","provider\treference\t",1)
    (work/"jvm-deltas.tsv").write_text(table)
    print(table,end="")
    compare.check_returncode()


if __name__ == "__main__":
    main()
