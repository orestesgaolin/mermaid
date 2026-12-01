/*******************************************************************************
 * Copyright (c) 2011, 2015 Kiel University and others.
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
// Generated from ELK 0.12.2 by north_south/generate.py.

import '../intermediate_edges.dart' show junctionPoints;
import '../intermediate_ports.dart'
    show PortConstraints, portConstraints, portDummy;
import '../lgraph.dart';
import '../phase.dart';
import '../property.dart';
import '../p3_layer_sweep_crossing_minimizer.dart'
    show barycenterAssociates, considerModelOrder, ModelOrderStrategy;
import '../port_distribution.dart' show northSouthOriginPort;
import 'forster_constraint_resolver.dart'
    show inLayerLayoutUnit, inLayerSuccessors;

const northSouthNodeOrigin = Property<Object?>('northSouthNodeOrigin');
const northSouthCrossingHint = Property<int>('crossingHint', 0);
const allowNorthSouthPortSwitch = Property<bool>(
  'allowNonFlowPortsToSwitchSides',
  false,
);

void _successor(LNode node, LNode successor) {
  final list = node.getProperty(inLayerSuccessors);
  if (list == null) {
    node.setProperty(inLayerSuccessors, [successor]);
  } else {
    list.add(successor);
  }
}

void _insert(LNode node, int index, Layer layer) {
  node.layer = layer;
  layer.nodes.insert(index, node);
}

const _associatesKey = barycenterAssociates;
const _junctionsKey = junctionPoints;

class NorthSouthPortPreprocessor implements ILayoutProcessor {
  @override
  void process(LGraph layeredGraph) {
    int pointer;
    List<LNode> northDummyNodes = [];
    List<LNode> southDummyNodes = [];
    for (final layer in layeredGraph.layers) {
      pointer = -1;
      List<LNode> nodeArray = layer.nodes.toList();
      for (final node in nodeArray) {
        pointer++;
        if (!(node.type == NodeType.normal &&
            node.getProperty(portConstraints).isSideFixed)) {
          continue;
        }
        if (!node.getProperty(portConstraints).isOrderFixed &&
            node.graph.getProperty(considerModelOrder) ==
                ModelOrderStrategy.none) {
          sortPortList(node);
        }
        node.setProperty(inLayerLayoutUnit, node);
        northDummyNodes.clear();
        southDummyNodes.clear();
        List<LNode> barycenterAssociates = [];
        List<LPort> portList = [];
        portList.addAll(node.ports.where((p) => p.side == PortSide.north));
        if (node.graph.getProperty(considerModelOrder) !=
            ModelOrderStrategy.none) {
          portList = modelOrderNorthSouthInputReversing(portList, node);
        }
        createDummyNodes(
          layeredGraph,
          portList,
          northDummyNodes,
          southDummyNodes,
          barycenterAssociates,
        );
        int insertPoint = pointer;
        LNode successor = node;
        for (final dummy in northDummyNodes) {
          _insert(dummy, insertPoint, layer);
          pointer++;
          dummy.setProperty(inLayerLayoutUnit, node);
          assert(dummy.ports.isNotEmpty);
          LPort dummyPort = dummy.ports.first;
          LPort originPort = dummyPort.getProperty(northSouthOriginPort)!;
          if (!originPort.getProperty(allowNorthSouthPortSwitch)) {
            _successor(dummy, successor);
          }
        }
        portList.clear();
        for (final port in node.ports.where((p) => p.side == PortSide.south)) {
          portList.insert(0, port);
        }
        if (node.graph.getProperty(considerModelOrder) !=
            ModelOrderStrategy.none) {
          portList = modelOrderNorthSouthInputReversing(portList, node);
        }
        createDummyNodes(
          layeredGraph,
          portList,
          southDummyNodes,
          null,
          barycenterAssociates,
        );
        LNode predecessor = node;
        for (final dummy in southDummyNodes) {
          _insert(dummy, ++pointer, layer);
          dummy.setProperty(inLayerLayoutUnit, node);
          assert(dummy.ports.isNotEmpty);
          LPort dummyPort = dummy.ports.first;
          LPort originPort = dummyPort.getProperty(northSouthOriginPort)!;
          if (!originPort.getProperty(allowNorthSouthPortSwitch)) {
            _successor(predecessor, dummy);
          }
        }
        if (!barycenterAssociates.isEmpty) {
          node.setProperty(_associatesKey, barycenterAssociates);
        }
      }
    }
  }

  void sortPortList(LNode node) {
    int ports = node.ports.length;
    int inPorts = 0;
    int inOutPorts = ports;
    int outPorts = 2 * ports;
    for (final port in node.ports) {
      switch (port.side) {
        case PortSide.undefined:
          break;
        case PortSide.east:
        case PortSide.west:
          port.id = -1;
          break;
        case PortSide.north:
        case PortSide.south:
          int incoming = port.incomingEdges.length;
          int outgoing = port.outgoingEdges.length;
          if (incoming > 0 && outgoing > 0) {
            port.id = inOutPorts++;
          } else if (incoming > 0) {
            port.id = inPorts++;
          } else if (outgoing > 0) {
            port.id = outPorts++;
          } else {
            port.id = inPorts++;
          }
          break;
      }
    }
    final initial = {
      for (var i = 0; i < node.ports.length; i++) node.ports[i]: i,
    };
    node.ports.sort((port1, port2) {
      PortSide side1 = port1.side;
      PortSide side2 = port2.side;
      if (side1 != side2) {
        return side1.index - side2.index;
      } else {
        if (port1.id == port2.id) {
          return initial[port1]! - initial[port2]!;
        } else {
          if (side1 == PortSide.north) {
            return port1.id - port2.id;
          } else {
            return port2.id - port1.id;
          }
        }
      }
    });
  }

  List<LPort> modelOrderNorthSouthInputReversing(
    List<LPort> portList,
    LNode node,
  ) {
    List<LPort> incoming = [];
    List<LPort> outgoing = [];
    for (final port in portList) {
      if (!port.incomingEdges.isEmpty) {
        incoming.add(port);
      } else {
        outgoing.add(port);
      }
    }
    incoming.insertAll(0, outgoing.reversed);
    return incoming;
  }

  void createDummyNodes(
    LGraph layeredGraph,
    List<LPort> ports,
    List<LNode> dummyNodes,
    List<LNode>? opposingSideDummyNodes,
    List<LNode> barycenterAssociates,
  ) {
    List<LPort> inPorts = [];
    List<LPort> outPorts = [];
    List<LPort> inOutPorts = [];
    List<LEdge> sameSideSelfLoopEdges = [];
    List<LEdge> northSouthSelfLoopEdges = [];
    for (final port in ports) {
      for (final edge in port.outgoingEdges) {
        if (edge.source!.node == edge.target!.node) {
          if (port.side == edge.target!.side) {
            sameSideSelfLoopEdges.add(edge);
            continue;
          } else if (port.side == PortSide.north &&
              edge.target!.side == PortSide.south) {
            northSouthSelfLoopEdges.add(edge);
            continue;
          }
        }
      }
    }
    for (final edge in northSouthSelfLoopEdges) {
      createNorthSouthSelfLoopDummyNodes(
        layeredGraph,
        edge,
        dummyNodes,
        opposingSideDummyNodes!,
        PortSide.east,
      );
    }
    for (final edge in sameSideSelfLoopEdges) {
      createSameSideSelfLoopDummyNode(layeredGraph, edge, dummyNodes);
    }
    for (final port in ports) {
      bool hasInput = port.incomingEdges.length > 0;
      bool hasOutput = port.outgoingEdges.length > 0;
      if (hasInput && hasOutput) {
        inOutPorts.add(port);
      } else if (hasInput) {
        inPorts.add(port);
      } else if (hasOutput) {
        outPorts.add(port);
      }
    }
    for (final inPort in inPorts) {
      barycenterAssociates.add(
        createDummyNode(layeredGraph, inPort, null, dummyNodes),
      );
    }
    for (final outPort in outPorts) {
      barycenterAssociates.add(
        createDummyNode(layeredGraph, null, outPort, dummyNodes),
      );
    }
    for (final inOutPort in inOutPorts) {
      barycenterAssociates.add(
        createDummyNode(layeredGraph, inOutPort, inOutPort, dummyNodes),
      );
    }
  }

  LNode createDummyNode(
    LGraph layeredGraph,
    LPort? inPort,
    LPort? outPort,
    List<LNode> dummyNodes,
  ) {
    LNode dummy = LNode(layeredGraph);
    dummy.type = NodeType.northSouthPort;
    dummy.setProperty(portConstraints, PortConstraints.fixedPos);
    int crossingHint = 0;
    if (inPort != null) {
      assert(!(inPort.incomingEdges.isEmpty && inPort.outgoingEdges.isEmpty));
      LPort dummyInputPort = LPort(dummy);
      dummyInputPort.setProperty(northSouthOriginPort, inPort);
      dummy.setProperty(northSouthNodeOrigin, inPort.node);
      dummyInputPort.side = PortSide.west;
      dummy.ports.add(dummyInputPort);
      List<LEdge> edgeArray = inPort.incomingEdges.toList();
      for (final edge in edgeArray) {
        edge.target = dummyInputPort;
      }
      inPort.setProperty(portDummy, dummy);
      crossingHint++;
    }
    if (outPort != null) {
      assert(!(outPort.incomingEdges.isEmpty && outPort.outgoingEdges.isEmpty));
      LPort dummyOutputPort = LPort(dummy);
      dummy.setProperty(northSouthNodeOrigin, outPort.node);
      dummyOutputPort.setProperty(northSouthOriginPort, outPort);
      dummyOutputPort.side = PortSide.east;
      dummy.ports.add(dummyOutputPort);
      List<LEdge> edgeArray = outPort.outgoingEdges.toList();
      for (final edge in edgeArray) {
        edge.source = dummyOutputPort;
      }
      outPort.setProperty(portDummy, dummy);
      crossingHint++;
    }
    dummy.setProperty(northSouthCrossingHint, crossingHint);
    dummyNodes.add(dummy);
    return dummy;
  }

  void createSameSideSelfLoopDummyNode(
    LGraph layeredGraph,
    LEdge selfLoop,
    List<LNode> dummyNodes,
  ) {
    LNode dummy = LNode(layeredGraph);
    dummy.type = NodeType.northSouthPort;
    dummy.setProperty(portConstraints, PortConstraints.fixedPos);
    dummy.setProperty(northSouthNodeOrigin, selfLoop);
    LPort dummyInputPort = LPort(dummy);
    dummyInputPort.setProperty(northSouthOriginPort, selfLoop.target!);
    dummyInputPort.side = PortSide.west;
    dummy.ports.add(dummyInputPort);
    LPort dummyOutputPort = LPort(dummy);
    dummyOutputPort.setProperty(northSouthOriginPort, selfLoop.source!);
    dummyOutputPort.side = PortSide.east;
    dummy.ports.add(dummyOutputPort);
    selfLoop.source!.setProperty(portDummy, dummy);
    selfLoop.target!.setProperty(portDummy, dummy);
    selfLoop.source = null;
    selfLoop.target = null;
    dummyNodes.add(dummy);
    dummy.setProperty(northSouthCrossingHint, 2);
  }

  void createNorthSouthSelfLoopDummyNodes(
    LGraph layeredGraph,
    LEdge selfLoop,
    List<LNode> northDummyNodes,
    List<LNode> southDummyNodes,
    PortSide portSide,
  ) {
    LNode northDummy = LNode(layeredGraph);
    northDummy.type = NodeType.northSouthPort;
    northDummy.setProperty(portConstraints, PortConstraints.fixedPos);
    northDummy.setProperty(northSouthNodeOrigin, selfLoop.source!.node);
    LPort northDummyOutputPort = LPort(northDummy);
    northDummyOutputPort.setProperty(northSouthOriginPort, selfLoop.source!);
    northDummyOutputPort.side = portSide;
    northDummy.ports.add(northDummyOutputPort);
    selfLoop.source!.setProperty(portDummy, northDummy);
    LNode southDummy = LNode(layeredGraph);
    southDummy.type = NodeType.northSouthPort;
    southDummy.setProperty(portConstraints, PortConstraints.fixedPos);
    southDummy.setProperty(northSouthNodeOrigin, selfLoop.target!.node);
    LPort southDummyInputPort = LPort(southDummy);
    southDummyInputPort.setProperty(northSouthOriginPort, selfLoop.target!);
    southDummyInputPort.side = portSide;
    southDummy.ports.add(southDummyInputPort);
    selfLoop.target!.setProperty(portDummy, southDummy);
    selfLoop.source = northDummyOutputPort;
    selfLoop.target = southDummyInputPort;
    northDummyNodes.insert(0, northDummy);
    southDummyNodes.add(southDummy);
    northDummy.setProperty(northSouthCrossingHint, 1);
    southDummy.setProperty(northSouthCrossingHint, 1);
  }
}

class NorthSouthPortPostprocessor implements ILayoutProcessor {
  @override
  void process(LGraph layeredGraph) {
    for (final layer in layeredGraph.layers) {
      List<LNode> nodeArray = layer.nodes.toList();
      for (final node in nodeArray) {
        if (node.type != NodeType.northSouthPort) {
          continue;
        }
        if (node.getProperty(northSouthNodeOrigin) is LEdge) {
          processSelfLoop(node);
        } else {
          final sameOriginPort =
              node.ports.length >= 2 &&
              node.ports.every(
                (p) =>
                    p.getProperty(northSouthOriginPort) ==
                    node.ports.first.getProperty(northSouthOriginPort),
              );
          for (final port in node.ports) {
            if (!port.incomingEdges.isEmpty) {
              processInputPort(port, sameOriginPort);
            }
            if (!port.outgoingEdges.isEmpty) {
              processOutputPort(port, sameOriginPort);
            }
          }
        }
        layer.nodes.remove(node);
        node.layer = null;
      }
    }
  }

  void processInputPort(LPort inputPort, bool addJunctionPoints) {
    LPort originPort = inputPort.getProperty(northSouthOriginPort)!;
    double x = originPort.absoluteAnchor.x;
    double y = inputPort.node.position.y;
    List<LEdge> edgeArray = inputPort.incomingEdges.toList();
    for (final inEdge in edgeArray) {
      inEdge.target = originPort;
      inEdge.bendPoints.add(KVector(x, y));
      if (addJunctionPoints) {
        KVectorChain? junctionPoints = inEdge.getProperty(_junctionsKey);
        if (junctionPoints == null) {
          junctionPoints = KVectorChain();
          inEdge.setProperty(_junctionsKey, junctionPoints);
        }
        junctionPoints.add(KVector(x, y));
      }
    }
  }

  void processOutputPort(LPort outputPort, bool addJunctionPoints) {
    LPort originPort = outputPort.getProperty(northSouthOriginPort)!;
    double x = originPort.absoluteAnchor.x;
    double y = outputPort.node.position.y;
    List<LEdge> edgeArray = outputPort.outgoingEdges.toList();
    for (final outEdge in edgeArray) {
      outEdge.source = originPort;
      outEdge.bendPoints.points.insert(0, KVector(x, y));
      if (addJunctionPoints) {
        KVectorChain? junctionPoints = outEdge.getProperty(_junctionsKey);
        if (junctionPoints == null) {
          junctionPoints = KVectorChain();
          outEdge.setProperty(_junctionsKey, junctionPoints);
        }
        junctionPoints.add(KVector(x, y));
      }
    }
  }

  void processSelfLoop(LNode dummy) {
    LEdge selfLoop = dummy.getProperty(northSouthNodeOrigin) as LEdge;
    LPort inputPort = dummy.ports.firstWhere((p) => p.side == PortSide.west);
    LPort outputPort = dummy.ports.firstWhere((p) => p.side == PortSide.east);
    LPort originInputPort = inputPort.getProperty(northSouthOriginPort)!;
    LPort originOutputPort = outputPort.getProperty(northSouthOriginPort)!;
    selfLoop.source = originOutputPort;
    selfLoop.target = originInputPort;
    KVector bendPoint = outputPort.node.position.clone();
    bendPoint.x = originOutputPort.absoluteAnchor.x;
    selfLoop.bendPoints.add(bendPoint);
    bendPoint = inputPort.node.position.clone();
    bendPoint.x = originInputPort.absoluteAnchor.x;
    selfLoop.bendPoints.add(bendPoint);
  }
}
