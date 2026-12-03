// Copyright (c) Kiel University and others.
// SPDX-License-Identifier: EPL-2.0 OR GPL-3.0-or-later
// Translated from ELK 0.12.2 PartitionPreprocessor, Midprocessor and Postprocessor.
import 'cycle_edge_reversal.dart';
import 'lgraph.dart';
import 'phase.dart';
import 'property.dart';

const layerPartition = Property<int?>('partitioning.partition');
const _temporaryPort = Property<bool>('partitionDummy', false);

class PartitionPreprocessor implements ILayoutProcessor {
  @override
  void process(LGraph graph) {
    final reverse = <LEdge>[];
    for (final node in graph.layerlessNodes) {
      final partition = node.getProperty(layerPartition);
      if (partition == null) continue;
      bool reachesLower() {
        final visited = {node}, queue = [node];
        for (var i = 0; i < queue.length; i++) {
          final current = queue[i];
          if ((current.getProperty(layerPartition) ?? partition) < partition) {
            return true;
          }
          for (final e in current.outgoingEdges) {
            if (visited.add(e.target!.node)) queue.add(e.target!.node);
          }
        }
        return false;
      }

      bool? indirect;
      for (final edge in node.outgoingEdges) {
        final target = edge.target!.node.getProperty(layerPartition);
        if (target == null
            ? (indirect ??= reachesLower())
            : target < partition) {
          reverse.add(edge);
        }
      }
    }
    for (final edge in reverse) {
      reverseCycleEdge(graph, edge);
      edge.setProperty(
        LProps.priorityDirection,
        1000 + edge.getProperty(LProps.priorityDirection),
      );
    }
  }
}

class PartitionMidprocessor implements ILayoutProcessor {
  @override
  void process(LGraph graph) {
    final groups = <int, List<LNode>>{};
    for (final node in graph.layerlessNodes) {
      if (node.getProperty(layerPartition) case final id?) {
        (groups[id] ??= []).add(node);
      }
    }
    final ids = groups.keys.toList()..sort();
    LPort port(LNode node, PortSide side) {
      final p = LPort(node)..side = side;
      p.setProperty(_temporaryPort, true);
      node.ports.add(p);
      return p;
    }

    for (var i = 1; i < ids.length; i++) {
      for (final source in groups[ids[i - 1]]!) {
        final start = port(source, PortSide.east);
        for (final target in groups[ids[i]]!) {
          LEdge()
            ..source = start
            ..target = port(target, PortSide.west);
        }
      }
    }
  }
}

class PartitionPostprocessor implements ILayoutProcessor {
  @override
  void process(LGraph graph) {
    for (final layer in graph.layers) {
      for (final node in layer.nodes) {
        node.ports.removeWhere((p) => p.getProperty(_temporaryPort));
      }
    }
  }
}
