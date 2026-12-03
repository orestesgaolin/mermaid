// Copyright (c) Kiel University and others.
// SPDX-License-Identifier: EPL-2.0
// Dart port of ELK rectpacking's greedy width approximation and strip placement.
import 'dart:math' as math;

import '../api/graph.dart';
import '../api/result.dart';
import 'flat_layout.dart';

part 'rectpacking.g.dart';

typedef _Candidate = ({
  ElkPoint origin,
  double width,
  double height,
  List<double> cost,
});

/// Evaluate ELK's four placements for each rectangle: right of/below the
/// previous rectangle, and right of/below the complete drawing.
(double, List<ElkPoint>) _approximate(
  ElkGraph graph,
  double gap,
  double ratio,
) {
  final nodes = graph.children;
  final origins = [const ElkPoint(0, 0)];
  var width = nodes.first.width, height = nodes.first.height;
  final opt = graph.layoutOptions;
  final padding = opt.resolvedPadding;
  final shift =
      '${opt.option('rectpacking.widthApproximation.lastPlaceShift')}' !=
      'false';
  final goal = opt.option('rectpacking.widthApproximation.optimizationGoal');
  for (int i = 1; i < nodes.length; i++) {
    final node = nodes[i], last = nodes[i - 1], prev = origins.last;
    final right = prev.x + last.width + gap, below = prev.y + last.height + gap;
    double upper = shift ? 0 : prev.y, left = shift ? 0 : prev.x;
    if (shift) {
      for (int j = 0; j < i; j++) {
        final nextX = origins[j].x + nodes[j].width + gap;
        final nextY = origins[j].y + nodes[j].height + gap;
        if (right < nextX) upper = math.max(upper, nextY);
        if (below < nextY) left = math.max(left, nextX);
      }
    }
    final candidates = <_Candidate>[];
    for (final origin in [
      ElkPoint(right, upper),
      ElkPoint(left, below),
      ElkPoint(width + gap, 0),
      ElkPoint(0, height + gap),
    ]) {
      final w = math.max(width, origin.x + node.width);
      final h = math.max(height, origin.y + node.height);
      final paddedWidth = w + padding.left + padding.right,
          paddedHeight = h + padding.top + padding.bottom;
      final scale = -_scaleMeasure(paddedWidth, paddedHeight, ratio);
      final area = paddedWidth * paddedHeight;
      final deviation = (paddedWidth / paddedHeight - ratio).abs();
      final cost = switch (goal) {
        'AREA_DRIVEN' => [area, scale, deviation],
        'ASPECT_RATIO_DRIVEN' => [deviation, area, scale],
        _ => [scale, area, deviation],
      };
      candidates.add((origin: origin, width: w, height: h, cost: cost));
    }
    var best = [0, 1, 2, 3];
    for (int k = 0; k < 3 && best.length > 1; k++) {
      final min = best.map((j) => candidates[j].cost[k]).reduce(math.min);
      best = best.where((j) => candidates[j].cost[k] == min).toList();
    }
    var chosen = best.first;
    if (best.length > 1) {
      final second = best[1];
      if (chosen % 2 == second % 2) {
        chosen = second;
      } else if (chosen == 0 && second == 1) {
        if (_calculateAreaLPB(prev, last, node, candidates[1].origin) <
            _calculateAreaLPR(prev, last, node, candidates[0].origin)) {
          chosen = 1;
        }
      }
    }
    final selected = candidates[chosen];
    origins.add(selected.origin);
    width = selected.width;
    height = selected.height;
  }
  return (width, origins);
}

ElkResult layoutRectPacking(ElkGraph graph) {
  final nodes = graph.children, options = graph.layoutOptions;
  if (nodes.isEmpty) return finishFlatLayout(graph, [], route: false);
  final gap = options.spacingNodeNode ?? 15;
  final ratio = options.aspectRatio;
  final strategy =
      options.option('rectpacking.packing.strategy')?.toString() ??
      'COMPACTION';
  final useTarget =
      options.option('rectpacking.widthApproximation.strategy') ==
      'TARGET_WIDTH';
  final (width, greedy) = useTarget
      ? (
          double.tryParse(
                '${options.option('rectpacking.widthApproximation.targetWidth')}',
              ) ??
              (throw ArgumentError(
                'TARGET_WIDTH requires rectpacking.widthApproximation.targetWidth',
              )),
          [for (final n in nodes) ElkPoint(n.x ?? 0, n.y ?? 0)],
        )
      : _approximate(graph, gap, ratio);
  if (strategy == 'NONE') return finishFlatLayout(graph, greedy, route: false);
  final reevaluate =
      '${options.option('rectpacking.packing.compaction.rowHeightReevaluation')}' ==
      'true';
  final rects = [for (final node in nodes) _PackingRect(node, reevaluate)];
  final rows = _InitialPlacement.place(rects, width, gap);
  if (strategy == 'COMPACTION') {
    for (int i = 0; i < rows.length; i++) {
      final row = rows[i];
      if (i > 0) row.setY(rows[i - 1].getY() + rows[i - 1].getHeight() + gap);
      final (_, again) = _Compaction.compact(i, rows, width, gap, reevaluate);
      if (again) {
        for (final block in row.children) {
          block.setFixed(false);
          block.setPositionFixed(false);
          block.resetBlock();
        }
        row.resetStacks();
        row.setWidth(width);
        i--;
      } else {
        double rowWidth = 0, rowHeight = 0;
        for (final stack in row.stacks) {
          stack.updateDimension();
          rowHeight = math.max(rowHeight, stack.height);
          rowWidth += stack.width;
        }
        row.setHeight(rowHeight);
        row.setWidth(rowWidth + gap * math.max(0, row.stacks.length - 1));
      }
    }
  }
  return finishFlatLayout(graph, [
    for (final rect in rects) ElkPoint(rect.x, rect.y),
  ], route: false);
}

/// Mutable node geometry shared by the generated ELK block and stack classes.
class _PackingRect {
  _PackingRect(this.node, this.reevaluate);
  final ElkNode node;
  final bool reevaluate;
  bool get inNewRow =>
      '${node.layoutOptions?.option('rectpacking.inNewRow')}' == 'true';
  double x = 0, y = 0;
  double getWidth() => node.width;
  double getHeight() => node.height;
  double getX() => x;
  double getY() => y;
  void setX(double value) => x = value;
  void setY(double value) => y = value;
  void setLocation(double left, double top) {
    x = left;
    y = top;
  }
}
