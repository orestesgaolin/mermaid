"""Generate the ELK Layered forced-model-order sorting slice from a Maven sources JAR."""

import re
import sys
import zipfile
from pathlib import Path


def body(source, marker):
    start = source.index("{", source.index(marker))
    depth = 1
    for end in range(start + 1, len(source)):
        depth += (source[end] == "{") - (source[end] == "}")
        if not depth:
            return source[start + 1 : end]
    raise ValueError(marker)


def translate(s):
    replacements = {
        "HashSet<LNode>": "Set<LNode>",
        "new HashSet<>()": "<LNode>{}",
        "new HashMap<>()": "<LNode, Set<LNode>>{}",
        "boolean ": "bool ",
        "Integer.compare(": "intCompare(",
        "List<Integer>": "List<int>",
        "BarycenterState ": "State ",
        "CMGroupModelOrderCalculator.": "",
        "s1.barycenter.compareTo(s2.barycenter)": "s1.barycenter!.compareTo(s2.barycenter!)",
        "LGraphElement ": "Props ",
        "this.biggerThan": "biggerThan",
        "this.smallerThan": "smallerThan",
        "layer.size()": "layer.length",
        "comparator.compare(": "comparator(",
        "layer.get(j - 1)": "layer[j - 1]",
        "layer.get(i)": "layer[i]",
        "layer.set(j, layer[j - 1]);": "layer[j] = layer[j - 1];",
        "layer.set(j, temp);": "layer[j] = temp;",
    }
    for a, b in replacements.items():
        s = s.replace(a, b)
    s = re.sub(r"for \(LNode (\w+) : ", r"for (LNode \1 in ", s)
    s = re.sub(r"(biggerThan|smallerThan)\.get\((\w+)\)", r"\1[\2]!", s)
    s = re.sub(
        r"(biggerThan|smallerThan)\.put\((\w+), <LNode>\{\}\);",
        r"\1[\2] = <LNode>{};",
        s,
    )
    s = re.sub(
        r"(LayeredOptions|InternalProperties|LayerConstraint|GroupOrderStrategy)\.(\w+)",
        r"'\2'",
        s,
    )
    key = "CONSIDER_MODEL_ORDER_GROUP_MODEL_ORDER_CROSSING_MINIMIZATION_ID"
    pattern = rf"n1\.getProperty\('{key}'\)\s*!= n2\.getProperty\('{key}'\)"
    s = re.sub(pattern, "n1.groupBox != n2.groupBox", s)
    s = s.replace("element.getProperty('" + key + "')", "element.getInt('" + key + "')")
    s = s.replace("element.getProperty('MODEL_ORDER')", "element.getInt('MODEL_ORDER')")
    s = re.sub(r"return (offset\s*\*[^;]+);", r"return (\1).toSigned(32);", s)
    return s.strip()


jar, output = sys.argv[1:]
with zipfile.ZipFile(jar) as z:

    def get(name):
        return z.read(
            next(k for k in z.namelist() if k.endswith("/" + name + ".java"))
        ).decode()

    source = get("ModelOrderBarycenterHeuristic")
    license = source.split("package ")[0].strip()

    def clean(s):
        return re.sub(r"//[^\n]*|/\*[\s\S]*?\*/", "", s)

    source = clean(source)
    parts = [
        "// GENERATED from ELK Java. See generate.py.\n" + license,
        "part of 'harness.dart';",
        "class Heuristic {",
        "Map<LNode,Set<LNode>> biggerThan={}, smallerThan={};",
        "State stateOf(LNode n)=>n.state;",
    ]

    def emit(signature, s, marker):
        parts.extend([signature + " {", translate(body(s, marker)), "}"])

    emit("int compare(LNode n1,LNode n2)", source, "(n1, n2) ->")
    methods = [
        (
            "int compareBasedOnTansitiveDependencies(LNode n1,LNode n2)",
            "private int compareBasedOnTansitiveDependencies",
        ),
        (
            "int compareBasedOnBarycenter(LNode n1,LNode n2)",
            "private int compareBasedOnBarycenter",
        ),
        (
            "void updateBiggerAndSmallerAssociations(LNode bigger,LNode smaller)",
            "private void updateBiggerAndSmallerAssociations",
        ),
        (
            "void insertionSort(List<LNode> layer, int Function(LNode,LNode) comparator, Heuristic barycenterHeuristic)",
            "public static void insertionSort",
        ),
        ("void clearTransitiveOrdering()", "public void clearTransitiveOrdering"),
    ]
    for sig, m in methods:
        emit(sig, source, m)
    if "calculateModelOrderOrGroupModelOrder" in source:
        raw = get("CMGroupModelOrderCalculator")
        parts.insert(1, raw.split("package ")[0].strip())
        calc = clean(raw)
        emit(
            "int calculateModelOrderOrGroupModelOrder(Props element,Props other,LGraph parent,int offset)",
            calc,
            "public static int calculateModelOrderOrGroupModelOrder",
        )
    parts.append("}")
    Path(output).write_text("\n".join(parts) + "\n")
