// SPDX-License-Identifier: EPL-2.0 OR GPL-3.0-or-later
// Generated from Eclipse Layout Kernel 0.12.2.
part of '../intermediate_labels.dart';

class LabelDummyInserter implements ILayoutProcessor {
  @override
  void process(LGraph layeredGraph) {
    List<LNode> newDummyNodes = [];
    double edgeGap = layeredGraph.getProperty(edgeLabelSpacing);
    double labelLabelSpacing = layeredGraph.getProperty(labelStackSpacing);
    ElkDirection layoutDirection = layeredGraph.getProperty(
      labelLayoutDirection,
    );
    for (final node in layeredGraph.layerlessNodes) {
      for (final edge in node.outgoingEdges) {
        if (edgeNeedsToBeProcessed(edge)) {
          double thickness = retrieveThickness(edge);
          List<LLabel> representedLabels = <LLabel>[];
          LNode dummyNode = createLabelDummy(
            layeredGraph,
            edge,
            thickness,
            representedLabels,
          );
          newDummyNodes.add(dummyNode);
          KVector dummySize = dummyNode.size;
          for (final label in edge.labels.toList()) {
            if (label.getProperty(labelPlacement) ==
                ElkEdgeLabelPlacement.center) {
              if (layoutDirection.vertical) {
                dummySize.x += label.size.x + labelLabelSpacing;
                dummySize.y = math.max(dummySize.y, label.size.y);
              } else {
                dummySize.x = math.max(dummySize.x, label.size.x);
                dummySize.y += label.size.y + labelLabelSpacing;
              }
              representedLabels.add(label);
              edge.labels.remove(label);
            }
          }
          if (layoutDirection.vertical) {
            dummySize.x -= labelLabelSpacing;
            dummySize.y += edgeGap + thickness;
          } else {
            dummySize.y += edgeGap - labelLabelSpacing + thickness;
          }
        }
      }
    }
    layeredGraph.layerlessNodes.addAll(newDummyNodes);
  }

  bool edgeNeedsToBeProcessed(LEdge edge) {
    return edge.source!.node != edge.target!.node &&
        edge.labels.any(
          (l) => l.getProperty(labelPlacement) == ElkEdgeLabelPlacement.center,
        );
  }

  double retrieveThickness(LEdge edge) {
    double thickness = edge.getProperty(labelEdgeThickness);
    if (thickness < 0) {
      thickness = 0;
      edge.setProperty(labelEdgeThickness, thickness);
    }
    return thickness;
  }

  LNode createLabelDummy(
    LGraph layeredGraph,
    LEdge edge,
    double thickness,
    List<LLabel> representedLabels,
  ) {
    LNode dummyNode = LNode(layeredGraph);
    dummyNode.type = NodeType.label;
    dummyNode.setProperty(labelDummyOriginEdge, edge);
    dummyNode.setProperty(_representedLabels, representedLabels);
    dummyNode.setProperty(portConstraints, PortConstraints.fixedPos);
    dummyNode.setProperty(longEdgeSource, edge.source!);
    dummyNode.setProperty(longEdgeTarget, edge.target!);
    LongEdgeSplitter.splitEdge(edge, dummyNode);
    double portPos = _floor(thickness / 2);
    for (final dummyPort in dummyNode.ports) {
      dummyPort.position.y = portPos;
    }
    return dummyNode;
  }
}

class LabelDummyRemover implements ILayoutProcessor {
  @override
  void process(LGraph layeredGraph) {
    double edgeGap = layeredGraph.getProperty(edgeLabelSpacing);
    double labelLabelSpacing = layeredGraph.getProperty(labelStackSpacing);
    ElkDirection layoutDirection = layeredGraph.getProperty(
      labelLayoutDirection,
    );
    for (final layer in layeredGraph.layers) {
      for (final node in layer.nodes.toList()) {
        if (node.type == NodeType.label) {
          LEdge originEdge = node.getProperty(labelDummyOriginEdge)!;
          double thickness = originEdge.getProperty(labelEdgeThickness);
          bool labelsBelowEdge =
              node.getProperty(selectedLabelSide) == LabelSide.below;
          KVector currLabelPos = node.position.clone();
          if (labelsBelowEdge) {
            currLabelPos.y += thickness + edgeGap;
          }
          KVector labelSpace = KVector(
            node.size.x,
            node.size.y + (node.isInlineEdgeLabel ? 0 : -thickness - edgeGap),
          );
          List<LLabel> representedLabels = node.getProperty(
            _representedLabels,
          )!;
          if (layoutDirection.vertical) {
            placeLabelsForVerticalLayout(
              representedLabels,
              currLabelPos,
              labelLabelSpacing,
              labelSpace,
              labelsBelowEdge,
              layoutDirection,
            );
          } else {
            placeLabelsForHorizontalLayout(
              representedLabels,
              currLabelPos,
              labelLabelSpacing,
              labelSpace,
            );
          }
          originEdge.labels.addAll(representedLabels);
          LongEdgeJoiner.joinAt(node, false);
          layer.nodes.remove(node);
          node.layer = null;
        }
      }
    }
  }

  void placeLabelsForHorizontalLayout(
    List<LLabel> labels,
    KVector labelPos,
    double labelSpacing,
    KVector labelSpace,
  ) {
    for (final label in labels) {
      label.position.x = labelPos.x + (labelSpace.x - label.size.x) / 2.0;
      label.position.y = labelPos.y;
      labelPos.y += label.size.y + labelSpacing;
    }
  }

  void placeLabelsForVerticalLayout(
    List<LLabel> labels,
    KVector labelPos,
    double labelSpacing,
    KVector labelSpace,
    bool leftAligned,
    ElkDirection layoutDirection,
  ) {
    bool inline = labels.every((label) => label.getProperty(loopInlineLabel));
    List<LLabel> effectiveLabels = labels;
    if (layoutDirection == ElkDirection.up) {
      effectiveLabels = effectiveLabels.reversed.toList();
    }
    for (final label in effectiveLabels) {
      label.position.x = labelPos.x;
      if (inline) {
        label.position.y = labelPos.y + (labelSpace.y - label.size.y) / 2;
      } else if (leftAligned) {
        label.position.y = labelPos.y;
      } else {
        label.position.y = labelPos.y + labelSpace.y - label.size.y;
      }
      labelPos.x += label.size.x + labelSpacing;
    }
  }
}

class LabelDummySwitcher implements ILayoutProcessor {
  late List<double> layerWidths;
  @override
  void process(LGraph layeredGraph) {
    CenterEdgeLabelPlacementStrategy defaultPlacementStrategy = layeredGraph
        .getProperty(centerLabelStrategy);
    assignIdsToLayers(layeredGraph);
    Map<CenterEdgeLabelPlacementStrategy, List<LabelDummyInfo>>
    labelDummyInfos = gatherLabelDummyInfos(
      layeredGraph,
      defaultPlacementStrategy,
    );
    layerWidths = List.filled(layeredGraph.layers.length, 0);
    for (final strategy in CenterEdgeLabelPlacementStrategy.values) {
      if (strategy.usesLabelSizeInformation() &&
          !labelDummyInfos[strategy]!.isEmpty) {
        calculateLayerWidths(layeredGraph);
        break;
      }
    }
    for (final strategy in CenterEdgeLabelPlacementStrategy.values) {
      if (!strategy.usesLabelSizeInformation()) {
        processStrategy(labelDummyInfos[strategy]!);
      }
    }
    for (final strategy in CenterEdgeLabelPlacementStrategy.values) {
      if (strategy.usesLabelSizeInformation()) {
        processStrategy(labelDummyInfos[strategy]!);
      }
    }
  }

  void assignIdsToLayers(LGraph layeredGraph) {
    int layerIndex = 0;
    for (final layer in layeredGraph.layers) {
      layer.id = layerIndex;
      layerIndex++;
    }
  }

  Map<CenterEdgeLabelPlacementStrategy, List<LabelDummyInfo>>
  gatherLabelDummyInfos(
    LGraph layeredGraph,
    CenterEdgeLabelPlacementStrategy defaultPlacementStrategy,
  ) {
    Map<CenterEdgeLabelPlacementStrategy, List<LabelDummyInfo>> infos = {};
    for (final strategy in CenterEdgeLabelPlacementStrategy.values) {
      infos[strategy] = [];
    }
    layeredGraph.layers
        .expand((layer) => layer.nodes)
        .where((node) => node.type == NodeType.label)
        .map(
          (labelDummy) => LabelDummyInfo(labelDummy, defaultPlacementStrategy),
        )
        .forEach(
          (dummyInfo) => infos[dummyInfo.placementStrategy]!.add(dummyInfo),
        );
    return infos;
  }

  void calculateLayerWidths(LGraph layeredGraph) {
    assert(layerWidths.length == layeredGraph.layers.length);
    for (final layer in layeredGraph.layers) {
      layerWidths[layer.id] = _maxNormalWidth(layer);
    }
  }

  void processStrategy(List<LabelDummyInfo> labelDummyInfos) {
    if (labelDummyInfos.isEmpty) {
      return;
    }
    if (labelDummyInfos[0].placementStrategy ==
        CenterEdgeLabelPlacementStrategy.spaceEfficientLayer) {
      computeSpaceEfficientAssignment(labelDummyInfos);
    } else {
      for (final labelDummyInfo in labelDummyInfos) {
        switch (labelDummyInfo.placementStrategy) {
          case CenterEdgeLabelPlacementStrategy.spaceEfficientLayer:
            break;
          case CenterEdgeLabelPlacementStrategy.centerLayer:
            assignLayer(
              labelDummyInfo,
              findCenterLayerTargetId(labelDummyInfo),
            );
            break;
          case CenterEdgeLabelPlacementStrategy.medianLayer:
            assignLayer(
              labelDummyInfo,
              findMedianLayerTargetId(labelDummyInfo),
            );
            break;
          case CenterEdgeLabelPlacementStrategy.widestLayer:
            assignLayer(
              labelDummyInfo,
              findWidestLayerTargetId(labelDummyInfo),
            );
            break;
          case CenterEdgeLabelPlacementStrategy.headLayer:
            setEndLayerNodeAlignment(labelDummyInfo);
            assignLayer(
              labelDummyInfo,
              findEndLayerTargetId(labelDummyInfo, true),
            );
            break;
          case CenterEdgeLabelPlacementStrategy.tailLayer:
            setEndLayerNodeAlignment(labelDummyInfo);
            assignLayer(
              labelDummyInfo,
              findEndLayerTargetId(labelDummyInfo, false),
            );
            break;
        }
        updateLongEdgeSourceLabelDummyInfo(labelDummyInfo);
      }
    }
  }

  int findWidestLayerTargetId(LabelDummyInfo labelDummyInfo) {
    int widestLayerIndex = labelDummyInfo.leftmostLayerId;
    for (
      int index = widestLayerIndex + 1;
      index <= labelDummyInfo.rightmostLayerId;
      index++
    ) {
      if (layerWidths[index] > layerWidths[widestLayerIndex]) {
        widestLayerIndex = index;
      }
    }
    return widestLayerIndex;
  }

  int findCenterLayerTargetId(LabelDummyInfo labelDummyInfo) {
    List<double> layerWidthSums = computeLayerWidthSums(labelDummyInfo);
    double threshold = layerWidthSums[layerWidthSums.length - 1] / 2;
    for (int i = 0; i < layerWidthSums.length; i++) {
      if (layerWidthSums[i] >= threshold) {
        return labelDummyInfo.leftmostLayerId + i;
      }
    }
    assert(false);
    return labelDummyInfo.leftmostLayerId +
        labelDummyInfo.leftLongEdgeDummies.length;
  }

  List<double> computeLayerWidthSums(LabelDummyInfo labelDummyInfo) {
    LGraph lgraph = labelDummyInfo.labelDummy.graph;
    double edgeNodeSpacing = lgraph.getProperty(labelEdgeNodeBetween) * 2;
    double nodeNodeSpacing = lgraph.getProperty(labelNodeNodeBetween);
    double minSpaceBetweenLayers = math.max(edgeNodeSpacing, nodeNodeSpacing);
    List<double> layerWidthSums = List.filled(
      labelDummyInfo.totalDummyCount(),
      0,
    );
    double currentWidthSum = -minSpaceBetweenLayers;
    int currentIndex = 0;
    for (final leftDummy in labelDummyInfo.leftLongEdgeDummies) {
      currentWidthSum +=
          layerWidths[leftDummy.layer!.id] + minSpaceBetweenLayers;
      layerWidthSums[currentIndex++] = currentWidthSum;
    }
    currentWidthSum +=
        layerWidths[labelDummyInfo.labelDummy.layer!.id] +
        minSpaceBetweenLayers;
    layerWidthSums[currentIndex++] = currentWidthSum;
    for (final rightDummy in labelDummyInfo.rightLongEdgeDummies) {
      currentWidthSum +=
          layerWidths[rightDummy.layer!.id] + minSpaceBetweenLayers;
      layerWidthSums[currentIndex++] = currentWidthSum;
    }
    return layerWidthSums;
  }

  int findMedianLayerTargetId(LabelDummyInfo labelDummyInfo) {
    int layers = labelDummyInfo.totalDummyCount();
    int lowerMedian = (layers - 1) ~/ 2;
    return labelDummyInfo.leftmostLayerId + lowerMedian;
  }

  int findEndLayerTargetId(LabelDummyInfo labelDummyInfo, bool headLayer) {
    bool reversed = isPartOfReversedEdge(labelDummyInfo);
    if ((headLayer && !reversed) || (!headLayer && reversed)) {
      return labelDummyInfo.rightmostLayerId;
    } else {
      return labelDummyInfo.leftmostLayerId;
    }
  }

  void setEndLayerNodeAlignment(LabelDummyInfo labelDummyInfo) {
    assert(
      labelDummyInfo.placementStrategy ==
              CenterEdgeLabelPlacementStrategy.headLayer ||
          labelDummyInfo.placementStrategy ==
              CenterEdgeLabelPlacementStrategy.tailLayer,
    );
    bool isHeadLabel =
        labelDummyInfo.placementStrategy ==
        CenterEdgeLabelPlacementStrategy.headLayer;
    bool reversed = isPartOfReversedEdge(labelDummyInfo);
    if ((isHeadLabel && !reversed) || (!isHeadLabel && reversed)) {
      labelDummyInfo.labelDummy.setProperty(labelAlignment, 2);
    } else {
      labelDummyInfo.labelDummy.setProperty(labelAlignment, 1);
    }
  }

  bool isPartOfReversedEdge(LabelDummyInfo labelDummyInfo) {
    assert(labelDummyInfo.labelDummy.type == NodeType.label);
    assert(labelDummyInfo.labelDummy.incomingEdges.isNotEmpty);
    assert(labelDummyInfo.labelDummy.outgoingEdges.isNotEmpty);
    LEdge incoming = labelDummyInfo.labelDummy.incomingEdges.first;
    LEdge outgoing = labelDummyInfo.labelDummy.outgoingEdges.first;
    return incoming.reversed || outgoing.reversed;
  }

  void computeSpaceEfficientAssignment(List<LabelDummyInfo> labelDummyInfos) {
    List<LabelDummyInfo> nonTrivialLabels = performTrivialAssignments(
      labelDummyInfos,
    );
    if (nonTrivialLabels.isEmpty) {
      return;
    }
    _stableSort(
      nonTrivialLabels,
      (info1, info2) =>
          _compare(info2.labelDummy.size.x, info1.labelDummy.size.x),
    );
    int labelCount = nonTrivialLabels.length;
    for (int labelIndex = 0; labelIndex < labelCount; labelIndex++) {
      assignLayer(
        nonTrivialLabels[labelIndex],
        findPotentiallyWidestLayer(nonTrivialLabels, labelIndex),
      );
    }
  }

  List<LabelDummyInfo> performTrivialAssignments(
    List<LabelDummyInfo> labelDummyInfos,
  ) {
    List<LabelDummyInfo> remainingLabels = [];
    for (final labelDummyInfo in labelDummyInfos) {
      if (labelDummyInfo.leftmostLayerId == labelDummyInfo.rightmostLayerId) {
        assignLayer(labelDummyInfo, labelDummyInfo.leftmostLayerId);
      } else if (!assignToWiderLayer(labelDummyInfo)) {
        remainingLabels.add(labelDummyInfo);
      }
    }
    return remainingLabels;
  }

  bool assignToWiderLayer(LabelDummyInfo labelDummyInfo) {
    double dummyWidth = labelDummyInfo.labelDummy.size.x;
    List<Layer> validLayers = labelDummyInfo.labelDummy.graph.layers.sublist(
      labelDummyInfo.leftmostLayerId,
      labelDummyInfo.rightmostLayerId + 1,
    );
    for (final layer in validLayers) {
      if (layer.size.x >= dummyWidth) {
        assignLayer(labelDummyInfo, layer.id);
        return true;
      }
    }
    return false;
  }

  int findPotentiallyWidestLayer(
    List<LabelDummyInfo> labelDummyInfos,
    int labelIndex,
  ) {
    assert(labelIndex >= 0 && labelIndex < labelDummyInfos.length);
    int labelCount = labelDummyInfos.length;
    LabelDummyInfo labelDummyInfo = labelDummyInfos[labelIndex];
    double labelDummyWidth = labelDummyInfo.labelDummy.size.x;
    int widestLayerIndex = labelDummyInfo.leftmostLayerId;
    double widestLayerWidth = 0;
    for (
      int layer = labelDummyInfo.leftmostLayerId;
      layer <= labelDummyInfo.rightmostLayerId;
      layer++
    ) {
      if (labelDummyWidth <= layerWidths[layer]) {
        return layer;
      }
      double potentialWidth = layerWidths[layer];
      LabelDummyInfo? largestUnassignedLabel;
      for (int label = labelIndex + 1; label < labelCount; label++) {
        LabelDummyInfo currLabelInfo = labelDummyInfos[label];
        if (currLabelInfo.leftmostLayerId <= layer &&
            currLabelInfo.rightmostLayerId >= layer) {
          largestUnassignedLabel = currLabelInfo;
        }
      }
      if (largestUnassignedLabel != null) {
        potentialWidth = math.max(
          potentialWidth,
          largestUnassignedLabel.labelDummy.size.x,
        );
      }
      if (potentialWidth > widestLayerWidth) {
        widestLayerIndex = layer;
        widestLayerWidth = potentialWidth;
      }
    }
    return widestLayerIndex;
  }

  void assignLayer(LabelDummyInfo labelDummyInfo, int targetLayerIndex) {
    assert(targetLayerIndex < labelDummyInfo.labelDummy.graph.layers.length);
    if (targetLayerIndex !=
        labelDummyInfo.leftmostLayerId +
            labelDummyInfo.leftLongEdgeDummies.length) {
      swapNodes(
        labelDummyInfo.labelDummy,
        labelDummyInfo.ithDummyNode(
          targetLayerIndex - labelDummyInfo.leftmostLayerId,
        ),
      );
    }
    int newLayerId = labelDummyInfo.labelDummy.layer!.id;
    layerWidths[newLayerId] = math.max(
      layerWidths[newLayerId],
      labelDummyInfo.labelDummy.size.x,
    );
    for (final label in labelDummyInfo.labelDummy.getProperty(
      _representedLabels,
    )!) {
      label.setProperty(includeLabel, true);
    }
  }

  void swapNodes(LNode labelDummy, LNode longEdgeDummy) {
    Layer layer1 = labelDummy.layer!;
    Layer layer2 = longEdgeDummy.layer!;
    int dummy1LayerPosition = layer1.nodes.indexOf(labelDummy);
    int dummy2LayerPosition = layer2.nodes.indexOf(longEdgeDummy);
    LPort inputPort1 = labelDummy.ports.firstWhere(
      (p) => p.incomingEdges.isNotEmpty,
    );
    LPort outputPort1 = labelDummy.ports.firstWhere(
      (p) => p.outgoingEdges.isNotEmpty,
    );
    LPort inputPort2 = longEdgeDummy.ports.firstWhere(
      (p) => p.incomingEdges.isNotEmpty,
    );
    LPort outputPort2 = longEdgeDummy.ports.firstWhere(
      (p) => p.outgoingEdges.isNotEmpty,
    );
    List<LEdge> incomingEdges1 = inputPort1.incomingEdges.toList();
    List<LEdge> outgoingEdges1 = outputPort1.outgoingEdges.toList();
    List<LEdge> incomingEdges2 = inputPort2.incomingEdges.toList();
    List<LEdge> outgoingEdges2 = outputPort2.outgoingEdges.toList();
    _moveTo(labelDummy, dummy2LayerPosition, layer2);
    for (final edge in incomingEdges2) {
      edge.target = inputPort1;
    }
    for (final edge in outgoingEdges2) {
      edge.source = outputPort1;
    }
    _moveTo(longEdgeDummy, dummy1LayerPosition, layer1);
    for (final edge in incomingEdges1) {
      edge.target = inputPort2;
    }
    for (final edge in outgoingEdges1) {
      edge.source = outputPort2;
    }
  }

  void updateLongEdgeSourceLabelDummyInfo(LabelDummyInfo labelDummyInfo) {
    doUpdateLongEdgeLabelDummyInfo(
      labelDummyInfo.labelDummy,
      (node) => node.incomingEdges.first.source!.node,
      true,
    );
  }

  void doUpdateLongEdgeLabelDummyInfo(
    LNode labelDummy,
    LNode Function(LNode) nextElement,
    bool value,
  ) {
    LNode longEdgeDummy = nextElement.call(labelDummy);
    while (longEdgeDummy.type == NodeType.longEdge) {
      longEdgeDummy.setProperty(longEdgeBeforeLabelDummy, value);
      longEdgeDummy = nextElement.call(longEdgeDummy);
    }
  }
}

class LabelDummyInfo {
  final LNode labelDummy;
  late CenterEdgeLabelPlacementStrategy placementStrategy;
  var leftLongEdgeDummies = <LNode>[], rightLongEdgeDummies = <LNode>[];
  late int leftmostLayerId, rightmostLayerId;
  LabelDummyInfo(
    this.labelDummy,
    CenterEdgeLabelPlacementStrategy defaultPlacementStrategy,
  ) {
    this.placementStrategy = defaultPlacementStrategy;
    gatherLeftLongEdgeDummies();
    gatherRightLongEdgeDummies();
    if (leftLongEdgeDummies.isEmpty) {
      leftmostLayerId = labelDummy.layer!.id;
    } else {
      leftmostLayerId = leftLongEdgeDummies[0].layer!.id;
    }
    if (rightLongEdgeDummies.isEmpty) {
      rightmostLayerId = labelDummy.layer!.id;
    } else {
      rightmostLayerId =
          rightLongEdgeDummies[rightLongEdgeDummies.length - 1].layer!.id;
    }
    for (final label in labelDummy.getProperty(_representedLabels)!) {
      if (label.hasProperty(centerLabelStrategy)) {
        placementStrategy = label.getProperty(centerLabelStrategy);
        break;
      }
    }
  }
  void gatherLeftLongEdgeDummies() {
    LNode source = labelDummy;
    do {
      source = source.incomingEdges.first.source!.node;
      if (source.type == NodeType.longEdge) {
        leftLongEdgeDummies.add(source);
      }
    } while (source.type == NodeType.longEdge);
    leftLongEdgeDummies = leftLongEdgeDummies.reversed.toList();
  }

  void gatherRightLongEdgeDummies() {
    LNode target = labelDummy;
    do {
      target = target.outgoingEdges.first.target!.node;
      if (target.type == NodeType.longEdge) {
        rightLongEdgeDummies.add(target);
      }
    } while (target.type == NodeType.longEdge);
  }

  int totalDummyCount() {
    return rightmostLayerId - leftmostLayerId + 1;
  }

  LNode ithDummyNode(int i) {
    if (i < leftLongEdgeDummies.length) {
      return leftLongEdgeDummies[i];
    } else if (i == leftLongEdgeDummies.length) {
      return labelDummy;
    } else {
      return rightLongEdgeDummies[i - leftLongEdgeDummies.length - 1];
    }
  }
}

class LabelSideSelector implements ILayoutProcessor {
  @override
  void process(LGraph layeredGraph) {
    EdgeLabelSideSelection mode = layeredGraph.getProperty(labelSideSelection);
    switch (mode) {
      case EdgeLabelSideSelection.alwaysUp:
        sameSide(layeredGraph, LabelSide.above);
        break;
      case EdgeLabelSideSelection.alwaysDown:
        sameSide(layeredGraph, LabelSide.below);
        break;
      case EdgeLabelSideSelection.directionUp:
        basedOnDirection(layeredGraph, LabelSide.above);
        break;
      case EdgeLabelSideSelection.directionDown:
        basedOnDirection(layeredGraph, LabelSide.below);
        break;
      case EdgeLabelSideSelection.smartUp:
        smart(layeredGraph, LabelSide.above);
        break;
      case EdgeLabelSideSelection.smartDown:
        smart(layeredGraph, LabelSide.below);
        break;
    }
  }

  void sameSide(LGraph graph, LabelSide labelSide) {
    for (final layer in graph.layers) {
      for (final node in layer.nodes) {
        if (node.type == NodeType.label) {
          applyLabelSide(node, labelSide);
        }
        for (final edge in node.outgoingEdges) {
          applyEdgeSide(edge, labelSide);
        }
      }
    }
  }

  void basedOnDirection(LGraph graph, LabelSide sideForRightwardEdges) {
    for (final layer in graph.layers) {
      for (final node in layer.nodes) {
        if (node.type == NodeType.label) {
          LabelSide side = nodePointsRight(node)
              ? sideForRightwardEdges
              : sideForRightwardEdges.opposite;
          applyLabelSide(node, side);
        }
        for (final edge in node.outgoingEdges) {
          LabelSide side = doesEdgePointRight(edge)
              ? sideForRightwardEdges
              : sideForRightwardEdges.opposite;
          applyEdgeSide(edge, side);
        }
      }
    }
  }

  void smart(LGraph graph, LabelSide defaultSide) {
    Queue<LNode> dummyNodeQueue = Queue();
    for (final layer in graph.layers) {
      bool topGroup = true;
      int labelDummiesInQueue = 0;
      for (final node in layer.nodes) {
        switch (node.type) {
          case NodeType.label:
            labelDummiesInQueue++;
            continue addDummy;
          addDummy:
          case NodeType.longEdge:
            dummyNodeQueue.add(node);
            break;
          case NodeType.normal:
            smartForRegularNode(node, defaultSide);
            continue checkQueue;
          checkQueue:
          default:
            if (!dummyNodeQueue.isEmpty) {
              smartForConsecutiveDummyNodeRun(
                dummyNodeQueue,
                labelDummiesInQueue,
                topGroup,
                false,
                defaultSide,
              );
            }
            topGroup = false;
            labelDummiesInQueue = 0;
        }
      }
      if (!dummyNodeQueue.isEmpty) {
        smartForConsecutiveDummyNodeRun(
          dummyNodeQueue,
          labelDummiesInQueue,
          topGroup,
          true,
          defaultSide,
        );
      }
    }
  }

  void smartForConsecutiveDummyNodeRun(
    Queue<LNode> dummyNodes,
    int labelDummyCount,
    bool topGroup,
    bool bottomGroup,
    LabelSide defaultSide,
  ) {
    assert(!dummyNodes.isEmpty);
    if (topGroup &&
        (!bottomGroup || dummyNodes.length > 1) &&
        labelDummyCount == 1 &&
        dummyNodes.first.type == NodeType.label) {
      applyLabelSide(dummyNodes.first, LabelSide.above);
    } else if (bottomGroup &&
        (!topGroup || dummyNodes.length > 1) &&
        labelDummyCount == 1 &&
        dummyNodes.last.type == NodeType.label) {
      applyLabelSide(dummyNodes.last, LabelSide.below);
    } else if (dummyNodes.length == 2) {
      applyLabelSide(dummyNodes.removeFirst(), LabelSide.above);
      applyLabelSide(dummyNodes.removeFirst(), LabelSide.below);
    } else {
      applyForDummyNodeRunWithSimpleLoops(
        dummyNodes,
        labelDummyCount,
        defaultSide,
      );
    }
    dummyNodes.clear();
  }

  void applyForDummyNodeRunWithSimpleLoops(
    Iterable<LNode> dummyNodes,
    int labelDummyCount,
    LabelSide defaultSide,
  ) {
    List<LNode> labelDummyRun = <LNode>[];
    LNode? prevLongEdgeSource = null;
    LNode? prevLongEdgeTarget = null;
    for (final currentDummy in dummyNodes) {
      assert(
        currentDummy.type == NodeType.label ||
            currentDummy.type == NodeType.longEdge,
      );
      LNode? currLongEdgeSource = getLongEdgeEndNode(currentDummy, true);
      LNode? currLongEdgeTarget = getLongEdgeEndNode(currentDummy, false);
      if (prevLongEdgeSource != currLongEdgeSource ||
          prevLongEdgeTarget != currLongEdgeTarget) {
        applyLabelSidesToLabelDummyRun(labelDummyRun, defaultSide);
        prevLongEdgeSource = currLongEdgeSource;
        prevLongEdgeTarget = currLongEdgeTarget;
      }
      labelDummyRun.add(currentDummy);
    }
    applyLabelSidesToLabelDummyRun(labelDummyRun, defaultSide);
  }

  LNode? getLongEdgeEndNode(LNode labelDummy, bool source) {
    final endPort = labelDummy.getProperty(
      source ? longEdgeSource : longEdgeTarget,
    );
    return endPort == null ? null : endPort.node;
  }

  void applyLabelSidesToLabelDummyRun(
    List<LNode> labelDummyRun,
    LabelSide defaultSide,
  ) {
    if (!labelDummyRun.isEmpty) {
      if (labelDummyRun.length == 2) {
        applyLabelSide(labelDummyRun[0], LabelSide.above);
        applyLabelSide(labelDummyRun[1], LabelSide.below);
      } else {
        for (final dummyNode in labelDummyRun) {
          applyLabelSide(dummyNode, defaultSide);
        }
      }
      labelDummyRun.clear();
    }
  }

  void smartForRegularNode(LNode node, LabelSide defaultSide) {
    Queue<List<LLabel>> endLabelQueue = Queue();
    PortSide? currentPortSide;
    for (final port in node.ports) {
      if (port.side != currentPortSide) {
        if (!endLabelQueue.isEmpty) {
          smartForRegularNodePortEndLabels(
            endLabelQueue,
            currentPortSide!,
            defaultSide,
          );
        }
        endLabelQueue.clear();
        currentPortSide = port.side;
      }
      final portEndLabels = gatherEndLabels(port);
      if (portEndLabels != null) {
        endLabelQueue.add(portEndLabels);
      }
    }
    if (!endLabelQueue.isEmpty) {
      smartForRegularNodePortEndLabels(
        endLabelQueue,
        currentPortSide!,
        defaultSide,
      );
    }
  }

  void smartForRegularNodePortEndLabels(
    Queue<List<LLabel>> endLabelQueue,
    PortSide portSide,
    LabelSide defaultSide,
  ) {
    assert(!endLabelQueue.isEmpty);
    if (endLabelQueue.length == 2) {
      if (portSide == PortSide.north || portSide == PortSide.east) {
        applyLabelListSide(endLabelQueue.removeFirst(), LabelSide.above);
        applyLabelListSide(endLabelQueue.removeFirst(), LabelSide.below);
      } else {
        applyLabelListSide(endLabelQueue.removeFirst(), LabelSide.below);
        applyLabelListSide(endLabelQueue.removeFirst(), LabelSide.above);
      }
    } else {
      for (final labelList in endLabelQueue) {
        applyLabelListSide(labelList, defaultSide);
      }
    }
  }

  void applyLabelSide(LNode labelDummy, LabelSide side) {
    if (labelDummy.type == NodeType.label) {
      LabelSide effectiveSide = labelDummy.isInlineEdgeLabel
          ? LabelSide.inline
          : side;
      labelDummy.setProperty(selectedLabelSide, effectiveSide);
      if (effectiveSide != LabelSide.below) {
        LEdge originEdge = labelDummy.getProperty(labelDummyOriginEdge)!;
        double thickness = originEdge.getProperty(labelEdgeThickness);
        double portPos = 0;
        if (effectiveSide == LabelSide.above) {
          portPos = labelDummy.size.y - _ceil(thickness / 2);
        } else if (effectiveSide == LabelSide.inline) {
          portPos =
              _ceil(
                (labelDummy.size.y -
                    labelDummy.graph.getProperty(edgeLabelSpacing) -
                    thickness),
              ) /
              2.0;
          labelDummy.size.y -= labelDummy.graph.getProperty(edgeLabelSpacing);
          labelDummy.size.y -= thickness;
        }
        for (final port in labelDummy.ports) {
          port.position.y = portPos;
        }
      }
    }
  }

  void applyEdgeSide(LEdge edge, LabelSide side) {
    for (final label in edge.labels) {
      label.setProperty(selectedLabelSide, side);
    }
  }

  void applyLabelListSide(List<LLabel> labels, LabelSide side) {
    for (final label in labels) {
      label.setProperty(selectedLabelSide, side);
    }
  }

  bool doesEdgePointRight(LEdge edge) {
    return !edge.reversed;
  }

  bool nodePointsRight(LNode labelDummy) {
    assert(labelDummy.type == NodeType.label);
    assert(labelDummy.incomingEdges.isNotEmpty);
    assert(labelDummy.outgoingEdges.isNotEmpty);
    LEdge incoming = labelDummy.incomingEdges.first;
    LEdge outgoing = labelDummy.outgoingEdges.first;
    return doesEdgePointRight(incoming) || doesEdgePointRight(outgoing);
  }
}
