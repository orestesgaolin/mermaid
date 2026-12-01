"""Generate Mermaid's three alternate P4 node placers from ELK 0.12.2."""

import argparse
import hashlib
from pathlib import Path
import re
import subprocess
import tempfile
import zipfile
import sys

sys.dont_write_bytecode = True
import network as simplex

HERE = Path(__file__).resolve().parent
TARGET = (
    HERE.parents[3] / "packages/elk/lib/src/layered/generated/other_node_placers.dart"
)
HASH = {
    "SimpleNodePlacer": "ee3f4958c7103ec5523f5e30f388006cd1b82f8a2168be6aede623e5da6f08ac",
    "LinearSegmentsNodePlacer": "fcaf702e927d0d9921d84e7d63ed543985248bc3d7058c5cb35834a9ca409bf5",
    "NetworkSimplexPlacer": "76c5df668dd14987aee10b17653cc6fa2376312e5d350d6658fd4277e8cbe05b",
}


def extract(src, name, occ=0):
    pattern = (
        r"(?:public |private |protected )?(?:static )?[\w<>\[\]]+ "
        + name
        + r"\([^)]*\)\s*\{"
    )
    m = list(re.finditer(pattern, src))[occ]
    a = m.end()
    level = 1
    for b in range(a, len(src)):
        level += (src[b] == "{") - (src[b] == "}")
        if not level:
            return m.group()[:-1].strip(), re.sub(r"\s+", " ", src[a:b]).strip()
    raise ValueError(name)


def method(src, name, sig=None, extra=None, occ=0):
    signature, s = extract(src, name, occ)
    if extra:
        s = extra(s)
    s = s.replace("0.0f", "0.0")
    for a, b in {
        "Spacings spacings = layeredGraph.getProperty(InternalProperties.SPACINGS);": "",
        "spacings = layeredGraph.getProperty(InternalProperties.SPACINGS);": "",
        "spacings.getVerticalSpacing(": "placementVerticalSpacing(",
        ".getMargin()": ".margin",
        ".getSize()": ".size",
        ".getPosition()": ".position",
        ".getLayers()": ".layers",
        ".getNodes()": ".nodes",
        ".getPorts()": ".ports",
        ".getAnchor()": ".anchor",
        ".getOutgoingEdges()": ".outgoingEdges",
        ".getIncomingEdges()": ".incomingEdges",
        ".getConnectedEdges()": ".connectedEdges",
        ".getSource()": ".source!",
        ".getTarget()": ".target!",
        ".getNode()": ".node",
        ".getLayer()": ".layer!",
        ".getGraph()": ".graph",
        ".getType()": ".type",
        ".getIndex()": ".index",
        ".getSide()": ".side",
        ".getLabels()": ".labels",
        ".getSuccessorPorts()": ".outgoingEdges.map((e) => e.target!)",
        ".isSelfLoop()": ".isSelfLoop",
        ".isInLayerEdge()": ".isInLayerEdge",
        ".isEmpty()": ".isEmpty",
        ".size()": ".length",
        ".doubleValue()": "",
        "Integer.MIN_VALUE": "-2147483648",
        "Integer.MAX_VALUE": "2147483647",
        "Math.min": "math.min",
        "Math.max": "math.max",
        "Math.abs": "_abs",
        "LayeredOptions.PRIORITY_STRAIGHTNESS": "bkPriorityStraightness",
        "LayeredOptions.SPACING_NODE_NODE": "bkNodeNodeSpacing",
        "LayeredOptions.SPACING_EDGE_EDGE": "bkEdgeEdgeSpacing",
        "LayeredOptions.NODE_PLACEMENT_LINEAR_SEGMENTS_DEFLECTION_DAMPENING": "placementDampening",
        "LayeredOptions.THOROUGHNESS": "layerThoroughness",
        "LayeredOptions.NODE_PLACEMENT_FAVOR_STRAIGHT_EDGES": "bkFavorStraightEdges",
        "List<Integer>": "List<int>",
        "Lists.newArrayList()": "[]",
        "new ArrayList<LinearSegment>()": "<LinearSegment>[]",
        "NodeType.LONG_EDGE": "NodeType.longEdge",
        "NodeType.NORTH_SOUTH_PORT": "NodeType.northSouthPort",
        "NodeType.NORMAL": "NodeType.normal",
        "PortSide.EAST": "PortSide.east",
        "PortSide.WEST": "PortSide.west",
        "PortSide.NORTH": "PortSide.north",
        "PortSide.SOUTH": "PortSide.south",
        "LinearSegment[]": "List<LinearSegment>",
        "int[]": "List<int>",
        "boolean ": "bool ",
        "new LinearSegment()": "LinearSegment()",
        "int[] ": "List<int> ",
        "layer : layeredGraph)": "layer : layeredGraph.layers)",
        "layer : lGraph)": "layer : lGraph.layers)",
        "l : lGraph)": "l : lGraph.layers)",
        "node : layer)": "node : layer.nodes)",
        "lNode : layer)": "lNode : layer.nodes)",
        "lNode : l)": "lNode : l.nodes)",
        "node : left)": "node : left.nodes)",
    }.items():
        s = s.replace(a, b)
    s = re.sub(r"(?:progressMonitor|monitor|pm)\.(?:begin|done)\([^;]*;", "", s)
    s = re.sub(r"IElkProgressMonitor pm = progressMonitor.subTask\(1\);", "", s)
    s = re.sub(
        r"for \((?:Layer|LNode|LPort|LEdge|LinearSegment|NEdge|Path|LLabel) (\w+) : ",
        r"for (final \1 in ",
        s,
    )
    s = re.sub(r"\.get\(([^()]*)\)", r"[\1]", s)
    s = re.sub(r"assert ([^;]*);", r"assert(\1);", s)
    s = re.sub(r"\b(?:new )?int\[([^\]]+)\]", r"List<int>.filled(\1,0)", s)
    if not sig:
        sig = re.sub(r"\b(private|public|final) ", "", signature)
        sig = (
            sig.replace("boolean ", "bool ")
            .replace("LinearSegment[]", "List<LinearSegment>")
            .replace("List<Integer>", "List<int>")
            .replace("final ", "")
        )
        sig = sig.replace(", IElkProgressMonitor monitor", "").replace(
            "IElkProgressMonitor monitor, ", ""
        )
    return f"{sig} {{\n{s}\n}}"


def linear(s):
    replacements = {
        "LNode lastNode = null;": "LNode? lastNode;",
        "LNode previousNode = null;": "LNode? previousNode;",
        "LNode nextNode = null;": "LNode? nextNode;",
        "LNode currentNode = nodeIter.next();": "LNode? currentNode = nodes[nodeIndex++];",
        "LinearSegment currentSegment = null;": "LinearSegment currentSegment;",
        "LinearSegment cycleSegment = null;": "LinearSegment? cycleSegment;",
        "Iterator<LNode> nodeIter = nodes.iterator();": "var nodeIndex = 0;",
        "Iterator<LNode> nodeIter = layer.getNodes().iterator();": "var nodeIndex = 0; final nodes = layer.nodes; if(nodes.isEmpty) continue;",
        "nodeIter.hasNext()": "nodeIndex < nodes.length",
        "nodeIter.next()": "nodes[nodeIndex++]",
        "Iterator<LNode> cycleNodesIter = layer.getNodes() .listIterator(indexInLayer + 1);": "var cycleIndex = indexInLayer+1;",
        "cycleNodesIter.hasNext()": "cycleIndex < nodes.length",
        "cycleNodesIter.next()": "nodes[cycleIndex++]",
        "ListIterator<LNode> iterator = nodes.listIterator(nodeIndex);": "var iterator = nodeIndex;",
        "iterator.hasNext()": "iterator < nodes.length",
        "iterator.next()": "nodes[iterator]",
        "iterator.remove()": "nodes.removeAt(iterator)",
        "seg = seg.refSegment;": "seg = seg.refSegment!;",
        "sortLinearSegments(layeredGraph, monitor)": "sortLinearSegments(layeredGraph)",
        "createDependencyGraphEdges(monitor, ": "createDependencyGraphEdges(",
        "linearSegments = null;": "",
        "spacings = null;": "",
        "new List[outgoingList.size()]": "[]",
        "segmentList.toArray(new LinearSegment[segmentList.size()])": "segmentList",
        ' @SuppressWarnings("unchecked") List<LinearSegment>[] outgoing = outgoingList.toArray([]);': " final outgoing = outgoingList;",
        "new LinearSegment[segments.length]": "List<LinearSegment>.from(segments)",
        "List<NodeType> recentNodeType": "List<NodeType?> recentNodeType",
        "NodeType[] recentNodeType = new NodeType[layeredGraph.getLayers().size()];": "",
        "recentNodeType[layer.getIndex()] = node.getType();": "",
        "LNode[] recentNode = new LNode[layeredGraph.getLayers().size()]": "final recentNode = List<LNode?>.filled(layeredGraph.layers.length,null)",
        "recentNode[layerIndex], node": "recentNode[layerIndex]!, node",
        "noIncoming.remove(0)": "noIncoming.removeAt(0)",
        "outgoing[segment.id].remove(0)": "outgoing[segment.id].removeAt(0)",
        "incomingCountList.set(currentNode.id, incomingCountList.get(currentNode.id) - 1)": "incomingCountList[currentNode.id]--",
        "incomingCountList.set(nextNode.id, incomingCountList.get(nextNode.id) + 1)": "incomingCountList[nextNode.id]++",
        "if (monitor.isLoggingEnabled()) { DebugUtil.logDebugGraph(monitor, layeredGraph, segmentList, outgoingList); }": "",
        "newRanks[": "newRanks[",
        "THRESHOLD_FACTOR": "20.0",
        "PENDULUM_ITERS": "4",
        "FINAL_ITERS": "3",
        "OVERLAP_DETECT": "0.0001",
        "INPUT_PRIO": "_inputPrio",
        "OUTPUT_PRIO": "_outputPrio",
        "Mode.FORW_PENDULUM": "_Mode.forward",
        "Mode.BACKW_PENDULUM": "_Mode.backward",
        "Mode.RUBBER": "_Mode.rubber",
        "Mode mode": "_Mode mode",
    }
    for a, b in replacements.items():
        s = s.replace(a, b)
    s = re.sub(r"Lists.newArrayListWithCapacity\(segmentList.size\(\)\)", "[]", s)
    return s


def constants(src, *names):
    result = []
    for n in names:
        m = re.search(r"(?:static final) (double|int) " + n + r" = ([\d.\-]+)d?;", src)
        result.append(f"static const {m[1]} {n} = {m[2]};")
    return "\n".join(result)


def sources(jar):
    out = {}
    for n, h in HASH.items():
        b = jar.read("org/eclipse/elk/alg/layered/p4nodes/" + n + ".java")
        if hashlib.sha256(b).hexdigest() != h:
            raise ValueError(n)
        out[n] = b.decode()
    return out


def render(raw):
    pre = raw["SimpleNodePlacer"]
    license = "\n".join(x.rstrip() for x in pre[: pre.index("*/") + 2].splitlines())
    src = {k: re.sub(r"/\*.*?\*/|//[^\n]*", "", v, flags=re.S) for k, v in raw.items()}
    parts = [
        license,
        "// Generated from ELK Layered 0.12.2 by alternative_placement/generate.py.",
        "part of '../alternative_node_placement.dart';",
    ]
    parts += [
        "class SimpleNodePlacer implements ILayoutProcessor {",
        "@override",
        method(
            src["SimpleNodePlacer"],
            "process",
            "void process(LGraph layeredGraph)",
            linear,
        ),
        "}",
    ]
    ls = src["LinearSegmentsNodePlacer"]
    parts += [
        "enum _Mode { forward, backward, rubber }",
        "const _inputPrio=Property<int>('linearSegments.inputPrio',0), _outputPrio=Property<int>('linearSegments.outputPrio',0);",
        """class LinearSegment {
                final nodes=<LNode>[];
                int id=0, indexInLastLayer=-1,lastLayer=-1,weight=0;
                double deflection=0;
                LinearSegment? refSegment;
                late NodeType nodeType;""",
        method(ls, "region", extra=linear),
        method(ls, "split", extra=linear),
        "}",
        "class LinearSegmentsNodePlacer implements ILayoutProcessor { late List<LinearSegment> linearSegments;",
    ]
    for n in [
        "process",
        "sortLinearSegments",
        "createDependencyGraphEdges",
        "fillSegment",
        "createUnbalancedPlacement",
        "balancePlacement",
        "calcDeflection",
        "mergeRegions",
        "postProcess",
    ]:
        parts.append(
            method(
                ls,
                n,
                "void process(LGraph layeredGraph)" if n == "process" else None,
                extra=linear,
            )
        )
    parts.append("}")
    parts.extend(network(src["NetworkSimplexPlacer"]))
    code = "\n".join(parts)
    code = re.sub(r"\b_(?:abs)\(([^()]+)\)", r"(\1).abs()", code)
    return code


def network(src):
    return simplex.parts(src, method, constants)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("sources_jar", type=Path)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    with zipfile.ZipFile(args.sources_jar) as jar:
        code = render(sources(jar))
    with tempfile.TemporaryDirectory() as tmp:
        f = Path(tmp) / TARGET.name
        f.write_text(code)
        subprocess.run(["dart", "format", "--language-version=3.12", f], check=True)
        if args.check:
            if f.read_bytes() != TARGET.read_bytes():
                raise ValueError("Placement source differs")
        else:
            TARGET.write_bytes(f.read_bytes())


if __name__ == "__main__":
    main()
