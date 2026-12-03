// Copyright (c) 2010, 2020 Kiel University and others.
// SPDX-License-Identifier: EPL-2.0 OR GPL-3.0-or-later
//
// Translated from ELK 0.12.2 LongestPathLayerer and LongestPathSourceLayerer.
import 'lgraph.dart';
import 'phase.dart';

class LongestPathLayerer implements ILayoutProcessor {
  const LongestPathLayerer({required this.fromSource});

  final bool fromSource;

  @override
  void process(LGraph graph) {
    final heights = <LNode, int>{};
    final rows = <List<LNode>>[];
    int visit(LNode node) {
      final known = heights[node];
      if (known != null) return known;
      var height = 0;
      final edges = fromSource ? node.incomingEdges : node.outgoingEdges;
      for (final edge in edges) {
        final next = (fromSource ? edge.source : edge.target)!.node;
        if (next != node) {
          final candidate = visit(next) + 1;
          if (candidate > height) height = candidate;
        }
      }
      while (rows.length <= height) {
        rows.add([]);
      }
      rows[height].add(node);
      heights[node] = height;
      return height;
    }

    for (final (index, node) in graph.layerlessNodes.indexed) {
      node.id = index;
    }
    for (final node in graph.layerlessNodes) {
      visit(node);
    }
    for (final row in fromSource ? rows : rows.reversed) {
      final layer = Layer(graph);
      graph.layers.add(layer);
      for (final node in row) {
        node.layer = layer;
        layer.nodes.add(node);
      }
    }
    graph.layerlessNodes.clear();
  }
}
