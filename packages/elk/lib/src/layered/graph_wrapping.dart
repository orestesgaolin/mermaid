// Copyright (c) Kiel University and others. SPDX-License-Identifier: EPL-2.0
// Port of ELK 0.12.2 intermediate/wrapping.
import 'dart:math' as math;

import '../api/options.dart';
import 'cycle_edge_reversal.dart';
import 'intermediate_edges.dart';
import 'intermediate_labels.dart' show labelEdgeThickness;
import 'intermediate_ports.dart' show portConstraints, PortConstraints;
import 'generated/north_south_ports.dart' show northSouthNodeOrigin;
import 'lgraph.dart';
import 'p4_bk_node_placer.dart' show bkNodeEdgeSpacing;
import 'p3_layer_sweep_crossing_minimizer.dart' show edgeModelOrder;
import 'p5_orthogonal_routing.dart' show joinWrappedSpline;
import 'phase.dart';
import 'property.dart';

part 'multi_edge_wrapping.dart';

class _Cuts {
  _Cuts(this.graph, this.options, this.multi) {
    final correction = number('correctionFactor', 1);
    ratio = options.aspectRatio * correction;
    if (options.direction == ElkDirection.up ||
        options.direction == ElkDirection.down) {
      ratio = 1 / ratio;
    }
    for (final l in graph.layers) {
      double w = 0, h = 0;
      for (final n in l.nodes) {
        w = math.max(
          w,
          n.size.x +
              n.margin.left +
              n.margin.right +
              options.resolvedNodeNodeBetweenLayers,
        );
        h +=
            n.size.y +
            n.margin.top +
            n.margin.bottom +
            options.resolvedNodeNode;
        for (final e in n.incomingEdges) {
          final from = e.source!.node;
          final origin = from.getProperty(northSouthNodeOrigin);
          if (from.type == NodeType.northSouthPort && origin is LNode) {
            h += origin.size.y + origin.margin.top + origin.margin.bottom;
          }
        }
      }
      widths.add(w);
      heights.add(h);
    }
    forbidden = indices('validify.forbiddenIndices').toSet();
  }
  final LGraph graph;
  final ElkLayoutOptions options;
  final bool multi;
  final widths = <double>[], heights = <double>[];
  late double ratio;
  late final Set<int> forbidden;
  Object? option(String key) => options.option('layered.wrapping.$key');
  double number(String key, double fallback) =>
      double.tryParse('${option(key)}') ?? fallback;
  List<int> indices(String key) => [
    for (final m in RegExp(r'-?\d+').allMatches('${option(key)}'))
      int.parse(m[0]!),
  ];

  bool allowed(int i, {required bool multiple}) {
    if (i <= 0 || i >= graph.layers.length || forbidden.contains(i)) {
      return false;
    }
    final layer = graph.layers[i];
    if ([
      ...layer.nodes,
      ...graph.layers[i - 1].nodes,
    ].any((n) => n.type == NodeType.label)) {
      return false;
    }
    if (multiple) return true;
    final incoming = [for (final n in layer.nodes) ...n.incomingEdges];
    return incoming.isEmpty ||
        incoming.every(
          (e) =>
              e.source!.node == incoming.first.source!.node &&
              e.target!.node == incoming.first.target!.node,
        );
  }

  List<int> find() {
    final n = widths.length;
    if (n == 0 || (!multi && ratio > n)) return [];
    final total = widths.reduce((x, y) => x + y);
    final maxHeight = heights.reduce(math.max);
    final rows = math.min(n, math.sqrt(total / (ratio * maxHeight)).round());
    List<int> cuts = [];
    switch (option('cutting.strategy')) {
      case 'MANUAL':
        cuts = indices('cutting.cuts');
      case 'ARD':
        for (var i = 1; i < rows; i++) {
          final desired = (i * n / rows).round();
          var low = desired - 1, high = desired;
          while (low > 0 &&
              (!allowed(low, multiple: multi) || cuts.contains(low))) {
            low--;
          }
          while (high < n &&
              (!allowed(high, multiple: multi) || cuts.contains(high))) {
            high++;
          }
          final cut = low == 0
              ? high
              : high >= n || desired - low <= high - desired
              ? low
              : high;
          if (allowed(cut, multiple: multi) && !cuts.contains(cut)) {
            cuts.add(cut);
            cuts.sort();
          }
        }
      default:
        final cumulative = [widths.first];
        for (final w in widths.skip(1)) {
          cumulative.add(cumulative.last + w);
        }
        final freedom = number('cutting.msd.freedom', 1).toInt();
        var best = double.negativeInfinity;
        for (
          var m = math.max(0, rows - 1 - freedom);
          m <= math.min(n - 1, rows - 1 + freedom);
          m++
        ) {
          final rowSum = total / (m + 1), candidate = <int>[];
          var w = double.negativeInfinity,
              h = 0.0,
              last = 0.0,
              tall = heights.first;
          if (m == 0) {
            w = total;
            h = maxHeight;
          } else {
            for (var i = 1; i < n; i++) {
              if (cumulative[i - 1] - last >= rowSum &&
                  allowed(i, multiple: multi)) {
                candidate.add(i);
                w = math.max(w, cumulative[i - 1] - last);
                h += tall;
                last = cumulative[i - 1];
                tall = heights[i];
              }
              tall = math.max(tall, heights[i]);
            }
            h += tall;
          }
          final scale = math.min(1 / w, 1 / ratio / h);
          if (scale > best) {
            best = scale;
            cuts = candidate;
          }
        }
    }
    if (multi && option('multiEdge.improveCuts').toString() != 'false') {
      cuts = _improveCuts(this, cuts);
    }
    if (!multi || option('validify.strategy') != null) {
      final legal = [
        for (var i = 1; i < n; i++)
          if (allowed(i, multiple: false)) i,
      ];
      if (option('validify.strategy') == 'LOOK_BACK') {
        cuts = _lookBack(cuts, legal);
      } else if (option('validify.strategy') != 'NONE') {
        final valid = <int>[];
        var offset = 0;
        for (final index in cuts) {
          var cut = index + offset;
          while (cut < n && !legal.contains(cut)) {
            cut++;
            offset++;
          }
          if (cut >= n) break;
          valid.add(cut);
        }
        cuts = valid;
      }
    }
    return multi
        ? cuts.where((i) => allowed(i, multiple: true)).toList()
        : cuts;
  }

  List<int> _lookBack(List<int> desired, List<int> valid) {
    if (valid.isEmpty || desired.isEmpty) return [];
    final legal = [-0x80000000, ...valid, 0x7fffffff], result = <int>[];
    var i = 0, c = 0, offset = 0;
    while (i < legal.length - 1 && c < desired.length) {
      final current = desired[c] + offset;
      while (legal[i + 1] < current) {
        i++;
      }
      if ((current - legal[i]).toSigned(32) >
          (legal[i + 1] - current).toSigned(32)) {
        i++;
      }
      final chosen = legal[i];
      result.add(chosen);
      offset += chosen - current;
      c++;
      while (c < desired.length && desired[c] + offset <= chosen) {
        c++;
      }
      i++;
    }
    return result;
  }
}

void _moveTo(LNode n, Layer? layer, [int? index]) {
  if (n.layer == layer && index == null) return;
  n.layer?.nodes.remove(n);
  n.layer = layer;
  if (layer != null) layer.nodes.insert(index ?? layer.nodes.length, n);
}

LPort _port(LNode node, PortSide side, [double y = 0]) {
  final p = LPort(node)..setSide(side);
  p.position.y = y;
  node.ports.add(p);
  return p;
}

List<LEdge> _wrapDummies(
  LGraph graph,
  LEdge original,
  int offset,
  ElkLayoutOptions options,
) {
  final target = original.target!,
      src = original.source!.node.layer!.index,
      dst = target.node.layer!.index;
  final result = <LEdge>[];
  var edge = original;
  for (var i = src; i <= dst; i++) {
    final layer = graph.layers[i];
    final dummy = LNode(graph)..type = NodeType.longEdge;
    _moveTo(dummy, layer, i == src ? layer.nodes.length - offset : null);
    dummy.setProperty(portConstraints, PortConstraints.fixedPos);
    dummy.setProperty(
      bkNodeEdgeSpacing,
      options.resolvedEdgeNode +
          (double.tryParse(
                '${options.option('layered.wrapping.additionalEdgeSpacing')}',
              ) ??
              10),
    );
    dummy.size.y = math.max(0, edge.getProperty(labelEdgeThickness));
    final y = (dummy.size.y / 2).floorToDouble();
    final a = _port(dummy, PortSide.west, y),
        b = _port(dummy, PortSide.east, y);
    edge.target = a;
    final next = LEdge()
      ..copyPropertiesFrom(edge)
      ..source = b
      ..target = target;
    next.setProperty(junctionPoints, null);
    final prev = edge.source!.node;
    dummy.setProperty(
      longEdgeSource,
      prev.type == NodeType.longEdge
          ? prev.getProperty(longEdgeSource)
          : edge.source,
    );
    dummy.setProperty(
      longEdgeTarget,
      prev.type == NodeType.longEdge
          ? prev.getProperty(longEdgeTarget)
          : next.target,
    );
    result.add(next);
    edge = next;
  }
  return result;
}

class SingleEdgeGraphWrapper implements ILayoutProcessor {
  SingleEdgeGraphWrapper(this.options);
  final ElkLayoutOptions options;
  @override
  void process(LGraph graph) {
    final cuts = _Cuts(graph, options, false).find();
    if (cuts.isEmpty) return;
    var newIndex = 0;
    for (final (i, layer) in graph.layers.indexed) {
      if (cuts.contains(i)) newIndex = 0;
      if (i != newIndex) {
        final newLayer = graph.layers[newIndex];
        for (final n in List.of(layer.nodes)) {
          _moveTo(n, newLayer);
          if (newIndex == 0) {
            for (final e in n.incomingEdges.toList()) {
              reverseCycleEdge(graph, e);
              _wrapDummies(graph, e, 1, options);
            }
          }
        }
      }
      newIndex++;
    }
    graph.layers.removeWhere((l) => l.nodes.isEmpty);
  }
}
