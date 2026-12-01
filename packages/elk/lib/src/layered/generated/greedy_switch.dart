/*******************************************************************************
 * Copyright (c) 2016, 2018 Kiel University and others.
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
// Generated from ELK 0.12.2's greedy switch and crossing counters.
import 'dart:collection';
import '../lgraph.dart';
import '../intermediate_ports.dart' show portConstraints, portDummy;
import '../port_distribution.dart' show northSouthOriginPort;
import 'sweep_hierarchy.dart' show sweepOrigin;
import 'forster_constraint_resolver.dart'
    show inLayerLayoutUnit, inLayerSuccessors;
import 'crossing_count.dart';
import 'binary_indexed_tree.dart';

List<LPort> _ports(LNode node, PortSide side) =>
    node.ports.where((p) => p.side == side).toList();
Iterable<LPort> _ordered(LNode node, PortSide side) {
  final ports = _ports(node, side);
  return side == PortSide.west || side == PortSide.south
      ? ports.reversed
      : ports;
}

class _NorthSouth {
  _NorthSouth(this.layer) {
    initializePortPositions();
  }
  final List<LNode> layer;
  final portPositions = <LPort, int>{};
  int upperLowerCrossings = 0, lowerUpperCrossings = 0;
  void initializePortPositions() {
    for (final node in layer) {
      setPortIdsOn(node, PortSide.south);
      setPortIdsOn(node, PortSide.north);
    }
  }

  void setPortIdsOn(LNode node, PortSide side) {
    Iterable<LPort> ports = _ordered(node, side);
    int portId = 0;
    for (final port in ports) {
      portPositions[port] = portId++;
    }
  }

  void countCrossings(LNode upperNode, LNode lowerNode) {
    upperLowerCrossings = 0;
    lowerUpperCrossings = 0;
    processIfTwoNorthSouthNodes(upperNode, lowerNode);
    processIfNorthSouthLongEdgeDummyCrossing(upperNode, lowerNode);
    processIfNormalNodeWithNSPortsAndLongEdgeDummy(upperNode, lowerNode);
  }

  void processIfTwoNorthSouthNodes(LNode upperNode, LNode lowerNode) {
    if (isNorthSouth(upperNode) &&
        isNorthSouth(lowerNode) &&
        !haveDifferentOrigins(upperNode, lowerNode)) {
      if (isNorthOfNormalNode(upperNode)) {
        countCrossingsOfTwoNorthSouthDummies(upperNode, lowerNode);
      } else {
        countCrossingsOfTwoNorthSouthDummies(lowerNode, upperNode);
      }
    }
  }

  void countCrossingsOfTwoNorthSouthDummies(
    LNode furtherFromNormalNode,
    LNode closerToNormalNode,
  ) {
    if (originPortPositionOf(furtherFromNormalNode) >
        originPortPositionOf(closerToNormalNode)) {
      List<LPort> closerEastPorts = _ports(closerToNormalNode, PortSide.east);
      upperLowerCrossings = closerEastPorts.isEmpty
          ? 0
          : closerEastPorts.first.degree;
      List<LPort> furtherWestPorts = _ports(
        furtherFromNormalNode,
        PortSide.west,
      );
      lowerUpperCrossings = furtherWestPorts.isEmpty
          ? 0
          : furtherWestPorts.first.degree;
    } else {
      List<LPort> closerWestPorts = _ports(closerToNormalNode, PortSide.west);
      upperLowerCrossings = closerWestPorts.isEmpty
          ? 0
          : closerWestPorts.first.degree;
      List<LPort> furtherEastPorts = _ports(
        furtherFromNormalNode,
        PortSide.east,
      );
      lowerUpperCrossings = furtherEastPorts.isEmpty
          ? 0
          : furtherEastPorts.first.degree;
    }
  }

  void processIfNorthSouthLongEdgeDummyCrossing(
    LNode upperNode,
    LNode lowerNode,
  ) {
    if (isNorthSouth(upperNode) && isLongEdgeDummy(lowerNode)) {
      if (isNorthOfNormalNode(upperNode)) {
        upperLowerCrossings = 1;
      } else {
        lowerUpperCrossings = 1;
      }
    } else if (isNorthSouth(lowerNode) && isLongEdgeDummy(upperNode)) {
      if (isNorthOfNormalNode(lowerNode)) {
        lowerUpperCrossings = 1;
      } else {
        upperLowerCrossings = 1;
      }
    }
  }

  void processIfNormalNodeWithNSPortsAndLongEdgeDummy(
    LNode upperNode,
    LNode lowerNode,
  ) {
    if (isNormal(upperNode) && isLongEdgeDummy(lowerNode)) {
      upperLowerCrossings = numberOfNorthSouthEdges(upperNode, PortSide.south);
      lowerUpperCrossings = numberOfNorthSouthEdges(upperNode, PortSide.north);
    }
    if (isNormal(lowerNode) && isLongEdgeDummy(upperNode)) {
      upperLowerCrossings = numberOfNorthSouthEdges(lowerNode, PortSide.north);
      lowerUpperCrossings = numberOfNorthSouthEdges(lowerNode, PortSide.south);
    }
  }

  int numberOfNorthSouthEdges(LNode node, PortSide side) {
    int numberOfEdges = 0;
    for (final port in _ports(node, side)) {
      numberOfEdges += hasConnectedNorthSouthEdge(port) ? 1 : 0;
    }
    return numberOfEdges;
  }

  bool hasConnectedNorthSouthEdge(LPort port) {
    return port.getProperty(portDummy) != null;
  }

  bool haveDifferentOrigins(LNode upperNode, LNode lowerNode) {
    return originPortOf(upperNode).node != originPortOf(lowerNode).node;
  }

  int originPortPositionOf(LNode node) {
    LPort origin = originPortOf(node);
    final LPort port = origin;
    return portPositions[port]!;
  }

  LPort originPortOf(LNode node) {
    LPort port = node.ports.first;
    LPort origin = port.getProperty(northSouthOriginPort)!;
    return origin;
  }

  bool isNorthOfNormalNode(LNode upperNode) {
    return originPortOf(upperNode).side == PortSide.north;
  }

  bool isLongEdgeDummy(LNode node) {
    return node.type == NodeType.longEdge;
  }

  bool isNormal(LNode node) {
    return node.type == NodeType.normal;
  }

  bool isNorthSouth(LNode node) {
    return node.type == NodeType.northSouthPort;
  }
}

class _Adjacencies {
  _Adjacencies(this.positions);
  final List<int> positions;
  int i = 0;
  bool get empty => i == positions.length;
  int get first => positions[i];
  int get size => positions.length - i;
  int below() {
    // Upper-bound search preserves the upstream multiplicity of parallel edges.
    var lo = i + 1, hi = positions.length;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (positions[mid] == first) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return positions.length - lo;
  }
}

class _Between {
  _Between(this.order, this.index) {
    for (final side in [PortSide.west, PortSide.east]) {
      var pos = 0;
      final neighbour = side == PortSide.west ? index - 1 : index + 1;
      if (neighbour < 0 || neighbour >= order.length) continue;
      for (final n in order[neighbour]) {
        for (final p in _ordered(
          n,
          side == PortSide.west ? PortSide.east : PortSide.west,
        )) {
          positions[p] = pos++;
        }
      }
    }
  }
  final List<List<LNode>> order;
  final int index;
  final positions = <LPort, int>{};
  final cache = <(LNode, PortSide), List<int>>{};
  List<int> adjacent(LNode n, PortSide side) => cache.putIfAbsent(
    (n, side),
    () => [
      for (final p in _ordered(n, side))
        for (final edge
            in (side == PortSide.west ? p.incomingEdges : p.outgoingEdges))
          if (!edge.isSelfLoop &&
              edge.source!.node.layer != edge.target!.node.layer)
            positions[(side == PortSide.west ? edge.source : edge.target)!]!,
    ]..sort(),
  );
  (int, int) count(LNode upper, LNode lower, [PortSide? selected]) {
    int upperLowerCrossings = 0, lowerUpperCrossings = 0;
    for (final side in [PortSide.west, PortSide.east]) {
      if (selected != null && selected != side) continue;
      final upperAdjacencies = _Adjacencies(adjacent(upper, side));
      final lowerAdjacencies = _Adjacencies(adjacent(lower, side));
      while (!upperAdjacencies.empty && !lowerAdjacencies.empty) {
        if (upperAdjacencies.first > lowerAdjacencies.first) {
          upperLowerCrossings += upperAdjacencies.size;
          lowerAdjacencies.i++;
        } else if (lowerAdjacencies.first > upperAdjacencies.first) {
          lowerUpperCrossings += lowerAdjacencies.size;
          upperAdjacencies.i++;
        } else {
          upperLowerCrossings += upperAdjacencies.below();
          lowerUpperCrossings += lowerAdjacencies.below();
          upperAdjacencies.i++;
          lowerAdjacencies.i++;
        }
      }
    }
    return (upperLowerCrossings, lowerUpperCrossings);
  }
}

class _PairCounter extends CrossingCount {
  _PairCounter(super.portPositions);
  late BinaryIndexedTree tree;
  void init(List<LNode> left, List<LNode>? right, PortSide side) {
    int pos = 0;
    for (final node in left) {
      for (final port in _ordered(node, side)) {
        portPositions[port.id] = pos++;
      }
    }
    if (right != null) {
      for (final node in right.reversed) {
        for (final port in _ports(node, PortSide.west)) {
          portPositions[port.id] = pos++;
        }
      }
    }
    tree = BinaryIndexedTree(pos);
  }

  int positionOf(LPort port) => portPositions[port.id];
  int compare(LPort a, LPort b) => positionOf(a).compareTo(positionOf(b));
  LPort other(LEdge e, LPort p) => e.source == p ? e.target! : e.source!;
  List<LPort> connectedPortsSortedByPosition(LPort upper, LPort lower) {
    final ports = SplayTreeSet<LPort>(compare);
    for (final p in [upper, lower]) {
      ports.add(p);
      for (final e in p.connectedEdges) {
        if (e.source != e.target) ports.add(other(e, p));
      }
    }
    return ports.toList();
  }

  List<LPort> connectedInLayerPortsSortedByPosition(
    LNode upper,
    LNode lower,
    PortSide side,
  ) {
    final ports = SplayTreeSet<LPort>(compare);
    for (final node in [upper, lower]) {
      for (final p in _ordered(node, side)) {
        for (final e in p.connectedEdges) {
          if (!e.isSelfLoop) {
            ports.add(p);
            if (e.source!.node.layer == e.target!.node.layer)
              ports.add(other(e, p));
          }
        }
      }
    }
    return ports.toList();
  }

  void switchPorts(LPort topPort, LPort bottomPort) {
    int topPortPos = portPositions[topPort.id];
    portPositions[topPort.id] = portPositions[bottomPort.id];
    portPositions[bottomPort.id] = topPortPos;
  }

  void switchNodes(LNode wasUpperNode, LNode wasLowerNode, PortSide side) {
    Iterable<LPort> ports = _ordered(wasUpperNode, side);
    for (final port in ports) {
      portPositions[port.id] =
          positionOf(port) + _ports(wasLowerNode, side).length;
    }
    ports = _ordered(wasLowerNode, side);
    for (final port in ports) {
      portPositions[port.id] =
          positionOf(port) - _ports(wasUpperNode, side).length;
    }
  }

  (int, int) portCounts(LPort upperPort, LPort lowerPort) {
    List<LPort> ports = connectedPortsSortedByPosition(upperPort, lowerPort);
    int upperLowerCrossings = countCrossingsOnPorts(ports, tree);
    tree.clear();
    switchPorts(upperPort, lowerPort);
    ports.sort(compare);
    int lowerUpperCrossings = countCrossingsOnPorts(ports, tree);
    tree.clear();
    switchPorts(lowerPort, upperPort);
    return (upperLowerCrossings, lowerUpperCrossings);
  }

  (int, int) nodeCounts(LNode upperNode, LNode lowerNode, PortSide side) {
    List<LPort> ports = connectedInLayerPortsSortedByPosition(
      upperNode,
      lowerNode,
      side,
    );
    int upperLowerCrossings = countInLayerCrossingsOnPorts(ports, tree);
    switchNodes(upperNode, lowerNode, side);
    tree.clear();
    ports.sort(compare);
    int lowerUpperCrossings = countInLayerCrossingsOnPorts(ports, tree);
    switchNodes(lowerNode, upperNode, side);
    tree.clear();
    return (upperLowerCrossings, lowerUpperCrossings);
  }
}

class _GreedyLayer {
  _GreedyLayer(
    this.order,
    this.index,
    List<int> positions,
    this.selected,
    this.parentCounter,
  ) : freeLayer = order[index],
      between = _Between(order, index),
      ns = _NorthSouth(order[index]),
      left = _PairCounter(positions),
      right = _PairCounter(positions) {
    left.init(freeLayer, null, PortSide.west);
    right.init(freeLayer, null, PortSide.east);
  }
  final List<List<LNode>> order;
  final int index;
  final List<LNode> freeLayer;
  final PortSide? selected;
  final _PairCounter? parentCounter;
  final _Between between;
  final _NorthSouth ns;
  final _PairCounter left, right;
  bool doesSwitchReduceCrossings(int i, int j) {
    if (constraintsPreventSwitch(i, j)) return false;
    final upper = freeLayer[i], lower = freeLayer[j];
    final l = left.nodeCounts(upper, lower, PortSide.west),
        r = right.nodeCounts(upper, lower, PortSide.east);
    ns.countCrossings(upper, lower);
    final pair = between.count(upper, lower, selected);
    final external =
        parentCounter?.portCounts(
          upper.getProperty(sweepOrigin)!,
          lower.getProperty(sweepOrigin)!,
        ) ??
        (0, 0);
    return external.$1 + pair.$1 + l.$1 + r.$1 + ns.upperLowerCrossings >
        external.$2 + pair.$2 + l.$2 + r.$2 + ns.lowerUpperCrossings;
  }

  void exchangeNodes(int i, int j, int layerIndex) {
    final upper = freeLayer[i], lower = freeLayer[j];
    left.switchNodes(upper, lower, PortSide.west);
    right.switchNodes(upper, lower, PortSide.east);
    parentCounter?.switchPorts(
      upper.getProperty(sweepOrigin)!,
      lower.getProperty(sweepOrigin)!,
    );
    freeLayer[i] = lower;
    freeLayer[j] = upper;
  }

  bool constraintsPreventSwitch(int nodeIndex, int lowerNodeIndex) {
    LNode upperNode = freeLayer[nodeIndex];
    LNode lowerNode = freeLayer[lowerNodeIndex];
    return haveSuccessorConstraints(upperNode, lowerNode) ||
        haveLayoutUnitConstraints(upperNode, lowerNode) ||
        areNormalAndNorthSouthPortDummy(upperNode, lowerNode);
  }

  bool haveSuccessorConstraints(LNode upperNode, LNode lowerNode) {
    final constraints = upperNode.getProperty(inLayerSuccessors);
    bool hasSuccessorConstraint = constraints?.contains(lowerNode) ?? false;
    return hasSuccessorConstraint;
  }

  bool haveLayoutUnitConstraints(LNode upperNode, LNode lowerNode) {
    bool neitherNodeIsLongEdgeDummy =
        upperNode.type != NodeType.longEdge &&
        lowerNode.type != NodeType.longEdge;
    final upperLayoutUnit = upperNode.getProperty(inLayerLayoutUnit);
    final lowerLayoutUnit = lowerNode.getProperty(inLayerLayoutUnit);
    bool areInDifferentLayoutUnits = upperLayoutUnit != lowerLayoutUnit;
    bool nodesHaveLayoutUnits =
        partOfMultiNodeLayoutUnit(upperNode, upperLayoutUnit) ||
        partOfMultiNodeLayoutUnit(lowerNode, lowerLayoutUnit);
    bool upperNodeHasNorthernEdges = hasEdgesOnSide(upperNode, PortSide.north);
    bool lowerNodeHasSouthernEdges = hasEdgesOnSide(lowerNode, PortSide.south);
    nodesHaveLayoutUnits =
        nodesHaveLayoutUnits ||
        hasEdgesOnSide(upperNode, PortSide.south) ||
        hasEdgesOnSide(lowerNode, PortSide.north);
    bool hasLayoutUnitConstraint =
        (nodesHaveLayoutUnits && areInDifferentLayoutUnits) ||
        (upperNodeHasNorthernEdges || lowerNodeHasSouthernEdges);
    return neitherNodeIsLongEdgeDummy && hasLayoutUnitConstraint;
  }

  bool hasEdgesOnSide(LNode node, PortSide side) {
    Iterable<LPort> ports = _ports(node, side);
    for (final port in ports) {
      if (port.getProperty(portDummy) != null ||
          port.connectedEdges.isNotEmpty) {
        return true;
      }
    }
    return false;
  }

  bool partOfMultiNodeLayoutUnit(LNode node, LNode? layoutUnit) {
    return layoutUnit != null && layoutUnit != node;
  }

  bool areNormalAndNorthSouthPortDummy(LNode upperNode, LNode lowerNode) {
    return isNorthSouthPortNode(upperNode) && isNormalNode(lowerNode) ||
        isNorthSouthPortNode(lowerNode) && isNormalNode(upperNode);
  }

  bool isNormalNode(LNode node) {
    return node.type == NodeType.normal;
  }

  bool isNorthSouthPortNode(LNode node) {
    return node.type == NodeType.northSouthPort;
  }

  bool untilStable(int freeLayerIndex) {
    bool improved = false;
    bool continueSwitching;
    do {
      continueSwitching = sweepDownwardInLayer(freeLayerIndex);
      improved = continueSwitching || improved;
    } while (continueSwitching);
    return improved;
  }

  bool sweepDownwardInLayer(int layerIndex) {
    bool continueSwitching = false;
    int lengthOfFreeLayer = order[layerIndex].length;
    for (
      int upperNodeIndex = 0;
      upperNodeIndex < lengthOfFreeLayer - 1;
      upperNodeIndex++
    ) {
      int lowerNodeIndex = upperNodeIndex + 1;
      continueSwitching =
          switchIfImproves(layerIndex, upperNodeIndex, lowerNodeIndex) ||
          continueSwitching;
    }
    return continueSwitching;
  }

  bool switchIfImproves(
    int layerIndex,
    int upperNodeIndex,
    int lowerNodeIndex,
  ) {
    bool continueSwitching = false;
    if (doesSwitchReduceCrossings(upperNodeIndex, lowerNodeIndex)) {
      exchangeNodes(upperNodeIndex, lowerNodeIndex, layerIndex);
      continueSwitching = true;
    }
    return continueSwitching;
  }
}

class GreedySwitch {
  GreedySwitch(
    this.order,
    int portCount, {
    required this.oneSided,
    this.parentOrder,
    this.parentNode,
  }) : positions = List.filled(portCount, 0),
       portCounter = _PairCounter(List.filled(portCount, 0));
  final List<List<LNode>> order;
  final List<int> positions;
  final _PairCounter portCounter;
  bool distribute(int index, bool forward) {
    final side = forward ? PortSide.west : PortSide.east;
    if (forward && index > 0) {
      portCounter.init(order[index - 1], order[index], PortSide.east);
    } else if (!forward && index < order.length - 1) {
      portCounter.init(order[index], order[index + 1], PortSide.east);
    } else {
      portCounter.init(order[index], null, side);
    }
    bool improved = false;
    for (final node in order[index]) {
      if (node.getProperty(portConstraints).isOrderFixed) continue;
      final ports = _ordered(node, side).toList();
      final nested = node.nestedGraph;
      final inner = nested == null || ports.isEmpty
          ? null
          : [for (final layer in nested.layers) layer.nodes];
      final innerCount = inner == null || inner.isEmpty
          ? null
          : _Between(inner, forward ? 0 : inner.length - 1);
      bool changed;
      do {
        changed = false;
        for (var i = 1; i < ports.length; i++) {
          final upper = ports[i - 1], lower = ports[i];
          final outside = portCounter.portCounts(upper, lower);
          final u = upper.getProperty(portDummy),
              l = lower.getProperty(portDummy);
          final inside = innerCount != null && u != null && l != null
              ? innerCount.count(u, l)
              : (0, 0);
          if (outside.$1 + inside.$1 <= outside.$2 + inside.$2) continue;
          portCounter.switchPorts(upper, lower);
          final a = node.ports.indexOf(upper), b = node.ports.indexOf(lower);
          node.ports[a] = lower;
          node.ports[b] = upper;
          ports[i - 1] = lower;
          ports[i] = upper;
          improved = changed = true;
        }
      } while (changed);
    }
    return improved;
  }

  final bool oneSided;
  final List<List<LNode>>? parentOrder;
  final LNode? parentNode;
  _GreedyLayer layer(int index, bool forward) {
    _PairCounter? counter;
    if (!oneSided &&
        parentOrder != null &&
        order[index].isNotEmpty &&
        order[index].first.type == NodeType.externalPort) {
      final parent = parentOrder!;
      final at = parent.indexWhere((layer) => layer.contains(parentNode));
      final ports = parent
          .expand((layer) => layer)
          .fold<int>(0, (n, node) => n + node.ports.length);
      counter = _PairCounter(List.filled(ports, 0));
      if (index == order.length - 1) {
        counter.init(
          parent[at],
          at + 1 < parent.length ? parent[at + 1] : [],
          PortSide.east,
        );
      } else {
        counter.init(at > 0 ? parent[at - 1] : [], parent[at], PortSide.east);
      }
    }
    return _GreedyLayer(
      order,
      index,
      positions,
      oneSided ? (forward ? PortSide.west : PortSide.east) : null,
      counter,
    );
  }

  bool setFirstLayerOrder(bool forward) {
    final i = forward ? 0 : order.length - 1;
    return layer(i, forward).sweepDownwardInLayer(i);
  }

  bool minimizeLayer(int index, bool forward) =>
      layer(index, forward).untilStable(index);
}
