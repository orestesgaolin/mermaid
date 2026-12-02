/*******************************************************************************
 * Copyright (c) 2016 Kiel University and others.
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
// Generated from ELK 0.12.2 LayerSweepTypeDecider and LayerSweepCrossingMinimizer.
import '../lgraph.dart';
import '../intermediate_ports.dart' show portConstraints, portDummy;
import '../property.dart';

const sweepiness = Property<double>('hierarchicalSweepiness', 0.1);
const sweepOrigin = Property<LPort?>('sweepExternalOrigin');
const insideConnections = Property<bool>('insideConnections', false);
const sweepHierarchy = Property<bool>('hierarchicalSweep', false);

class _NodeInfo {
  int connectedEdges = 0, randomInfluence = 0, hierarchicalInfluence = 0;
  void transfer(_NodeInfo other) {
    connectedEdges = (connectedEdges + other.connectedEdges).toSigned(32);
    randomInfluence = (randomInfluence + other.randomInfluence).toSigned(32);
    hierarchicalInfluence =
        (hierarchicalInfluence + other.hierarchicalInfluence).toSigned(32);
  }
}

bool useBottomUp(
  LGraph graph,
  List<List<LNode>> order,
  LNode? parent, {
  bool deterministic = false,
}) {
  final info = <LNode, _NodeInfo>{
    for (final layer in order)
      for (final n in layer) n: _NodeInfo(),
  };
  void transferInfoTo(_NodeInfo current, LNode target) {
    final to = info[target]!;
    to.transfer(current);
    to.connectedEdges = (to.connectedEdges + 1).toSigned(32);
  }

  Iterable<LPort> ports(LNode n, PortSide side) =>
      n.ports.where((p) => p.side == side);
  double boundary = graph.getProperty(sweepiness);
  if (boundary < -1 ||
      parent == null ||
      parent.getProperty(portConstraints).isOrderFixed ||
      ports(parent, PortSide.east).length < 2 &&
          ports(parent, PortSide.west).length < 2) {
    return true;
  }
  if (deterministic) {
    return false;
  }
  int pathsToRandom = 0;
  int pathsToHierarchical = 0;
  final nsPortDummies = <LNode>[];
  for (final layer in order) {
    for (final node in layer) {
      if (node.type == NodeType.northSouthPort) {
        nsPortDummies.add(node);
        continue;
      }
      final currentNode = info[node]!;
      if (node.type == NodeType.externalPort) {
        currentNode.hierarchicalInfluence = 1;
        if (node.getProperty(sweepOrigin)?.side == PortSide.east) {
          pathsToHierarchical =
              (pathsToHierarchical + currentNode.connectedEdges).toSigned(32);
        }
      } else if (!ports(node, PortSide.west).any((p) => p.degree > 0)) {
        currentNode.randomInfluence = 1;
      } else if (!ports(node, PortSide.east).any((p) => p.degree > 0)) {
        pathsToRandom = (pathsToRandom + currentNode.connectedEdges).toSigned(
          32,
        );
      }
      for (final edge in node.ports.expand((p) => p.outgoingEdges)) {
        pathsToRandom = (pathsToRandom + currentNode.randomInfluence).toSigned(
          32,
        );
        pathsToHierarchical =
            (pathsToHierarchical + currentNode.hierarchicalInfluence).toSigned(
              32,
            );
        transferInfoTo(currentNode, edge.target!.node);
      }
      Iterable<LPort> northSouthPorts = [
        ...ports(node, PortSide.north),
        ...ports(node, PortSide.south),
      ];
      for (final port in northSouthPorts) {
        final nsDummy = port.getProperty(portDummy);
        if (nsDummy != null) {
          pathsToRandom = (pathsToRandom + currentNode.randomInfluence)
              .toSigned(32);
          pathsToHierarchical =
              (pathsToHierarchical + currentNode.hierarchicalInfluence)
                  .toSigned(32);
          transferInfoTo(currentNode, nsDummy);
        }
      }
    }
    for (final node in nsPortDummies) {
      final currentNode = info[node]!;
      for (final edge in node.ports.expand((p) => p.outgoingEdges)) {
        pathsToRandom = (pathsToRandom + currentNode.randomInfluence).toSigned(
          32,
        );
        pathsToHierarchical =
            (pathsToHierarchical + currentNode.hierarchicalInfluence).toSigned(
              32,
            );
        transferInfoTo(currentNode, edge.target!.node);
      }
    }
    nsPortDummies.clear();
  }
  final allPaths = (pathsToRandom + pathsToHierarchical).toSigned(32);
  double normalized = allPaths == 0
      ? double.infinity
      : (pathsToRandom - pathsToHierarchical).toSigned(32) / allPaths;
  return normalized >= boundary;
}

void sortParentPorts(
  List<List<LNode>> nodeOrder,
  LNode parent,
  bool onRightMostLayer,
) {
  int endIndex = onRightMostLayer ? nodeOrder.length - 1 : 0;
  final lastLayer = nodeOrder[endIndex];
  int j = onRightMostLayer ? 0 : lastLayer.length - 1;
  if (lastLayer.isEmpty || lastLayer[j].type != NodeType.externalPort) {
    return;
  }
  final ports = parent.ports;
  for (int i = 0; i < ports.length; i++) {
    LPort port = ports[i];
    if (port.side == (onRightMostLayer ? PortSide.east : PortSide.west) &&
        port.getProperty(insideConnections)) {
      ports[i] = lastLayer[j].getProperty(sweepOrigin)!;
      j += onRightMostLayer ? 1 : -1;
    }
  }
}

List<LNode> sortedPortDummies(
  LNode parentNode,
  List<LNode> layerCloseToNodeEdge,
  PortSide side,
) {
  final sidePorts = parentNode.ports.where((p) => p.side == side);
  final ports = side == PortSide.west ? sidePorts.toList().reversed : sidePorts;
  final sortedDummies = <LNode>[];
  int i = 0;
  for (final port in ports) {
    if (port.getProperty(insideConnections)) {
      sortedDummies.add(port.getProperty(portDummy)!);
      i++;
    }
  }
  if (i < layerCloseToNodeEdge.length) {
    throw StateError(
      'Expected ${layerCloseToNodeEdge.length} hierarchical ports, found $i',
    );
  }
  return sortedDummies;
}
