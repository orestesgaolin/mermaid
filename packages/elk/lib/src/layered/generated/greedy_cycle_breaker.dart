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
/*******************************************************************************
 * Copyright (c) 2022, 2025 Kiel University and others.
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
// Generated from the ELK Layered 0.12.2 greedy cycle breakers.
import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import '../cycle_edge_reversal.dart';
import '../cycle_int.dart';
import '../java_random.dart';
import '../lgraph.dart';
import '../p3_layer_sweep_crossing_minimizer.dart' show modelOrder;
import '../phase.dart';
import '../property.dart';
import 'ordered_cycle_breakers.dart';

const cycleBreakingRandom = Property<JavaRandom?>('p1.random');

class GeneratedGreedyCycleBreaker implements ILayoutProcessor {
  GeneratedGreedyCycleBreaker({JavaRandom? random}) : _givenRandom = random;

  final JavaRandom? _givenRandom;
  late JavaRandom _random;
  late LGraph _layeredGraph;
  static final _empty = Int32List(0);
  late Int32List _indeg, _outdeg, _mark;
  final _sources = ListQueue<LNode>();
  final _sinks = ListQueue<LNode>();

  JavaRandom _randomForGraph(LGraph graph) {
    final existing = _givenRandom ?? graph.getProperty(cycleBreakingRandom);
    if (existing != null) return existing;
    final random = JavaRandom(1);
    graph.setProperty(cycleBreakingRandom, random);
    return random;
  }

  @override
  void process(LGraph graph) {
    _layeredGraph = graph;
    final nodes = graph.layerlessNodes;
    int unprocessedNodeCount = nodes.length;
    _indeg = Int32List(unprocessedNodeCount);
    _outdeg = Int32List(unprocessedNodeCount);
    _mark = Int32List(unprocessedNodeCount);
    int index = 0;
    for (final node in nodes) {
      node.id = index;
      for (final port in node.ports) {
        for (final edge in port.incomingEdges) {
          if (edge.source!.node == node) {
            continue;
          }
          int priority = edge.getProperty(LProps.priorityDirection);
          _indeg[index] += priority > 0 ? priority + 1 : 1;
        }
        for (final edge in port.outgoingEdges) {
          if (edge.target!.node == node) {
            continue;
          }
          int priority = edge.getProperty(LProps.priorityDirection);
          _outdeg[index] += priority > 0 ? priority + 1 : 1;
        }
      }
      if (_outdeg[index] == 0) {
        _sinks.add(node);
      } else if (_indeg[index] == 0) {
        _sources.add(node);
      }
      index++;
    }
    int nextRight = -1, nextLeft = 1;
    final maxNodes = <LNode>[];
    _random = _randomForGraph(graph);
    while (unprocessedNodeCount > 0) {
      while (_sinks.isNotEmpty) {
        LNode sink = _sinks.removeFirst();
        _mark[sink.id] = nextRight--;
        _updateNeighbors(sink);
        unprocessedNodeCount--;
      }
      while (_sources.isNotEmpty) {
        LNode source = _sources.removeFirst();
        _mark[source.id] = nextLeft++;
        _updateNeighbors(source);
        unprocessedNodeCount--;
      }
      if (unprocessedNodeCount > 0) {
        int maxOutflow = -2147483648;
        for (final node in nodes) {
          if (_mark[node.id] == 0) {
            int outflow = (_outdeg[node.id] - _indeg[node.id]).toSigned(32);
            if (outflow >= maxOutflow) {
              if (outflow > maxOutflow) {
                maxNodes.clear();
                maxOutflow = outflow;
              }
              maxNodes.add(node);
            }
          }
        }
        assert(maxOutflow > -2147483648);
        LNode maxNode = _chooseNodeWithMaxOutflow(maxNodes);
        _mark[maxNode.id] = nextLeft++;
        _updateNeighbors(maxNode);
        unprocessedNodeCount--;
      }
    }
    int shiftBase = nodes.length + 1;
    for (index = 0; index < nodes.length; index++) {
      if (_mark[index] < 0) {
        _mark[index] += shiftBase;
      }
    }
    for (final node in nodes) {
      final ports = node.ports.toList();
      for (final port in ports) {
        final outgoingEdges = port.outgoingEdges.toList();
        for (final edge in outgoingEdges) {
          int targetIx = edge.target!.node.id;
          if (_mark[node.id] > _mark[targetIx]) {
            reverseCycleEdge(graph, edge);
            graph.setProperty(LProps.cyclic, true);
          }
        }
      }
    }
    _dispose();
  }

  LNode _chooseNodeWithMaxOutflow(List<LNode> nodes) {
    return nodes[_random.nextInt(nodes.length)];
  }

  void _updateNeighbors(LNode node) {
    for (final port in node.ports) {
      for (final edge in port.connectedEdges) {
        LPort connectedPort = edge.source! == port
            ? edge.target!
            : edge.source!;
        LNode endpoint = connectedPort.node;
        if (node == endpoint) {
          continue;
        }
        int priority = edge.getProperty(LProps.priorityDirection);
        if (priority < 0) {
          priority = 0;
        }
        int index = endpoint.id;
        if (_mark[index] == 0) {
          if (edge.target! == connectedPort) {
            _indeg[index] -= priority + 1;
            if (_indeg[index] <= 0 && _outdeg[index] > 0) {
              _sources.add(endpoint);
            }
          } else {
            _outdeg[index] -= priority + 1;
            if (_outdeg[index] <= 0 && _indeg[index] > 0) {
              _sinks.add(endpoint);
            }
          }
        }
      }
    }
  }

  void _dispose() {
    _indeg = _empty;
    _outdeg = _empty;
    _mark = _empty;
    _sources.clear();
    _sinks.clear();
  }
}

class GeneratedGreedyModelOrderCycleBreaker
    extends GeneratedGreedyCycleBreaker {
  GeneratedGreedyModelOrderCycleBreaker({super.random});

  @override
  LNode _chooseNodeWithMaxOutflow(List<LNode> nodes) {
    LNode? returnNode;
    int minimumModelOrder = 2147483647;
    int offset = math.max(
      _layeredGraph.layerlessNodes.length,
      _layeredGraph.getProperty(cycleMaxModelOrder),
    );
    int bigOffset = cycleIntProduct(
      offset,
      _layeredGraph.getProperty(cycleModelOrderGroups),
    );
    GroupModelOrderCalculator moCalculator = GroupModelOrderCalculator();
    bool enforceGroupModelOrder = _layeredGraph.getProperty(
      cycleEnforceGroupOrder,
    );
    for (final node in nodes) {
      if (node.hasProperty(modelOrder)) {
        int candidateOrder = enforceGroupModelOrder
            ? moCalculator.computeConstraintGroupModelOrder(
                node,
                bigOffset,
                offset,
              )
            : moCalculator.computeConstraintModelOrder(node, offset);
        if (minimumModelOrder > candidateOrder) {
          minimumModelOrder = candidateOrder;
          returnNode = node;
        }
      }
    }
    if (returnNode == null) {
      return super._chooseNodeWithMaxOutflow(nodes);
    }
    return returnNode;
  }
}
