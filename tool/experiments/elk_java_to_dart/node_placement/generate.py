"""Generate the supported Brandes–Köpf placement algorithms from the ELK 0.12.2 sources JAR."""

import argparse
import hashlib
from pathlib import Path
import re
import subprocess
import tempfile
import zipfile


hashes = {
    "BKAlignedLayout": "e368f701c5f3e2f5fae6d8a2c29c52f424738fd2486c34e2a212f32ae7b6c401",
    "BKAligner": "aa44e2c5ec8b129269b9f67c16aaa724557a787e982b2931d9d7804fb94274f8",
    "BKCompactor": "1d4db7c99e0c0279ec55190a15b71176696b71af531b645ad33aa35f562d0933",
    "BKNodePlacer": "0601b7f0cedb7ec2591181b29f48beafd37d6a66fc22df606a8b1b7b58b79c0f",
    "NeighborhoodInformation": "e89977ece31df2beb8fb5a55a8e49bdbf52173cdc490115523ab236b0a521d1b",
    "ThresholdStrategy": "98cf371459bbed1dfa0efebae4ba37a135b2a21ceb8655b4b3be86bcac741dd0",
    "Spacings": "87954b96b711e46c3d412151b37901bc0080dea53e3ea4253c47531b34457a06",
}


def block(source, brace):
    depth = 1
    for end in range(brace + 1, len(source)):
        depth += (source[end] == "{") - (source[end] == "}")
        if depth == 0:
            return source[brace + 1 : end]
    raise ValueError("Unclosed source block")


def methods(source, names):
    result = []
    for name in names.split():
        match = re.search(
            r"^\s*(?:(?:private|protected|public|static|final)\s+)*([\w<> ,]+?)\s+"
            + name
            + r"\(([^)]*)\)\s*\{",
            source,
            re.M,
        )
        if not match:
            raise ValueError(f"Missing Java method {name}")
        signature = match[1].strip() + " " + name + "(" + match[2] + ")"
        result.append(signature + " {" + block(source, match.end() - 1) + "}")
    return "\n".join(result)


def translate(source):
    while "if (monitor.isLoggingEnabled())" in source:
        start = source.index("if (monitor.isLoggingEnabled())")
        brace = source.index("{", start)
        source = source[:start] + source[brace + len(block(source, brace)) + 2 :]
    # Progress monitors and cleanup only release JVM references used by this invocation.
    source = re.sub(
        r"^\s*(?:monitor\.(?:begin|done)\([^;]*\);|ni\.cleanup\(\);|bal\.cleanup\(\);|"
        r"LNode previous = null;|previous = node;|ni\.neighborComparator = ni.new NeighborComparator\(\);)\s*$",
        "",
        source,
        flags=re.M,
    )
    source = source.replace("for (BKAlignedLayout bal : layouts) {\n\n        }", "")
    source = re.sub(r"for \(BKAlignedLayout bal : layouts\)\s*\{\s*\}", "", source)
    rules = {
        ", final IElkProgressMonitor monitor": "",
        ",\n            final IElkProgressMonitor monitor": "",
        ", monitor)": ")",
        "final boolean": "final bool",
        "boolean ": "bool ",
        "Double.POSITIVE_INFINITY": "double.infinity",
        "Double.NEGATIVE_INFINITY": "double.negativeInfinity",
        "Integer.MAX_VALUE": "0x7fffffff",
        "Integer.MIN_VALUE": "(-0x80000000)",
        "FixedAlignment align": "BkFixedAlignment align",
        "FixedAlignment.NONE": "BkFixedAlignment.none",
        "FixedAlignment.BALANCED": "BkFixedAlignment.balanced",
        "layeredGraph.getProperty(LayeredOptions.NODE_PLACEMENT_BK_FIXED_ALIGNMENT)": "layeredGraph.getProperty(bkFixedAlignment)",
        "layeredGraph.getProperty(LayeredOptions.NODE_PLACEMENT_FAVOR_STRAIGHT_EDGES)": "layeredGraph.getProperty(bkFavorStraightEdges)",
        "layeredGraph.getProperty(LayeredOptions.SPACING_NODE_NODE).doubleValue()": "layeredGraph.getProperty(bkNodeNodeSpacing)",
        "edge.getProperty(LayeredOptions.PRIORITY_STRAIGHTNESS)": "edge.getProperty(bkPriorityStraightness)",
        "BKAlignedLayout rightdown = null, rightup = null, leftdown = null, leftup = null;": "late BKAlignedLayout rightdown, rightup, leftdown, leftup;",
        "BKAlignedLayout chosenLayout = null;": "BKAlignedLayout? chosenLayout;",
        "Lists.newArrayListWithCapacity(4)": "[]",
        "Lists.newArrayListWithCapacity(ni.nodeCount)": "[]",
        "Maps.newLinkedHashMap()": "{}",
        "Lists.newArrayList()": "[]",
        "Lists.newLinkedList()": "Queue()",
        "ICompactor compacter": "BKCompactor compacter",
        "int[] layerSize = new int[numberOfLayers]": "final layerSize = List<int>.filled(numberOfLayers, 0)",
        "new int[graph.getLayers().size()]": "List<int>.filled(graph.layers.length, 0)",
        "new int[ni.nodeCount]": "List<int>.filled(ni.nodeCount, 0)",
        "Iterator<Layer> layerIterator = layeredGraph.getLayers().listIterator(2);": "",
        "Layer currentLayer = layerIterator.next();": "final currentLayer = layeredGraph.layers[i + 1];",
        "Iterator<LNode> nodeIterator = currentLayer.getNodes().iterator();": "",
        "LNode v_l_i = nodeIterator.next();": "final v_l_i = currentLayer.nodes[l_1];",
        "for (Layer l : lGraph)": "for (Layer l : lGraph.layers)",
        "for (Layer layer : graph)": "for (Layer layer : graph.layers)",
        "for (Layer l : graph)": "for (Layer l : graph.layers)",
        "for (LNode n : l)": "for (LNode n : l.nodes)",
        "Pair<LNode, LEdge>": "(LNode, LEdge)",
        ".getFirst()": ".$1",
        ".getSecond()": ".$2",
        "Pair.of(": "(",
        "Arrays.sort(calculatedYs)": "calculatedYs.sort()",
        "Lists.reverse(layers)": "layeredGraph.layers.reversed",
        "Lists.reverse(nodes)": "layer.nodes.reversed",
        "List<Layer> layers =": "Iterable<Layer> layers =",
        "List<LNode> nodes =": "Iterable<LNode> nodes =",
        "List<(LNode, LEdge)> neighbors = null;": "late List<(LNode, LEdge)> neighbors;",
        "((int) Math.floor(((d + 1.0) / 2.0)))": "((d + 1.0) / 2.0).floor()",
        "((int) Math.ceil(((d + 1.0) / 2.0)))": "((d + 1.0) / 2.0).ceil()",
        "NodeType.LONG_EDGE": "NodeType.longEdge",
        "VDirection.UP": "VDirection.up",
        "VDirection.DOWN": "VDirection.down",
        "HDirection.LEFT": "HDirection.left",
        "HDirection.RIGHT": "HDirection.right",
        "Math.min": "math.min",
        "Math.max": "math.max",
        "getBlocks(bal)": "_BKPlacement.getBlocks(bal)",
        "getEdge(current, next)": "_BKPlacement.getEdge(current, next)",
        "List<LNode> blockContents = blocks.get(root);": "var blockContents = blocks[root];",
        "blocks.put(root, blockContents);": "blocks[root] = blockContents;",
        "Collections.sort(result, ni.neighborComparator);": "ni.sortNeighbors(result);",
        "ni.rightNeighbors.add(n.id, result);": "ni.rightNeighbors.insert(n.id, result);",
        "ni.leftNeighbors.add(n.id, result);": "ni.leftNeighbors.insert(n.id, result);",
        "blocks.keySet()": "blocks.keys",
        "sinkNodes.values()": "sinkNodes.values",
        "ClassNode node = sinkNodes.get(sinkNode);": "var node = sinkNodes[sinkNode];",
        "sinkNodes.put(node.node, node);": "sinkNodes[node.node] = node;",
        "Arrays.fill(bal.y, null);": "bal.y.fillRange(0, bal.y.length, null);",
        "LNode neighbor = null;": "late LNode neighbor;",
        "LNode neighborRoot = null;": "late LNode neighborRoot;",
        "spacings.getVerticalSpacing(": "_verticalSpacing(",
        ".getConnectedEdges()": ".ports.expand((p) => p.connectedEdges)",
        ".getNodes()": ".nodes",
        ".getLayers()": ".layers",
        ".getPosition()": ".position",
        ".getMargin()": ".margin",
        ".getSize()": ".size",
        ".getType()": ".type",
        ".getNode()": ".node",
        ".getLayer()": ".layer!",
        ".getIncomingEdges()": ".incomingEdges",
        ".getOutgoingEdges()": ".outgoingEdges",
        ".getSource()": ".source!",
        ".getTarget()": ".target!",
        ".getAnchor()": ".anchor",
        ".size()": ".length",
        ".isSelfLoop()": ".isSelfLoop",
        ".isInLayerEdge()": ".isInLayerEdge",
        ".isEmpty()": ".isEmpty",
        ".poll()": ".removeFirst()",
        ".push(": ".add(",
        ".pop()": ".removeLast()",
        "Double.isInfinite(t)": "t.isInfinite",
        "THRESHOLD": "double.maxFinite",
        "LEdge edge = pick.edge;": "LEdge edge = pick.edge!;",
        "LEdge edge = pp.edge;": "LEdge edge = pp.edge!;",
        "pick.edge.get": "pick.edge!.get",
        "pick.edge.source": "pick.edge!.source",
        "pick.edge.target": "pick.edge!.target",
        'throw new IllegalArgumentException("Node " + n\n                    + " is neither source nor target of edge " + edge);': 'throw ArgumentError("Node $n is neither source nor target of edge $edge");',
        "assert pp.edge != null;": "assert(pp.edge != null);",
        "assert DoubleMath.fuzzyEquals(availableSpace, 0, EPSILON) || availableSpace >= 0;": "assert(availableSpace.abs() <= 0.0001 || availableSpace >= 0);",
        "n.classShift +": "n.classShift! +",
        "(e.target.classShift,": "(e.target.classShift!,",
        " = n.classShift;": " = n.classShift!;",
        "0.0d": "0.0",
        "0d": "0.0",
    }
    for old, new in rules.items():
        source = source.replace(old, new)
    source = re.sub(
        r"case (LEFT|RIGHT)(UP|DOWN):",
        lambda m: "case BkFixedAlignment." + m[1].lower() + m[2].title() + ":",
        source,
    )
    source = re.sub(
        r"double\[\] (\w+) = new double\[noOfLayouts\];",
        r"final \1 = List<double>.filled(noOfLayouts, 0);",
        source,
    )
    source = re.sub(r"for \([\w<>, ()]+? (\w+) : ", r"for (final \1 in ", source)
    source = re.sub(r"\.get\(([^()]*)\)", r"[\1]", source)
    source = re.sub(r"([\w.!\[\]]+)\.equals\(([^()]+)\)", r"(\1 == \2)", source)
    source = re.sub(r"(bal\.od\[[^;]+?\]) &= ([^;]+);", r"\1 = \1 && (\2);", source)
    source = source.replace("LEdge getEdge(", "static LEdge? getEdge(").replace(
        "LEdge edge = _BKPlacement.getEdge(current, next);",
        "final edge = _BKPlacement.getEdge(current, next)!;",
    )
    source = re.sub(r"LNode (get(?:Lower|Upper)Neighbor)\(", r"LNode? \1(", source)
    source = re.sub(
        r"LNode neighbor = (get(?:Lower|Upper)Neighbor)\(",
        r"final neighbor = \1(",
        source,
    )
    source = source.replace(
        "Map<LNode, List<LNode>> getBlocks(",
        "static Map<LNode, List<LNode>> getBlocks(",
    )
    source = source.replace(
        "NeighborhoodInformation buildFor(", "static NeighborhoodInformation buildFor("
    )
    source = source.replace("void determineAll", "static void determineAll")
    # Java uses null in its y array for the not-yet-placed recursion marker.
    for m in reversed(list(re.finditer(r"\by\[", source))):
        i = m.end()
        depth = 1
        while depth:
            depth += (source[i] == "[") - (source[i] == "]")
            i += 1
        if not re.match(r"\s*(?:=(?!=)|!= null)", source[i:]):
            source = source[:i] + "!" + source[i:]
    source = re.sub(r"\bnew ", "", source)
    source = re.sub(r"\n\s*\n", "\n", source)
    for name in (
        "BKAlignedLayout",
        "BKAligner",
        "BKCompactor",
        "NeighborhoodInformation",
        "VDirection",
        "HDirection",
        "ThresholdStrategy",
        "NullThresholdStrategy",
        "SimpleThresholdStrategy",
        "Postprocessable",
        "ClassNode",
        "ClassEdge",
    ):
        source = re.sub(r"\b" + name + r"\b", "_" + name, source)
    return re.sub(r"([,(]\s*)final (?!\w+ in )", r"\1", source)


def generate(sources):
    def group(java, name, declarations, names, base=None):
        src = sources[java]
        if base:
            src = block(src, src.index("{", src.index("class " + base + " ")))
        return (
            "class "
            + name
            + " {\n"
            + declarations
            + "\n"
            + translate(methods(src, names))
            + "\n}"
        )

    chunks = [
        group(
            "BKNodePlacer",
            "_BKPlacement",
            """
      late LGraph lGraph;
      late _NeighborhoodInformation ni;
      bool produceBalancedLayout = false;
      final markedEdges = <LEdge>{};
      static const MIN_LAYERS_FOR_CONFLICTS = 3;""",
            "process markConflicts createBalancedLayout incidentToInnerSegment getEdge getBlocks checkOrderConstraint",
        ),
        group(
            "NeighborhoodInformation",
            "_NeighborhoodInformation",
            """
      int nodeCount = 0;
      late List<int> nodeIndex, layerIndex;
      late List<List<(LNode,LEdge)>> leftNeighbors, rightNeighbors;
      void sortNeighbors(List<(LNode,LEdge)> neighbors) {
        // Java's stable sort preserves port traversal order for equal positions.
        if (neighbors.length < 2) return;
        final indexed = neighbors.indexed.toList();
        indexed.sort((a,b) {
          final rank = nodeIndex[a.$2.$1.id].compareTo(nodeIndex[b.$2.$1.id]);
          return rank == 0 ? a.$1.compareTo(b.$1) : rank;
        });
        for (var i=0;i<neighbors.length;i++) { neighbors[i] = indexed[i].$2; }
      }""",
            "buildFor determineAllLeftNeighbors determineAllRightNeighbors",
        ),
        group(
            "BKAligner",
            "_BKAligner",
            """
      _BKAligner(this.layeredGraph, this.ni);
      final LGraph layeredGraph;
      final _NeighborhoodInformation ni;""",
            "verticalAlignment insideBlockShift",
        ),
        group(
            "BKAlignedLayout",
            "_BKAlignedLayout",
            """
      _BKAlignedLayout(this.layeredGraph, int nodeCount, this.vdir, this.hdir) {
        // All three node arrays are initialized by the alignment/compaction passes.
        final initial = LNode(layeredGraph);
        root = List.filled(nodeCount, initial);
        align = List.filled(nodeCount, initial);
        sink = List.filled(nodeCount, initial);
        innerShift = List.filled(nodeCount, 0);
        blockSize = List.filled(nodeCount, 0);
        shift = List.filled(nodeCount, 0);
        y = List.filled(nodeCount, null);
        su = List.filled(nodeCount, false);
        od = List.filled(nodeCount, true);
      }
      final LGraph layeredGraph;
      final _VDirection? vdir;
      final _HDirection? hdir;
      late final List<LNode> root, align, sink;
      late final List<double> innerShift, blockSize, shift;
      late final List<double?> y;
      late final List<bool> su, od;""",
            "layoutSize calculateDelta shiftBlock checkSpaceAbove checkSpaceBelow getMinY getMaxY getLowerNeighbor getUpperNeighbor",
        ),
        group(
            "BKCompactor",
            "_BKCompactor",
            """
      _BKCompactor(this.layeredGraph, this.ni) : threshStrategy =
          layeredGraph.getProperty(bkImproveStraightness) ? _SimpleThresholdStrategy() : _NullThresholdStrategy();
      final LGraph layeredGraph;
      final _NeighborhoodInformation ni;
      final _ThresholdStrategy threshStrategy;
      final sinkNodes = <LNode, _ClassNode>{};""",
            "horizontalCompaction placeBlock placeClasses getOrCreateClassNode",
        ),
        group(
            "BKCompactor",
            "_ClassNode",
            """
      double? classShift;
      late LNode node;
      final outgoing = <_ClassEdge>[];
      int indegree = 0;""",
            "addEdge",
        ),
        """class _ClassEdge { late _ClassNode target; double separation = 0; }""",
        group(
            "ThresholdStrategy",
            "_ThresholdStrategy",
            """
      late _BKAlignedLayout bal;
      late _NeighborhoodInformation ni;
      final blockFinished = <LNode>{};
      final postProcessablesQueue = Queue<_Postprocessable>();
      final postProcessablesStack = <_Postprocessable>[];
      double calculateThreshold(double oldThresh, LNode blockRoot, LNode currentNode);
      void postProcess();""",
            "init finishBlock getOther",
        ).replace("class _ThresholdStrategy", "abstract class _ThresholdStrategy", 1),
        group(
            "ThresholdStrategy",
            "_NullThresholdStrategy extends _ThresholdStrategy",
            "",
            "calculateThreshold postProcess",
            "NullThresholdStrategy",
        ),
        group(
            "ThresholdStrategy",
            "_SimpleThresholdStrategy extends _ThresholdStrategy",
            "",
            "calculateThreshold pickEdge getBound postProcess process",
            "SimpleThresholdStrategy",
        ),
        """class _Postprocessable {
      _Postprocessable(this.free,this.isRoot);
      final LNode free;
      final bool isRoot;
      bool hasEdges = false;
      LEdge? edge;
    }
    enum _VDirection { up, down }
    enum _HDirection { left, right }""",
    ]
    # ELK selects spacing based on both types, including label and external-port dummies.
    props = {
        "SPACING_NODE_NODE": "bkNodeNodeSpacing",
        "SPACING_EDGE_NODE": "bkNodeEdgeSpacing",
        "SPACING_EDGE_EDGE": "bkEdgeEdgeSpacing",
        "SPACING_PORT_PORT": "bkPortPortSpacing",
        "SPACING_LABEL_NODE": "bkLabelNodeSpacing",
        "SPACING_LABEL_PORT_VERTICAL": "bkLabelPortSpacing",
    }
    body = methods(sources["Spacings"], "precalculateNodeTypeSpacings")
    pairs = []
    for match in re.finditer(r"nodeTypeSpacing\(([^)]+)\)", body):
        types = re.findall(r"NodeType\.(\w+)", match[1])
        prop = props[re.findall(r"LayeredOptions\.(\w+)", match[1])[0]]
        types = [
            t.split("_")[0].lower() + "".join(w.title() for w in t.split("_")[1:])
            for t in types
        ]
        a, b = types[0], types[-1]
        pairs.append(
            f"(NodeType.{a}, NodeType.{b})"
            + (f" || (NodeType.{b}, NodeType.{a})" if a != b else "")
            + f" => {prop},"
        )
    chunks.append(
        "double _verticalSpacing(LNode a, LNode b) { final property = switch((a.type,b.type)){\n"
        + "\n".join(pairs)
        + """
           _ => throw StateError('No ELK spacing for ${a.type} and ${b.type}'),
        };
        final fallback = a.graph.getProperty(property);
        return math.max(a.hasProperty(property) ? a.getProperty(property) : fallback,
                        b.hasProperty(property) ? b.getProperty(property) : fallback);
    }"""
    )
    return "\n\n".join(chunks)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("sources_jar", type=Path)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    sources = {}
    with zipfile.ZipFile(args.sources_jar) as jar:
        for name, digest in hashes.items():
            package = "options/" if name == "Spacings" else "p4nodes/bk/"
            data = jar.read("org/eclipse/elk/alg/layered/" + package + name + ".java")
            if hashlib.sha256(data).hexdigest() != digest:
                raise ValueError("Unexpected ELK source: " + name)
            raw = data.decode()
            header = "\n".join(line.rstrip() for line in raw[: raw.index("*/") + 2].splitlines())
            sources[name] = re.sub(r"/\*.*?\*/|//[^\n]*", "", raw, flags=re.S)
    path = (
        Path(__file__).resolve().parents[4]
        / "packages/elk/lib/src/layered/generated/bk_node_placer.dart"
    )
    with tempfile.TemporaryDirectory() as work:
        result = Path(work) / path.name
        result.write_text(
            header
            + "\n// Generated from ELK 0.12.2 by node_placement/generate.py.\npart of '../p4_bk_node_placer.dart';\n\n"
            + generate(sources)
        )
        subprocess.run(
            ["dart", "format", "--language-version=3.12", str(result)], check=True
        )
        if args.check:
            if result.read_bytes() != path.read_bytes():
                raise ValueError(f"Regenerate {path}")
        else:
            path.write_bytes(result.read_bytes())


if __name__ == "__main__":
    main()
