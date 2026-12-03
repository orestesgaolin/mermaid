// Copyright (c) Kiel University and others.
// SPDX-License-Identifier: EPL-2.0
// Dart port of ELK rectpacking's greedy width approximation and strip placement.
import 'dart:math' as math;

import '../api/graph.dart';
import '../api/result.dart';
import 'box.dart';
import 'flat_layout.dart';
import 'node_micro_layout.dart';
import 'sized_leaf.dart';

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
  List<ElkNode> nodes,
  double gap,
  double ratio,
) {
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
  final options = graph.layoutOptions;
  final omitShapes = options.option('omitNodeMicroLayout').toString() == 'true';
  final nodes = [
    for (final n in graph.children)
      omitShapes ? n : layoutNodeShapes(n, options),
  ];
  bool enabled(String key) => '${options.option(key)}' == 'true';
  if (nodes.isEmpty) return finishFlatLayout(graph, [], route: false);
  final gap = options.spacingNodeNode ?? 15;
  if (enabled('rectpacking.trybox') && nodes.length >= 3) {
    var stackable = false;
    for (var i = 2; i < nodes.length; i++) {
      final a = nodes[i - 2].height,
          b = nodes[i - 1].height,
          c = nodes[i].height;
      if (a >= b + c + gap || c >= a + b + gap) {
        stackable = true;
        break;
      }
    }
    if (!stackable) {
      return layoutBox(
        ElkGraph(
          id: graph.id,
          width: graph.width,
          height: graph.height,
          layoutOptions: options,
          children: nodes,
          edges: graph.edges,
        ),
        modelOrderPriority: true,
      );
    }
  }
  if (enabled('rectpacking.orderBySize')) {
    final order = {for (final (i, n) in nodes.indexed) n: i};
    nodes.sort((a, b) {
      final comparison = b.height.compareTo(a.height);
      return comparison == 0 ? order[a]!.compareTo(order[b]!) : comparison;
    });
  }
  if (enabled('interactive')) {
    final fixed = <({ElkNode node, int desired, int index})>[];
    for (final (index, node) in nodes.indexed) {
      final pos = int.tryParse(
        '${node.layoutOptions?.option('rectpacking.desiredPosition')}',
      );
      if (pos != null) fixed.add((node: node, desired: pos, index: index));
    }
    final moving = {for (final item in fixed) item.node};
    nodes.removeWhere(moving.contains);
    fixed.sort((a, b) {
      final comparison = a.desired.compareTo(b.desired);
      return comparison == 0 ? b.index.compareTo(a.index) : comparison;
    });
    for (final item in fixed) {
      nodes.insert(math.min(item.desired, nodes.length), item.node);
    }
  }
  final ratio = options.aspectRatio;
  final strategy =
      options.option('rectpacking.packing.strategy')?.toString() ??
      'COMPACTION';
  final useTarget =
      options.option('rectpacking.widthApproximation.strategy') ==
      'TARGET_WIDTH';
  final (approxWidth, greedy) = useTarget
      ? (
          double.tryParse(
                '${options.option('rectpacking.widthApproximation.targetWidth')}',
              ) ??
              (throw ArgumentError(
                'TARGET_WIDTH requires rectpacking.widthApproximation.targetWidth',
              )),
          [for (final n in nodes) ElkPoint(n.x ?? 0, n.y ?? 0)],
        )
      : _approximate(graph, nodes, gap, ratio);
  final padding = options.resolvedPadding;
  final hpad = padding.left + padding.right,
      vpad = padding.top + padding.bottom;
  var minWidth = 0.0, minHeight = 0.0;
  if ('${options.option('nodeSize.constraints')}'.contains('MINIMUM_SIZE')) {
    final dimensions = RegExp(r'[-+]?(?:\d*\.\d+|\d+)(?:[eE][-+]?\d+)?')
        .allMatches('${options.option('nodeSize.minimum')}')
        .map((m) => double.parse(m[0]!))
        .toList();
    if (dimensions.length == 2) {
      minWidth = dimensions[0];
      minHeight = dimensions[1];
    }
    if ('${options.option('nodeSize.options') ?? 'DEFAULT_MINIMUM_SIZE'}'
        .contains('DEFAULT_MINIMUM_SIZE')) {
      if (minWidth <= 0) minWidth = 20;
      if (minHeight <= 0) minHeight = 20;
    }
  }
  final width = math.max(approxWidth, minWidth);
  final reevaluate = enabled(
    'rectpacking.packing.compaction.rowHeightReevaluation',
  );
  final rects = [for (final node in nodes) _PackingRect(node, reevaluate)];
  final expansion =
      options.option('rectpacking.whiteSpaceElimination.strategy') ?? 'NONE';
  var drawingWidth = 0.0, drawingHeight = 0.0, additionalHeight = 0.0;
  if (strategy == 'NONE') {
    if (expansion != 'NONE') {
      throw ArgumentError(
        'Rectangle expansion requires a packing strategy with rows',
      );
    }
    for (final (i, rect) in rects.indexed) {
      rect.setLocation(greedy[i].x, greedy[i].y);
      drawingWidth = math.max(drawingWidth, rect.x + rect.width);
      drawingHeight = math.max(drawingHeight, rect.y + rect.height);
    }
    drawingWidth = math.max(drawingWidth, minWidth - hpad);
    additionalHeight = math.max(0, minHeight - vpad - drawingHeight);
    drawingHeight += 2 * additionalHeight;
  } else {
    final first = _packRows(rects, width, gap, reevaluate, strategy);
    final rows = first.rows;
    drawingWidth = math.max(first.width, minWidth - hpad);
    additionalHeight = math.max(0, minHeight - vpad - first.height);
    drawingHeight =
        first.height + additionalHeight * (strategy == 'COMPACTION' ? 1 : 2);
    var increase = first.increase, decrease = first.decrease;
    final iterations =
        int.tryParse(
          '${options.option('rectpacking.packing.compaction.iterations')}',
        ) ??
        1;
    for (int i = 1; strategy == 'COMPACTION' && i < iterations; i++) {
      final actualRatio = (drawingWidth + hpad) / (drawingHeight + vpad);
      var nextWidth = width;
      if (rects.length > 1 && actualRatio < ratio && increase.isFinite) {
        nextWidth += increase;
      } else if (rects.length > 1 && actualRatio > ratio && decrease.isFinite) {
        nextWidth = math.max(minWidth, width - decrease);
      }
      final clone = [for (final n in nodes) _PackingRect(n, reevaluate)];
      final next = _packRows(clone, nextWidth, gap, reevaluate, strategy);
      final w = math.max(next.width, minWidth - hpad),
          h = math.max(next.height, minHeight - vpad);
      if (_scaleMeasure(w, h, ratio) >=
          _scaleMeasure(drawingWidth, drawingHeight, ratio)) {
        drawingWidth = w;
        drawingHeight = h;
        increase = next.increase;
        decrease = next.decrease;
        for (final (i, r) in clone.indexed) {
          rects[i].setLocation(r.x, r.y);
        }
      }
    }
    if (expansion != 'NONE') {
      if (expansion == 'TO_ASPECT_RATIO') {
        if (drawingWidth / drawingHeight < ratio) {
          drawingWidth = drawingHeight * ratio;
        } else {
          additionalHeight += drawingWidth / ratio - drawingHeight;
          drawingHeight += additionalHeight;
        }
      }
      final heightPerRow = additionalHeight / rows.length;
      for (final (index, row) in rows.indexed) {
        row.setY(row.y + index * heightPerRow);
        row.expand(drawingWidth, heightPerRow);
      }
    }
  }
  final offset = rectPackingAlignmentOffset(
    options.option('contentAlignment'),
    drawingWidth - rects.map((r) => r.x + r.width).reduce(math.max),
    drawingHeight - rects.map((r) => r.y + r.height).reduce(math.max),
  );
  final dx = padding.left + offset.x, dy = padding.top + offset.y;
  final fixedSize = enabled('nodeSize.fixedGraphSize');
  return finishFlatLayout(
    ElkGraph(
      layoutOptions: options,
      edges: graph.edges,
      children: [
        for (final r in rects)
          if (omitShapes)
            sizedLeaf(r.node, r.width, r.height)
          else
            layoutNodeShapes(sizedLeaf(r.node, r.width, r.height), options),
      ],
    ),
    [for (final r in rects) ElkPoint(r.x + dx, r.y + dy)],
    route: false,
    preserveSections: true,
    computedNodeOptions: {
      if (enabled('interactive'))
        for (final (i, r) in rects.indexed)
          r.node.id: {'rectpacking.currentPosition': i},
    },
    normalize: false,
    width: fixedSize ? graph.width : drawingWidth + hpad,
    height: fixedSize ? graph.height : drawingHeight + vpad,
  );
}

/// ELK translates child origins and contained edges after expanding a node.
ElkPoint rectPackingAlignmentOffset(
  Object? alignment,
  double widthChange,
  double heightChange,
) {
  final flags = '$alignment';
  double offset(double growth, String center, String end) {
    if (growth <= 0) return 0;
    if (flags.contains(center)) return growth / 2;
    return flags.contains(end) ? growth : 0;
  }

  return ElkPoint(
    offset(widthChange, 'H_CENTER', 'H_RIGHT'),
    offset(heightChange, 'V_CENTER', 'V_BOTTOM'),
  );
}

({
  List<_RectRow> rows,
  double width,
  double height,
  double increase,
  double decrease,
})
_packRows(
  List<_PackingRect> rects,
  double width,
  double gap,
  bool reevaluate,
  String strategy,
) {
  var increase = double.infinity, decrease = double.infinity, maxDecrease = 0.0;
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
        if (i + 1 < rows.length) {
          increase = math.min(
            row.width + gap + rows[i + 1].getFirstBlock().width - width,
            decrease,
          );
          if (row.stacks.isNotEmpty) {
            final lastWidth =
                row.stacks.last.width + (row.stacks.length <= 1 ? 0 : gap);
            maxDecrease = math.max(maxDecrease, lastWidth);
            decrease = math.min(maxDecrease, lastWidth);
          }
        }
        if (rows.length == 1) {
          final block = row.stacks.last.blocks.last;
          for (final subrow in block.rows) {
            decrease = math.min(decrease, block.width - subrow.width);
            increase = math.min(increase, subrow.width + gap);
          }
        }
      }
    }
  } else {
    for (final row in rows) {
      for (final block in row.children) {
        final stack = _BlockStack(block.x, block.y, gap)..addBlock(block);
        row.stacks.add(stack);
      }
    }
  }
  return (
    rows: rows,
    width: rows.fold(0.0, (v, r) => math.max(v, r.width)),
    height:
        rows.fold(0.0, (v, r) => v + r.height) +
        gap * math.max(0, rows.length - 1),
    increase: increase,
    decrease: decrease,
  );
}

/// Mutable node geometry shared by the generated ELK block and stack classes.
class _PackingRect {
  _PackingRect(this.node, this.reevaluate)
    : width = node.width,
      height = node.height;
  double width, height;
  final ElkNode node;
  final bool reevaluate;
  bool get inNewRow =>
      '${node.layoutOptions?.option('rectpacking.inNewRow')}' == 'true';
  double x = 0, y = 0;
  double getWidth() => width;
  double getHeight() => height;
  double getX() => x;
  double getY() => y;
  void setWidth(double value) => width = value;
  void setHeight(double value) => height = value;
  void setX(double value) => x = value;
  void setY(double value) => y = value;
  void setLocation(double left, double top) {
    x = left;
    y = top;
  }
}
