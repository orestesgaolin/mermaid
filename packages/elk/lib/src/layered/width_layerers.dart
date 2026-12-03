// Copyright (c) Kiel University and others.
// SPDX-License-Identifier: EPL-2.0 OR GPL-3.0-or-later
//
// Translated from the ELK 0.12.2 CoffmanGrahamLayerer, MinWidthLayerer and
// StretchWidthLayerer. All three construct layers from sinks towards sources.
import 'dart:math' as math;
import 'dart:typed_data';

import '../api/options.dart';
import 'lgraph.dart';
import 'phase.dart';

class WidthLayerer implements ILayoutProcessor {
  const WidthLayerer(this.options);

  final ElkLayoutOptions options;

  int _intOption(String key, int fallback) =>
      int.tryParse('${options.option('layered.layering.$key')}') ?? fallback;

  @override
  void process(LGraph graph) {
    final nodes = graph.layerlessNodes;
    if (nodes.isEmpty) return;
    for (final (i, n) in nodes.indexed) {
      n.id = i;
    }
    final rows = switch (options.option('layered.layering.strategy')) {
      'COFFMAN_GRAHAM' => _coffmanGraham(
        nodes,
        _intOption('coffmanGraham.layerBound', 0x7fffffff),
      ),
      'MIN_WIDTH' => _minWidth(
        nodes,
        options.resolvedEdgeEdge,
        _intOption('minWidth.upperBoundOnWidth', 4),
        _intOption('minWidth.upperLayerEstimationScalingFactor', 2),
      ),
      'STRETCH_WIDTH' => _stretchWidth(nodes, options.resolvedEdgeEdge),
      final strategy => throw ArgumentError.value(
        strategy,
        'layering strategy',
      ),
    };
    for (final row in rows.reversed) {
      final layer = Layer(graph);
      graph.layers.add(layer);
      for (final n in row) {
        n.layer = layer;
        layer.nodes.add(n);
      }
    }
    nodes.clear();
  }
}

// Match java.util.PriorityQueue's decisions when the upstream comparator
// considers two candidates equivalent, including its choice of the left child.
class _NodeQueue {
  _NodeQueue(this.compare);
  final Comparator<LNode> compare;
  final heap = <LNode>[];

  void add(LNode n) {
    var i = heap.length;
    heap.add(n);
    while (i > 0) {
      final parent = (i - 1) ~/ 2;
      if (compare(n, heap[parent]) >= 0) break;
      heap[i] = heap[parent];
      i = parent;
    }
    heap[i] = n;
  }

  LNode removeFirst() {
    final first = heap.first;
    final last = heap.removeLast();
    if (heap.isEmpty) return first;
    var i = 0;
    while (2 * i + 1 < heap.length) {
      var child = 2 * i + 1;
      if (child + 1 < heap.length &&
          compare(heap[child], heap[child + 1]) > 0) {
        child++;
      }
      if (compare(last, heap[child]) <= 0) break;
      heap[i] = heap[child];
      i = child;
    }
    heap[i] = last;
    return first;
  }
}

List<List<LNode>> _coffmanGraham(List<LNode> nodes, int bound) {
  final transitive = <LEdge>{};
  var edgeId = 0;
  for (final n in nodes) {
    for (final e in n.outgoingEdges) {
      e.id = edgeId++;
    }
    final visited = <LNode>{};
    void visit(LNode v) {
      if (!visited.add(v)) return;
      for (final e in v.outgoingEdges) {
        final w = e.target!.node;
        for (final incoming in w.incomingEdges) {
          if (incoming.source!.node == n) transitive.add(incoming);
        }
        visit(w);
      }
    }

    for (final e in n.outgoingEdges) {
      visit(e.target!.node);
    }
  }

  final predecessors = [for (final _ in nodes) <int>[]];
  final order = List.filled(nodes.length, 0);
  final sources = _NodeQueue((a, b) {
    final first = predecessors[a.id], second = predecessors[b.id];
    var i = first.length, j = second.length;
    // The upstream comparator uses reverse ListIterators and tests hasNext()
    // after finding equal predecessor suffixes. Its final fallback returns 1
    // when at least one pair has been consumed, even for equal-length lists.
    while (i > 0 && j > 0) {
      final x = first[--i], y = second[--j];
      if (x != y || x > 127) return x.compareTo(y);
    }
    if (i == first.length && j == second.length) return a.id.compareTo(b.id);
    return i == first.length ? -1 : 1;
  });
  final incoming = [
    for (final n in nodes)
      n.incomingEdges.where((e) => !transitive.contains(e)).length,
  ];
  final outgoing = [
    for (final n in nodes)
      n.outgoingEdges.where((e) => !transitive.contains(e)).length,
  ];
  for (final n in nodes) {
    if (incoming[n.id] == 0) sources.add(n);
  }
  var nextOrder = 0;
  while (sources.heap.isNotEmpty) {
    final n = sources.removeFirst();
    order[n.id] = nextOrder++;
    for (final e in n.outgoingEdges) {
      if (transitive.contains(e)) continue;
      final v = e.target!.node;
      predecessors[v.id].add(order[n.id]);
      if (--incoming[v.id] == 0) sources.add(v);
    }
  }
  final sinks = _NodeQueue((a, b) => order[b.id].compareTo(order[a.id]));
  for (final n in nodes) {
    if (outgoing[n.id] == 0) sinks.add(n);
  }
  var row = <LNode>[];
  final rows = [row];
  while (sinks.heap.isNotEmpty) {
    final n = sinks.removeFirst();
    if (row.length >= bound ||
        n.outgoingEdges.any((e) => row.contains(e.target!.node))) {
      row = [];
      rows.add(row);
    }
    row.add(n);
    for (final e in n.incomingEdges) {
      if (transitive.contains(e)) continue;
      final v = e.source!.node;
      if (--outgoing[v.id] == 0) sinks.add(v);
    }
  }
  return rows;
}

List<List<LNode>> _minWidth(
  List<LNode> nodes,
  double spacing,
  int bound,
  int compensator,
) {
  final minimum = nodes
      .where((n) => n.type == NodeType.normal)
      .fold(double.infinity, (v, n) => math.min(v, n.size.y));
  final scale = math.max(1.0, minimum);
  final size = [for (final n in nodes) n.size.y / scale];
  final average = size.reduce((a, b) => a + b) / nodes.length;
  final dummy = spacing / scale;
  final outDegree = [
    for (final n in nodes) n.outgoingEdges.where((e) => !e.isSelfLoop).length,
  ];
  final inDegree = [
    for (final n in nodes) n.incomingEdges.where((e) => !e.isSelfLoop).length,
  ];
  final successors = [
    for (final n in nodes)
      {
        for (final e in n.outgoingEdges)
          if (!e.isSelfLoop) e.target!.node,
      },
  ];
  final sorted = nodes.toList()
    ..sort((a, b) {
      final byDegree = outDegree[b.id].compareTo(outDegree[a.id]);
      return byDegree != 0 ? byDegree : a.id.compareTo(b.id);
    });

  var best = <List<LNode>>[];
  var bestWidth = double.infinity;
  for (final w in bound < 0 ? [1, 2, 3, 4] : [bound]) {
    for (final c in compensator < 0 ? [1, 2] : [compensator]) {
      final limit = w * average;
      final remaining = sorted.toSet(), placed = <LNode>{};
      final rows = <List<LNode>>[];
      var row = <LNode>[];
      var width = 0.0,
          widthUp = 0.0,
          spanning = 0.0,
          outgoing = 0.0,
          real = 0.0,
          widest = 0.0;
      while (remaining.isNotEmpty) {
        final n = remaining
            .where((v) => placed.containsAll(successors[v.id]))
            .firstOrNull;
        if (n != null) {
          remaining.remove(n);
          row.add(n);
          width += size[n.id] - outDegree[n.id] * dummy;
          widthUp += inDegree[n.id] * dummy;
          outgoing += outDegree[n.id] * dummy;
          real += size[n.id];
        }
        if (n == null ||
            remaining.isEmpty ||
            (width >= limit && size[n.id] > outDegree[n.id] * dummy) ||
            widthUp >= c * limit) {
          if (row.isEmpty) {
            throw StateError('MinWidth requires an acyclic graph');
          }
          rows.add(row);
          placed.addAll(row);
          row = [];
          spanning -= outgoing;
          widest = math.max(widest, spanning * dummy + real);
          spanning += widthUp;
          width = widthUp;
          widthUp = outgoing = real = 0.0;
        }
      }
      if (widest < bestWidth ||
          (widest == bestWidth && rows.length < best.length)) {
        best = rows;
        bestWidth = widest;
      }
    }
  }
  return best;
}

List<List<LNode>> _stretchWidth(List<LNode> nodes, double spacing) {
  final outDegree = {for (final n in nodes) n: n.outgoingEdges.length};
  final inDegree = {for (final n in nodes) n: n.incomingEdges.length};
  final ranks = {
    for (final n in nodes)
      n: n.incomingEdges.fold(
        outDegree[n]!,
        (m, e) => math.max(m, outDegree[e.source!.node]!),
      ),
  };
  final sorted = nodes.toList()
    ..sort((a, b) {
      final byRank = ranks[b]!.compareTo(ranks[a]!);
      return byRank != 0 ? byRank : a.id.compareTo(b.id);
    });
  for (final (i, n) in sorted.indexed) {
    n.id = i;
  }
  final real = nodes.where((n) => n.type == NodeType.normal);
  final minimum = real.fold(double.infinity, (m, n) => math.min(m, n.size.y));
  final maximum = real.fold(
    double.negativeInfinity,
    (m, n) => math.max(m, n.size.y),
  );
  final scale = math.max(1.0, minimum);
  final dummy = spacing / scale;
  final sizes = {for (final n in nodes) n: n.size.y / scale};
  var maxWidth = math.max(1.0, maximum) / scale;
  final influence = Float32List.fromList([
    outDegree.values.reduce((a, b) => a + b) / nodes.length,
  ]).first;

  while (true) {
    final remaining = sorted.toSet();
    final pending = Map.of(outDegree);
    var row = <LNode>[];
    final rows = [row];
    var width = 0.0, widthUp = 0.0;
    while (remaining.isNotEmpty) {
      final n = remaining.where((v) => pending[v]! <= 0).firstOrNull;
      final nextWidth = n == null
          ? 0.0
          : width - outDegree[n]! * dummy + sizes[n]!;
      final nextUp = n == null ? 0.0 : widthUp + inDegree[n]! * dummy;
      final full =
          nextWidth > maxWidth || nextUp > maxWidth * influence * dummy;
      if (n == null || (full && row.isNotEmpty)) {
        if (row.isEmpty) {
          throw StateError('StretchWidth requires an acyclic graph');
        }
        for (final placed in row) {
          for (final e in placed.incomingEdges) {
            final pred = e.source!.node;
            pending[pred] = pending[pred]! - 1;
          }
        }
        row = [];
        rows.add(row);
        width = widthUp;
        widthUp = 0;
      } else if (full) {
        break;
      } else {
        row.add(n);
        remaining.remove(n);
        width = nextWidth;
        widthUp = nextUp;
      }
    }
    if (remaining.isEmpty) return rows;
    maxWidth++;
  }
}
