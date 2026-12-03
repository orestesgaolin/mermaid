// Copyright (c) Kiel University and others.
// SPDX-License-Identifier: EPL-2.0 OR GPL-3.0-or-later
//
// Translated from ELK 0.12.2 BFSNodeOrderCycleBreaker, DFSNodeOrderCycleBreaker,
// SCCNodeTypeCycleBreaker, SCConnectivity and Tarjan.
import 'dart:collection';
import 'dart:math' as math;

import 'cycle_edge_reversal.dart';
import 'cycle_int.dart';
import 'generated/ordered_cycle_breakers.dart';
import 'lgraph.dart';
import 'p3_layer_sweep_crossing_minimizer.dart' show modelOrder;
import 'phase.dart';
import 'property.dart';

const cyclePreferredSource = Property<int?>('p1.preferredSourceId');
const cyclePreferredTarget = Property<int?>('p1.preferredTargetId');
const cycleLayerId = Property<int>('p1.reversedLayerId', -1);

class NodeOrderCycleBreaker implements ILayoutProcessor {
  const NodeOrderCycleBreaker({required this.depthFirst});
  final bool depthFirst;

  @override
  void process(LGraph graph) {
    final nodes = graph.layerlessNodes;
    final sources = <LNode>{}, sinks = <LNode>{};
    for (final (i, n) in nodes.indexed) {
      n.id = i;
      if (n.incomingEdges.isEmpty) sources.add(n);
      if (n.outgoingEdges.isEmpty) sinks.add(n);
    }
    final visited = <LNode>{}, active = <LNode>{}, reverse = <LEdge>[];
    final queue = ListQueue<LNode>();
    final grouped = graph.getProperty(cycleEnforceGroupOrder);
    final offset = graph.getProperty(cycleMaxModelOrder);
    void visit(LNode n) {
      if (!visited.add(n)) return;
      if (depthFirst) active.add(n);
      final groups = <int, List<LEdge>>{};
      for (final e in n.outgoingEdges) {
        final target = e.target!.node;
        if (!target.hasProperty(modelOrder)) {
          groups[0x7fffffff - groups.length] = [e];
        } else {
          var order = target.getProperty(modelOrder);
          if (grouped) {
            order =
                (cycleIntProduct(offset, target.getProperty(cycleGroupId)) +
                        order)
                    .toSigned(32);
          }
          (groups[order] ??= []).add(e);
        }
      }
      for (final key in groups.keys.toList()..sort()) {
        final edges = groups[key]!, first = edges.first;
        if (first.isSelfLoop) continue;
        final target = first.target!.node;
        final back = depthFirst
            ? active.contains(target)
            : visited.contains(target) &&
                  !sources.contains(n) &&
                  !sinks.contains(target);
        if (back) {
          reverse.addAll(edges);
        } else if (depthFirst) {
          visit(target);
        } else {
          queue.addLast(target);
        }
      }
      if (depthFirst) active.remove(n);
    }

    for (final n in [...sources, ...nodes]) {
      visit(n);
      while (queue.isNotEmpty) {
        visit(queue.removeFirst());
      }
    }
    for (final e in reverse) {
      reverseCycleEdge(graph, e);
      graph.setProperty(LProps.cyclic, true);
    }
  }
}

class StrongComponentCycleBreaker implements ILayoutProcessor {
  const StrongComponentCycleBreaker({required this.preferNodeType});
  final bool preferNodeType;

  @override
  void process(LGraph graph) {
    final offset = math.max(
      graph.layerlessNodes.length,
      graph.getProperty(cycleMaxModelOrder),
    );
    final grouped = graph.getProperty(cycleEnforceGroupOrder);
    final big = cycleIntProduct(
      offset,
      graph.getProperty(cycleModelOrderGroups),
    );
    while (true) {
      final components = _components(graph);
      if (components.isEmpty) return;
      final reverse = <LEdge>[];
      for (final component in components) {
        final calculator = GroupModelOrderCalculator();
        int order(LNode n) => grouped
            ? calculator.computeConstraintGroupModelOrder(n, big, offset)
            : calculator.computeConstraintModelOrder(n, offset);
        var min = component.first, max = min;
        var low = order(min), high = low;
        for (final n in component.skip(1)) {
          final value = order(n);
          if (value < low) {
            min = n;
            low = value;
          }
          if (value > high) {
            max = n;
            high = value;
          }
        }
        // The JVM compares boxed group ids by identity for preferred types.
        bool matches(int id, int? preferred) =>
            id == preferred && id >= -128 && id <= 127;
        final source =
            preferNodeType &&
            matches(
              min.getProperty(cycleGroupId),
              graph.getProperty(cyclePreferredSource),
            );
        final target =
            preferNodeType &&
            matches(
              max.getProperty(cycleGroupId),
              graph.getProperty(cyclePreferredTarget),
            );
        if (source ||
            (!target && min.incomingEdges.length > max.outgoingEdges.length)) {
          reverse.addAll(
            min.incomingEdges.where((e) => component.contains(e.source!.node)),
          );
        } else {
          // SCCNodeType includes every outgoing edge of a preferred target.
          reverse.addAll(
            max.outgoingEdges.where(
              (e) => target || component.contains(e.target!.node),
            ),
          );
        }
      }
      for (final e in reverse) {
        reverseCycleEdge(graph, e, adaptPorts: false);
        final n = e.source!.node;
        n.setProperty(cycleLayerId, n.getProperty(cycleLayerId) + 1);
        graph.setProperty(LProps.cyclic, true);
      }
    }
  }

  List<Set<LNode>> _components(LGraph graph) {
    final result = <Set<LNode>>[], stack = <LNode>[], onStack = <LNode>{};
    final index = <LNode, int>{}, low = <LNode, int>{};
    void visit(LNode n) {
      index[n] = low[n] = index.length;
      stack.add(n);
      onStack.add(n);
      for (final e in n.outgoingEdges) {
        final target = e.target!.node;
        if (!index.containsKey(target)) {
          visit(target);
          low[n] = math.min(low[n]!, low[target]!);
        } else if (onStack.contains(target)) {
          low[n] = math.min(low[n]!, index[target]!);
        }
      }
      // ELK compares boxed Integer lowlinks and indices by identity.
      if (low[n] != index[n] || index[n]! > 127) return;
      final component = <LNode>{};
      do {
        final v = stack.removeLast();
        onStack.remove(v);
        component.add(v);
        if (v == n) break;
      } while (stack.isNotEmpty);
      if (component.length > 1) result.add(component);
    }

    for (final n in graph.layerlessNodes) {
      if (!index.containsKey(n)) {
        visit(n);
        stack.clear();
      }
    }
    return result;
  }
}
