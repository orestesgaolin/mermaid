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
// Generated from ELK 0.12.2 CrossingsCounter.java.
import '../lgraph.dart';
import '../intermediate_ports.dart' show portDummy;
import '../port_distribution.dart' show northSouthOriginPort;
import 'forster_constraint_resolver.dart' show inLayerLayoutUnit;
import 'binary_indexed_tree.dart';

class NorthSouthCrossings {
  NorthSouthCrossings(this.portPositions);
  final List<int> portPositions;
  final ends = <int>[];
  late BinaryIndexedTree indexTree;
  Iterable<LPort> sidePorts(LNode node, PortSide side) =>
      node.ports.where((port) => port.side == side);

  int count(List<LNode> layer) {
    List<LPort> ports = initPositionsForNorthSouthCounting(layer);
    indexTree = BinaryIndexedTree(ports.length);
    return countNorthSouthCrossingsOnPorts(ports);
  }

  int countNorthSouthCrossingsOnPorts(Iterable<LPort> ports) {
    int crossings = 0;
    final targetsAndDegrees = <(LPort, int)>[];
    for (final port in ports) {
      indexTree.removeAll(positionOf(port));
      targetsAndDegrees.clear();
      switch (port.node.type) {
        case NodeType.normal:
          final dummy = port.getProperty(portDummy)!;
          for (final p in dummy.ports) {
            targetsAndDegrees.add((p, p.degree));
          }
          break;
        case NodeType.longEdge:
          for (final p in port.node.ports.where((p) => p != port).take(1)) {
            targetsAndDegrees.add((p, p.degree));
          }
          break;
        case NodeType.northSouthPort:
          final dummyPort = port.getProperty(northSouthOriginPort)!;
          targetsAndDegrees.add((dummyPort, port.degree));
          break;
        default:
          break;
      }
      for (final targetAndDegree in targetsAndDegrees) {
        int endPosition = positionOf(targetAndDegree.$1);
        if (endPosition > positionOf(port)) {
          crossings += indexTree.rank(endPosition) * targetAndDegree.$2;
          ends.add(endPosition);
        }
      }
      while (ends.isNotEmpty) {
        indexTree.add(ends.removeLast());
      }
    }
    return crossings.toSigned(32);
  }

  List<LPort> initPositionsForNorthSouthCounting(List<LNode> nodes) {
    final List<LPort> ports = [];
    final stack = <LNode>[];
    LNode? lastLayoutUnit;
    int index = 0;
    for (int i = 0; i < nodes.length; i++) {
      LNode current = nodes[i];
      if (isLayoutUnitChanged(lastLayoutUnit, current)) {
        index = emptyStack(stack, ports, PortSide.east, index);
      }
      if (current.hasProperty(inLayerLayoutUnit)) {
        lastLayoutUnit = current.getProperty(inLayerLayoutUnit);
      }
      switch (current.type) {
        case NodeType.normal:
          for (final p in getNorthSouthPortsWithIncidentEdges(
            current,
            PortSide.north,
          )) {
            portPositions[p.id] = index++;
            ports.add(p);
          }
          index = emptyStack(stack, ports, PortSide.east, index);
          for (final p in getNorthSouthPortsWithIncidentEdges(
            current,
            PortSide.south,
          )) {
            portPositions[p.id] = index++;
            ports.add(p);
          }
          break;
        case NodeType.northSouthPort:
          if (!sidePorts(current, PortSide.west).isEmpty) {
            LPort p = sidePorts(current, PortSide.west).first;
            portPositions[p.id] = index++;
            ports.add(p);
          }
          if (!sidePorts(current, PortSide.east).isEmpty) {
            stack.add(current);
          }
          break;
        case NodeType.longEdge:
          for (final p in sidePorts(current, PortSide.west)) {
            portPositions[p.id] = index++;
            ports.add(p);
          }
          for (final _ in sidePorts(current, PortSide.east)) {
            stack.add(current);
          }
          break;
        default:
          break;
      }
    }
    emptyStack(stack, ports, PortSide.east, index);
    return ports;
  }

  int emptyStack(
    List<LNode> stack,
    List<LPort> ports,
    PortSide side,
    int startIndex,
  ) {
    int index = startIndex;
    while (stack.isNotEmpty) {
      LNode dummy = stack.removeLast();
      LPort p = sidePorts(dummy, side).first;
      portPositions[p.id] = index++;
      ports.add(p);
    }
    return index;
  }

  Iterable<LPort> getNorthSouthPortsWithIncidentEdges(
    LNode node,
    PortSide side,
  ) {
    return sidePorts(node, side).where((p) => p.hasProperty(portDummy));
  }

  bool isLayoutUnitChanged(LNode? lastUnit, LNode node) {
    if (lastUnit == null ||
        lastUnit == node ||
        !node.hasProperty(inLayerLayoutUnit)) {
      return false;
    }
    final unit = node.getProperty(inLayerLayoutUnit);
    return unit != lastUnit;
  }

  int positionOf(LPort port) {
    return portPositions[port.id];
  }
}
