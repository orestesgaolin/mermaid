"""Pinned Maven dependencies shared by the Java provider comparison tools."""

import os
from pathlib import Path
import subprocess
import xml.etree.ElementTree as ET

VERSION = "0.12.2"
ARTIFACTS = [
    "graph.json",
    "alg.layered",
    "alg.common",
    "alg.force",
    "alg.mrtree",
    "alg.radial",
    "alg.rectpacking",
    "alg.disco",
    "alg.spore",
    "alg.vertiflex",
    "alg.topdownpacking",
]
PROVIDERS = {
    "box",
    "random",
    "fixed",
    "mrtree",
    "radial",
    "force",
    "stress",
    "rectpacking",
    "disco",
    "sporeOverlap",
    "sporeCompaction",
    "vertiflex",
    "topdownpacking",
}


def pom(path):
    project = ET.Element("project", xmlns="http://maven.apache.org/POM/4.0.0")
    for tag, text in [
        ("modelVersion", "4.0.0"),
        ("groupId", "local.elk"),
        ("artifactId", "provider-layout-comparison"),
        ("version", "1"),
    ]:
        ET.SubElement(project, tag).text = text
    deps = ET.SubElement(project, "dependencies")
    for artifact in ARTIFACTS:
        dep = ET.SubElement(deps, "dependency")
        for tag, text in [
            ("groupId", "org.eclipse.elk"),
            ("artifactId", "org.eclipse.elk." + artifact),
            ("version", VERSION),
        ]:
            ET.SubElement(dep, tag).text = text
    ET.ElementTree(project).write(path)


def resolve_classpath(work: Path) -> Path:
    pom_file = work / "pom.xml"
    classpath = work / "classpath.txt"
    pom(pom_file)
    subprocess.run(
        [
            os.environ.get("MVN", "mvn"),
            "-B",
            "-ntp",
            "-q",
            "-f",
            pom_file,
            f"-Dmdep.outputFile={classpath}",
            "org.apache.maven.plugins:maven-dependency-plugin:3.11.0:build-classpath",
        ],
        check=True,
    )
    return classpath
