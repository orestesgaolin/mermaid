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
// Generated from ELK 0.12.2 hierarchical port constraint and routing processors.
import 'dart:math' as math;
import '../lgraph.dart';
import '../phase.dart';
import '../property.dart';
import '../intermediate_ports.dart' show extPortSide, PortConstraints;
import '../intermediate_sizing.dart'
    show spacingPortPort, portRatioOrPosition, InnermostNodeMarginCalculator;
import '../p4_bk_node_placer.dart' show bkNodeNodeSpacing, bkEdgeEdgeSpacing;
import '../p5_orthogonal_routing.dart' show routeHierarchyChannel;
import 'forster_constraint_resolver.dart' show inLayerSuccessors;
import 'hierarchy_ports.dart';
import 'sweep_hierarchy.dart' show sweepOrigin;

const hierarchyExternalPortSize = Property<KVector?>(
  'hierarchy.externalPortSize',
);
const hierarchyReplacedDummies = Property<List<LNode>>(
  'hierarchy.replacedDummies',
  [],
);
const hierarchyReplacedDummy = Property<LNode?>('hierarchy.replacedDummy');
const _alignment = Property<int>('p5.alignment', 0);
const hierarchyIncludePortLabels = Property<bool>(
  'hierarchy.includePortLabels',
  false,
);
const hierarchyInsidePortLabels = Property<bool>(
  'hierarchy.insidePortLabels',
  false,
);
const hierarchyOutsidePortLabels = Property<bool>(
  'hierarchy.outsidePortLabels',
  false,
);
const hierarchyPortLabelHorizontal = Property<double>(
  'hierarchy.portLabelHorizontal',
  1,
);
const hierarchyPortLabelVertical = Property<double>(
  'hierarchy.portLabelVertical',
  1,
);
const hierarchyLabelLabelSpacing = Property<double>(
  'hierarchy.labelLabelSpacing',
  3,
);
void _addSuccessor(LNode node, LNode next) {
  node.setProperty(inLayerSuccessors, [
    ...?node.getProperty(inLayerSuccessors),
    next,
  ]);
}

void _setLayer(LNode node, Layer? layer) {
  node.layer?.nodes.remove(node);
  node.layer = layer;
  layer?.nodes.add(node);
}

void _stableSort(List<LNode> nodes, int Function(LNode, LNode) compare) {
  final original = {for (int i = 0; i < nodes.length; i++) nodes[i]: i};
  nodes.sort((a, b) {
    final value = compare(a, b);
    return value != 0 ? value : original[a]!.compareTo(original[b]!);
  });
}

class HierarchicalPortConstraintProcessor implements ILayoutProcessor {
  int compare(LNode node1, LNode node2) {
    NodeType nodeType1 = node1.type;
    double nodePos1 = node1.getProperty(portRatioOrPosition);
    NodeType nodeType2 = node2.type;
    double nodePos2 = node2.getProperty(portRatioOrPosition);
    if (nodeType2 != NodeType.externalPort) {
      return -1;
    } else if (nodeType1 != NodeType.externalPort) {
      return 1;
    } else {
      if (nodePos1 == nodePos2) {
        return 0;
      } else {
        return nodePos1 < nodePos2 ? -1 : 1;
      }
    }
  }

  @override
  void process(LGraph layeredGraph) {
    _eastWest(layeredGraph);
    processNorthernAndSouthernPortDummies(layeredGraph);
  }

  void _eastWest(LGraph layeredGraph) {
    if (!layeredGraph.getProperty(portConstraintsKey).isOrderFixed) {
      return;
    }
    List<Layer> layers = layeredGraph.layers;
    _eastWestLayer(layers.first);
    _eastWestLayer(layers.last);
  }

  void _eastWestLayer(Layer layer) {
    List<LNode> nodes = List.of(layer.nodes);
    _stableSort(nodes, compare);
    LNode? lastHierarchicalDummy;
    for (final node in nodes) {
      if (node.type != NodeType.externalPort) {
        break;
      }
      PortSide externalPortSide = node.getProperty(extPortSide);
      if (externalPortSide != PortSide.west &&
          externalPortSide != PortSide.east) {
        continue;
      }
      if (lastHierarchicalDummy != null) {
        _addSuccessor(lastHierarchicalDummy, node);
      }
      lastHierarchicalDummy = node;
    }
  }

  void processNorthernAndSouthernPortDummies(LGraph layeredGraph) {
    PortConstraints portConstraints = layeredGraph.getProperty(
      portConstraintsKey,
    );
    if (!portConstraints.isSideFixed) {
      return;
    }
    List<Layer> layers = layeredGraph.layers;
    int layerCount = layers.length;
    final extPortToDummyNodeMap = <Map<LPort?, LNode>>[];
    final newDummyNodes = <List<LNode>>[];
    extPortToDummyNodeMap.add({});
    extPortToDummyNodeMap.add({});
    newDummyNodes.add([]);
    newDummyNodes.add([]);
    List<LNode> originalExternalPortDummies = [];
    for (int currLayerIdx = 0; currLayerIdx < layerCount; currLayerIdx++) {
      Layer currentLayer = layers[currLayerIdx];
      Map<LPort?, LNode> prevExtPortToDummyNodesMap =
          extPortToDummyNodeMap[currLayerIdx];
      Map<LPort?, LNode> nextExtPortToDummyNodesMap = {};
      extPortToDummyNodeMap.add(nextExtPortToDummyNodesMap);
      List<LNode> prevNewDummyNodes = newDummyNodes[currLayerIdx];
      List<LNode> nextNewDummyNodes = [];
      newDummyNodes.add(nextNewDummyNodes);
      for (final currentNode in currentLayer.nodes) {
        if (isNorthernOrSouthernDummy(currentNode)) {
          originalExternalPortDummies.add(currentNode);
          continue;
        }
        for (final edge in currentNode.incomingEdges) {
          LNode sourceNode = edge.source!.node;
          if (!isNorthernOrSouthernDummy(sourceNode)) {
            continue;
          }
          var prevLayerDummy =
              prevExtPortToDummyNodesMap[sourceNode.getProperty(sweepOrigin)];
          if (prevLayerDummy == null) {
            prevLayerDummy = createDummy(layeredGraph, sourceNode);
            prevExtPortToDummyNodesMap[sourceNode.getProperty(sweepOrigin)] =
                prevLayerDummy;
            prevNewDummyNodes.add(prevLayerDummy);
          }
          edge.source = prevLayerDummy.ports[1];
        }
        for (final edge in currentNode.outgoingEdges) {
          LNode targetNode = edge.target!.node;
          if (!isNorthernOrSouthernDummy(targetNode)) {
            continue;
          }
          var nextLayerDummy =
              nextExtPortToDummyNodesMap[targetNode.getProperty(sweepOrigin)];
          if (nextLayerDummy == null) {
            nextLayerDummy = createDummy(layeredGraph, targetNode);
            nextExtPortToDummyNodesMap[targetNode.getProperty(sweepOrigin)] =
                nextLayerDummy;
            nextNewDummyNodes.add(nextLayerDummy);
          }
          edge.target = nextLayerDummy.ports[0];
        }
      }
    }
    for (int i = 0; i < newDummyNodes.length; i++) {
      List<LNode> nodeList = newDummyNodes[i];
      if (nodeList.isEmpty) {
        continue;
      }
      late Layer layer;
      if (i == 0) {
        layer = Layer(layeredGraph);
        layers.insert(0, layer);
      } else if (i == extPortToDummyNodeMap.length - 1) {
        layer = Layer(layeredGraph);
        layers.add(layer);
      } else {
        layer = layers[i - 1];
      }
      for (final dummy in nodeList) {
        _setLayer(dummy, layer);
      }
    }
    for (final originalDummy in originalExternalPortDummies) {
      _setLayer(originalDummy, null);
    }
    layeredGraph.setProperty(
      hierarchyReplacedDummies,
      originalExternalPortDummies,
    );
  }

  bool isNorthernOrSouthernDummy(LNode node) {
    NodeType nodeType = node.type;
    if (nodeType == NodeType.externalPort) {
      PortSide portSide = node.getProperty(extPortSide);
      return portSide == PortSide.north || portSide == PortSide.south;
    }
    return false;
  }

  LNode createDummy(LGraph layeredGraph, LNode originalDummy) {
    LNode newDummy = LNode(layeredGraph);
    newDummy.copyPropertiesFrom(originalDummy);
    newDummy.setProperty(hierarchyReplacedDummy, originalDummy);
    newDummy.setProperty(portConstraintsKey, PortConstraints.fixedPos);
    newDummy.setProperty(_alignment, 3);
    newDummy.type = NodeType.externalPort;
    LPort inputPort = LPort(newDummy);
    newDummy.ports.add(inputPort);
    inputPort.side = PortSide.west;
    LPort outputPort = LPort(newDummy);
    newDummy.ports.add(outputPort);
    outputPort.side = PortSide.east;
    return newDummy;
  }
}

class HierarchicalPortOrthogonalEdgeRouter implements ILayoutProcessor {
  double northernExtPortEdgeRoutingHeight = 0;
  @override
  void process(LGraph layeredGraph) {
    northernExtPortEdgeRoutingHeight = 0.0;
    List<LNode> northSouthDummies = restoreNorthSouthDummies(layeredGraph);
    setNorthSouthDummyCoordinates(layeredGraph, northSouthDummies);
    routeEdges(layeredGraph, northSouthDummies);
    removeTemporaryNorthSouthDummies(layeredGraph);
    fixCoordinates(layeredGraph);
    correctSlantedEdgeSegments(layeredGraph);
  }

  List<LNode> restoreNorthSouthDummies(LGraph layeredGraph) {
    final restoredDummies = <LNode>[];
    if (!layeredGraph.hasProperty(hierarchyReplacedDummies)) {
      return restoredDummies;
    }
    for (final dummy in layeredGraph.getProperty(hierarchyReplacedDummies)) {
      restoreDummy(dummy, layeredGraph);
      restoredDummies.add(dummy);
    }
    for (final layer in layeredGraph.layers) {
      for (final node in layer.nodes) {
        if (node.type != NodeType.externalPort) {
          continue;
        }
        final replacedDummy = node.getProperty(hierarchyReplacedDummy);
        if (replacedDummy != null) {
          assert(replacedDummy.type == NodeType.externalPort);
          connectNodeToDummy(layeredGraph, node, replacedDummy);
        }
      }
    }
    for (final dummy in restoredDummies) {
      _setLayer(dummy, layeredGraph.layers.last);
    }
    return restoredDummies;
  }

  void restoreDummy(LNode dummy, LGraph graph) {
    PortSide portSide = dummy.getProperty(extPortSide);
    LPort dummyPort = dummy.ports.first;
    if (portSide == PortSide.north) {
      dummyPort.side = PortSide.south;
    } else if (portSide == PortSide.south) {
      dummyPort.side = PortSide.north;
    }
    if (graph.getProperty(hierarchyIncludePortLabels)) {
      double portLabelSpacingHorizontal = dummy.getProperty(
        hierarchyPortLabelHorizontal,
      );
      double portLabelSpacingVertical = dummy.getProperty(
        hierarchyPortLabelVertical,
      );
      double labelLabelSpacing = dummy.getProperty(hierarchyLabelLabelSpacing);
      if (graph.getProperty(hierarchyInsidePortLabels)) {
        double currentY = portLabelSpacingVertical;
        double xCenterRelativeToPort = dummy.size.x / 2 - dummyPort.position.x;
        for (final label in dummyPort.labels) {
          label.position.y = currentY;
          label.position.x = xCenterRelativeToPort - label.size.x / 2;
          currentY += label.size.y + labelLabelSpacing;
        }
      } else if (graph.getProperty(hierarchyOutsidePortLabels)) {
        for (final label in dummyPort.labels) {
          label.position.x =
              portLabelSpacingHorizontal + dummy.size.x - dummyPort.position.x;
        }
      }
      InnermostNodeMarginCalculator().processNode(dummy);
    }
  }

  void connectNodeToDummy(LGraph layeredGraph, LNode node, LNode dummy) {
    LPort outPort = LPort(node);
    node.ports.add(outPort);
    PortSide side = node.getProperty(extPortSide);
    outPort.side = side;
    LPort inPort = dummy.ports.first;
    LEdge edge = LEdge();
    edge.source = outPort;
    edge.target = inPort;
  }

  void setNorthSouthDummyCoordinates(
    LGraph layeredGraph,
    List<LNode> northSouthDummies,
  ) {
    PortConstraints constraints = layeredGraph.getProperty(portConstraintsKey);
    KVector graphSize = layeredGraph.size;
    LInsets graphPadding = layeredGraph.padding;
    double graphWidth = graphSize.x + graphPadding.left + graphPadding.right;
    double northY = 0 - graphPadding.top - layeredGraph.offset.y;
    double southY =
        graphSize.y +
        graphPadding.top +
        graphPadding.bottom -
        layeredGraph.offset.y;
    List<LNode> northernDummies = [];
    List<LNode> southernDummies = [];
    for (final dummy in northSouthDummies) {
      switch (constraints) {
        case PortConstraints.free:
        case PortConstraints.fixedSide:
        case PortConstraints.fixedOrder:
          calculateNorthSouthDummyPositions(dummy);
          break;
        case PortConstraints.fixedRatio:
          applyNorthSouthDummyRatio(dummy, graphWidth);
          dummy.position.x -= dummy.graph.padding.left + dummy.graph.offset.x;
          break;
        case PortConstraints.fixedPos:
          applyNorthSouthDummyPosition(dummy);
          dummy.position.x -= dummy.graph.padding.left + dummy.graph.offset.x;
          graphSize.x = math.max(
            graphSize.x,
            dummy.position.x + dummy.size.x / 2.0,
          );
          break;
        default:
          break;
      }
      switch (dummy.getProperty(extPortSide)) {
        case PortSide.north:
          dummy.position.y = northY;
          northernDummies.add((dummy));
          break;
        case PortSide.south:
          dummy.position.y = southY;
          southernDummies.add(dummy);
          break;
        default:
          break;
      }
    }
    switch (constraints) {
      case PortConstraints.free:
      case PortConstraints.fixedSide:
        ensureUniquePositions(northernDummies, layeredGraph);
        ensureUniquePositions(southernDummies, layeredGraph);
        break;
      case PortConstraints.fixedOrder:
        restoreProperOrder(northernDummies, layeredGraph);
        restoreProperOrder(southernDummies, layeredGraph);
        break;
      default:
        break;
    }
  }

  void calculateNorthSouthDummyPositions(LNode dummy) {
    LPort dummyInPort = dummy.ports.first;
    if (dummyInPort.degree == 0) {
      dummy.position.x = 0;
    } else {
      double posSum = 0.0;
      for (final connectedPort in dummyInPort.connectedEdges.map(
        (edge) => edge.source == dummyInPort ? edge.target! : edge.source!,
      )) {
        posSum +=
            connectedPort.node.position.x +
            connectedPort.position.x +
            connectedPort.anchor.x;
      }
      final anchor = dummy.getProperty(hierarchyPortAnchor);
      double offset = anchor == null ? 0 : anchor.x;
      dummy.position.x = posSum / dummyInPort.degree - offset;
    }
  }

  void applyNorthSouthDummyRatio(LNode dummy, double width) {
    final anchor = dummy.getProperty(hierarchyPortAnchor);
    double offset = anchor == null ? 0 : anchor.x;
    dummy.position.x = width * dummy.getProperty(portRatioOrPosition) - offset;
  }

  void applyNorthSouthDummyPosition(LNode dummy) {
    final anchor = dummy.getProperty(hierarchyPortAnchor);
    double offset = anchor == null ? 0 : anchor.x;
    dummy.position.x = dummy.getProperty(portRatioOrPosition) - offset;
  }

  void ensureUniquePositions(List<LNode> dummies, LGraph graph) {
    if (dummies.isEmpty) {
      return;
    }
    List<LNode> dummyArray = List.of(dummies);
    _stableSort(dummyArray, (a, b) => a.position.x.compareTo(b.position.x));
    assignAscendingCoordinates(dummyArray, graph);
  }

  void restoreProperOrder(List<LNode> dummies, LGraph graph) {
    if (dummies.isEmpty) {
      return;
    }
    List<LNode> dummyArray = List.of(dummies);
    _stableSort(
      dummyArray,
      (a, b) => a
          .getProperty(portRatioOrPosition)
          .compareTo(b.getProperty(portRatioOrPosition)),
    );
    assignAscendingCoordinates(dummyArray, graph);
  }

  void assignAscendingCoordinates(List<LNode> dummies, LGraph graph) {
    double spacing = graph.getProperty(spacingPortPort);
    double nextValidCoordinate =
        dummies[0].position.x +
        dummies[0].size.x +
        dummies[0].margin.right +
        spacing;
    for (int index = 1; index < dummies.length; index++) {
      KVector currentPosition = dummies[index].position;
      KVector currentSize = dummies[index].size;
      LInsets currentMargin = dummies[index].margin;
      double delta =
          currentPosition.x - currentMargin.left - nextValidCoordinate;
      if (delta < 0) {
        currentPosition.x -= delta;
      }
      KVector graphSize = graph.size;
      graphSize.x = math.max(graphSize.x, currentPosition.x + currentSize.x);
      nextValidCoordinate =
          currentPosition.x + currentSize.x + currentMargin.right + spacing;
    }
  }

  void routeEdges(LGraph layeredGraph, Iterable<LNode> northSouthDummies) {
    Set<LNode> northernSourceLayer = <LNode>{};
    Set<LNode> northernTargetLayer = <LNode>{};
    Set<LNode> southernSourceLayer = <LNode>{};
    Set<LNode> southernTargetLayer = <LNode>{};
    double nodeSpacing = layeredGraph.getProperty(bkNodeNodeSpacing);
    double edgeSpacing = layeredGraph.getProperty(bkEdgeEdgeSpacing);
    for (final hierarchicalPortDummy in northSouthDummies) {
      PortSide portSide = hierarchicalPortDummy.getProperty(extPortSide);
      if (portSide == PortSide.north) {
        northernTargetLayer.add(hierarchicalPortDummy);
        for (final edge in hierarchicalPortDummy.incomingEdges) {
          northernSourceLayer.add(edge.source!.node);
        }
      } else if (portSide == PortSide.south) {
        southernTargetLayer.add(hierarchicalPortDummy);
        for (final edge in hierarchicalPortDummy.incomingEdges) {
          southernSourceLayer.add(edge.source!.node);
        }
      }
    }
    if (!northernSourceLayer.isEmpty) {
      int slots = routeHierarchyChannel(
        layeredGraph,
        northernSourceLayer,
        northernTargetLayer,
        -nodeSpacing - layeredGraph.offset.y,
        edgeSpacing,
        northToSouth: false,
      );
      if (slots > 0) {
        northernExtPortEdgeRoutingHeight =
            nodeSpacing + (slots - 1) * edgeSpacing;
        layeredGraph.offset.y += northernExtPortEdgeRoutingHeight;
        layeredGraph.size.y += northernExtPortEdgeRoutingHeight;
      }
    }
    if (!southernSourceLayer.isEmpty) {
      int slots = routeHierarchyChannel(
        layeredGraph,
        southernSourceLayer,
        southernTargetLayer,
        layeredGraph.size.y + nodeSpacing - layeredGraph.offset.y,
        edgeSpacing,
        northToSouth: true,
      );
      if (slots > 0) {
        layeredGraph.size.y += nodeSpacing + (slots - 1) * edgeSpacing;
      }
    }
  }

  void removeTemporaryNorthSouthDummies(LGraph layeredGraph) {
    List<LNode> nodesToRemove = [];
    for (final layer in layeredGraph.layers) {
      for (final node in layer.nodes) {
        if (node.type != NodeType.externalPort) {
          continue;
        }
        if (!node.hasProperty(hierarchyReplacedDummy)) {
          continue;
        }
        LPort? nodeInPort;
        LPort? nodeOutPort;
        LPort? nodeOriginPort;
        for (final port in node.ports) {
          switch (port.side) {
            case PortSide.west:
              nodeInPort = port;
              break;
            case PortSide.east:
              nodeOutPort = port;
              break;
            default:
              nodeOriginPort = port;
          }
        }
        LEdge nodeToOriginEdge = nodeOriginPort!.outgoingEdges.first;
        final incomingEdgeBendPoints = [
          for (final p in nodeToOriginEdge.bendPoints.points) p.clone(),
        ];
        KVector firstBendPoint = nodeOriginPort.position.clone();
        firstBendPoint.add(node.position);
        incomingEdgeBendPoints.insert(0, firstBendPoint);
        final outgoingEdgeBendPoints = [
          for (final p in nodeToOriginEdge.bendPoints.points.reversed)
            p.clone(),
        ];
        KVector lastBendPoint = nodeOriginPort.position.clone();
        lastBendPoint.add(node.position);
        outgoingEdgeBendPoints.add(lastBendPoint);
        final replacedDummy = node.getProperty(hierarchyReplacedDummy)!;
        LPort replacedDummyPort = replacedDummy.ports.first;
        var edges = nodeInPort!.incomingEdges.toList();
        for (final edge in edges) {
          edge.target = replacedDummyPort;
          edge.bendPoints.addAll(incomingEdgeBendPoints.map((p) => p.clone()));
        }
        edges = nodeOutPort!.outgoingEdges.toList();
        for (final edge in edges) {
          edge.source = replacedDummyPort;
          edge.bendPoints.points.insertAll(
            0,
            outgoingEdgeBendPoints.map((p) => p.clone()),
          );
        }
        nodeToOriginEdge.source = null;
        nodeToOriginEdge.target = null;
        nodesToRemove.add(node);
      }
    }
    for (final node in nodesToRemove) {
      _setLayer(node, null);
    }
  }

  void fixCoordinates(LGraph layeredGraph) {
    PortConstraints constraints = layeredGraph.getProperty(portConstraintsKey);
    List<Layer> layers = layeredGraph.layers;
    _fixLayer(layers.first, constraints, layeredGraph);
    _fixLayer(layers.last, constraints, layeredGraph);
  }

  void _fixLayer(Layer layer, PortConstraints constraints, LGraph graph) {
    LInsets padding = graph.padding;
    KVector offset = graph.offset;
    KVector graphActualSize = KVector(
      graph.size.x + graph.padding.left + graph.padding.right,
      graph.size.y + graph.padding.top + graph.padding.bottom,
    );
    double newActualGraphHeight = graphActualSize.y;
    for (final node in layer.nodes) {
      if (node.type != NodeType.externalPort) {
        continue;
      }
      PortSide side = node.getProperty(extPortSide);
      final extPortSize =
          node.getProperty(hierarchyExternalPortSize) ??
          node.getProperty(sweepOrigin)?.size ??
          node.size;
      KVector nodePosition = node.position;
      switch (side) {
        case PortSide.east:
          nodePosition.x = graph.size.x + padding.right - offset.x;
          break;
        case PortSide.west:
          nodePosition.x = -offset.x - padding.left;
          break;
        default:
          break;
      }
      double requiredActualGraphHeight = 0.0;
      switch (side) {
        case PortSide.east:
        case PortSide.west:
          if (constraints == PortConstraints.fixedRatio) {
            double ratio = node.getProperty(portRatioOrPosition);
            nodePosition.y =
                graphActualSize.y * ratio -
                (node.getProperty(hierarchyPortAnchor)?.y ?? 0);
            requiredActualGraphHeight = nodePosition.y + extPortSize.y;
            node.position.y -= graph.padding.top + graph.offset.y;
          } else if (constraints == PortConstraints.fixedPos) {
            nodePosition.y =
                node.getProperty(portRatioOrPosition) -
                (node.getProperty(hierarchyPortAnchor)?.y ?? 0);
            requiredActualGraphHeight = nodePosition.y + extPortSize.y;
            node.position.y -= graph.padding.top + graph.offset.y;
          }
          break;
        default:
          break;
      }
      newActualGraphHeight = math.max(
        newActualGraphHeight,
        requiredActualGraphHeight,
      );
    }
    graph.size.y += newActualGraphHeight - graphActualSize.y;
    for (final node in layer.nodes) {
      if (node.type != NodeType.externalPort) {
        continue;
      }
      PortSide side = node.getProperty(extPortSide);
      KVector nodePosition = node.position;
      switch (side) {
        case PortSide.north:
          nodePosition.y = -offset.y - padding.top;
          break;
        case PortSide.south:
          nodePosition.y = graph.size.y + padding.bottom - offset.y;
          break;
        default:
          break;
      }
    }
  }

  void correctSlantedEdgeSegments(LGraph layeredGraph) {
    List<Layer> layers = layeredGraph.layers;
    _correctLayer(layers.first);
    _correctLayer(layers.last);
  }

  void _correctLayer(Layer layer) {
    for (final node in layer.nodes) {
      if (node.type != NodeType.externalPort) {
        continue;
      }
      PortSide side = node.getProperty(extPortSide);
      if (side == PortSide.east || side == PortSide.west) {
        for (final edge in node.connectedEdges) {
          KVectorChain bendPoints = edge.bendPoints;
          if (bendPoints.isEmpty) {
            continue;
          }
          LPort sourcePort = edge.source!;
          if (sourcePort.node == node) {
            KVector firstBendPoint = bendPoints.points.first;
            firstBendPoint.y = sourcePort.absoluteAnchor.y;
          }
          LPort targetPort = edge.target!;
          if (targetPort.node == node) {
            KVector lastBendPoint = bendPoints.points.last;
            lastBendPoint.y = targetPort.absoluteAnchor.y;
          }
        }
      }
    }
  }
}
