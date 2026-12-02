"""Bindings for NetworkSimplexPlacer's graph views, streams and builders."""

import re


def builders(s):
    for typ in ("NNode", "NEdge"):
        while match := re.search(typ + r"\.of\([^)]*\)", s):
            args = {}
            pos = match.end()
            while True:
                call = re.match(r"\s*\.(\w+)\(", s[pos:])
                if call is None:
                    raise ValueError(s[pos : pos + 100])
                start = pos + call.end()
                end = start
                depth = 1
                while depth:
                    depth += (s[end] == "(") - (s[end] == ")")
                    end += 1
                args[call[1]] = s[start : end - 1].strip()
                pos = end
                if call[1] == "create":
                    break
            if typ == "NNode":
                out = f"NNode({args['create']}, {args.get('origin', 'null')})"
            else:
                out = f"NEdge({args['source']}, {args['target']}, delta: {args['delta']}, weight: {args['weight']})"
            s = s[: match.start()] + out + s[pos:]
    return s


def streams(s):
    # Java streams retain encounter order, including each port's adjacency lists.
    s = s.replace(
        "lGraph.getLayers().stream() .flatMap(layer -> layer.getNodes().stream())",
        "lGraph.layers.expand((l) => l.nodes)",
    )
    s = s.replace(
        "lGraph.getLayers().stream() .flatMap(l -> l.getNodes().stream())",
        "lGraph.layers.expand((l) => l.nodes)",
    )
    s = s.replace(
        ".flatMap(node -> StreamSupport.stream(node.getOutgoingEdges().spliterator(), false))",
        ".expand((n) => n.outgoingEdges)",
    )
    s = s.replace(
        ".flatMap(n -> StreamSupport.stream(n.getConnectedEdges().spliterator(), false))",
        ".expand((n) => n.connectedEdges)",
    )
    s = s.replace(".filter(", ".where(").replace(
        "Arrays.stream(nodeReps)", "nodeReps.whereType<NodeRep>()"
    )
    s = s.replace("lNode.getPorts().stream()", "lNode.ports")
    s = s.replace(".getIncomingEdges().stream()", ".incomingEdges").replace(
        ".getOutgoingEdges().stream()", ".outgoingEdges"
    )
    s = s.replace(
        "nGraph.nodes.stream().map(n -> n.layer).min(Integer::compare).get()",
        "nGraph.nodes.map((n) => n.layer).reduce(math.min)",
    )
    s = s.replace(
        "nGraph.nodes.stream().map(n -> n.layer).max(Integer::compare).get()",
        "nGraph.nodes.map((n) => n.layer).reduce(math.max)",
    )
    s = s.replace(
        "lGraph.getLayers().stream().reduce((left, right) -> { markCrossingEdges(left, right); return right; });",
        "for (var index=1;index<lGraph.layers.length;index++) {markCrossingEdges(lGraph.layers[index-1], lGraph.layers[index]);}",
    )
    s = s.replace("portMap.put(p, singleNode)", "portMap[p] = singleNode")
    s = re.sub(r"(\.forEach|\.where)\((\w+) -> ", r"\1((\2) => ", s)
    s = s.replace(") => {", ") {")
    return s


def translate(s):
    s = builders(streams(s))
    for a, b in {
        "this.spacings = layeredGraph.getProperty(InternalProperties.SPACINGS);": "",
        "this.lGraph = null;": "",
        "this.nGraph = null;": "",
        "this.nodeReps = null;": "",
        "this.edgeReps = null;": "",
        "this.nodeState = null;": "",
        "this.crossing = null;": "",
        "this.twoPaths = null;": "",
        "new NodeRep[nodeIdx]": "List<NodeRep?>.filled(nodeIdx,null)",
        "new EdgeRep[edgeIdx]": "List<EdgeRep?>.filled(edgeIdx,null)",
        "NodeRep lastRep = null;": "NodeRep? lastRep;",
        "new NGraph()": "NGraph()",
        "NetworkSimplex.forGraph(nGraph) .withIterationLimit(iterLimit) .withBalancing(false) .execute(progressMonitor.subTask(1))": "NetworkSimplex(nGraph,iterationLimit:iterLimit).execute()",
        "NetworkSimplex.forGraph(nGraph) .withIterationLimit(iterLimit) .withBalancing(false) .execute(pm.subTask(1))": "NetworkSimplex(nGraph,iterationLimit:iterLimit).execute()",
        "Math.floor(y)": "y.floorToDouble()",
        "Math.round(y)": "(y+0.5).floorToDouble()",
        'assert DoubleMath.fuzzyEquals(srcOffset - tgtOffset, Math.round(srcOffset - tgtOffset), EPSILON) : "Port positions must be integral";': "assert(((srcOffset - tgtOffset) - (srcOffset - tgtOffset).roundToDouble()).abs() <= EPSILON);",
        "(int) Math.max(0, srcOffset - tgtOffset)": "math.max(0.0, srcOffset-tgtOffset).toInt()",
        "(int) Math.max(0, tgtOffset - srcOffset)": "math.max(0.0, tgtOffset-srcOffset).toInt()",
        "(int) Math.ceil(spacing)": "spacing.ceil()",
        "(int) Math.ceil(minHeight)": "minHeight.ceil()",
        "(int) Math.ceil(portSurrounding.bottom + lastPort.getSize().y)": "(portSurrounding.bottom + lastPort!.size.y).ceil()",
        "Lists.reverse(lNode.getPortSideView(PortSide.WEST))": "lNode.getPortSideView(PortSide.WEST).reversed",
        "PortSide.SIDES_EAST_WEST.contains": "_eastWest.contains",
        "this.lGraph = layeredGraph;": "lGraph = layeredGraph;",
        "LNode other = sp.getProperty": "LNode? other = sp.getProperty",
        "LPort lastPort = null;": "LPort? lastPort;",
        "Iterables.isEmpty(ports)": "ports.isEmpty",
        "portMap.put(port, nNode);": "portMap[port] = nNode;",
        "portMap.get(lEdge.getSource())": "portMap[lEdge.getSource()]!",
        "portMap.get(lEdge.getTarget())": "portMap[lEdge.getTarget()]!",
        "portMap.get(thePort)": "portMap[thePort]!",
        "portMap.get(p)": "portMap[p]!",
        "inLayerEdge.getOther(thePort)": "(inLayerEdge.source == thePort ? inLayerEdge.target! : inLayerEdge.source!)",
        "InternalProperties.PORT_DUMMY": "portDummy",
        "final NNode src, tgt;": "NNode src, tgt;",
        "getEdgeWeight(edge.getSource().getNode().getType(),": "getTypeWeight(edge.getSource().getNode().getType(),",
        "getEdgeWeight(NodeType.": "getTypeWeight(NodeType.",
        "Spacings.getIndividualOrDefault(corners.origin, LayeredOptions.SPACING_PORT_PORT)": "_portSpacing(corners.origin)",
        "Spacings.getIndividualOrDefault(lNode, LayeredOptions.SPACING_PORT_PORT)": "_portSpacing(lNode)",
        "Spacings.getIndividualOrDefault(corners.origin, LayeredOptions.SPACING_PORTS_SURROUNDING)": "_surrounding(corners.origin)",
        "lNode.getProperty(LayeredOptions.SPACING_PORTS_SURROUNDING)": "_nodeSurrounding(lNode)",
        "ElkMargin ": "LInsets? ",
        "new ElkMargin()": "LInsets()",
        "new ElkMargin(portSpacing, portSpacing, portSpacing, portSpacing)": "LInsets(portSpacing,portSpacing,portSpacing,portSpacing)",
        "Set<NodeLabelPlacement> placement = node.getProperty(LayeredOptions.NODE_LABELS_PLACEMENT);": "final placement = node.getProperty(nodeLabelPlacement);",
        "placement.contains(NodeLabelPlacement.V_BOTTOM)": "placement == ElkNodeLabelPlacement.bottomCenter",
        "placement.contains(NodeLabelPlacement.V_CENTER)": "placement == ElkNodeLabelPlacement.center",
        "getNodeFlexibility(": "_flexibility(",
        "LayeredOptions.PORT_CONSTRAINTS": "portConstraints",
        ".isPosFixed()": ".isPosFixed",
        ".isFlexibleSizeWhereSpacePermits()": ".sizeWherePermitted",
        ".isFlexibleSize()": ".flexibleSize",
        ".isFlexiblePorts()": ".flexiblePorts",
        "NodeFlexibility.NODE_SIZE_WHERE_SPACE_PERMITS": "NodeFlexibility.sizeWherePermitted",
        "NodeFlexibility.NONE": "NodeFlexibility.none",
        "nNode.layer - minY": "nNode.layer - minY",
        "double minY = nodeRep.head.layer": "double minY = nodeRep.head.layer.toDouble()",
        "double maxY = nodeRep.tail.layer": "double maxY = nodeRep.tail.layer.toDouble()",
        "new boolean[edgeCount]": "List<bool>.filled(edgeCount,false)",
        ".count()": ".length",
        "path.containsFlexibleNode(nf -> nf.sizeWherePermitted)": "path.containsFlexibleNode((nf) => nf.sizeWherePermitted)",
        "Iterator<LEdge> pathIt = path.iterator();": "var pathIndex=0;",
        "LEdge last = null;": "LEdge? last;",
        "while (pathIt.hasNext())": "while (pathIndex < path.length)",
        "LEdge cur = pathIt.next();": "LEdge cur = path[pathIndex++];",
        "!pathIt.hasNext()": "pathIndex>=path.length",
        "Queue<Path> q = Lists.newLinkedList();": "final q=Queue<Path>();",
        "Stack<Path> s = new Stack<>();": "final s=<Path>[];",
        "q.poll()": "q.removeFirst()",
        "s.pop()": "s.removeLast()",
        "Object centerOrigin": "final centerOrigin",
        "!(centerOrigin instanceof LNode)": "centerOrigin is! LNode",
        "assert centerOrigin instanceof LNode;": "",
        "final LNode centerNode = (LNode) centerOrigin;": "final centerNode = centerOrigin;",
        "Double.POSITIVE_INFINITY": "double.infinity",
        "Math.ceil(spacings.getVerticalSpacing(above, centerNode))": "placementVerticalSpacing(above,centerNode).ceilToDouble()",
        "Math.ceil(spacings.getVerticalSpacing(below, centerNode))": "placementVerticalSpacing(below,centerNode).ceilToDouble()",
        "DoubleMath.fuzzyEquals(aboveDist, belowDist, EPSILON)": "(aboveDist==belowDist || (aboveDist-belowDist).abs()<=EPSILON)",
        "= +length(": "= length(",
        "edge.getOther(current)": "(edge.source!.node==current ? edge.target!.node : edge.source!.node)",
        "new Path()": "<LEdge>[]",
        "new NodeRep(": "NodeRep(",
        "new EdgeRep(": "EdgeRep(",
        "Lists.reverse(right.getNodes())": "right.nodes.reversed",
        "ListIterator<LEdge> openEdgesIt = openEdges.listIterator(openEdges.size());": "var cursor=openEdges.length;",
        "openEdgesIt.previous()": "openEdges[--cursor]",
        "openEdgesIt.hasPrevious()": "cursor>0",
        "openEdgesIt.remove()": "openEdges.removeAt(cursor)",
    }.items():
        s = s.replace(a, b)
    s = re.sub(
        r"(\w+)\.getPortSideView\((PortSide.\w+)\)",
        r"\1.ports.where((p) => p.side == \2).toList()",
        s,
    )
    s = re.sub(r"\b(nodeReps|edgeReps)\[([^]]+)\](?! =)", r"\1[\2]!", s)
    return s


def parts(src, method, constants):
    result = [
        """class NodeRep {
        NodeRep(this.origin,this.isFlexible,this.head,this.tail);
        final LNode origin; final bool isFlexible; final NNode head,tail;
    }
    class EdgeRep {
        EdgeRep(this.origin,NNode dummy,this.left,this.right);
        final LEdge origin; final NEdge left,right;""",
        method(src, "isStraight"),
        method(src, "notStraightBy"),
        "}",
        "typedef Path = List<LEdge>; extension _PlacementPath on Path {",
    ]

    def path(s):
        for a, b in {
            "this.stream() .map(e -> e.getTarget().getNode().getType()) .anyMatch(t -> t == NodeType.LONG_EDGE)": "any((e) => e.target!.node.type == NodeType.longEdge)",
            "this.stream() .map(e -> e.getTarget().getNode()) .anyMatch(n -> p.test(getNodeFlexibility(n)))": "any((e) => p(_flexibility(e.target!.node)))",
            "this.get(0)": "this[0]",
            "get(0)": "this[0]",
            "get(1)": "this[1]",
            "p.test(nf)": "p(nf)",
            "new IllegalStateException": "StateError",
            "if (size()": "if (length",
            "return isFlexibleNode(": "return NetworkSimplexPlacer.isFlexibleNode(",
        }.items():
            s = s.replace(a, b)
        return translate(s)

    for name in [
        "containsLongEdgeDummy",
        "containsFlexibleNode",
        "orderTwoPath",
        "isTwoPathCenterNodeFlexible",
    ]:
        result.append(
            method(
                src,
                name,
                "bool containsFlexibleNode(bool Function(NodeFlexibility) p)"
                if name == "containsFlexibleNode"
                else None,
                path,
            )
        )
    result += [
        "}",
        """class NetworkSimplexPlacer implements ILayoutProcessor {
        late LGraph lGraph; late NGraph nGraph;
        late List<NodeRep?> nodeReps; late List<EdgeRep?> edgeReps;
        final portMap = <LPort,NNode>{};
        int nodeCount=0, edgeCount=0;
        late List<int> nodeState; late List<Path> twoPaths; late List<bool> crossing;
        final flexibleWhereSpacePermitsEdges = <NEdge>{};""",
        constants(
            src,
            "EDGE_WEIGHT_BASE",
            "SMALL_EDGE_WEIGHT",
            "LONG_EDGE_VS_PATH_FACTOR",
            "NODE_SIZE_WEIGHT_STATIC",
            "NODE_SIZE_WEIGHT_FLEXIBLE",
            "EPSILON",
            "VISITED",
            "OTHER",
            "JUNCTION",
        ),
    ]
    for name in (
        "process prepare buildInitialAuxiliaryGraph transformLayer transformFixedPosNode transformFixedOrderNode transformPorts transformEdges transformEdge "
        "insertInLayerEdgeAuxiliaryEdges insertNorthSouthAuxiliaryEdges insertFlexibleWhereSpaceAuxiliaryEdges applyPositions adjustLabelPosition getEdgeWeight "
        "isHandledEdge isFlexibleNode preferStraightEdges postProcessTwoPaths improveTwoPath length identifyPaths follow getNodeState markEdgeCrossings markCrossingEdges"
    ).split():
        result.append(
            method(
                src,
                name,
                "void process(LGraph layeredGraph)" if name == "process" else None,
                lambda s: translate(s).replace(
                    "cleanup();",
                    "portMap.clear(); flexibleWhereSpacePermitsEdges.clear();",
                ),
            )
        )
    result.append(
        method(
            src,
            "getEdgeWeight",
            "double getTypeWeight(NodeType nodeType1,NodeType nodeType2)",
            translate,
            1,
        )
    )
    result.append("}")
    return result
