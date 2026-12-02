"""Generate three complete cycle-breaking processors and the model-order calculator."""
import argparse
import hashlib
from pathlib import Path
import re
import subprocess
import tempfile
import zipfile


TARGET = (Path(__file__).resolve().parents[4] /
          "packages/elk/lib/src/layered/generated/ordered_cycle_breakers.dart")
PACKAGE = "org/eclipse/elk/alg/layered/p1cycles/"
HASHES = {
    "DepthFirstCycleBreaker": "8bbc3302b7e7969ab10bedf02ebf8da141861aea38e25ae61b9e45838a6fac5a",
    "InteractiveCycleBreaker": "255d807b58b269474dbb86a15628bd3bf93c72bcc6a83c2af928b87924b74f7a",
    "ModelOrderCycleBreaker": "07d3f2b75f97f4e8d4f20f1967aa6525c46d254fbf59f09b16edd8384b53480a",
    "GroupModelOrderCalculator": "b7074ae1f798de592c2060c8b6b72e5750b1fb2d710099f83b0e7861f7b1be35",
}
METHODS = {
    "DepthFirstCycleBreaker": ("process", "dfs"),
    "InteractiveCycleBreaker": ("process", "findCycles"),
    "ModelOrderCycleBreaker": ("process",),
    "GroupModelOrderCalculator": (
        "computeConstraintModelOrder", "computeConstraintGroupModelOrder", "resetInternalCounters",
    ),
}

# Bind the Java graph/property API to the equivalent fields on Dart's LGraph.
ADAPTERS = """
import 'dart:math' as math;

import '../cycle_edge_reversal.dart';
import '../cycle_int.dart';
import '../intermediate_constraints.dart' show LayerConstraint, layerConstraint;
import '../lgraph.dart';
import '../p3_layer_sweep_crossing_minimizer.dart' as p3 show modelOrder;
import '../phase.dart';
import '../property.dart';

const cycleMaxModelOrder = Property<int>('modelOrder.maximum', 0);
const cycleModelOrderGroups = Property<int>('modelOrderGroups.cb.number', 0);
const cycleEnforceGroupOrder = Property<bool>('p1.enforceGroupOrder', false);
const cycleGroupId = Property<int>('p1.groupId', 0);
const cycleInteractiveTopLeft = Property<bool>('p1.interactiveTopLeft', false);

// InteractiveCycleBreaker only reads the x coordinate of ELK's reference point.
double _interactiveX(LNode node) => node.graph.getProperty(cycleInteractiveTopLeft)
    ? node.position.x
    : node.position.x + node.size.x / 2.0;
"""


def method(source, name):
    """Match nested blocks in a pinned, comment-free Java method."""
    match = re.search(r"(?:public|private) (?:void|int) " + name + r"\([^)]*\)\s*\{", source)
    if not match:
        raise ValueError(f"Missing Java method {name}")
    depth = 1
    for brace in re.finditer(r"[{}]", source[match.end():]):
        depth += 1 if brace.group() == "{" else -1
        if depth == 0:
            return source[match.start():match.end() + brace.end()]
    raise ValueError(f"Unclosed Java method {name}")


def translate(text):
    text = re.sub(r"\b(public |private |final |new (?=GroupModelOrderCalculator))", "", text)
    text = re.sub(r"monitor\.(begin|done)\([^;]*\);", "", text)
    text = re.sub(r", IElkProgressMonitor monitor", "", text)
    text = re.sub(r"for \((?:LNode|LPort|LEdge) (\w+) : ", r"for (final \1 in ", text)
    text = re.sub(r"assert ([^;]+);", r"assert(\1);", text)
    text = re.sub(r"this\.(\w+) = null;", r"\1 = [];", text)
    text = re.sub(r"(\w+)\.getInteractiveReferencePoint\(\)\.x", r"_interactiveX(\1)", text)
    text = re.sub(r"edge\.reverse\((\w+), true\)", r"reverseCycleEdge(\1, edge)", text)
    text = re.sub(r"\.getProperty\(\s*LayeredOptions\.CONSIDER_MODEL_ORDER_GROUP_MODEL_ORDER_CB_GROUP_ORDER_STRATEGY\) == GroupOrderStrategy\.ENFORCED",
                  ".getProperty(cycleEnforceGroupOrder)", text)
    for old, new in {
        "public ": "", "boolean ": "bool ", ".getLayerlessNodes()": ".layerlessNodes",
        ".getOutgoingEdges()": ".outgoingEdges", ".getIncomingEdges()": ".incomingEdges",
        "Iterables.isEmpty(node.incomingEdges)": "node.incomingEdges.isEmpty",
        ".getPorts(PortType.OUTPUT)": ".ports.where((port) => port.outgoingEdges.isNotEmpty)",
        ".getTarget().getNode()": ".target!.node", ".isSelfLoop()": ".isSelfLoop",
        ".size()": ".length", "nodes.get(i)": "nodes[i]", "Math.max(": "math.max(",
        "new boolean[nodeCount]": "List<bool>.filled(nodeCount, false)",
        "new ArrayList<>()": "[]", "Lists.newArrayList()": "[]",
        "InternalProperties.CYCLIC": "LProps.cyclic",
        "InternalProperties.MAX_MODEL_ORDER_NODES": "cycleMaxModelOrder",
        "InternalProperties.CB_NUM_MODEL_ORDER_GROUPS": "cycleModelOrderGroups",
        "InternalProperties.MODEL_ORDER": "p3.modelOrder",
        "LayeredOptions.LAYERING_LAYER_CONSTRAINT": "layerConstraint",
        "LayeredOptions.CONSIDER_MODEL_ORDER_GROUP_MODEL_ORDER_CYCLE_BREAKING_ID": "cycleGroupId",
        "case FIRST_SEPARATE:": "case LayerConstraint.firstSeparate:",
        "case FIRST:": "case LayerConstraint.first:",
        "case LAST_SEPARATE:": "case LayerConstraint.lastSeparate:",
        "case LAST:": "case LayerConstraint.last:",
        "default:": "case LayerConstraint.none:",
        "return modelOrder;": "return modelOrder.toSigned(32);",
        "offset * layeredGraph.getProperty(cycleModelOrderGroups)":
            "cycleIntProduct(offset, layeredGraph.getProperty(cycleModelOrderGroups))",
        "node.getProperty(cycleGroupId)\n                    * smallOffset":
            "cycleIntProduct(node.getProperty(cycleGroupId), smallOffset)",
        "void process(": "@override\nvoid process(",
    }.items():
        text = text.replace(old, new)
    for identifier in ("visited", "active", "sources", "edgesToBeReversed",
                       "dfs", "findCycles", "firstSeparateNodes", "lastSeparateNodes"):
        text = re.sub(r"\b" + identifier + r"\b", "_" + identifier, text)
    return text.replace("this.", "")


def generate(archive):
    headers, classes = [], []
    for name, digest in HASHES.items():
        raw = archive.read(PACKAGE + name + ".java")
        if hashlib.sha256(raw).hexdigest() != digest:
            raise ValueError(f"Unexpected ELK 0.12.2 source for {name}")
        source = raw.decode()
        headers.append("\n".join(line.rstrip() for line in source[:source.index("*/") + 2].splitlines()))
        code = re.sub(r"/\*.*?\*/|//[^\n]*", "", source, flags=re.S)
        fields = []
        if name == "DepthFirstCycleBreaker":
            for jtype, field in re.findall(r"private (List<\w+>|boolean\[\]) (\w+);", code):
                fields.append(translate("late " + jtype.replace("boolean[]", "List<bool>") + " " + field + ";"))
        if name == "GroupModelOrderCalculator":
            declaration = f"class {name}"
            fields.extend(translate(f"int {field} = 0;") for field in
                          re.findall(r"private int (\w+) = 0;", code))
        else:
            declaration = f"class Generated{name} implements ILayoutProcessor"
        bodies = [translate(method(code, m)) for m in METHODS[name]]
        classes.append(declaration + " {\n" + "\n".join(fields + bodies) + "\n}")
    return ("// Generated from ELK Layered 0.12.2 cycle-breaking processors.\n"
            + "\n".join(headers) + "\n" + ADAPTERS + "\n".join(classes) + "\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("sources_jar", type=Path)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    with zipfile.ZipFile(args.sources_jar) as archive, tempfile.TemporaryDirectory() as work:
        result = Path(work) / TARGET.name
        result.write_text(generate(archive))
        subprocess.run(["dart", "format", "--language-version=3.12", result], check=True)
        generated = result.read_bytes()
    if args.check:
        if TARGET.read_bytes() != generated:
            raise SystemExit(f"Generated output differs from {TARGET}")
    else:
        TARGET.write_bytes(generated)


if __name__ == "__main__":
    main()
