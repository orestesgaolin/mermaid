// Copyright (c) Kiel University and others.
// SPDX-License-Identifier: EPL-2.0 OR GPL-3.0-or-later
//
// Translated from ELK 0.12.2 NodePromotion.java.
import 'dart:math' as math;

import '../api/options.dart';
import 'lgraph.dart';
import 'model_order_sort.dart';
import 'phase.dart';
import 'p3_layer_sweep_crossing_minimizer.dart' show modelOrder;

class NodePromotion implements ILayoutProcessor {
  const NodePromotion(this.options);
  final ElkLayoutOptions options;

  @override
  void process(LGraph graph) {
    if (graph.layers.isEmpty) return;
    final strategy = options
        .option('layered.layering.nodePromotion.strategy')
        .toString();
    var index = 0;
    for (final layer in graph.layers) {
      for (final n in layer.nodes) {
        n.id = index++;
      }
    }
    final byOrder = strategy.startsWith('MODEL_ORDER_');
    final rows = byOrder
        ? _promoteByOrder(graph, strategy == 'MODEL_ORDER_LEFT_TO_RIGHT')
        : _DummyPromotion(graph, options).run(strategy);
    graph.layers.clear();
    final keys = rows.keys.toList()..sort();
    for (final key in byOrder ? keys : keys.reversed) {
      if (rows[key]!.isEmpty) continue;
      final layer = Layer(graph)..id = key;
      graph.layers.add(layer);
      for (final node in rows[key]!) {
        node.layer = layer;
        layer.nodes.add(node);
      }
    }
  }
}

class _DummyPromotion {
  _DummyPromotion(this.graph, this.options) {
    final count = graph.layers.length;
    width = List.filled(count, 0, growable: true);
    pixelWidth = List.filled(count, 0, growable: true);
    var spanning = 0;
    for (final (i, layer) in graph.layers.indexed) {
      final rank = count - i - 1;
      var incoming = 0, outgoing = 0;
      var pixels = 0.0;
      for (final n in layer.nodes) {
        nodes.add(n);
        ranks.add(rank);
        inputs.add(n.incomingEdges.length);
        outputs.add(n.outgoingEdges.length);
        incoming += inputs[n.id];
        outgoing += outputs[n.id];
        pixels += n.size.y + options.resolvedNodeNode;
      }
      spanning -= incoming;
      width[rank] = layer.nodes.length + spanning;
      pixelWidth[rank] =
          pixels + spanning * options.resolvedEdgeNodeBetweenLayers;
      maxWidth = math.max(maxWidth, width[rank]);
      maxPixels = math.max(maxPixels, pixelWidth[rank]);
      dummyCount += spanning;
      spanning += outgoing;
    }
  }
  final LGraph graph;
  final ElkLayoutOptions options;
  final nodes = <LNode>[];
  final inputs = <int>[], outputs = <int>[];
  var ranks = <int>[];
  late List<int> width;
  late List<double> pixelWidth;
  var maxWidth = 0, maxPixels = 0.0, dummyCount = 0;
  late int height;

  Map<int, List<LNode>> run(String strategy) {
    height = graph.layers.length;
    if (strategy == 'NIKOLOV_IMPROVED' ||
        strategy == 'NIKOLOV_IMPROVED_PIXEL') {
      _iterate('NO_BOUNDARY');
      if (strategy == 'NIKOLOV_IMPROVED' && width.reduce(math.max) > maxWidth) {
        _iterate('NIKOLOV');
      }
      if (strategy == 'NIKOLOV_IMPROVED_PIXEL' &&
          pixelWidth.reduce(math.max) > maxPixels) {
        _iterate('NIKOLOV_PIXEL');
      }
    } else {
      _iterate(strategy);
    }
    final rows = <int, List<LNode>>{};
    for (final n in nodes) {
      final id = ranks[n.id];
      (rows[id] ??= []).add(n);
    }
    // NodePromotion uses the opposite numbering for non-model-order phases.
    return rows;
  }

  (int, bool) _promote(LNode node, String strategy) {
    final id = node.id, old = ranks[id], next = old + 1;
    final size = node.size.y + options.resolvedNodeNode,
        dummy = options.resolvedEdgeNodeBetweenLayers;
    width[old] += outputs[id] - 1;
    pixelWidth[old] = pixelWidth[old] - size + outputs[id] * dummy;
    if (next >= height) {
      height++;
      width.add(1);
      pixelWidth.add(size);
    } else {
      width[next] += 1 - inputs[id];
      pixelWidth[next] = pixelWidth[next] + size - inputs[id] * dummy;
    }
    var fits = switch (strategy) {
      'NIKOLOV' => width[next] <= maxWidth && width[old] <= maxWidth,
      'NIKOLOV_PIXEL' =>
        pixelWidth[next] <= maxPixels && pixelWidth[old] <= maxPixels,
      _ => true,
    };
    var diff = outputs[id] - inputs[id];
    for (final e in node.incomingEdges) {
      final src = e.source!.node;
      if (ranks[src.id] == next) {
        final (delta, ok) = _promote(src, strategy);
        diff += delta;
        fits = fits && ok;
      }
    }
    ranks[id] = next;
    return (diff, fits);
  }

  void _iterate(String strategy) {
    var savedRanks = List.of(ranks);
    var savedDummies = dummyCount, savedHeight = height;
    // The original keeps these by reference until accepting the first move.
    var savedWidths = width, savedPixels = pixelWidth;
    var iterations = 0, reduced = 0;
    final percent =
        int.tryParse(
          '${options.option('layered.layering.nodePromotion.maxIterations')}',
        ) ??
        0;
    final limit =
        ((strategy == 'NODECOUNT_PERCENTAGE' ? nodes.length : dummyCount) *
                percent /
                100)
            .ceil();
    while (true) {
      var promotions = 0;
      for (final node in nodes) {
        if (inputs[node.id] == 0) continue;
        final (delta, fits) = _promote(node, strategy);
        if (delta < 0 && fits) {
          promotions++;
          savedRanks = List.of(ranks);
          dummyCount += delta;
          reduced += savedDummies - dummyCount;
          savedDummies = dummyCount + delta;
          savedHeight = height;
          savedWidths = List.of(width);
          savedPixels = List.of(pixelWidth);
        } else {
          ranks = List.of(savedRanks);
          dummyCount = savedDummies;
          width = List.of(savedWidths);
          pixelWidth = List.of(savedPixels);
          height = savedHeight;
        }
      }
      iterations++;
      if (promotions == 0 ||
          (strategy == 'NODECOUNT_PERCENTAGE' && iterations >= limit) ||
          (strategy == 'DUMMYNODE_PERCENTAGE' && reduced >= limit)) {
        return;
      }
    }
  }
}

Map<int, List<LNode>> _promoteByOrder(LGraph graph, bool forward) {
  final step = forward ? 1 : -1;
  final ranks = <LNode, int>{}, rows = <int, List<LNode>>{};
  bool ordered(LNode n) => n.hasProperty(modelOrder);
  int order(LNode n) => n.getProperty(modelOrder);
  bool later(LNode a, LNode b) =>
      forward ? order(a) > order(b) : order(a) < order(b);
  Iterable<LNode> adjacent(LNode n, bool direction) => direction
      ? n.outgoingEdges.map((e) => e.target!.node)
      : n.incomingEdges.map((e) => e.source!.node);
  for (final (key, layer) in graph.layers.indexed) {
    final list = layer.nodes.toList();
    sortLayerModelOrder(
      list,
      (a, b) => ordered(a) && ordered(b) && later(a, b),
    );
    if (list.isNotEmpty) rows[key] = list;
    for (final n in list) {
      ranks[n] = key;
    }
  }
  bool permit(LNode n, List<LNode> row, List<LNode> next) {
    if (!ordered(n) || row.any((v) => ordered(v) && later(v, n))) return false;
    var byOrder = false, throughDummies = true, hasLabels = false;
    for (final v in next) {
      if (ordered(v)) {
        if (v != n) {
          byOrder = byOrder || later(n, v);
          throughDummies = false;
        }
      } else if (!byOrder && throughDummies && v.type == NodeType.label) {
        hasLabels = true;
        final before = adjacent(v, !forward).first;
        if (before == n &&
            (ranks[adjacent(v, forward).first]! - ranks[n]!) * step <= 2) {
          throughDummies = false;
        }
      }
    }
    if (hasLabels && throughDummies) {
      final adjacentNode = adjacent(n, forward).first;
      if (adjacentNode.type == NodeType.normal &&
          (ranks[adjacentNode]! - ranks[n]!) * step <= 2) {
        throughDummies = false;
      }
    }
    return byOrder || throughDummies;
  }

  void move(LNode n) {
    final queue = <LNode>{n};
    while (queue.isNotEmpty) {
      final v = queue.first;
      queue.remove(v);
      final old = ranks[v]!, next = old + step;
      rows[old]!.remove(v);
      (rows[next] ??= []).add(v);
      ranks[v] = next;
      // ELK compares boxed Integer layer keys by identity here. Promoting a
      // node creates a fresh key outside the JVM integer cache.
      if (next >= -128 && next <= 127) {
        queue.addAll(
          adjacent(v, forward).where((other) => ranks[other] == next),
        );
      }
    }
  }

  bool changed;
  do {
    changed = false;
    for (
      var rank = forward ? rows.length - 2 : 1;
      forward ? rank >= 0 : rank < rows.length;
      rank -= step
    ) {
      final row = rows[rank];
      if (row == null || row.isEmpty) continue;
      final extreme = forward
          ? rows.keys.reduce(math.max)
          : rows.keys.reduce(math.min);
      if (rank == extreme) continue;
      final next = rows[rank + step] ?? [];
      for (var i = 0; i < row.length; i++) {
        final n = row[i];
        if (permit(n, row, next)) {
          move(n);
          changed = true;
          i--;
        }
      }
    }
  } while (changed);
  return rows;
}
