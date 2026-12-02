// Generated from ELK Layered 0.12.2 cycle-breaking processors.
/*******************************************************************************
 * Copyright (c) 2017, 2020 Kiel University and others.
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
/*******************************************************************************
 * Copyright (c) 2021, 2025 Kiel University and others.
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
 * Copyright (c) 2025 Kiel University and others.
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

import 'dart:math' as math;

import '../cycle_edge_reversal.dart';
import '../cycle_int.dart';
import '../intermediate_constraints.dart' show LayerConstraint, layerConstraint;
import '../lgraph.dart';
import '../p3_layer_sweep_crossing_minimizer.dart' as p3 show modelOrder;
import '../phase.dart';
import '../property.dart';

const cycleMaxModelOrder = Property<int>('modelOrder.maximum', 0);
const cycleModelOrderGroups = Property<int>('modelOrderGroups.cb.number', 0);
const cycleEnforceGroupOrder = Property<bool>('p1.enforceGroupOrder', false);
const cycleGroupId = Property<int>('p1.groupId', 0);
const cycleInteractiveTopLeft = Property<bool>('p1.interactiveTopLeft', false);

// InteractiveCycleBreaker only reads the x coordinate of ELK's reference point.
double _interactiveX(LNode node) =>
    node.graph.getProperty(cycleInteractiveTopLeft)
    ? node.position.x
    : node.position.x + node.size.x / 2.0;

class GeneratedDepthFirstCycleBreaker implements ILayoutProcessor {
  late List<LNode> _sources;
  late List<bool> _visited;
  late List<bool> _active;
  late List<LEdge> _edgesToBeReversed;
  @override
  void process(LGraph graph) {
    List<LNode> nodes = graph.layerlessNodes;

    int nodeCount = nodes.length;

    _sources = [];
    _visited = List<bool>.filled(nodeCount, false);
    _active = List<bool>.filled(nodeCount, false);
    _edgesToBeReversed = [];

    int index = 0;
    for (final node in nodes) {
      node.id = index;
      if (node.incomingEdges.isEmpty) {
        _sources.add(node);
      }
      index++;
    }

    for (final source in _sources) {
      _dfs(source);
    }

    for (int i = 0; i < nodeCount; i++) {
      if (!_visited[i]) {
        LNode n = nodes[i];
        assert(n.id == i);
        _dfs(n);
      }
    }

    for (final edge in _edgesToBeReversed) {
      reverseCycleEdge(graph, edge);
      graph.setProperty(LProps.cyclic, true);
    }

    _sources = [];
    _visited = [];
    _active = [];
    _edgesToBeReversed = [];
  }

  void _dfs(LNode n) {
    if (_visited[n.id]) {
      return;
    }

    _visited[n.id] = true;
    _active[n.id] = true;

    for (final out in n.outgoingEdges) {
      if (out.isSelfLoop) {
        continue;
      }

      LNode target = out.target!.node;

      if (_active[target.id]) {
        _edgesToBeReversed.add(out);
      } else {
        _dfs(target);
      }
    }

    _active[n.id] = false;
  }
}

class GeneratedInteractiveCycleBreaker implements ILayoutProcessor {
  @override
  void process(LGraph layeredGraph) {
    List<LEdge> revEdges = [];
    for (final source in layeredGraph.layerlessNodes) {
      source.id = 1;
      double sourcex = _interactiveX(source);
      for (final port in source.ports.where(
        (port) => port.outgoingEdges.isNotEmpty,
      )) {
        for (final edge in port.outgoingEdges) {
          LNode target = edge.target!.node;
          if (target != source) {
            double targetx = _interactiveX(target);
            if (targetx < sourcex) {
              revEdges.add(edge);
            }
          }
        }
      }
    }

    for (final edge in revEdges) {
      reverseCycleEdge(layeredGraph, edge);
    }

    revEdges.clear();
    for (final node in layeredGraph.layerlessNodes) {
      if (node.id > 0) {
        _findCycles(node, revEdges);
      }
    }

    for (final edge in revEdges) {
      reverseCycleEdge(layeredGraph, edge);
    }

    revEdges.clear();
  }

  void _findCycles(LNode node1, List<LEdge> revEdges) {
    node1.id = -1;
    for (final port in node1.ports.where(
      (port) => port.outgoingEdges.isNotEmpty,
    )) {
      for (final edge in port.outgoingEdges) {
        LNode node2 = edge.target!.node;
        if (node1 != node2) {
          if (node2.id < 0) {
            revEdges.add(edge);
          } else if (node2.id > 0) {
            _findCycles(node2, revEdges);
          }
        }
      }
    }

    node1.id = 0;
  }
}

class GeneratedModelOrderCycleBreaker implements ILayoutProcessor {
  @override
  void process(LGraph layeredGraph) {
    List<LEdge> revEdges = [];

    int offset = math.max(
      layeredGraph.layerlessNodes.length,
      layeredGraph.getProperty(cycleMaxModelOrder),
    );
    int bigOffset = cycleIntProduct(
      offset,
      layeredGraph.getProperty(cycleModelOrderGroups),
    );
    bool enforceGroupModelOrder = layeredGraph.getProperty(
      cycleEnforceGroupOrder,
    );
    for (final source in layeredGraph.layerlessNodes) {
      GroupModelOrderCalculator calculator = GroupModelOrderCalculator();
      int modelOrderSource = enforceGroupModelOrder
          ? calculator.computeConstraintGroupModelOrder(
              source,
              bigOffset,
              offset,
            )
          : calculator.computeConstraintModelOrder(source, offset);

      for (final port in source.ports.where(
        (port) => port.outgoingEdges.isNotEmpty,
      )) {
        for (final edge in port.outgoingEdges) {
          LNode target = edge.target!.node;
          int modelOrderTarget = enforceGroupModelOrder
              ? calculator.computeConstraintGroupModelOrder(
                  target,
                  bigOffset,
                  offset,
                )
              : calculator.computeConstraintModelOrder(target, offset);
          if (modelOrderTarget < modelOrderSource) {
            revEdges.add(edge);
          }
        }
      }
    }

    for (final edge in revEdges) {
      reverseCycleEdge(layeredGraph, edge);
      layeredGraph.setProperty(LProps.cyclic, true);
    }
    revEdges.clear();
  }
}

class GroupModelOrderCalculator {
  int _firstSeparateNodes = 0;
  int _lastSeparateNodes = 0;
  int computeConstraintModelOrder(LNode node, int offset) {
    int modelOrder = 0;
    switch (node.getProperty(layerConstraint)) {
      case LayerConstraint.firstSeparate:
        modelOrder = 2 * -offset + _firstSeparateNodes;
        _firstSeparateNodes++;
        break;
      case LayerConstraint.first:
        modelOrder = -offset;
        break;
      case LayerConstraint.last:
        modelOrder = offset;
        break;
      case LayerConstraint.lastSeparate:
        modelOrder = 2 * offset + _lastSeparateNodes;
        _lastSeparateNodes++;
        break;
      case LayerConstraint.none:
        break;
    }
    if (node.hasProperty(p3.modelOrder)) {
      modelOrder += node.getProperty(p3.modelOrder);
    }
    return modelOrder.toSigned(32);
  }

  int computeConstraintGroupModelOrder(
    LNode node,
    int offset,
    int smallOffset,
  ) {
    int modelOrder = 0;
    switch (node.getProperty(layerConstraint)) {
      case LayerConstraint.firstSeparate:
        modelOrder = 2 * -offset + _firstSeparateNodes;
        _firstSeparateNodes++;
        break;
      case LayerConstraint.first:
        modelOrder = -offset;
        break;
      case LayerConstraint.last:
        modelOrder = offset;
        break;
      case LayerConstraint.lastSeparate:
        modelOrder = 2 * offset + _lastSeparateNodes;
        _lastSeparateNodes++;
        break;
      case LayerConstraint.none:
        break;
    }
    if (node.hasProperty(p3.modelOrder)) {
      modelOrder +=
          cycleIntProduct(node.getProperty(cycleGroupId), smallOffset) +
          node.getProperty(p3.modelOrder);
    }
    return modelOrder.toSigned(32);
  }

  void resetInternalCounters() {
    _firstSeparateNodes = 0;
    _lastSeparateNodes = 0;
  }
}
