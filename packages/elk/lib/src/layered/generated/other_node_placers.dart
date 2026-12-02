/*******************************************************************************
 * Copyright (c) 2010, 2015 Kiel University and others.
 *
 * This program and the accompanying materials are made available under the
 * terms of the Eclipse Public License 2.0 which is available at
 * http://www.eclipse.org/legal/epl-2.0.

 * This Source Code may also be made available under the following Secondary
 * Licenses when the conditions for such availability set forth in the Eclipse
 * Public License v. 2.0 are satisfied: GPL-3.0 which is available at
 * https://www.gnu.org/licenses/gpl-3.0-standalone.html.
 *
 * SPDX-License-Identifier: EPL-2.0 OR GPL-3.0-or-later
 *******************************************************************************/
// Generated from ELK Layered 0.12.2 by alternative_placement/generate.py.
part of '../alternative_node_placement.dart';

class SimpleNodePlacer implements ILayoutProcessor {
  @override
  void process(LGraph layeredGraph) {
    double maxHeight = 0;
    for (final layer in layeredGraph.layers) {
      KVector layerSize = layer.size;
      layerSize.y = 0;
      LNode? lastNode;
      for (final node in layer.nodes) {
        if (lastNode != null) {
          layerSize.y += placementVerticalSpacing(node, lastNode);
        }
        layerSize.y += node.margin.top + node.size.y + node.margin.bottom;
        lastNode = node;
      }
      maxHeight = math.max(maxHeight, layerSize.y);
    }
    for (final layer in layeredGraph.layers) {
      KVector layerSize = layer.size;
      double pos = (maxHeight - layerSize.y) / 2;
      LNode? lastNode;
      for (final node in layer.nodes) {
        if (lastNode != null) {
          pos += placementVerticalSpacing(node, lastNode);
        }
        pos += node.margin.top;
        node.position.y = pos;
        pos += node.size.y + node.margin.bottom;
        lastNode = node;
      }
    }
  }
}

enum _Mode { forward, backward, rubber }

const _inputPrio = Property<int>('linearSegments.inputPrio', 0),
    _outputPrio = Property<int>('linearSegments.outputPrio', 0);

class LinearSegment {
  final nodes = <LNode>[];
  int id = 0, indexInLastLayer = -1, lastLayer = -1, weight = 0;
  double deflection = 0;
  LinearSegment? refSegment;
  late NodeType nodeType;
  LinearSegment region() {
    LinearSegment seg = this;
    while (seg.refSegment != null) {
      seg = seg.refSegment!;
    }
    return seg;
  }

  LinearSegment split(LNode node, int newId) {
    int nodeIndex = nodes.indexOf(node);
    LinearSegment newSegment = LinearSegment();
    newSegment.id = newId;
    var iterator = nodeIndex;
    while (iterator < nodes.length) {
      LNode movedNode = nodes[iterator];
      movedNode.id = newId;
      newSegment.nodes.add(movedNode);
      nodes.removeAt(iterator);
    }
    return newSegment;
  }
}

class LinearSegmentsNodePlacer implements ILayoutProcessor {
  late List<LinearSegment> linearSegments;
  void process(LGraph layeredGraph) {
    sortLinearSegments(layeredGraph);
    createUnbalancedPlacement(layeredGraph);
    balancePlacement(layeredGraph);
    postProcess(layeredGraph);
  }

  List<LinearSegment> sortLinearSegments(LGraph layeredGraph) {
    List<LinearSegment> segmentList = [];
    for (final layer in layeredGraph.layers) {
      for (final node in layer.nodes) {
        node.id = -1;
        int inprio = -2147483648, outprio = -2147483648;
        for (final port in node.ports) {
          for (final edge in port.incomingEdges) {
            int prio = edge.getProperty(bkPriorityStraightness);
            inprio = math.max(inprio, prio);
          }
          for (final edge in port.outgoingEdges) {
            int prio = edge.getProperty(bkPriorityStraightness);
            outprio = math.max(outprio, prio);
          }
        }
        node.setProperty(_inputPrio, inprio);
        node.setProperty(_outputPrio, outprio);
      }
    }
    int nextLinearSegmentID = 0;
    for (final layer in layeredGraph.layers) {
      for (final node in layer.nodes) {
        if (node.id < 0) {
          LinearSegment segment = LinearSegment();
          segment.id = nextLinearSegmentID++;
          fillSegment(node, segment);
          segmentList.add(segment);
        }
      }
    }
    List<List<LinearSegment>> outgoingList = [];
    List<int> incomingCountList = [];
    for (int i = 0; i < segmentList.length; i++) {
      outgoingList.add(<LinearSegment>[]);
      incomingCountList.add(0);
    }
    createDependencyGraphEdges(
      layeredGraph,
      segmentList,
      outgoingList,
      incomingCountList,
    );
    List<LinearSegment> segments = segmentList;
    final outgoing = outgoingList;
    List<int> incomingCount = List<int>.filled(incomingCountList.length, 0);
    for (int i = 0; i < incomingCount.length; i++) {
      incomingCount[i] = incomingCountList[i];
    }
    int nextRank = 0;
    List<LinearSegment> noIncoming = [];
    for (int i = 0; i < segments.length; i++) {
      if (incomingCount[i] == 0) {
        noIncoming.add(segments[i]);
      }
    }
    List<int> newRanks = List<int>.filled(segments.length, 0);
    while (!noIncoming.isEmpty) {
      LinearSegment segment = noIncoming.removeAt(0);
      newRanks[segment.id] = nextRank++;
      while (!outgoing[segment.id].isEmpty) {
        LinearSegment target = outgoing[segment.id].removeAt(0);
        incomingCount[target.id]--;
        if (incomingCount[target.id] == 0) {
          noIncoming.add(target);
        }
      }
    }
    linearSegments = List<LinearSegment>.from(segments);
    for (int i = 0; i < segments.length; i++) {
      assert(outgoing[i].isEmpty);
      LinearSegment ls = segments[i];
      int rank = newRanks[i];
      linearSegments[rank] = ls;
      ls.id = rank;
      for (final node in ls.nodes) {
        node.id = rank;
      }
    }
    return linearSegments;
  }

  void createDependencyGraphEdges(
    LGraph layeredGraph,
    List<LinearSegment> segmentList,
    List<List<LinearSegment>> outgoingList,
    List<int> incomingCountList,
  ) {
    int nextLinearSegmentID = segmentList.length;
    int layerIndex = 0;
    for (final layer in layeredGraph.layers) {
      List<LNode> nodes = layer.nodes;
      if (nodes.isEmpty) {
        continue;
      }
      var nodeIndex = 0;
      int indexInLayer = 0;
      LNode? previousNode;
      LNode? currentNode = nodes[nodeIndex++];
      LinearSegment currentSegment;
      while (currentNode != null) {
        currentSegment = segmentList[currentNode.id];
        if (currentSegment.indexInLastLayer >= 0) {
          LinearSegment? cycleSegment;
          var cycleIndex = indexInLayer + 1;
          while (cycleIndex < nodes.length) {
            LNode cycleNode = nodes[cycleIndex++];
            cycleSegment = segmentList[cycleNode.id];
            if (cycleSegment.lastLayer == currentSegment.lastLayer &&
                cycleSegment.indexInLastLayer <
                    currentSegment.indexInLastLayer) {
              break;
            } else {
              cycleSegment = null;
            }
          }
          if (cycleSegment != null) {
            if (previousNode != null) {
              incomingCountList[currentNode.id]--;
              outgoingList[previousNode.id].remove(currentSegment);
            }
            currentSegment = currentSegment.split(
              currentNode,
              nextLinearSegmentID++,
            );
            segmentList.add(currentSegment);
            outgoingList.add(<LinearSegment>[]);
            if (previousNode != null) {
              outgoingList[previousNode.id].add(currentSegment);
              incomingCountList.add(1);
            } else {
              incomingCountList.add(0);
            }
          }
        }
        LNode? nextNode;
        if (nodeIndex < nodes.length) {
          nextNode = nodes[nodeIndex++];
          LinearSegment nextSegment = segmentList[nextNode.id];
          outgoingList[currentNode.id].add(nextSegment);
          incomingCountList[nextNode.id]++;
        }
        currentSegment.lastLayer = layerIndex;
        currentSegment.indexInLastLayer = indexInLayer++;
        previousNode = currentNode;
        currentNode = nextNode;
      }
      layerIndex++;
    }
  }

  bool fillSegment(LNode node, LinearSegment segment) {
    NodeType nodeType = node.type;
    if (node.id >= 0) {
      return false;
    } else {
      node.id = segment.id;
      segment.nodes.add(node);
    }
    segment.nodeType = nodeType;
    if (nodeType == NodeType.longEdge || nodeType == NodeType.northSouthPort) {
      for (final sourcePort in node.ports) {
        for (final targetPort in sourcePort.outgoingEdges.map(
          (e) => e.target!,
        )) {
          LNode targetNode = targetPort.node;
          NodeType targetNodeType = targetNode.type;
          if (node.layer! != targetNode.layer!) {
            if (targetNodeType == NodeType.longEdge ||
                targetNodeType == NodeType.northSouthPort) {
              if (fillSegment(targetNode, segment)) {
                return true;
              }
            }
          }
        }
      }
    }
    return true;
  }

  void createUnbalancedPlacement(LGraph layeredGraph) {
    List<int> nodeCount = List<int>.filled(layeredGraph.layers.length, 0);
    final recentNode = List<LNode?>.filled(layeredGraph.layers.length, null);
    for (final segment in linearSegments) {
      double uppermostPlace = 0.0;
      for (final node in segment.nodes) {
        int layerIndex = node.layer!.index;
        nodeCount[layerIndex]++;
        double spacing = layeredGraph.getProperty(bkEdgeEdgeSpacing);
        if (nodeCount[layerIndex] > 0) {
          if (recentNode[layerIndex] != null) {
            spacing = placementVerticalSpacing(recentNode[layerIndex]!, node);
          }
        }
        uppermostPlace = math.max(uppermostPlace, node.layer!.size.y + spacing);
      }
      for (final node in segment.nodes) {
        node.position.y = uppermostPlace + node.margin.top;
        Layer layer = node.layer!;
        layer.size.y =
            uppermostPlace + node.margin.top + node.size.y + node.margin.bottom;
        recentNode[layer.index] = node;
      }
    }
  }

  void balancePlacement(LGraph layeredGraph) {
    double deflectionDampening = layeredGraph.getProperty(placementDampening);
    int thoroughness = layeredGraph.getProperty(layerThoroughness);
    int pendulumIters = 4;
    int finalIters = 3;
    double threshold = 20.0 / thoroughness;
    bool ready = false;
    _Mode mode = _Mode.forward;
    double lastTotalDeflection = 2147483647;
    do {
      bool incoming = mode != _Mode.backward;
      bool outgoing = mode != _Mode.forward;
      double totalDeflection = 0;
      for (final segment in linearSegments) {
        segment.refSegment = null;
        calcDeflection(segment, incoming, outgoing, deflectionDampening);
        totalDeflection += (segment.deflection).abs();
      }
      bool merged;
      do {
        merged = mergeRegions(layeredGraph);
      } while (merged);
      for (final segment in linearSegments) {
        double deflection = segment.region().deflection;
        if (deflection != 0) {
          for (final node in segment.nodes) {
            node.position.y += deflection;
          }
        }
      }
      if (mode == _Mode.forward || mode == _Mode.backward) {
        pendulumIters--;
        if (pendulumIters <= 0 &&
            (totalDeflection < lastTotalDeflection ||
                -pendulumIters > thoroughness)) {
          mode = _Mode.rubber;
          lastTotalDeflection = 2147483647;
        } else if (mode == _Mode.forward) {
          mode = _Mode.backward;
          lastTotalDeflection = totalDeflection;
        } else {
          mode = _Mode.forward;
          lastTotalDeflection = totalDeflection;
        }
      } else {
        ready =
            totalDeflection >= lastTotalDeflection ||
            lastTotalDeflection - totalDeflection < threshold;
        lastTotalDeflection = totalDeflection;
        if (ready) {
          finalIters--;
        }
      }
    } while (!(ready && finalIters <= 0));
  }

  void calcDeflection(
    LinearSegment segment,
    bool incoming,
    bool outgoing,
    double deflectionDampening,
  ) {
    double segmentDeflection = 0;
    int nodeWeightSum = 0;
    for (final node in segment.nodes) {
      double nodeDeflection = 0;
      int edgeWeightSum = 0;
      int inputPrio = incoming ? node.getProperty(_inputPrio) : -2147483648;
      int outputPrio = outgoing ? node.getProperty(_outputPrio) : -2147483648;
      int minPrio = math.max(inputPrio, outputPrio);
      for (final port in node.ports) {
        double portpos = node.position.y + port.position.y + port.anchor.y;
        if (outgoing) {
          for (final edge in port.outgoingEdges) {
            LPort otherPort = edge.target!;
            LNode otherNode = otherPort.node;
            if (segment != linearSegments[otherNode.id]) {
              int otherPrio = math.max(
                otherNode.getProperty(_inputPrio),
                otherNode.getProperty(_outputPrio),
              );
              int prio = edge.getProperty(bkPriorityStraightness);
              if (prio >= minPrio && prio >= otherPrio) {
                nodeDeflection +=
                    otherNode.position.y +
                    otherPort.position.y +
                    otherPort.anchor.y -
                    portpos;
                edgeWeightSum++;
              }
            }
          }
        }
        if (incoming) {
          for (final edge in port.incomingEdges) {
            LPort otherPort = edge.source!;
            LNode otherNode = otherPort.node;
            if (segment != linearSegments[otherNode.id]) {
              int otherPrio = math.max(
                otherNode.getProperty(_inputPrio),
                otherNode.getProperty(_outputPrio),
              );
              int prio = edge.getProperty(bkPriorityStraightness);
              if (prio >= minPrio && prio >= otherPrio) {
                nodeDeflection +=
                    otherNode.position.y +
                    otherPort.position.y +
                    otherPort.anchor.y -
                    portpos;
                edgeWeightSum++;
              }
            }
          }
        }
      }
      if (edgeWeightSum > 0) {
        segmentDeflection += nodeDeflection / edgeWeightSum;
        nodeWeightSum++;
      }
    }
    if (nodeWeightSum > 0) {
      segment.deflection =
          deflectionDampening * segmentDeflection / nodeWeightSum;
      segment.weight = nodeWeightSum;
    } else {
      segment.deflection = 0;
      segment.weight = 0;
    }
  }

  bool mergeRegions(LGraph layeredGraph) {
    bool changed = false;
    double nodeSpacing = layeredGraph.getProperty(bkNodeNodeSpacing);
    double threshold = 0.0001 * nodeSpacing;
    for (final layer in layeredGraph.layers) {
      var nodeIndex = 0;
      final nodes = layer.nodes;
      if (nodes.isEmpty) continue;
      LNode node1 = nodes[nodeIndex++];
      LinearSegment region1 = linearSegments[node1.id].region();
      while (nodeIndex < nodes.length) {
        LNode node2 = nodes[nodeIndex++];
        LinearSegment region2 = linearSegments[node2.id].region();
        if (region1 != region2) {
          double spacing = placementVerticalSpacing(node1, node2);
          double node1Extent =
              node1.position.y +
              node1.size.y +
              node1.margin.bottom +
              region1.deflection +
              spacing;
          double node2Extent =
              node2.position.y - node2.margin.top + region2.deflection;
          if (node1Extent > node2Extent + threshold) {
            int weightSum = region1.weight + region2.weight;
            assert(weightSum > 0);
            region2.deflection =
                (region2.weight * region2.deflection +
                    region1.weight * region1.deflection) /
                weightSum;
            region2.weight = weightSum;
            region1.refSegment = region2;
            changed = true;
          }
        }
        node1 = node2;
        region1 = region2;
      }
    }
    return changed;
  }

  void postProcess(LGraph layeredGraph) {
    for (final segment in linearSegments) {
      double minRoomAbove = 2147483647, minRoomBelow = 2147483647;
      for (final node in segment.nodes) {
        double roomAbove, roomBelow;
        int index = node.index;
        if (index > 0) {
          LNode neighbor = node.layer!.nodes[index - 1];
          double spacing = placementVerticalSpacing(node, neighbor);
          roomAbove =
              node.position.y -
              node.margin.top -
              (neighbor.position.y +
                  neighbor.size.y +
                  neighbor.margin.bottom +
                  spacing);
        } else {
          roomAbove = node.position.y - node.margin.top;
        }
        minRoomAbove = math.min(roomAbove, minRoomAbove);
        if (index < node.layer!.nodes.length - 1) {
          LNode neighbor = node.layer!.nodes[index + 1];
          double spacing = placementVerticalSpacing(node, neighbor);
          roomBelow =
              neighbor.position.y -
              neighbor.margin.top -
              (node.position.y + node.size.y + node.margin.bottom + spacing);
        } else {
          roomBelow = 2 * node.position.y;
        }
        minRoomBelow = math.min(roomBelow, minRoomBelow);
      }
      double minDisplacement = 2147483647;
      bool foundPlace = false;
      LNode firstNode = segment.nodes[0];
      for (final target in firstNode.ports) {
        double pos = firstNode.position.y + target.position.y + target.anchor.y;
        for (final edge in target.incomingEdges) {
          LPort source = edge.source!;
          double d =
              source.node.position.y +
              source.position.y +
              source.anchor.y -
              pos;
          if ((d).abs() < (minDisplacement).abs() &&
              (d).abs() < (d < 0 ? minRoomAbove : minRoomBelow)) {
            minDisplacement = d;
            foundPlace = true;
          }
        }
      }
      LNode lastNode = segment.nodes[segment.nodes.length - 1];
      for (final source in lastNode.ports) {
        double pos = lastNode.position.y + source.position.y + source.anchor.y;
        for (final edge in source.outgoingEdges) {
          LPort target = edge.target!;
          double d =
              target.node.position.y +
              target.position.y +
              target.anchor.y -
              pos;
          if ((d).abs() < (minDisplacement).abs() &&
              (d).abs() < (d < 0 ? minRoomAbove : minRoomBelow)) {
            minDisplacement = d;
            foundPlace = true;
          }
        }
      }
      if (foundPlace && minDisplacement != 0) {
        for (final node in segment.nodes) {
          node.position.y += minDisplacement;
        }
      }
    }
  }
}

class NodeRep {
  NodeRep(this.origin, this.isFlexible, this.head, this.tail);
  final LNode origin;
  final bool isFlexible;
  final NNode head, tail;
}

class EdgeRep {
  EdgeRep(this.origin, NNode dummy, this.left, this.right);
  final LEdge origin;
  final NEdge left, right;
  bool isStraight() {
    return notStraightBy() == 0;
  }

  int notStraightBy() {
    return (left.target.layer - left.delta) -
        (right.target.layer - right.delta);
  }
}

typedef Path = List<LEdge>;

extension _PlacementPath on Path {
  bool containsLongEdgeDummy() {
    if (this.isEmpty) {
      return false;
    }
    if (this[0].source!.node.type == NodeType.longEdge) {
      return true;
    }
    return any((e) => e.target!.node.type == NodeType.longEdge);
  }

  bool containsFlexibleNode(bool Function(NodeFlexibility) p) {
    if (this.isEmpty) {
      return false;
    }
    NodeFlexibility nf = _flexibility(this[0].source!.node);
    if (p(nf)) {
      return true;
    }
    return any((e) => p(_flexibility(e.target!.node)));
  }

  void orderTwoPath() {
    if (length != 2) {
      throw StateError("Order only allowed for two paths.");
    }
    LEdge first = this[0];
    LEdge second = this[1];
    if (first.target!.node != second.source!.node) {
      clear();
      add(second);
      add(first);
    }
  }

  bool isTwoPathCenterNodeFlexible() {
    return NetworkSimplexPlacer.isFlexibleNode(this[0].target!.node);
  }
}

class NetworkSimplexPlacer implements ILayoutProcessor {
  late LGraph lGraph;
  late NGraph nGraph;
  late List<NodeRep?> nodeReps;
  late List<EdgeRep?> edgeReps;
  final portMap = <LPort, NNode>{};
  int nodeCount = 0, edgeCount = 0;
  late List<int> nodeState;
  late List<Path> twoPaths;
  late List<bool> crossing;
  final flexibleWhereSpacePermitsEdges = <NEdge>{};
  static const double EDGE_WEIGHT_BASE = 4;
  static const double SMALL_EDGE_WEIGHT = 0.1;
  static const double LONG_EDGE_VS_PATH_FACTOR = 2;
  static const double NODE_SIZE_WEIGHT_STATIC = 10000;
  static const double NODE_SIZE_WEIGHT_FLEXIBLE = 1;
  static const double EPSILON = 0.00001;
  static const int VISITED = -1;
  static const int OTHER = 0;
  static const int JUNCTION = 2;
  void process(LGraph layeredGraph) {
    lGraph = layeredGraph;
    prepare();
    buildInitialAuxiliaryGraph();
    insertNorthSouthAuxiliaryEdges();
    insertInLayerEdgeAuxiliaryEdges();
    if (lGraph.getProperty(bkFavorStraightEdges)) {
      preferStraightEdges();
    }
    nGraph.makeConnected();
    int iterLimit =
        layeredGraph.getProperty(layerThoroughness) * nGraph.nodes.length;
    NetworkSimplex(nGraph, iterationLimit: iterLimit).execute();
    if (!flexibleWhereSpacePermitsEdges.isEmpty) {
      insertFlexibleWhereSpaceAuxiliaryEdges();
      for (final edge in flexibleWhereSpacePermitsEdges) {
        edge.weight = NODE_SIZE_WEIGHT_FLEXIBLE;
      }
      NetworkSimplex(nGraph, iterationLimit: iterLimit).execute();
    }
    if (layeredGraph.getProperty(bkFavorStraightEdges)) {
      postProcessTwoPaths();
    }
    applyPositions();
    portMap.clear();
    flexibleWhereSpacePermitsEdges.clear();
  }

  void prepare() {
    this.nGraph = NGraph();
    int nodeIdx = 0;
    int edgeIdx = 0;
    for (final l in lGraph.layers) {
      for (final lNode in l.nodes) {
        lNode.id = nodeIdx++;
        for (final e in lNode.outgoingEdges) {
          e.id = edgeIdx++;
        }
        bool anchorMustBeInteger = isFlexibleNode(lNode);
        for (final p in lNode.ports) {
          if (anchorMustBeInteger) {
            double y = p.anchor.y;
            if (y != y.floorToDouble()) {
              double offset = y - (y + 0.5).floorToDouble();
              p.anchor.y -= offset;
            }
          }
          double y = p.position.y + p.anchor.y;
          if (y != y.floorToDouble()) {
            double offset = y - (y + 0.5).floorToDouble();
            p.position.y -= offset;
          }
        }
      }
    }
    this.nodeCount = nodeIdx;
    this.edgeCount = edgeIdx;
    this.nodeReps = List<NodeRep?>.filled(nodeIdx, null);
    this.edgeReps = List<EdgeRep?>.filled(edgeIdx, null);
    this.flexibleWhereSpacePermitsEdges.clear();
  }

  void buildInitialAuxiliaryGraph() {
    for (final l in lGraph.layers) {
      transformLayer(l);
    }
    transformEdges();
  }

  void transformLayer(Layer layer) {
    NodeRep? lastRep;
    for (final lNode in layer.nodes) {
      NodeRep nodeRep;
      if (isFlexibleNode(lNode)) {
        nodeRep = transformFixedOrderNode(lNode);
      } else {
        nodeRep = transformFixedPosNode(lNode);
      }
      nodeReps[lNode.id] = nodeRep;
      if (lastRep != null) {
        double spacing =
            lastRep.origin.margin.bottom +
            placementVerticalSpacing(lastRep.origin, lNode) +
            lNode.margin.top;
        if (!lastRep.isFlexible) {
          spacing += lastRep.origin.size.y;
        }
        NEdge(lastRep.tail, nodeRep.head, delta: spacing.ceil(), weight: 0);
      }
      lastRep = nodeRep;
    }
  }

  NodeRep transformFixedPosNode(LNode lNode) {
    NNode singleNode = NNode(nGraph, lNode);
    lNode.ports
        .where((p) => _eastWest.contains(p.side))
        .forEach((p) => portMap[p] = singleNode);
    return NodeRep(lNode, false, singleNode, singleNode);
  }

  NodeRep transformFixedOrderNode(LNode lNode) {
    NNode topLeft = NNode(nGraph, lNode);
    NNode bottomLeft = NNode(nGraph, lNode);
    NodeRep corners = NodeRep(lNode, true, topLeft, bottomLeft);
    double minHeight = lNode.size.y;
    NodeFlexibility nf = _flexibility(lNode);
    double sizeWeight = NODE_SIZE_WEIGHT_STATIC;
    if (nf.flexibleSize) {
      sizeWeight = NODE_SIZE_WEIGHT_FLEXIBLE;
    }
    NEdge nodeSizeEdge = NEdge(
      topLeft,
      bottomLeft,
      delta: minHeight.ceil(),
      weight: sizeWeight,
    );
    if (nf == NodeFlexibility.sizeWherePermitted) {
      flexibleWhereSpacePermitsEdges.add(nodeSizeEdge);
    }
    transformPorts(
      lNode.ports.where((p) => p.side == PortSide.west).toList().reversed,
      corners,
    );
    transformPorts(
      lNode.ports.where((p) => p.side == PortSide.east).toList(),
      corners,
    );
    return corners;
  }

  void transformPorts(Iterable<LPort> ports, NodeRep corners) {
    if (ports.isEmpty) {
      return;
    }
    final double portSpacing = _portSpacing(corners.origin);
    LInsets? portSurrounding = _surrounding(corners.origin);
    if (portSurrounding == null) {
      portSurrounding = LInsets();
    }
    NNode lastNNode = corners.head;
    LPort? lastPort;
    for (final port in ports) {
      double spacing = 0;
      if (lastPort == null) {
        spacing = portSurrounding.top;
      } else {
        spacing = portSpacing;
        spacing += lastPort.size.y;
      }
      NNode nNode = NNode(nGraph, port);
      portMap[port] = nNode;
      NEdge(lastNNode, nNode, delta: spacing.ceil(), weight: 0);
      lastPort = port;
      lastNNode = nNode;
    }
    NEdge(
      lastNNode,
      corners.tail,
      delta: (portSurrounding.bottom + lastPort!.size.y).ceil(),
      weight: 0,
    );
  }

  void transformEdges() {
    lGraph.layers
        .expand((l) => l.nodes)
        .expand((n) => n.outgoingEdges)
        .where((e) => isHandledEdge(e))
        .forEach((e) => transformEdge(e));
  }

  void transformEdge(LEdge lEdge) {
    NNode dummy = NNode(nGraph, null);
    NodeRep srcRep = nodeReps[lEdge.source!.node.id]!;
    NodeRep tgtRep = nodeReps[lEdge.target!.node.id]!;
    LPort srcPort = lEdge.source!;
    LPort tgtPort = lEdge.target!;
    double srcOffset = srcPort.anchor.y;
    double tgtOffset = tgtPort.anchor.y;
    if (!srcRep.isFlexible) {
      srcOffset += srcPort.position.y;
    }
    if (!tgtRep.isFlexible) {
      tgtOffset += tgtPort.position.y;
    }
    assert(
      ((srcOffset - tgtOffset) - (srcOffset - tgtOffset).roundToDouble())
              .abs() <=
          EPSILON,
    );
    int tgtDelta = math.max(0.0, srcOffset - tgtOffset).toInt();
    int srcDelta = math.max(0.0, tgtOffset - srcOffset).toInt();
    double weight = getEdgeWeight(lEdge);
    NEdge left = NEdge(
      dummy,
      portMap[lEdge.source!]!,
      delta: srcDelta,
      weight: weight,
    );
    NEdge right = NEdge(
      dummy,
      portMap[lEdge.target!]!,
      delta: tgtDelta,
      weight: weight,
    );
    EdgeRep edgeRep = EdgeRep(lEdge, dummy, left, right);
    edgeReps[lEdge.id] = edgeRep;
  }

  void insertInLayerEdgeAuxiliaryEdges() {
    lGraph.layers
        .expand((l) => l.nodes)
        .where((n) => n.type == NodeType.normal)
        .expand((n) => n.connectedEdges)
        .where((e) => e.isInLayerEdge)
        .forEach((inLayerEdge) {
          bool srcIsDummy = inLayerEdge.source!.node.type != NodeType.normal;
          LPort thePort = srcIsDummy
              ? inLayerEdge.target!
              : inLayerEdge.source!;
          LNode dummyNode =
              (inLayerEdge.source == thePort
                      ? inLayerEdge.target!
                      : inLayerEdge.source!)
                  .node;
          NNode portRep = portMap[thePort]!;
          NNode dummyRep = nodeReps[dummyNode.id]!.head;
          NNode src, tgt;
          if (thePort.node.index < dummyNode.index) {
            src = portRep;
            tgt = dummyRep;
          } else {
            src = dummyRep;
            tgt = portRep;
          }
          NEdge(src, tgt, delta: 0, weight: EDGE_WEIGHT_BASE);
        });
  }

  void insertNorthSouthAuxiliaryEdges() {
    lGraph.layers.expand((l) => l.nodes).forEach((n) {
      for (final sp
          in n.ports.where((p) => p.side == PortSide.south).toList()) {
        LNode? other = sp.getProperty(portDummy);
        if (other != null) {
          NEdge(
            nodeReps[n.id]!.tail,
            nodeReps[other.id]!.head,
            delta: 0,
            weight: SMALL_EDGE_WEIGHT,
          );
        }
      }
      for (final sp
          in n.ports.where((p) => p.side == PortSide.north).toList()) {
        LNode? other = sp.getProperty(portDummy);
        if (other != null) {
          NEdge(
            nodeReps[other.id]!.tail,
            nodeReps[n.id]!.head,
            delta: 0,
            weight: SMALL_EDGE_WEIGHT,
          );
        }
      }
    });
  }

  void insertFlexibleWhereSpaceAuxiliaryEdges() {
    int minLayer = nGraph.nodes.map((n) => n.layer).reduce(math.min);
    int maxLayer = nGraph.nodes.map((n) => n.layer).reduce(math.max);
    int usedLayers = maxLayer - minLayer;
    NNode globalSource = NNode(nGraph, null);
    NNode globalSink = NNode(nGraph, null);
    NEdge(
      globalSource,
      globalSink,
      delta: usedLayers,
      weight: NODE_SIZE_WEIGHT_STATIC * 2,
    );
    nodeReps
        .whereType<NodeRep>()
        .where((nr) => nr.origin.type == NodeType.normal)
        .where((nr) => nr.origin.ports.length > 1)
        .forEach((nr) {
          NEdge(
            globalSource,
            nr.tail,
            delta: nr.tail.layer - minLayer,
            weight: 0,
          );
          NEdge(
            nr.head,
            globalSink,
            delta: usedLayers - nr.head.layer,
            weight: 0,
          );
        });
  }

  void applyPositions() {
    for (final l in lGraph.layers) {
      for (final lNode in l.nodes) {
        NodeRep nodeRep = nodeReps[lNode.id]!;
        double minY = nodeRep.head.layer.toDouble();
        double maxY = nodeRep.tail.layer.toDouble();
        lNode.position.y = minY;
        double sizeDelta = (maxY - minY) - lNode.size.y;
        bool flexibleNode = isFlexibleNode(lNode);
        NodeFlexibility nf = _flexibility(lNode);
        if (flexibleNode && nf.sizeWherePermitted) {
          lNode.size.y += sizeDelta;
        }
        if (flexibleNode && nf.flexiblePorts) {
          for (final p in lNode.ports) {
            if (_eastWest.contains(p.side)) {
              NNode nNode = portMap[p]!;
              p.position.y = nNode.layer - minY;
            }
          }
          for (final label in lNode.labels) {
            adjustLabelPosition(lNode, label, sizeDelta);
          }
          if (nf.sizeWherePermitted) {
            lNode.ports
                .where((p) => p.side == PortSide.south)
                .toList()
                .forEach((p) => p.position.y += sizeDelta);
          }
        }
      }
    }
  }

  void adjustLabelPosition(LNode node, LLabel label, double sizeDelta) {
    final placement = node.getProperty(nodeLabelPlacement);
    if (placement == ElkNodeLabelPlacement.bottomCenter) {
      label.position.y += sizeDelta;
    } else if (placement == ElkNodeLabelPlacement.center) {
      label.position.y += sizeDelta / 2.0;
    }
  }

  double getEdgeWeight(LEdge edge) {
    int priority = math.max(1, edge.getProperty(bkPriorityStraightness));
    double edgeTypeWeight = getTypeWeight(
      edge.source!.node.type,
      edge.target!.node.type,
    );
    return priority * edgeTypeWeight;
  }

  static bool isHandledEdge(LEdge edge) {
    return !edge.isSelfLoop && !edge.isInLayerEdge;
  }

  static bool isFlexibleNode(LNode lNode) {
    if (lNode.type != NodeType.normal) {
      return false;
    }
    if (lNode.ports.length <= 1) {
      return false;
    }
    PortConstraints pc = lNode.getProperty(portConstraints);
    if (pc.isPosFixed) {
      return false;
    }
    NodeFlexibility nf = _flexibility(lNode);
    if (nf == NodeFlexibility.none) {
      return false;
    }
    if (!nf.sizeWherePermitted) {
      double portSpacing = _portSpacing(lNode);
      LInsets? additionalPortSpacing = _nodeSurrounding(lNode);
      if (additionalPortSpacing == null) {
        additionalPortSpacing = LInsets(
          portSpacing,
          portSpacing,
          portSpacing,
          portSpacing,
        );
      }
      List<LPort> westPorts = lNode.ports
          .where((p) => p.side == PortSide.west)
          .toList();
      double requiredWestHeight =
          additionalPortSpacing.top +
          additionalPortSpacing.bottom +
          (westPorts.length - 1) * portSpacing;
      if (requiredWestHeight > lNode.size.y) {
        return false;
      }
      List<LPort> eastPorts = lNode.ports
          .where((p) => p.side == PortSide.east)
          .toList();
      double requiredEastHeight =
          additionalPortSpacing.top +
          additionalPortSpacing.bottom +
          (eastPorts.length - 1) * portSpacing;
      if (requiredEastHeight > lNode.size.y) {
        return false;
      }
    }
    return true;
  }

  void preferStraightEdges() {
    nodeState = List<int>.filled(nodeCount, 0);
    twoPaths = [];
    lGraph.layers
        .expand((l) => l.nodes)
        .forEach((n) => nodeState[n.id] = getNodeState(n));
    markEdgeCrossings();
    List<Path> identifiedPaths = identifyPaths();
    for (final path in identifiedPaths) {
      if (path.length <= 1) {
        continue;
      }
      if (path.length == 2) {
        path.orderTwoPath();
        if (!path.isTwoPathCenterNodeFlexible()) {
          twoPaths.add(path);
        }
        continue;
      }
      if (path.containsLongEdgeDummy() ||
          path.containsFlexibleNode((nf) => nf.sizeWherePermitted)) {
        continue;
      }
      var pathIndex = 0;
      LEdge? last;
      while (pathIndex < path.length) {
        LEdge cur = path[pathIndex++];
        EdgeRep curRep = edgeReps[cur.id]!;
        double weight;
        if (last == null || pathIndex >= path.length) {
          weight = getTypeWeight(NodeType.normal, NodeType.longEdge);
        } else {
          weight = getTypeWeight(NodeType.longEdge, NodeType.longEdge);
        }
        weight *= LONG_EDGE_VS_PATH_FACTOR;
        double oldLeftWeight = curRep.left.weight;
        curRep.left.weight = math.max(
          oldLeftWeight,
          oldLeftWeight + (weight - oldLeftWeight),
        );
        double oldRightWeight = curRep.right.weight;
        curRep.right.weight = math.max(
          oldRightWeight,
          oldRightWeight + (weight - oldRightWeight),
        );
        last = cur;
      }
    }
  }

  void postProcessTwoPaths() {
    final q = Queue<Path>();
    q.addAll(twoPaths);
    final s = <Path>[];
    while (!q.isEmpty) {
      Path path = q.removeFirst();
      bool tryAgain = improveTwoPath(path, true);
      if (tryAgain) {
        s.add(path);
      }
    }
    while (!s.isEmpty) {
      Path path = s.removeLast();
      improveTwoPath(path, false);
    }
  }

  bool improveTwoPath(Path path, bool probe) {
    EdgeRep leftEdge = edgeReps[path[0].id]!;
    EdgeRep rightEdge = edgeReps[path[1].id]!;
    if (leftEdge.isStraight() && rightEdge.isStraight()) {
      return false;
    }
    final centerOrigin = leftEdge.right.target.origin;
    if (centerOrigin is! LNode) {
      return false;
    }
    final centerNode = centerOrigin;
    final NodeRep nNode = nodeReps[centerNode.id]!;
    int nodeIndex = centerNode.index;
    double aboveDist = double.infinity;
    if (nodeIndex > 0) {
      LNode above = centerNode.layer!.nodes[nodeIndex - 1];
      NodeRep aboveRep = nodeReps[above.id]!;
      double spacing = placementVerticalSpacing(
        above,
        centerNode,
      ).ceilToDouble();
      aboveDist =
          (nNode.head.layer - centerNode.margin.top) -
          (aboveRep.head.layer + above.size.y + above.margin.bottom) -
          spacing;
    }
    double belowDist = double.infinity;
    if (nodeIndex < centerNode.layer!.nodes.length - 1) {
      LNode below = centerNode.layer!.nodes[nodeIndex + 1];
      NodeRep belowRep = nodeReps[below.id]!;
      double spacing = placementVerticalSpacing(
        below,
        centerNode,
      ).ceilToDouble();
      belowDist =
          (belowRep.head.layer - below.margin.top) -
          (nNode.head.layer + centerNode.size.y + centerNode.margin.bottom) -
          spacing;
    }
    if (probe &&
        (aboveDist == belowDist || (aboveDist - belowDist).abs() <= EPSILON)) {
      return true;
    }
    int a = length(leftEdge.left);
    int b = -length(leftEdge.right);
    int c = -length(rightEdge.left);
    int d = length(rightEdge.right);
    bool caseD =
        (leftEdge.notStraightBy() > 0 && rightEdge.notStraightBy() < 0);
    bool caseC =
        (leftEdge.notStraightBy() < 0 && rightEdge.notStraightBy() > 0);
    bool caseB =
        leftEdge.left.target.layer + leftEdge.right.delta <
        rightEdge.right.target.layer + rightEdge.left.delta;
    bool caseA =
        leftEdge.left.target.layer + leftEdge.right.delta >
        rightEdge.right.target.layer + rightEdge.left.delta;
    int move = 0;
    if (!caseD && !caseC) {
      if (caseA) {
        if (aboveDist + c > 0) {
          move = c;
        } else if (belowDist - a > 0) {
          move = a;
        }
      } else if (caseB) {
        if (aboveDist + b > 0) {
          move = b;
        } else if (belowDist - d > 0) {
          move = d;
        }
      }
    }
    nNode.head.layer += move;
    if (nNode.isFlexible) {
      nNode.tail.layer += move;
    }
    return false;
  }

  static int length(NEdge edge) {
    return (edge.source.layer - edge.target.layer).abs() - edge.delta;
  }

  List<Path> identifyPaths() {
    final List<Path> paths = [];
    lGraph.layers
        .expand((l) => l.nodes)
        .where((n) => nodeState[n.id] == JUNCTION)
        .forEach((junction) {
          for (final e in junction.connectedEdges) {
            if (!isHandledEdge(e)) {
              continue;
            }
            Path path = follow(e, junction, <LEdge>[]);
            if (path.length > 1) {
              paths.add(path);
            }
          }
        });
    return paths;
  }

  Path follow(LEdge edge, LNode current, Path path) {
    LNode other = (edge.source!.node == current
        ? edge.target!.node
        : edge.source!.node);
    path.add(edge);
    if (nodeState[other.id] == VISITED ||
        nodeState[other.id] == JUNCTION ||
        crossing[edge.id]) {
      return path;
    }
    nodeState[other.id] = VISITED;
    for (final incident in other.connectedEdges) {
      if (!isHandledEdge(incident) || (incident == edge)) {
        continue;
      }
      return follow(incident, other, path);
    }
    return path;
  }

  static int getNodeState(LNode node) {
    int inco = 0;
    int ouco = 0;
    for (final p in node.ports) {
      inco += p.incomingEdges.where((e) => !e.isSelfLoop).length;
      ouco += p.outgoingEdges.where((e) => !e.isSelfLoop).length;
      if (inco > 1 || ouco > 1) {
        return JUNCTION;
      }
    }
    if (inco + ouco == 1) {
      return JUNCTION;
    }
    return OTHER;
  }

  void markEdgeCrossings() {
    crossing = List<bool>.filled(edgeCount, false);
    for (var index = 1; index < lGraph.layers.length; index++) {
      markCrossingEdges(lGraph.layers[index - 1], lGraph.layers[index]);
    }
  }

  void markCrossingEdges(Layer left, Layer right) {
    final List<LEdge> openEdges = [];
    for (final node in left.nodes) {
      for (final port
          in node.ports.where((p) => p.side == PortSide.east).toList()) {
        for (final edge in port.outgoingEdges) {
          if (edge.isInLayerEdge ||
              edge.isSelfLoop ||
              edge.target!.node.layer! != right) {
            continue;
          }
          openEdges.add(edge);
        }
      }
    }
    for (final node in right.nodes.reversed) {
      for (final port
          in node.ports.where((p) => p.side == PortSide.west).toList()) {
        for (final edge in port.incomingEdges) {
          if (edge.isInLayerEdge ||
              edge.isSelfLoop ||
              edge.source!.node.layer! != left) {
            continue;
          }
          if (!openEdges.isEmpty) {
            var cursor = openEdges.length;
            LEdge last = openEdges[--cursor];
            while (last != edge && cursor > 0) {
              crossing[last.id] = true;
              crossing[edge.id] = true;
              last = openEdges[--cursor];
            }
            if (cursor > 0) {
              openEdges.removeAt(cursor);
            }
          }
        }
      }
    }
  }

  double getTypeWeight(NodeType nodeType1, NodeType nodeType2) {
    if (nodeType1 == NodeType.normal && nodeType2 == NodeType.normal) {
      return 1 * EDGE_WEIGHT_BASE;
    } else if (nodeType1 == NodeType.normal || nodeType2 == NodeType.normal) {
      return 2 * EDGE_WEIGHT_BASE;
    } else {
      return 8 * EDGE_WEIGHT_BASE;
    }
  }
}
