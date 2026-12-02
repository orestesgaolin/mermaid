/*******************************************************************************
 * Copyright (c) 2015 Kiel University and others.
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
// Generated from ELK 0.12.2 by node_placement/generate.py.
part of '../p4_bk_node_placer.dart';

class _BKPlacement {
  late LGraph lGraph;
  late _NeighborhoodInformation ni;
  bool produceBalancedLayout = false;
  final markedEdges = <LEdge>{};
  static const MIN_LAYERS_FOR_CONFLICTS = 3;
  void process(LGraph layeredGraph) {
    this.lGraph = layeredGraph;
    ni = _NeighborhoodInformation.buildFor(layeredGraph);
    BkFixedAlignment align = layeredGraph.getProperty(bkFixedAlignment);
    bool favorStraightEdges = layeredGraph.getProperty(bkFavorStraightEdges);
    produceBalancedLayout =
        (align == BkFixedAlignment.none && !favorStraightEdges) ||
        align == BkFixedAlignment.balanced;
    markConflicts(layeredGraph);
    late _BKAlignedLayout rightdown, rightup, leftdown, leftup;
    List<_BKAlignedLayout> layouts = [];
    switch (layeredGraph.getProperty(bkFixedAlignment)) {
      case BkFixedAlignment.leftDown:
        leftdown = _BKAlignedLayout(
          layeredGraph,
          ni.nodeCount,
          _VDirection.down,
          _HDirection.left,
        );
        layouts.add(leftdown);
        break;
      case BkFixedAlignment.leftUp:
        leftup = _BKAlignedLayout(
          layeredGraph,
          ni.nodeCount,
          _VDirection.up,
          _HDirection.left,
        );
        layouts.add(leftup);
        break;
      case BkFixedAlignment.rightDown:
        rightdown = _BKAlignedLayout(
          layeredGraph,
          ni.nodeCount,
          _VDirection.down,
          _HDirection.right,
        );
        layouts.add(rightdown);
        break;
      case BkFixedAlignment.rightUp:
        rightup = _BKAlignedLayout(
          layeredGraph,
          ni.nodeCount,
          _VDirection.up,
          _HDirection.right,
        );
        layouts.add(rightup);
        break;
      default:
        leftdown = _BKAlignedLayout(
          layeredGraph,
          ni.nodeCount,
          _VDirection.down,
          _HDirection.left,
        );
        leftup = _BKAlignedLayout(
          layeredGraph,
          ni.nodeCount,
          _VDirection.up,
          _HDirection.left,
        );
        rightdown = _BKAlignedLayout(
          layeredGraph,
          ni.nodeCount,
          _VDirection.down,
          _HDirection.right,
        );
        rightup = _BKAlignedLayout(
          layeredGraph,
          ni.nodeCount,
          _VDirection.up,
          _HDirection.right,
        );
        layouts.add(rightdown);
        layouts.add(rightup);
        layouts.add(leftdown);
        layouts.add(leftup);
    }
    _BKAligner aligner = _BKAligner(layeredGraph, ni);
    for (final bal in layouts) {
      aligner.verticalAlignment(bal, markedEdges);
      aligner.insideBlockShift(bal);
    }
    _BKCompactor compacter = _BKCompactor(layeredGraph, ni);
    for (final bal in layouts) {
      compacter.horizontalCompaction(bal);
    }
    _BKAlignedLayout? chosenLayout;
    if (produceBalancedLayout) {
      _BKAlignedLayout balanced = createBalancedLayout(layouts, ni.nodeCount);
      if (checkOrderConstraint(layeredGraph, balanced)) {
        chosenLayout = balanced;
      }
    }
    if (chosenLayout == null) {
      for (final bal in layouts) {
        if (checkOrderConstraint(layeredGraph, bal)) {
          if (chosenLayout == null ||
              chosenLayout.layoutSize() > bal.layoutSize()) {
            chosenLayout = bal;
          }
        }
      }
    }
    if (chosenLayout == null) {
      chosenLayout = layouts[0];
    }
    for (final layer in layeredGraph.layers) {
      for (final node in layer.nodes) {
        node.position.y =
            chosenLayout.y[node.id]! + chosenLayout.innerShift[node.id];
      }
    }
    markedEdges.clear();
  }

  void markConflicts(LGraph layeredGraph) {
    int numberOfLayers = layeredGraph.layers.length;
    if (numberOfLayers < MIN_LAYERS_FOR_CONFLICTS) {
      return;
    }
    final layerSize = List<int>.filled(numberOfLayers, 0);
    int layerIndex = 0;
    for (final layer in layeredGraph.layers) {
      layerSize[layerIndex++] = layer.nodes.length;
    }
    for (int i = 1; i < numberOfLayers - 1; i++) {
      final currentLayer = layeredGraph.layers[i + 1];
      int k_0 = 0;
      int l = 0;
      for (int l_1 = 0; l_1 < layerSize[i + 1]; l_1++) {
        final v_l_i = currentLayer.nodes[l_1];
        if (l_1 == ((layerSize[i + 1]) - 1) ||
            incidentToInnerSegment(v_l_i, i + 1, i)) {
          int k_1 = layerSize[i] - 1;
          if (incidentToInnerSegment(v_l_i, i + 1, i)) {
            k_1 = ni.nodeIndex[ni.leftNeighbors[v_l_i.id][0].$1.id];
          }
          while (l <= l_1) {
            LNode v_l = currentLayer.nodes[l];
            if (!incidentToInnerSegment(v_l, i + 1, i)) {
              for (final upperNeighbor in ni.leftNeighbors[v_l.id]) {
                int k = ni.nodeIndex[upperNeighbor.$1.id];
                if (k < k_0 || k > k_1) {
                  markedEdges.add(upperNeighbor.$2);
                }
              }
            }
            l++;
          }
          k_0 = k_1;
        }
      }
    }
  }

  _BKAlignedLayout createBalancedLayout(
    List<_BKAlignedLayout> layouts,
    int nodeCount,
  ) {
    final int noOfLayouts = layouts.length;
    _BKAlignedLayout balanced = _BKAlignedLayout(lGraph, nodeCount, null, null);
    final width = List<double>.filled(noOfLayouts, 0);
    final min = List<double>.filled(noOfLayouts, 0);
    final max = List<double>.filled(noOfLayouts, 0);
    int minWidthLayout = 0;
    for (int i = 0; i < noOfLayouts; i++) {
      min[i] = 0x7fffffff;
      max[i] = (-0x80000000);
    }
    for (int i = 0; i < noOfLayouts; i++) {
      _BKAlignedLayout bal = layouts[i];
      width[i] = bal.layoutSize();
      if (width[minWidthLayout] > width[i]) {
        minWidthLayout = i;
      }
      for (final l in lGraph.layers) {
        for (final n in l.nodes) {
          double nodePosY = bal.y[n.id]! + bal.innerShift[n.id];
          min[i] = math.min(min[i], nodePosY);
          max[i] = math.max(max[i], nodePosY + n.size.y);
        }
      }
    }
    final shift = List<double>.filled(noOfLayouts, 0);
    for (int i = 0; i < noOfLayouts; i++) {
      if (layouts[i].vdir == _VDirection.down) {
        shift[i] = min[minWidthLayout] - min[i];
      } else {
        shift[i] = max[minWidthLayout] - max[i];
      }
    }
    final calculatedYs = List<double>.filled(noOfLayouts, 0);
    for (final layer in lGraph.layers) {
      for (final node in layer.nodes) {
        for (int i = 0; i < noOfLayouts; i++) {
          calculatedYs[i] =
              layouts[i].y[node.id]! +
              layouts[i].innerShift[node.id] +
              shift[i];
        }
        calculatedYs.sort();
        balanced.y[node.id] = (calculatedYs[1] + calculatedYs[2]) / 2.0;
        balanced.innerShift[node.id] = 0.0;
      }
    }
    return balanced;
  }

  bool incidentToInnerSegment(LNode node, int layer1, int layer2) {
    if (node.type == NodeType.longEdge) {
      for (final edge in node.incomingEdges) {
        NodeType sourceNodeType = edge.source!.node.type;
        if (sourceNodeType == NodeType.longEdge &&
            ni.layerIndex[edge.source!.node.layer!.id] == layer2 &&
            ni.layerIndex[node.layer!.id] == layer1) {
          return true;
        }
      }
    }
    return false;
  }

  static LEdge? getEdge(LNode source, LNode target) {
    for (final edge in source.ports.expand((p) => p.connectedEdges)) {
      if ((edge.target!.node == target) || (edge.source!.node == target)) {
        return edge;
      }
    }
    return null;
  }

  static Map<LNode, List<LNode>> getBlocks(_BKAlignedLayout bal) {
    Map<LNode, List<LNode>> blocks = {};
    for (final layer in bal.layeredGraph.layers) {
      for (final node in layer.nodes) {
        LNode root = bal.root[node.id];
        var blockContents = blocks[root];
        if (blockContents == null) {
          blockContents = [];
          blocks[root] = blockContents;
        }
        blockContents.add(node);
      }
    }
    return blocks;
  }

  bool checkOrderConstraint(LGraph layeredGraph, _BKAlignedLayout bal) {
    bool feasible = true;
    for (final layer in layeredGraph.layers) {
      double pos = double.negativeInfinity;
      for (final node in layer.nodes) {
        double top =
            bal.y[node.id]! + bal.innerShift[node.id] - node.margin.top;
        double bottom =
            bal.y[node.id]! +
            bal.innerShift[node.id] +
            node.size.y +
            node.margin.bottom;
        if (top > pos && bottom > pos) {
          pos =
              bal.y[node.id]! +
              bal.innerShift[node.id] +
              node.size.y +
              node.margin.bottom;
        } else {
          feasible = false;
          break;
        }
      }
      if (!feasible) {
        break;
      }
    }
    return feasible;
  }
}

class _NeighborhoodInformation {
  int nodeCount = 0;
  late List<int> nodeIndex, layerIndex;
  late List<List<(LNode, LEdge)>> leftNeighbors, rightNeighbors;
  void sortNeighbors(List<(LNode, LEdge)> neighbors) {
    // Java's stable sort preserves port traversal order for equal positions.
    if (neighbors.length < 2) return;
    final indexed = neighbors.indexed.toList();
    indexed.sort((a, b) {
      final rank = nodeIndex[a.$2.$1.id].compareTo(nodeIndex[b.$2.$1.id]);
      return rank == 0 ? a.$1.compareTo(b.$1) : rank;
    });
    for (var i = 0; i < neighbors.length; i++) {
      neighbors[i] = indexed[i].$2;
    }
  }

  static _NeighborhoodInformation buildFor(LGraph graph) {
    _NeighborhoodInformation ni = _NeighborhoodInformation();
    ni.nodeCount = 0;
    for (final layer in graph.layers) {
      ni.nodeCount += layer.nodes.length;
    }
    int lId = 0;
    int lIndex = 0;
    ni.layerIndex = List<int>.filled(graph.layers.length, 0);
    int nId = 0;
    int nIndex = 0;
    ni.nodeIndex = List<int>.filled(ni.nodeCount, 0);
    for (final l in graph.layers) {
      l.id = lId++;
      ni.layerIndex[l.id] = lIndex++;
      nIndex = 0;
      for (final n in l.nodes) {
        n.id = nId++;
        ni.nodeIndex[n.id] = nIndex++;
      }
    }
    ni.leftNeighbors = [];
    determineAllLeftNeighbors(ni, graph);
    ni.rightNeighbors = [];
    determineAllRightNeighbors(ni, graph);
    return ni;
  }

  static void determineAllLeftNeighbors(
    _NeighborhoodInformation ni,
    LGraph graph,
  ) {
    for (final l in graph.layers) {
      for (final n in l.nodes) {
        List<(LNode, LEdge)> result = [];
        int maxPriority = 0;
        for (final edge in n.incomingEdges) {
          if (edge.isSelfLoop || edge.isInLayerEdge) {
            continue;
          }
          int edgePrio = edge.getProperty(bkPriorityStraightness);
          if (edgePrio > maxPriority) {
            maxPriority = edgePrio;
            result.clear();
          }
          if (edgePrio == maxPriority) {
            result.add((edge.source!.node, edge));
          }
        }
        ni.sortNeighbors(result);
        ni.leftNeighbors.insert(n.id, result);
      }
    }
  }

  static void determineAllRightNeighbors(
    _NeighborhoodInformation ni,
    LGraph graph,
  ) {
    for (final l in graph.layers) {
      for (final n in l.nodes) {
        List<(LNode, LEdge)> result = [];
        int maxPriority = 0;
        for (final edge in n.outgoingEdges) {
          if (edge.isSelfLoop || edge.isInLayerEdge) {
            continue;
          }
          int edgePrio = edge.getProperty(bkPriorityStraightness);
          if (edgePrio > maxPriority) {
            maxPriority = edgePrio;
            result.clear();
          }
          if (edgePrio == maxPriority) {
            result.add((edge.target!.node, edge));
          }
        }
        ni.sortNeighbors(result);
        ni.rightNeighbors.insert(n.id, result);
      }
    }
  }
}

class _BKAligner {
  _BKAligner(this.layeredGraph, this.ni);
  final LGraph layeredGraph;
  final _NeighborhoodInformation ni;
  void verticalAlignment(_BKAlignedLayout bal, Set<LEdge> markedEdges) {
    for (final layer in layeredGraph.layers) {
      for (final v in layer.nodes) {
        bal.root[v.id] = v;
        bal.align[v.id] = v;
        bal.innerShift[v.id] = 0.0;
      }
    }
    Iterable<Layer> layers = layeredGraph.layers;
    if (bal.hdir == _HDirection.left) {
      layers = layeredGraph.layers.reversed;
    }
    for (final layer in layers) {
      int r = -1;
      Iterable<LNode> nodes = layer.nodes;
      if (bal.vdir == _VDirection.up) {
        r = 0x7fffffff;
        nodes = layer.nodes.reversed;
      }
      for (final v_i_k in nodes) {
        late List<(LNode, LEdge)> neighbors;
        if (bal.hdir == _HDirection.left) {
          neighbors = ni.rightNeighbors[v_i_k.id];
        } else {
          neighbors = ni.leftNeighbors[v_i_k.id];
        }
        if (neighbors.length > 0) {
          int d = neighbors.length;
          int low = ((d + 1.0) / 2.0).floor() - 1;
          int high = ((d + 1.0) / 2.0).ceil() - 1;
          if (bal.vdir == _VDirection.up) {
            for (int m = high; m >= low; m--) {
              if ((bal.align[v_i_k.id] == v_i_k)) {
                (LNode, LEdge) u_m_pair = neighbors[m];
                LNode u_m = u_m_pair.$1;
                if (!markedEdges.contains(u_m_pair.$2) &&
                    r > ni.nodeIndex[u_m.id]) {
                  bal.align[u_m.id] = v_i_k;
                  bal.root[v_i_k.id] = bal.root[u_m.id];
                  bal.align[v_i_k.id] = bal.root[v_i_k.id];
                  bal.od[bal.root[v_i_k.id].id] =
                      bal.od[bal.root[v_i_k.id].id] &&
                      (v_i_k.type == NodeType.longEdge);
                  r = ni.nodeIndex[u_m.id];
                }
              }
            }
          } else {
            for (int m = low; m <= high; m++) {
              if ((bal.align[v_i_k.id] == v_i_k)) {
                (LNode, LEdge) um_pair = neighbors[m];
                LNode um = um_pair.$1;
                if (!markedEdges.contains(um_pair.$2) &&
                    r < ni.nodeIndex[um.id]) {
                  bal.align[um.id] = v_i_k;
                  bal.root[v_i_k.id] = bal.root[um.id];
                  bal.align[v_i_k.id] = bal.root[v_i_k.id];
                  bal.od[bal.root[v_i_k.id].id] =
                      bal.od[bal.root[v_i_k.id].id] &&
                      (v_i_k.type == NodeType.longEdge);
                  r = ni.nodeIndex[um.id];
                }
              }
            }
          }
        }
      }
    }
  }

  void insideBlockShift(_BKAlignedLayout bal) {
    Map<LNode, List<LNode>> blocks = _BKPlacement.getBlocks(bal);
    for (final root in blocks.keys) {
      double spaceAbove = 0.0;
      double spaceBelow = 0.0;
      spaceAbove = root.margin.top;
      spaceBelow = root.size.y + root.margin.bottom;
      bal.innerShift[root.id] = 0.0;
      LNode current = root;
      LNode next;
      while ((next = bal.align[current.id]) != root) {
        final edge = _BKPlacement.getEdge(current, next)!;
        double portPosDiff = 0.0;
        if (bal.hdir == _HDirection.left) {
          portPosDiff =
              edge.target!.position.y +
              edge.target!.anchor.y -
              edge.source!.position.y -
              edge.source!.anchor.y;
        } else {
          portPosDiff =
              edge.source!.position.y +
              edge.source!.anchor.y -
              edge.target!.position.y -
              edge.target!.anchor.y;
        }
        double nextInnerShift = bal.innerShift[current.id] + portPosDiff;
        bal.innerShift[next.id] = nextInnerShift;
        spaceAbove = math.max(spaceAbove, next.margin.top - nextInnerShift);
        spaceBelow = math.max(
          spaceBelow,
          nextInnerShift + next.size.y + next.margin.bottom,
        );
        current = next;
      }
      current = root;
      do {
        bal.innerShift[current.id] = bal.innerShift[current.id] + spaceAbove;
        current = bal.align[current.id];
      } while (current != root);
      bal.blockSize[root.id] = spaceAbove + spaceBelow;
    }
  }
}

class _BKAlignedLayout {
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
  late final List<bool> su, od;
  double layoutSize() {
    double min = double.infinity;
    double max = double.negativeInfinity;
    for (final layer in layeredGraph.layers) {
      for (final n in layer.nodes) {
        double yMin = y[n.id]!;
        double yMax = yMin + blockSize[root[n.id].id];
        min = math.min(min, yMin);
        max = math.max(max, yMax);
      }
    }
    return max - min;
  }

  double calculateDelta(LPort src, LPort tgt) {
    double srcPos =
        y[src.node.id]! +
        innerShift[src.node.id] +
        src.position.y +
        src.anchor.y;
    double tgtPos =
        y[tgt.node.id]! +
        innerShift[tgt.node.id] +
        tgt.position.y +
        tgt.anchor.y;
    return tgtPos - srcPos;
  }

  void shiftBlock(LNode rootNode, double delta) {
    LNode current = rootNode;
    do {
      double newPos = y[current.id]! + delta;
      y[current.id] = newPos;
      current = align[current.id];
    } while (current != rootNode);
  }

  double checkSpaceAbove(
    LNode blockRoot,
    double delta,
    _NeighborhoodInformation ni,
  ) {
    double availableSpace = delta;
    final LNode rootNode = blockRoot;
    LNode current = rootNode;
    do {
      current = align[current.id];
      double minYCurrent = getMinY(current);
      final neighbor = getUpperNeighbor(current, ni);
      if (neighbor != null) {
        double maxYNeighbor = getMaxY(neighbor);
        availableSpace = math.min(
          availableSpace,
          minYCurrent - (maxYNeighbor + _verticalSpacing(current, neighbor)),
        );
      }
    } while (rootNode != current);
    return availableSpace;
  }

  double checkSpaceBelow(
    LNode blockRoot,
    double delta,
    _NeighborhoodInformation ni,
  ) {
    double availableSpace = delta;
    final LNode rootNode = blockRoot;
    LNode current = rootNode;
    do {
      current = align[current.id];
      double maxYCurrent = getMaxY(current);
      final neighbor = getLowerNeighbor(current, ni);
      if (neighbor != null) {
        double minYNeighbor = getMinY(neighbor);
        availableSpace = math.min(
          availableSpace,
          minYNeighbor - (maxYCurrent + _verticalSpacing(current, neighbor)),
        );
      }
    } while (rootNode != current);
    return availableSpace;
  }

  double getMinY(LNode n) {
    LNode rootNode = root[n.id];
    return y[rootNode.id]! + innerShift[n.id] - n.margin.top;
  }

  double getMaxY(LNode n) {
    LNode rootNode = root[n.id];
    return y[rootNode.id]! + innerShift[n.id] + n.size.y + n.margin.bottom;
  }

  LNode? getLowerNeighbor(LNode n, _NeighborhoodInformation ni) {
    Layer l = n.layer!;
    int layerIndex = ni.nodeIndex[n.id];
    if (layerIndex < l.nodes.length - 1) {
      return l.nodes[layerIndex + 1];
    }
    return null;
  }

  LNode? getUpperNeighbor(LNode n, _NeighborhoodInformation ni) {
    Layer l = n.layer!;
    int layerIndex = ni.nodeIndex[n.id];
    if (layerIndex > 0) {
      return l.nodes[layerIndex - 1];
    }
    return null;
  }
}

class _BKCompactor {
  _BKCompactor(this.layeredGraph, this.ni)
    : threshStrategy = layeredGraph.getProperty(bkImproveStraightness)
          ? _SimpleThresholdStrategy()
          : _NullThresholdStrategy();
  final LGraph layeredGraph;
  final _NeighborhoodInformation ni;
  final _ThresholdStrategy threshStrategy;
  final sinkNodes = <LNode, _ClassNode>{};
  void horizontalCompaction(_BKAlignedLayout bal) {
    for (final layer in layeredGraph.layers) {
      for (final node in layer.nodes) {
        bal.sink[node.id] = node;
        bal.shift[node.id] = bal.vdir == _VDirection.up
            ? double.negativeInfinity
            : double.infinity;
      }
    }
    sinkNodes.clear();
    Iterable<Layer> layers = layeredGraph.layers;
    if (bal.hdir == _HDirection.left) {
      layers = layeredGraph.layers.reversed;
    }
    threshStrategy.init(bal, ni);
    bal.y.fillRange(0, bal.y.length, null);
    for (final layer in layers) {
      Iterable<LNode> nodes = layer.nodes;
      if (bal.vdir == _VDirection.up) {
        nodes = layer.nodes.reversed;
      }
      for (final v in nodes) {
        if ((bal.root[v.id] == v)) {
          placeBlock(v, bal);
        }
      }
    }
    placeClasses(bal);
    for (final layer in layers) {
      for (final v in layer.nodes) {
        bal.y[v.id] = bal.y[bal.root[v.id].id]!;
        if ((v == bal.root[v.id])) {
          double sinkShift = bal.shift[bal.sink[v.id].id];
          if ((bal.vdir == _VDirection.up &&
                  sinkShift > double.negativeInfinity) ||
              (bal.vdir == _VDirection.down && sinkShift < double.infinity)) {
            bal.y[v.id] = bal.y[v.id]! + sinkShift;
          }
        }
      }
    }
    threshStrategy.postProcess();
  }

  void placeBlock(LNode root, _BKAlignedLayout bal) {
    if (bal.y[root.id] != null) {
      return;
    }
    bool isInitialAssignment = true;
    bal.y[root.id] = 0.0;
    LNode currentNode = root;
    double thresh = bal.vdir == _VDirection.down
        ? double.negativeInfinity
        : double.infinity;
    do {
      int currentIndexInLayer = ni.nodeIndex[currentNode.id];
      int currentLayerSize = currentNode.layer!.nodes.length;
      if ((bal.vdir == _VDirection.down && currentIndexInLayer > 0) ||
          (bal.vdir == _VDirection.up &&
              currentIndexInLayer < (currentLayerSize - 1))) {
        late LNode neighbor;
        late LNode neighborRoot;
        if (bal.vdir == _VDirection.up) {
          neighbor = currentNode.layer!.nodes[currentIndexInLayer + 1];
        } else {
          neighbor = currentNode.layer!.nodes[currentIndexInLayer - 1];
        }
        neighborRoot = bal.root[neighbor.id];
        placeBlock(neighborRoot, bal);
        thresh = threshStrategy.calculateThreshold(thresh, root, currentNode);
        if ((bal.sink[root.id] == root)) {
          bal.sink[root.id] = bal.sink[neighborRoot.id];
        }
        if ((bal.sink[root.id] == bal.sink[neighborRoot.id])) {
          double spacing = _verticalSpacing(currentNode, neighbor);
          if (bal.vdir == _VDirection.up) {
            double currentBlockPosition = bal.y[root.id]!;
            double newPosition =
                bal.y[neighborRoot.id]! +
                bal.innerShift[neighbor.id] -
                neighbor.margin.top -
                spacing -
                currentNode.margin.bottom -
                currentNode.size.y -
                bal.innerShift[currentNode.id];
            if (isInitialAssignment) {
              isInitialAssignment = false;
              bal.y[root.id] = math.min(newPosition, thresh);
            } else {
              bal.y[root.id] = math.min(
                currentBlockPosition,
                math.min(newPosition, thresh),
              );
            }
          } else {
            double currentBlockPosition = bal.y[root.id]!;
            double newPosition =
                bal.y[neighborRoot.id]! +
                bal.innerShift[neighbor.id] +
                neighbor.size.y +
                neighbor.margin.bottom +
                spacing +
                currentNode.margin.top -
                bal.innerShift[currentNode.id];
            if (isInitialAssignment) {
              isInitialAssignment = false;
              bal.y[root.id] = math.max(newPosition, thresh);
            } else {
              bal.y[root.id] = math.max(
                currentBlockPosition,
                math.max(newPosition, thresh),
              );
            }
          }
        } else {
          double spacing = layeredGraph.getProperty(bkNodeNodeSpacing);
          _ClassNode sinkNode = getOrCreateClassNode(bal.sink[root.id], bal);
          _ClassNode neighborSink = getOrCreateClassNode(
            bal.sink[neighborRoot.id],
            bal,
          );
          if (bal.vdir == _VDirection.up) {
            double requiredSpace =
                bal.y[root.id]! +
                bal.innerShift[currentNode.id] +
                currentNode.size.y +
                currentNode.margin.bottom +
                spacing -
                (bal.y[neighborRoot.id]! +
                    bal.innerShift[neighbor.id] -
                    neighbor.margin.top);
            sinkNode.addEdge(neighborSink, requiredSpace);
          } else {
            double requiredSpace =
                bal.y[root.id]! +
                bal.innerShift[currentNode.id] -
                currentNode.margin.top -
                bal.y[neighborRoot.id]! -
                bal.innerShift[neighbor.id] -
                neighbor.size.y -
                neighbor.margin.bottom -
                spacing;
            sinkNode.addEdge(neighborSink, requiredSpace);
          }
        }
      } else {
        thresh = threshStrategy.calculateThreshold(thresh, root, currentNode);
      }
      currentNode = bal.align[currentNode.id];
    } while (currentNode != root);
    threshStrategy.finishBlock(root);
  }

  void placeClasses(_BKAlignedLayout bal) {
    Queue<_ClassNode> sinks = Queue();
    for (final n in sinkNodes.values) {
      if (n.indegree == 0) {
        sinks.add(n);
      }
    }
    while (!sinks.isEmpty) {
      _ClassNode n = sinks.removeFirst();
      if (n.classShift == null) {
        n.classShift = 0.0;
      }
      for (final e in n.outgoing) {
        if (e.target.classShift == null) {
          e.target.classShift = n.classShift! + e.separation;
        } else if (bal.vdir == _VDirection.down) {
          e.target.classShift = math.min(
            e.target.classShift!,
            n.classShift! + e.separation,
          );
        } else {
          e.target.classShift = math.max(
            e.target.classShift!,
            n.classShift! + e.separation,
          );
        }
        e.target.indegree--;
        if (e.target.indegree == 0) {
          sinks.add(e.target);
        }
      }
    }
    for (final n in sinkNodes.values) {
      bal.shift[n.node.id] = n.classShift!;
    }
  }

  _ClassNode getOrCreateClassNode(LNode sinkNode, _BKAlignedLayout bal) {
    var node = sinkNodes[sinkNode];
    if (node == null) {
      node = _ClassNode();
      node.node = sinkNode;
      sinkNodes[node.node] = node;
    }
    return node;
  }
}

class _ClassNode {
  double? classShift;
  late LNode node;
  final outgoing = <_ClassEdge>[];
  int indegree = 0;
  void addEdge(_ClassNode target, double separation) {
    _ClassEdge se = _ClassEdge();
    se.target = target;
    se.separation = separation;
    target.indegree++;
    outgoing.add(se);
  }
}

class _ClassEdge {
  late _ClassNode target;
  double separation = 0;
}

abstract class _ThresholdStrategy {
  late _BKAlignedLayout bal;
  late _NeighborhoodInformation ni;
  final blockFinished = <LNode>{};
  final postProcessablesQueue = Queue<_Postprocessable>();
  final postProcessablesStack = <_Postprocessable>[];
  double calculateThreshold(
    double oldThresh,
    LNode blockRoot,
    LNode currentNode,
  );
  void postProcess();
  void init(_BKAlignedLayout theBal, _NeighborhoodInformation theNi) {
    this.bal = theBal;
    this.ni = theNi;
    blockFinished.clear();
    postProcessablesQueue.clear();
    postProcessablesStack.clear();
  }

  void finishBlock(LNode n) {
    blockFinished.add(n);
  }

  LNode getOther(LEdge edge, LNode n) {
    if (edge.source!.node == n) {
      return edge.target!.node;
    } else if (edge.target!.node == n) {
      return edge.source!.node;
    } else {
      throw ArgumentError("Node $n is neither source nor target of edge $edge");
    }
  }
}

class _NullThresholdStrategy extends _ThresholdStrategy {
  double calculateThreshold(
    double oldThresh,
    LNode blockRoot,
    LNode currentNode,
  ) {
    if (bal.vdir == _VDirection.up) {
      return double.infinity;
    } else {
      return double.negativeInfinity;
    }
  }

  void postProcess() {}
}

class _SimpleThresholdStrategy extends _ThresholdStrategy {
  double calculateThreshold(
    double oldThresh,
    LNode blockRoot,
    LNode currentNode,
  ) {
    bool isRoot = (blockRoot == currentNode);
    bool isLast = (bal.align[currentNode.id] == blockRoot);
    if (!(isRoot || isLast)) {
      return oldThresh;
    }
    double t = oldThresh;
    if (bal.hdir == _HDirection.right) {
      if (isRoot) {
        t = getBound(blockRoot, true);
      }
      if (t.isInfinite && isLast) {
        t = getBound(currentNode, false);
      }
    } else {
      if (isRoot) {
        t = getBound(blockRoot, true);
      }
      if (t.isInfinite && isLast) {
        t = getBound(currentNode, false);
      }
    }
    return t;
  }

  _Postprocessable pickEdge(_Postprocessable pp) {
    Iterable<LEdge> edges;
    if (pp.isRoot) {
      edges = bal.hdir == _HDirection.right
          ? pp.free.incomingEdges
          : pp.free.outgoingEdges;
    } else {
      edges = bal.hdir == _HDirection.left
          ? pp.free.incomingEdges
          : pp.free.outgoingEdges;
    }
    bool hasEdges = false;
    for (final e in edges) {
      bool onlyDummies = bal.od[bal.root[pp.free.id].id];
      if (!onlyDummies && e.isInLayerEdge) {
        continue;
      }
      if (bal.su[bal.root[pp.free.id].id] || bal.su[bal.root[pp.free.id].id]) {
        continue;
      }
      hasEdges = true;
      if (blockFinished.contains(bal.root[getOther(e, pp.free).id])) {
        pp.hasEdges = true;
        pp.edge = e;
        return pp;
      }
    }
    pp.hasEdges = hasEdges;
    pp.edge = null;
    return pp;
  }

  double getBound(LNode blockNode, bool isRoot) {
    double invalid = bal.vdir == _VDirection.up
        ? double.infinity
        : double.negativeInfinity;
    final _Postprocessable pick = pickEdge(_Postprocessable(blockNode, isRoot));
    if (pick.edge == null && pick.hasEdges) {
      postProcessablesQueue.add(pick);
      return invalid;
    } else if (pick.edge != null) {
      double threshold;
      LPort left = pick.edge!.source!;
      LPort right = pick.edge!.target!;
      if (isRoot) {
        LPort rootPort = bal.hdir == _HDirection.right ? right : left;
        LPort otherPort = bal.hdir == _HDirection.right ? left : right;
        LNode otherRoot = bal.root[otherPort.node.id];
        threshold =
            bal.y[otherRoot.id]! +
            bal.innerShift[otherPort.node.id] +
            otherPort.position.y +
            otherPort.anchor.y -
            bal.innerShift[rootPort.node.id] -
            rootPort.position.y -
            rootPort.anchor.y;
      } else {
        LPort rootPort = bal.hdir == _HDirection.left ? right : left;
        LPort otherPort = bal.hdir == _HDirection.left ? left : right;
        threshold =
            bal.y[bal.root[otherPort.node.id].id]! +
            bal.innerShift[otherPort.node.id] +
            otherPort.position.y +
            otherPort.anchor.y -
            bal.innerShift[rootPort.node.id] -
            rootPort.position.y -
            rootPort.anchor.y;
      }
      bal.su[bal.root[left.node.id].id] = true;
      bal.su[bal.root[right.node.id].id] = true;
      return threshold;
    }
    return invalid;
  }

  void postProcess() {
    while (!postProcessablesQueue.isEmpty) {
      _Postprocessable pp = postProcessablesQueue.removeFirst();
      _Postprocessable pick = pickEdge(pp);
      if (pick.edge == null) {
        continue;
      }
      LEdge edge = pick.edge!;
      bool onlyDummies = bal.od[bal.root[pp.free.id].id];
      if (!onlyDummies && edge.isInLayerEdge) {
        continue;
      }
      bool moved = process(pp);
      if (!moved) {
        postProcessablesStack.add(pp);
      }
    }
    while (!postProcessablesStack.isEmpty) {
      process(postProcessablesStack.removeLast());
    }
  }

  bool process(_Postprocessable pp) {
    assert(pp.edge != null);
    LEdge edge = pp.edge!;
    LPort fix;
    if (edge.source!.node == pp.free) {
      fix = edge.target!;
    } else {
      fix = edge.source!;
    }
    LPort block;
    if (edge.source!.node == pp.free) {
      block = edge.source!;
    } else {
      block = edge.target!;
    }
    double delta = bal.calculateDelta(fix, block);
    if (delta > 0 && delta < double.maxFinite) {
      double availableSpace = bal.checkSpaceAbove(block.node, delta, ni);
      assert(availableSpace.abs() <= 0.0001 || availableSpace >= 0);
      bal.shiftBlock(block.node, -availableSpace);
      return availableSpace > 0;
    } else if (delta < 0 && -delta < double.maxFinite) {
      double availableSpace = bal.checkSpaceBelow(block.node, -delta, ni);
      assert(availableSpace.abs() <= 0.0001 || availableSpace >= 0);
      bal.shiftBlock(block.node, availableSpace);
      return availableSpace > 0;
    }
    return false;
  }
}

class _Postprocessable {
  _Postprocessable(this.free, this.isRoot);
  final LNode free;
  final bool isRoot;
  bool hasEdges = false;
  LEdge? edge;
}

enum _VDirection { up, down }

enum _HDirection { left, right }

double _verticalSpacing(LNode a, LNode b) {
  final property = switch ((a.type, b.type)) {
    (NodeType.normal, NodeType.normal) => bkNodeNodeSpacing,
    (NodeType.normal, NodeType.longEdge) ||
    (NodeType.longEdge, NodeType.normal) => bkNodeEdgeSpacing,
    (NodeType.normal, NodeType.northSouthPort) ||
    (NodeType.northSouthPort, NodeType.normal) => bkNodeEdgeSpacing,
    (NodeType.normal, NodeType.externalPort) ||
    (NodeType.externalPort, NodeType.normal) => bkNodeEdgeSpacing,
    (NodeType.normal, NodeType.label) ||
    (NodeType.label, NodeType.normal) => bkNodeNodeSpacing,
    (NodeType.longEdge, NodeType.longEdge) => bkEdgeEdgeSpacing,
    (NodeType.longEdge, NodeType.northSouthPort) ||
    (NodeType.northSouthPort, NodeType.longEdge) => bkEdgeEdgeSpacing,
    (NodeType.longEdge, NodeType.externalPort) ||
    (NodeType.externalPort, NodeType.longEdge) => bkEdgeEdgeSpacing,
    (NodeType.longEdge, NodeType.label) ||
    (NodeType.label, NodeType.longEdge) => bkNodeEdgeSpacing,
    (NodeType.northSouthPort, NodeType.northSouthPort) => bkEdgeEdgeSpacing,
    (NodeType.northSouthPort, NodeType.externalPort) ||
    (NodeType.externalPort, NodeType.northSouthPort) => bkEdgeEdgeSpacing,
    (NodeType.northSouthPort, NodeType.label) ||
    (NodeType.label, NodeType.northSouthPort) => bkLabelNodeSpacing,
    (NodeType.externalPort, NodeType.externalPort) => bkPortPortSpacing,
    (NodeType.externalPort, NodeType.label) ||
    (NodeType.label, NodeType.externalPort) => bkLabelPortSpacing,
    (NodeType.label, NodeType.label) => bkEdgeEdgeSpacing,
    (NodeType.breakingPoint, NodeType.breakingPoint) => bkEdgeEdgeSpacing,
    (NodeType.breakingPoint, NodeType.normal) ||
    (NodeType.normal, NodeType.breakingPoint) => bkNodeEdgeSpacing,
    (NodeType.breakingPoint, NodeType.label) ||
    (NodeType.label, NodeType.breakingPoint) => bkNodeEdgeSpacing,
    (NodeType.breakingPoint, NodeType.longEdge) ||
    (NodeType.longEdge, NodeType.breakingPoint) => bkNodeEdgeSpacing,
    _ => throw StateError('No ELK spacing for ${a.type} and ${b.type}'),
  };
  final fallback = a.graph.getProperty(property);
  return math.max(
    a.hasProperty(property) ? a.getProperty(property) : fallback,
    b.hasProperty(property) ? b.getProperty(property) : fallback,
  );
}
