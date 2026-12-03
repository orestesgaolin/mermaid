/*******************************************************************************
 * Copyright (c) 2020 Kiel University and others.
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
// Generated from ELK 0.12.2 SortByInputModelProcessor and its comparators.
import '../lgraph.dart';
import '../phase.dart';
import '../model_order_groups.dart';
import '../property.dart';
import '../intermediate_ports.dart' show portConstraints, PortConstraints;
import '../intermediate_edges.dart' show longEdgeTarget;
import '../p3_layer_sweep_crossing_minimizer.dart'
    show modelOrder, edgeModelOrder, considerModelOrder, ModelOrderStrategy;

part '../weighted_model_order.dart';

int _groupedOrder(
  LGraphElement element,
  LGraphElement other,
  LGraph graph,
  int offset,
) => groupedModelOrder(element, other, graph, offset, _order(element));
const _longTargetNode = Property<LNode?>('longEdgeTargetNode');
const _targetOrders = Property<Map<LNode, int>?>('targetNodeModelOrder');
bool _hasOrder(LGraphElement e) =>
    e.hasProperty(e is LEdge ? edgeModelOrder : modelOrder);
int _order(LGraphElement e) =>
    _hasOrder(e) ? e.getProperty(e is LEdge ? edgeModelOrder : modelOrder) : -1;

class _NodeComparator {
  _NodeComparator(
    this.graph,
    this.previousLayer,
    this.orderingStrategy,
    this.beforePorts, {
    int? missingOrder,
  }) : missingEdgeOrder =
           missingOrder ?? graph.getProperty(longEdgeMissingOrder);
  final LGraph graph;
  final List<LNode> previousLayer;
  final ModelOrderStrategy orderingStrategy;
  final bool beforePorts;
  final int missingEdgeOrder;
  final biggerThan = <LNode, Set<LNode>>{}, smallerThan = <LNode, Set<LNode>>{};
  int compare(LNode n1, LNode n2) {
    if (!biggerThan.containsKey(n1)) {
      biggerThan[n1] = {};
    } else if (biggerThan[n1]!.contains(n2)) {
      return 1;
    }
    if (!biggerThan.containsKey(n2)) {
      biggerThan[n2] = {};
    } else if (biggerThan[n2]!.contains(n1)) {
      return -1;
    }
    if (!smallerThan.containsKey(n1)) {
      smallerThan[n1] = {};
    } else if (smallerThan[n1]!.contains(n2)) {
      return -1;
    }
    if (!smallerThan.containsKey(n2)) {
      smallerThan[n2] = {};
    } else if (biggerThan[n2]!.contains(n1)) {
      return 1;
    }
    if (orderingStrategy == ModelOrderStrategy.preferEdges ||
        !_hasOrder(n1) ||
        !_hasOrder(n2)) {
      LPort? p1SourcePort;
      for (final p in n1.ports) {
        if (!p.incomingEdges.isEmpty) {
          if (p.incomingEdges.first.source!.node.layer!.id ==
              (n1.layer!.id - 1)) {
            p1SourcePort = p.incomingEdges.first.source!;
            break;
          }
        }
      }
      LPort? p2SourcePort;
      for (final p in n2.ports) {
        if (!p.incomingEdges.isEmpty) {
          if (p.incomingEdges.first.source!.node.layer!.id ==
              (n2.layer!.id - 1)) {
            p2SourcePort = p.incomingEdges.first.source!;
            break;
          }
        }
      }
      if (p1SourcePort != null && p2SourcePort != null) {
        LNode p1Node = p1SourcePort.node;
        LNode p2Node = p2SourcePort.node;
        if (p1Node == p2Node) {
          for (final port in p1Node.ports) {
            if (port == p1SourcePort) {
              updateBiggerAndSmallerAssociations(n2, n1);
              return -1;
            } else if (port == p2SourcePort) {
              updateBiggerAndSmallerAssociations(n1, n2);
              return 1;
            }
          }
          int n1EdgeOrder = getModelOrderFromConnectedEdges(n1);
          int n2EdgeOrder = getModelOrderFromConnectedEdges(n2);
          if (n1EdgeOrder > n2EdgeOrder) {
            updateBiggerAndSmallerAssociations(n1, n2);
            return 1;
          } else {
            updateBiggerAndSmallerAssociations(n2, n1);
            return -1;
          }
        }
        for (final previousNode in previousLayer) {
          if (previousNode == p1Node) {
            updateBiggerAndSmallerAssociations(n2, n1);
            return -1;
          } else if (previousNode == p2Node) {
            updateBiggerAndSmallerAssociations(n1, n2);
            return 1;
          }
        }
      }
      if (p1SourcePort != null && p2SourcePort == null ||
          p1SourcePort == null && p2SourcePort != null) {
        int comparedWithLongEdgeFeedback = handleHelperDummyNodes(n1, n2);
        if (comparedWithLongEdgeFeedback != 0) {
          if (comparedWithLongEdgeFeedback > 0) {
            updateBiggerAndSmallerAssociations(n1, n2);
          } else {
            updateBiggerAndSmallerAssociations(n2, n1);
          }
          return comparedWithLongEdgeFeedback;
        }
        if (!_hasOrder(n1) || !_hasOrder(n2)) {
          int n1ModelOrder = getModelOrderFromConnectedEdges(n1);
          int n2ModelOrder = getModelOrderFromConnectedEdges(n2);
          if (n1ModelOrder > n2ModelOrder) {
            updateBiggerAndSmallerAssociations(n1, n2);
            return 1;
          } else {
            updateBiggerAndSmallerAssociations(n2, n1);
            return -1;
          }
        }
      }
      if (p1SourcePort == null && p2SourcePort == null) {
        int comparedWithLongEdgeFeedback = handleHelperDummyNodes(n1, n2);
        if (comparedWithLongEdgeFeedback != 0) {
          if (comparedWithLongEdgeFeedback > 0) {
            updateBiggerAndSmallerAssociations(n1, n2);
          } else {
            updateBiggerAndSmallerAssociations(n2, n1);
          }
          return comparedWithLongEdgeFeedback;
        }
      }
    }
    if (_hasOrder(n1) && _hasOrder(n2)) {
      int n1ModelOrder = _groupedOrder(
        n1,
        n2,
        graph,
        graph.getProperty(maximumNodeOrder),
      );
      int n2ModelOrder = _groupedOrder(
        n2,
        n1,
        graph,
        graph.getProperty(maximumNodeOrder),
      );
      if (n1ModelOrder > n2ModelOrder) {
        updateBiggerAndSmallerAssociations(n1, n2);
        return 1;
      } else {
        updateBiggerAndSmallerAssociations(n2, n1);
        return -1;
      }
    } else {
      updateBiggerAndSmallerAssociations(n2, n1);
      return -1;
    }
  }

  int getModelOrderFromConnectedEdges(LNode n) {
    final sourcePort = n.ports
        .where((p) => p.incomingEdges.isNotEmpty)
        .firstOrNull;
    if (sourcePort != null) {
      LEdge edge = sourcePort.incomingEdges.first;
      {
        return _order(edge);
      }
    }
    return missingEdgeOrder;
  }

  void updateBiggerAndSmallerAssociations(LNode bigger, LNode smaller) {
    Set<LNode> biggerNodeBiggerThan = biggerThan[bigger]!;
    Set<LNode> smallerNodeBiggerThan = biggerThan[smaller]!;
    Set<LNode> biggerNodeSmallerThan = smallerThan[bigger]!;
    Set<LNode> smallerNodeSmallerThan = smallerThan[smaller]!;
    biggerNodeBiggerThan.add(smaller);
    smallerNodeSmallerThan.add(bigger);
    for (final verySmall in smallerNodeBiggerThan) {
      biggerNodeBiggerThan.add(verySmall);
      smallerThan[verySmall]!.add(bigger);
      smallerThan[verySmall]!.addAll(biggerNodeSmallerThan);
    }
    for (final veryBig in biggerNodeSmallerThan) {
      smallerNodeSmallerThan.add(veryBig);
      biggerThan[veryBig]!.add(smaller);
      biggerThan[veryBig]!.addAll(smallerNodeBiggerThan);
    }
  }

  int handleHelperDummyNodes(LNode n1, LNode n2) {
    if (n1.type == NodeType.longEdge && n2.type == NodeType.normal) {
      LPort dummyNodeSourcePort = getFirstIncomingSourcePortOfNode(n1);
      LNode dummyNodeSourceNode = dummyNodeSourcePort.node;
      LPort dummyNodeTargetPort = getFirstOutgoingTargetPortOfNode(n1);
      LNode dummyNodeTargetNode = dummyNodeTargetPort.node;
      int dummyLayerId = n1.layer!.id;
      if (dummyNodeSourceNode.layer!.id != dummyLayerId &&
          dummyNodeTargetNode.layer!.id != dummyLayerId) {
        return 0;
      }
      if (dummyNodeSourceNode == n2) {
        updateBiggerAndSmallerAssociations(n1, n2);
        return 1;
      } else {
        if (dummyNodeTargetNode == n2) {
          updateBiggerAndSmallerAssociations(n1, n2);
          return 1;
        }
        return compare(dummyNodeSourceNode, n2);
      }
    } else if (n1.type == NodeType.normal && n2.type == NodeType.longEdge) {
      LPort dummyNodeSourcePort = getFirstIncomingSourcePortOfNode(n2);
      LNode dummyNodeSourceNode = dummyNodeSourcePort.node;
      LPort dummyNodeTargetPort = getFirstOutgoingTargetPortOfNode(n2);
      LNode dummyNodeTargetNode = dummyNodeTargetPort.node;
      int dummyLayerId = n1.layer!.id;
      if (dummyNodeSourceNode.layer!.id != dummyLayerId &&
          dummyNodeTargetNode.layer!.id != dummyLayerId) {
        return 0;
      }
      if (dummyNodeSourceNode == n1) {
        updateBiggerAndSmallerAssociations(n2, n1);
        return -1;
      } else {
        if (dummyNodeTargetNode == n1) {
          updateBiggerAndSmallerAssociations(n2, n1);
          return -1;
        }
        return compare(n1, dummyNodeSourceNode);
      }
    } else if (n1.type == NodeType.longEdge && n2.type == NodeType.longEdge) {
      LPort n1dummyNodeSourcePort = getFirstIncomingSourcePortOfNode(n1);
      LPort n1dummyNodeTargetPort = getFirstOutgoingTargetPortOfNode(n1);
      LNode n1dummySourceNode = n1dummyNodeSourcePort.node;
      LNode n1dummyTargetNode = n1dummyNodeTargetPort.node;
      int n1LayerId = n1.layer!.id;
      bool n1SourceFeedbackNode = false;
      bool n1TargetFeedbackNode = false;
      LPort n2dummyNodeSourcePort = getFirstIncomingSourcePortOfNode(n2);
      LPort n2dummyNodeTargetPort = getFirstOutgoingTargetPortOfNode(n2);
      LNode n2dummySourceNode = n2dummyNodeSourcePort.node;
      LNode n2dummyTargetNode = n2dummyNodeTargetPort.node;
      int n2LayerId = n2.layer!.id;
      bool n2SourceFeedbackNode = false;
      bool n2TargetFeedbackNode = false;
      LNode n1ReferenceNode = n1;
      LNode n2ReferenceNode = n2;
      if (n1dummySourceNode.layer!.id == n1LayerId) {
        n1SourceFeedbackNode = true;
        n1ReferenceNode = n1dummySourceNode;
      } else if (n1dummyTargetNode.layer!.id == n1LayerId) {
        n1TargetFeedbackNode = true;
        n1ReferenceNode = n1dummyTargetNode;
      }
      if (n2dummySourceNode.layer!.id == n2LayerId) {
        n2SourceFeedbackNode = true;
        n2ReferenceNode = n2dummySourceNode;
      } else if (n2dummyTargetNode.layer!.id == n2LayerId) {
        n2TargetFeedbackNode = true;
        n2ReferenceNode = n2dummyTargetNode;
      }
      if (n1ReferenceNode == n2ReferenceNode) {
        if (this.beforePorts) {
          if (n1SourceFeedbackNode && n2SourceFeedbackNode) {
            int returnValue = _PortComparator(
              graph,
              previousLayer,
              orderingStrategy,
              null,
              n2TargetFeedbackNode,
            ).compare(n1dummyNodeSourcePort, n2dummyNodeSourcePort);
            if (returnValue > 0) {
              updateBiggerAndSmallerAssociations(n2, n1);
              return 1;
            } else {
              updateBiggerAndSmallerAssociations(n1, n2);
              return -1;
            }
          } else if (n1SourceFeedbackNode && n2TargetFeedbackNode) {
            updateBiggerAndSmallerAssociations(n2, n1);
            return 1;
          } else if (n1TargetFeedbackNode && n2SourceFeedbackNode) {
            updateBiggerAndSmallerAssociations(n1, n2);
            return -1;
          } else if (n1TargetFeedbackNode && n2TargetFeedbackNode) {
            return 0;
          }
        } else {
          for (final port in n1ReferenceNode.ports) {
            if (n1dummyNodeSourcePort == port) {
              updateBiggerAndSmallerAssociations(n2, n1);
              return -1;
            } else if (n2dummyNodeSourcePort == port) {
              updateBiggerAndSmallerAssociations(n1, n2);
              return 1;
            }
          }
        }
      }
      return compare(n1ReferenceNode, n2ReferenceNode);
    } else {
      return 0;
    }
  }

  LPort? getFirstIncomingPortOfNode(LNode node) {
    return node.ports.where((p) => p.incomingEdges.isNotEmpty).firstOrNull;
  }

  LPort getFirstIncomingSourcePortOfNode(LNode node) {
    return getFirstIncomingPortOfNode(node)!.incomingEdges.first.source!;
  }

  LPort? getFirstOutgoingPortOfNode(LNode node) {
    return node.ports.where((p) => p.outgoingEdges.isNotEmpty).firstOrNull;
  }

  LPort getFirstOutgoingTargetPortOfNode(LNode node) {
    return getFirstOutgoingPortOfNode(node)!.outgoingEdges.first.target!;
  }

  void clearTransitiveOrdering() {
    biggerThan.clear();
    smallerThan.clear();
  }
}

class _PortComparator {
  _PortComparator(
    this.graph,
    this.previousLayer,
    this.strategy,
    this.targetNodeModelOrder,
    this.portModelOrder,
  );
  final LGraph graph;
  final List<LNode> previousLayer;
  final ModelOrderStrategy strategy;
  final Map<LNode, int>? targetNodeModelOrder;
  final bool portModelOrder;
  final biggerThan = <LPort, Set<LPort>>{}, smallerThan = <LPort, Set<LPort>>{};
  int compare(LPort originalP1, LPort originalP2) {
    LPort p1 = originalP1;
    LPort p2 = originalP2;
    if (!biggerThan.containsKey(p1)) {
      biggerThan[p1] = {};
    } else if (biggerThan[p1]!.contains(p2)) {
      return 1;
    }
    if (!biggerThan.containsKey(p2)) {
      biggerThan[p2] = {};
    } else if (biggerThan[p2]!.contains(p1)) {
      return -1;
    }
    if (!smallerThan.containsKey(p1)) {
      smallerThan[p1] = {};
    } else if (smallerThan[p1]!.contains(p2)) {
      return -1;
    }
    if (!smallerThan.containsKey(p2)) {
      smallerThan[p2] = {};
    } else if (biggerThan[p2]!.contains(p1)) {
      return 1;
    }
    if (p1.side != p2.side) {
      int result = p1.side.index.compareTo(p2.side.index);
      if (result > 0) {
        updateBiggerAndSmallerAssociations(p1, p2, 1);
      } else {
        updateBiggerAndSmallerAssociations(p2, p1, 1);
      }
      return result;
    }
    int reverseOrder = 1;
    if (!p1.incomingEdges.isEmpty && !p2.incomingEdges.isEmpty) {
      if (p1.side == PortSide.west && p2.side == PortSide.west ||
          p1.side == PortSide.north && p2.side == PortSide.north ||
          p1.side == PortSide.south && p2.side == PortSide.south) {
        reverseOrder = -reverseOrder;
      }
      LPort p1SourcePort = p1.incomingEdges.first.source!;
      LPort p2SourcePort = p2.incomingEdges.first.source!;
      LNode p1Node = p1SourcePort.node;
      LNode p2Node = p2SourcePort.node;
      if (p1Node == p2Node) {
        for (final port in p1Node.ports) {
          if (p1SourcePort == port) {
            updateBiggerAndSmallerAssociations(p2, p1, reverseOrder);
            return -reverseOrder;
          } else if (p2SourcePort == port) {
            updateBiggerAndSmallerAssociations(p1, p2, reverseOrder);
            return reverseOrder;
          }
        }
      }
      if (p1SourcePort.node.type == NodeType.longEdge &&
          p2SourcePort.node.type == NodeType.longEdge &&
          p1Node.layer!.id == p2Node.layer!.id &&
          p1Node.layer!.id == p1.node.layer!.id) {
        final feedbackLayer = p1Node.layer!.nodes;
        int inPreviousLayer = checkReferenceLayer(
          feedbackLayer,
          p1Node,
          p2Node,
          p1,
          p2,
        );
        if (inPreviousLayer != 0) {
          if (p1.side == PortSide.east && p2.side == PortSide.east) {
            reverseOrder = -reverseOrder;
          }
          if (inPreviousLayer > 0) {
            updateBiggerAndSmallerAssociations(p1, p2, reverseOrder);
            return reverseOrder;
          } else {
            updateBiggerAndSmallerAssociations(p2, p1, reverseOrder);
            return -reverseOrder;
          }
        }
      }
      int inPreviousLayer = checkReferenceLayer(
        previousLayer,
        p1Node,
        p2Node,
        p1,
        p2,
      );
      if (inPreviousLayer != 0) {
        if (inPreviousLayer > 0) {
          updateBiggerAndSmallerAssociations(p1, p2, reverseOrder);
          return reverseOrder;
        } else {
          updateBiggerAndSmallerAssociations(p2, p1, reverseOrder);
          return -reverseOrder;
        }
      }
      if (portModelOrder) {
        int result = checkPortModelOrder(p1, p2);
        if (result != 0) {
          if (result > 0) {
            updateBiggerAndSmallerAssociations(p1, p2, reverseOrder);
            return reverseOrder;
          } else {
            updateBiggerAndSmallerAssociations(p2, p1, reverseOrder);
            return -reverseOrder;
          }
        }
      }
    }
    if (!p1.outgoingEdges.isEmpty && !p2.outgoingEdges.isEmpty) {
      if (p1.side == PortSide.west && p2.side == PortSide.west ||
          p1.side == PortSide.south && p2.side == PortSide.south) {
        reverseOrder = -reverseOrder;
      }
      final p1TargetNode = p1.getProperty(_longTargetNode);
      final p2TargetNode = p2.getProperty(_longTargetNode);
      if (this.strategy == ModelOrderStrategy.preferNodes &&
          p1TargetNode != null &&
          p2TargetNode != null &&
          _hasOrder(p1TargetNode) &&
          _hasOrder(p2TargetNode)) {
        int p1MO = _groupedOrder(
          p1TargetNode,
          p2TargetNode,
          graph,
          graph.getProperty(maximumNodeOrder),
        );
        int p2MO = _groupedOrder(
          p2TargetNode,
          p1TargetNode,
          graph,
          graph.getProperty(maximumNodeOrder),
        );
        if (p1MO > p2MO) {
          updateBiggerAndSmallerAssociations(p1, p2, reverseOrder);
          return reverseOrder;
        } else {
          updateBiggerAndSmallerAssociations(p2, p1, reverseOrder);
          return -reverseOrder;
        }
      }
      if (portModelOrder) {
        int result = checkPortModelOrder(p1, p2);
        if (result != 0) {
          if (result > 0) {
            updateBiggerAndSmallerAssociations(p1, p2, reverseOrder);
            return reverseOrder;
          } else {
            updateBiggerAndSmallerAssociations(p2, p1, reverseOrder);
            return -reverseOrder;
          }
        }
      }
      int p1Order = 0;
      int p2Order = 0;
      if (_hasOrder(p1.outgoingEdges.first)) {
        p1Order = _groupedOrder(
          p1.outgoingEdges.first,
          p2.outgoingEdges.first,
          graph,
          p1.outgoingEdges.length + p1.incomingEdges.length,
        );
      }
      if (_hasOrder(p2.outgoingEdges.first)) {
        p2Order = _groupedOrder(
          p2.outgoingEdges.first,
          p1.outgoingEdges.first,
          graph,
          p2.outgoingEdges.length + p2.incomingEdges.length,
        );
      }
      if (p1TargetNode != null && p1TargetNode == p2TargetNode) {
        if (p1Order > p2Order) {
          updateBiggerAndSmallerAssociations(p1, p2, reverseOrder);
          return reverseOrder;
        } else {
          updateBiggerAndSmallerAssociations(p2, p1, reverseOrder);
          return -reverseOrder;
        }
      }
      if (targetNodeModelOrder != null) {
        if (targetNodeModelOrder!.containsKey(p1TargetNode)) {
          p1Order = targetNodeModelOrder![p1TargetNode]!;
        }
        if (targetNodeModelOrder!.containsKey(p2TargetNode)) {
          p2Order = targetNodeModelOrder![p2TargetNode]!;
        }
      }
      if (p1Order > p2Order) {
        updateBiggerAndSmallerAssociations(p1, p2, reverseOrder);
        return reverseOrder;
      } else {
        updateBiggerAndSmallerAssociations(p2, p1, reverseOrder);
        return -reverseOrder;
      }
    }
    if (!p1.incomingEdges.isEmpty && !p2.outgoingEdges.isEmpty) {
      updateBiggerAndSmallerAssociations(p1, p2, reverseOrder);
      return 1;
    } else if (!p1.outgoingEdges.isEmpty && !p2.incomingEdges.isEmpty) {
      updateBiggerAndSmallerAssociations(p2, p1, reverseOrder);
      return -1;
    } else if (_hasOrder(p1) && _hasOrder(p2)) {
      int numberOfPorts = p1.node.ports.length;
      int p1MO = _groupedOrder(p1, p2, graph, numberOfPorts);
      int p2MO = _groupedOrder(p2, p1, graph, numberOfPorts);
      if (p1.side == PortSide.west && p2.side == PortSide.west ||
          p1.side == PortSide.south && p2.side == PortSide.south) {
        reverseOrder = -reverseOrder;
      }
      if (p1MO > p2MO) {
        updateBiggerAndSmallerAssociations(p1, p2, reverseOrder);
        return reverseOrder;
      } else {
        updateBiggerAndSmallerAssociations(p2, p1, reverseOrder);
        return -reverseOrder;
      }
    } else {
      updateBiggerAndSmallerAssociations(p2, p1, reverseOrder);
      return -reverseOrder;
    }
  }

  int checkPortModelOrder(LPort p1, LPort p2) {
    int numberOfPorts = p1.node.ports.length;
    if (_hasOrder(p1) && _hasOrder(p2)) {
      int p1Order = _groupedOrder(p1, p2, graph, numberOfPorts);
      int p2Order = _groupedOrder(p2, p1, graph, numberOfPorts);
      return p1Order.compareTo(p2Order);
    }
    return 0;
  }

  void updateBiggerAndSmallerAssociations(
    LPort biggerOri,
    LPort smallerOri,
    int reverseOrder,
  ) {
    LPort bigger = biggerOri;
    LPort smaller = smallerOri;
    if (reverseOrder < 0) {
      bigger = smallerOri;
      smaller = biggerOri;
    }
    Set<LPort> biggerPortBiggerThan = biggerThan[bigger]!;
    Set<LPort> smallerPortBiggerThan = biggerThan[smaller]!;
    Set<LPort> biggerPortSmallerThan = smallerThan[bigger]!;
    Set<LPort> smallerPortSmallerThan = smallerThan[smaller]!;
    biggerPortBiggerThan.add(smaller);
    smallerPortSmallerThan.add(bigger);
    for (final verySmall in smallerPortBiggerThan) {
      biggerPortBiggerThan.add(verySmall);
      smallerThan[verySmall]!.add(bigger);
      smallerThan[verySmall]!.addAll(biggerPortSmallerThan);
    }
    for (final veryBig in biggerPortSmallerThan) {
      smallerPortSmallerThan.add(veryBig);
      biggerThan[veryBig]!.add(smaller);
      biggerThan[veryBig]!.addAll(smallerPortBiggerThan);
    }
  }

  int checkReferenceLayer(
    Iterable<LNode> layer,
    LNode p1Node,
    LNode p2Node,
    LPort p1,
    LPort p2,
  ) {
    for (final node in layer) {
      if (node == p1Node) {
        return -1;
      } else if (node == p2Node) {
        return 1;
      }
    }
    return 0;
  }
}

class SortByInputModelProcessor implements ILayoutProcessor {
  @override
  void process(LGraph graph) {
    final strategy = graph.getProperty(considerModelOrder);
    if (strategy == ModelOrderStrategy.none) return;
    for (var i = 0; i < graph.layers.length; i++) {
      final layer = graph.layers[i]..id = i;
      final previousLayer = graph.layers[i == 0 ? 0 : i - 1];
      final explicitOrder =
          strategy != ModelOrderStrategy.preferEdges &&
          graph.getProperty(crossingGroupStrategy) != 'ENFORCED' &&
          _sortByExplicitOrder(layer.nodes);
      if (!explicitOrder) {
        insertionSort(
          layer.nodes,
          _NodeComparator(graph, List.of(previousLayer.nodes), strategy, true),
        );
      }
      // Port comparisons never change the previous layer's node order.
      final referenceNodes = previousLayer.nodes;
      for (final node in layer.nodes) {
        final constraints = node.getProperty(portConstraints);
        if (constraints != PortConstraints.fixedOrder &&
            constraints != PortConstraints.fixedPos) {
          final comparator = _PortComparator(
            graph,
            referenceNodes,
            strategy,
            _targets(node),
            graph.getProperty(portModelOrderEnabled),
          );
          _sortPorts(node.ports, comparator.compare);
        }
      }
      if (!explicitOrder) {
        insertionSort(
          layer.nodes,
          _NodeComparator(graph, List.of(previousLayer.nodes), strategy, false),
        );
      }
    }
  }

  // With an explicit model index on every node, the upstream comparator
  // only compares those indices. Its insertion sort preserves tied nodes'
  // input order and port sorting cannot change its result.
  static bool _sortByExplicitOrder(List<LNode> nodes) {
    var sorted = true;
    int? previous;
    for (final node in nodes) {
      if (!_hasOrder(node)) return false;
      final order = node.getProperty(modelOrder);
      if (previous != null && previous > order) sorted = false;
      previous = order;
    }
    if (!sorted) {
      final entries = [
        for (var i = 0; i < nodes.length; i++)
          (order: nodes[i].getProperty(modelOrder), index: i, node: nodes[i]),
      ];
      entries.sort((a, b) {
        final comparison = a.order.compareTo(b.order);
        return comparison == 0 ? a.index.compareTo(b.index) : comparison;
      });
      for (var i = 0; i < nodes.length; i++) {
        nodes[i] = entries[i].node;
      }
    }
    return true;
  }

  static Map<LNode, int> _targets(LNode node) {
    final cached = node.getProperty(_targetOrders);
    if (cached != null) return cached;
    final targets = <LNode, int>{};
    for (final port in node.ports.where((p) => p.outgoingEdges.isNotEmpty)) {
      final target = getTargetNode(port);
      port.setProperty(_longTargetNode, target);
      final edge = port.outgoingEdges.first;
      if (target != null && !edge.reversed) {
        final order = _order(edge);
        if (order < (targets[target] ?? 0x7fffffff)) targets[target] = order;
      }
    }
    node.setProperty(_targetOrders, targets);
    return targets;
  }

  static LNode? getTargetNode(LPort port) {
    late LNode node;
    LEdge edge = port.outgoingEdges.first;
    do {
      node = edge.target!.node;
      if (node.hasProperty(longEdgeTarget)) {
        return node.getProperty(longEdgeTarget)!.node;
      }
      if (node.type != NodeType.normal &&
          node.ports.any((p) => p.outgoingEdges.isNotEmpty)) {
        edge = node.ports.expand((p) => p.outgoingEdges).first;
      } else if (node.type != NodeType.normal) {
        return null;
      }
    } while (node.type != NodeType.normal);
    return node;
  }

  static void insertionSort(List<LNode> layer, _NodeComparator comparator) {
    LNode temp;
    for (int i = 1; i < layer.length; i++) {
      temp = layer[i];
      int j = i;
      while (j > 0 && comparator.compare(layer[j - 1], temp) > 0) {
        layer[j] = layer[j - 1];
        j--;
      }
      layer[j] = temp;
    }
    comparator.clearTransitiveOrdering();
  }

  // Java Collections.sort detects an initial ascending or descending run
  // before inserting the remaining ports using binary search.
  static void _sortPorts(
    List<LPort> ports,
    int Function(LPort, LPort) compare,
  ) {
    if (ports.length < 2) return;
    int run = 2;
    final descending = compare(ports[1], ports[0]) < 0;
    while (run < ports.length &&
        (compare(ports[run], ports[run - 1]) < 0) == descending) {
      run++;
    }
    if (descending) {
      ports.setRange(0, run, ports.take(run).toList().reversed);
    }
    for (int i = run; i < ports.length; i++) {
      final port = ports[i];
      var lower = 0, upper = i;
      while (lower < upper) {
        final middle = (lower + upper) ~/ 2;
        if (compare(port, ports[middle]) < 0) {
          upper = middle;
        } else {
          lower = middle + 1;
        }
      }
      for (var j = i; j > lower; j--) {
        ports[j] = ports[j - 1];
      }
      ports[lower] = port;
    }
  }
}
