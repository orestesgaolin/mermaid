"""Generate the P2 driver from ELK's published NetworkSimplexLayerer.java."""
import argparse
import hashlib
from pathlib import Path
import re
import subprocess
import tempfile
import zipfile


TARGET = (Path(__file__).resolve().parents[4] /
          "packages/elk/lib/src/layered/generated/network_simplex_layerer.dart")
SOURCE = "org/eclipse/elk/alg/layered/p2layers/NetworkSimplexLayerer.java"
SHA256 = "75c2adea4007eb52dc01643293d193ad24b4cebaa80e61d9ccfc873a221a268b"

ADAPTER = """
import 'dart:math' as math;

import '../lgraph.dart';
import '../phase.dart';
import '../property.dart';
import 'network_simplex.dart';

const layerThoroughness = Property<int>('layered.thoroughness', 7);
const layerPriorityShortness = Property<int>('layered.priority.shortness', 0);

// LNode.setLayer() in Java maintains both ends of the node/layer association.
void _setLayer(LNode node, Layer layer) {
  node.layer?.nodes.remove(node);
  node.layer = layer;
  layer.nodes.add(node);
}

class GeneratedNetworkSimplexLayerer implements ILayoutProcessor {
  List<bool> _nodeVisited = const [];
  List<LNode> _componentNodes = const [];
"""


def method(java, name):
    declaration = re.search(
        r"(?:public|private) (?:List<List<LNode>>|NGraph|LPort|void) " + name + r"\([^)]*\) \{",
        java,
    )
    if not declaration:
        raise ValueError(f"Missing Java method {name}")
    depth = 1
    for brace in re.finditer(r"[{}]", java[declaration.end():]):
        depth += 1 if brace.group() == "{" else -1
        if depth == 0:
            return java[declaration.start():declaration.end() + brace.end()]
    raise ValueError(f"Missing closing brace in {name}")


def translate(text):
    text = re.sub(r"\b(public |private |final |new (?=Layer\(|NGraph\())", "", text)
    text = re.sub(r"monitor\.(begin|done)\([^;]*\);", "", text)
    text = text.replace(", IElkProgressMonitor monitor", "")
    text = re.sub(r"for \(([\w<>]+) (\w+) : ", r"for (final \2 in ", text)
    # Replace the three Java builder calls with the Dart graph/solver constructors.
    text = re.sub(r"NNode\.of\(\)\s*\.origin\((\w+)\)\s*\.create\((\w+)\)", r"NNode(\2, \1)", text)
    text = re.sub(
        r"NEdge\.of\(lEdge\)\s*\.weight\(([^\n]+)\)\s*\.delta\((\d+)\)\s*"
        r"\.source\(([^\n]+)\)\s*\.target\(([^\n]+)\)\s*\.create\(\)",
        r"NEdge(\3, \4, weight: \1, delta: \2)", text)
    text = re.sub(
        r"NetworkSimplex\.forGraph\((\w+)\)\.withIterationLimit\((\w+)\)\s*"
        r"\.withPreviousLayering\((\w+)\)\s*\.withBalancing\((\w+)\)\s*\.execute\(monitor.subTask\(1\)\)",
        r"NetworkSimplex(\1, iterationLimit: \2, previousLayering: \3, balance: \4).execute()", text)
    replacements = {
        "layeredGraph = theLayeredGraph;": "final layeredGraph = theLayeredGraph;",
        "this.layeredGraph = null;": "",  # graph is scoped to process()
        "this.componentNodes = null;": "componentNodes = const [];",
        "this.nodeVisited = null;": "nodeVisited = const [];",
        "nodeVisited == null || ": "",
        "new boolean[theNodes.size()]": "List<bool>.filled(theNodes.length, false)",
        "Arrays.fill(nodeVisited, false)": "nodeVisited.fillRange(0, nodeVisited.length, false)",
        "componentNodes = Lists.newArrayList()": "componentNodes = <LNode>[]",
        "LinkedList<List<LNode>> components = Lists.newLinkedList()": "final components = <List<LNode>>[]",
        "Maps.newHashMap()": "<LNode, NNode>{}",
        "nodeMap.put(lNode, nNode)": "nodeMap[lNode] = nNode",
        "nodeMap.get(lEdge.getSource().getNode())": "nodeMap[lEdge.source!.node]!",
        "nodeMap.get(lEdge.getTarget().getNode())": "nodeMap[lEdge.target!.node]!",
        "1 * Math.max(": "math.max(",
        "LayeredOptions.PRIORITY_SHORTNESS": "layerPriorityShortness",
        "LayeredOptions.THOROUGHNESS": "layerThoroughness",
        "theLayeredGraph.getProperty(layerThoroughness) * ITER_LIMIT_FACTOR":
            "(theLayeredGraph.getProperty(layerThoroughness) * _iterLimitFactor).toSigned(32)",
        "thoroughness * (int) Math.sqrt(connComp.size())":
            "(thoroughness * math.sqrt(connComp.length).floor()).toSigned(32)",
        "int[] previousLayeringNodeCounts = null": "List<int>? previousLayeringNodeCounts",
        "new int[layeredGraph.getLayers().size()]": "List<int>.filled(layeredGraph.layers.length, 0)",
        "List<List<LNode>> connectedComponents = connectedComponents(theNodes)":
            "final components = connectedComponents(theNodes)",
        "in connectedComponents)": "in components)",
        "if (connectedComponents.size()": "if (components.length",
        "in layeredGraph)": "in layeredGraph.layers)",
        "layers.add(layers.size(), Layer(layeredGraph))": "layers.add(Layer(layeredGraph))",
        "lNode.setLayer(layers.get(nNode.layer))": "_setLayer(lNode, layers[nNode.layer])",
        "(LNode) nNode.origin": "nNode.origin as LNode",
        ".getLayerlessNodes()": ".layerlessNodes",
        ".getNodes()": ".nodes",
        ".getOutgoingEdges()": ".outgoingEdges",
        ".isSelfLoop()": ".isSelfLoop",
        ".getNode()": ".node",
        ".getPorts()": ".ports",
        ".getConnectedEdges()": ".connectedEdges",
        ".getLayers()": ".layers",
        ".getFirst()": ".first",
        ".size()": ".length",
        ".isEmpty()": ".isEmpty",
        ".addFirst(": ".insert(0, ",
        ".addLast(": ".add(",
        "edge.getSource().equals(port)": "edge.source == port",
        "edge.getTarget().equals(port)": "edge.target == port",
        "return edge.getSource()": "return edge.source!",
        "return edge.getTarget()": "return edge.target!",
        "new IllegalArgumentException(": "ArgumentError(",
    }
    for old, new in replacements.items():
        text = text.replace(old, new)
    names = ("nodeVisited", "componentNodes", "connectedComponents", "connectedComponentsDFS",
             "initialize", "getOpposite", "dispose")
    text = re.sub(r"\b(" + "|".join(names) + r")\b", lambda m: "_" + m.group(), text)
    return text


def generate(archive):
    raw = archive.read(SOURCE)
    if hashlib.sha256(raw).hexdigest() != SHA256:
        raise ValueError(f"Unexpected upstream source for {SOURCE}")
    source = raw.decode()
    license = "\n".join(line.rstrip() for line in source[:source.index("*/") + 2].splitlines())
    java = re.sub(r"/\*.*?\*/|//[^\n]*", "", source, flags=re.S)
    factor = re.search(r"private static final int ITER_LIMIT_FACTOR = (\d+);", java).group(1)
    methods = ["process", "connectedComponents", "connectedComponentsDFS", "initialize",
               "getOpposite", "dispose"]
    body = "\n".join(translate(method(java, name)) for name in methods)
    return (f"{license}\n// Generated from ELK Layered 0.12.2 NetworkSimplexLayerer.java.\n"
            f"{ADAPTER}  static const _iterLimitFactor = {factor};\n  @override\n{body}\n}}\n")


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
