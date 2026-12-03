// Copyright (c) 2022–2023 Kiel University and others.
// SPDX-License-Identifier: EPL-2.0 OR GPL-3.0-or-later
import 'dart:math' as math;

import '../api/graph.dart';
import '../api/options.dart';
import '../api/result.dart';
import 'elk_engine.dart';
import 'flat_layout.dart';
import 'sized_leaf.dart';

part 'topdownpacking.g.dart';

double _positive(ElkLayoutOptions o, String key, double fallback) {
  final raw = o.option(key);
  if (raw == null) return fallback;
  final n = double.tryParse('$raw');
  if (n == null || !n.isFinite || n <= 0) throw ArgumentError.value(raw, key);
  return n;
}

double _width(ElkLayoutOptions o) =>
    _positive(o, 'topdown.hierarchicalNodeWidth', 150);
double _ratio(ElkLayoutOptions o) =>
    _positive(o, 'topdown.hierarchicalNodeAspectRatio', 1.414);

ElkResult layoutTopdownPacking(ElkGraph graph) {
  final o = graph.layoutOptions, p = o.resolvedPadding;
  final spacing = o.spacingNodeNode ?? 20;
  final cellWidth = _width(o), ratio = _ratio(o), count = graph.children.length;
  if (count == 0) {
    return ElkResult(
      width: graph.width,
      height: graph.height,
      children: [],
      edges: [],
    );
  }
  final (cols, rows, requiredWidth, requiredHeight) = _predictGrid(
    count,
    spacing,
    cellWidth,
    ratio,
    p,
  );
  final width = math.max(graph.width, requiredWidth),
      height = math.max(graph.height, requiredHeight);
  final cellHeight = cellWidth / ratio;
  final extraY = math.max(0.0, height - requiredHeight) / (rows + 1);
  final points = <ElkPoint>[], widths = <double>[];
  for (var i = 0; i < count; i++) {
    final row = i ~/ cols, col = i % cols;
    final n = math.min(cols, count - row * cols);
    final right = p.left + n * cellWidth + (n - 1) * spacing + p.right;
    final extraX = math.max(0.0, width - right) / n;
    widths.add(cellWidth + extraX);
    // The upstream whitespace pass accumulates its vertical shift per node.
    points.add(
      ElkPoint(
        p.left + col * (widths.last + spacing),
        p.top + row * (cellHeight + spacing) + i * extraY,
      ),
    );
  }
  final flat = finishFlatLayout(
    graph,
    points,
    normalize: false,
    route: false,
    width: width,
    height: height,
  );
  return ElkResult(
    width: width,
    height: height,
    children: [
      for (final (i, n) in flat.children.indexed)
        ElkPositionedNode(
          id: n.id,
          x: n.x,
          y: n.y,
          width: widths[i],
          height: cellHeight + extraY,
          labels: n.labels,
          ports: n.ports,
        ),
    ],
    edges: [
      for (final e in graph.edges)
        ElkPositionedEdge(
          id: e.id,
          sections: e.sections,
          labels: [for (final l in e.labels) positionedLabel(l)],
        ),
    ],
  );
}

String _nodeType(ElkLayoutOptions o) {
  final type = o.option('topdown.nodeType');
  if (type != null) return '$type';
  return switch (o.providerName) {
    'topdownpacking' => 'PARALLEL_NODE',
    'layered' || 'force' => 'HIERARCHICAL_NODE',
    _ => throw ArgumentError(
      'A top-down graph using ${o.providerName} requires topdown.nodeType.',
    ),
  };
}

(double, double) _childArea(ElkResult result) {
  double left = double.infinity, top = double.infinity, right = 0, bottom = 0;
  void include(double x, double y, double w, double h) {
    left = math.min(left, x);
    top = math.min(top, y);
    right = math.max(right, x + w);
    bottom = math.max(bottom, y + h);
  }

  for (final n in result.children) {
    include(n.x, n.y, n.width, n.height);
  }
  for (final e in result.edges) {
    for (final l in e.labels) {
      include(l.x, l.y, l.width, l.height);
    }
    for (final s in e.sections) {
      for (final p in s.points) {
        include(p.x, p.y, 0, 0);
      }
    }
  }
  return (left.isFinite ? right - left : 0, top.isFinite ? bottom - top : 0);
}

ElkPositionedEdge _transformEdge(
  ElkPositionedEdge e,
  double scale,
  double dx,
  double dy,
) {
  ElkPoint pt(ElkPoint p) => ElkPoint(p.x * scale + dx, p.y * scale + dy);
  return ElkPositionedEdge(
    id: e.id,
    sections: [
      for (final s in e.sections)
        ElkEdgeSection(
          startPoint: pt(s.startPoint),
          endPoint: pt(s.endPoint),
          bendPoints: s.bendPoints.map(pt).toList(),
        ),
    ],
    junctionPoints: e.junctionPoints.map(pt).toList(),
    labels: [
      for (final l in e.labels)
        ElkPositionedLabel(
          text: l.text,
          width: l.width * scale,
          height: l.height * scale,
          x: l.x * scale + dx,
          y: l.y * scale + dy,
        ),
    ],
  );
}

ElkLayoutOptions _localOptions(ElkLayoutOptions o, {double? aspectRatio}) =>
    o.copyWith(
      rawOptions: {...o.rawOptions, 'org.eclipse.elk.topdownLayout': false},
      aspectRatio: aspectRatio,
      direction: o.providerName == 'layered'
          ? o.direction ?? ElkDirection.right
          : o.direction,
    );

(double, double) _preSize(
  ElkNode node,
  ElkLayoutOptions o,
  List<ElkNode> siblings,
  double parentSpacing,
  Map<ElkNode, ElkResult> plans,
) {
  final p = o.resolvedPadding;
  final w = _width(o), r = _ratio(o);
  if (o.providerName == 'topdownpacking') {
    if (_nodeType(o) == 'HIERARCHICAL_NODE') {
      throw ArgumentError('A top-down packing child must be a parallel node.');
    }
    final (_, _, pw, ph) = _predictGrid(
      node.children.length,
      o.spacingNodeNode ?? 20,
      w,
      r,
      p,
    );
    return (math.max(node.width, pw), math.max(node.height, ph));
  }
  final kind = o.option('topdown.sizeApproximator')?.toString();
  var width = w, height = w / r;
  if (kind == 'COUNT_CHILDREN') {
    width *= math.sqrt(node.children.length);
    height = width / r;
  } else if (kind == 'LOOKAHEAD_LAYOUT') {
    final lookahead = const Elk().layout(
      ElkGraph(
        layoutOptions: _localOptions(o),
        edges: node.edges,
        children: [
          for (final child in node.children)
            ElkNode(
              id: child.id,
              layoutOptions: child.layoutOptions,
              priority: child.priority,
              width: math.max(
                child.width,
                _width(child.layoutOptions ?? const ElkLayoutOptions()) *
                    math.sqrt(child.children.length),
              ),
              height: math.max(
                child.height,
                _width(child.layoutOptions ?? const ElkLayoutOptions()) *
                    math.sqrt(child.children.length) /
                    _ratio(child.layoutOptions ?? const ElkLayoutOptions()),
              ),
            ),
        ],
      ),
    );
    final (aw, ah) = _childArea(lookahead);
    final base = w * math.sqrt(node.children.length);
    width = math.max(p.left + p.right + 1, base);
    height = math.max(p.top + p.bottom + 1, aw == 0 ? base : base * ah / aw);
  } else if (kind == 'FIXED_INTEGER_RATIO_BOXES') {
    final categories = _positive(o, 'topdown.sizeCategories', 3).toInt();
    if (categories < 1) {
      throw ArgumentError.value(categories, 'topdown.sizeCategories');
    }
    int weight(ElkNode n) {
      final childWeight =
          int.tryParse(
            '${n.layoutOptions?.option('topdown.sizeCategoriesHierarchicalNodeWeight')}',
          ) ??
          4;
      return n.children.fold(
        0,
        (sum, c) => sum + (c.isCompound ? childWeight : 1),
      );
    }

    final largest = math.max(
      math.pow(4, categories).toDouble(),
      siblings.map(weight).reduce(math.max).toDouble(),
    );
    final step = math.exp(math.log(largest) / categories);
    var category = 0, threshold = step;
    while (category < categories - 1 && weight(node) >= threshold) {
      category++;
      threshold *= step;
    }
    final factor = math.pow(2, category);
    width = w * factor - p.left - p.right - parentSpacing;
    height = w / r * factor - p.top - p.bottom - parentSpacing;
  } else if (kind == 'LAYOUT_NEXT_LEVEL') {
    final leaves = <ElkNode>[];
    for (final child in node.children) {
      final co = child.layoutOptions ?? ElkLayoutOptions.fromElkJson({});
      var (cw, ch) = (child.width, child.height);
      if (child.isCompound) {
        (cw, ch) = co.option('topdown.sizeApproximator') == null
            ? (_width(co), _width(co) / _ratio(co))
            : _preSize(
                child,
                co,
                node.children,
                o.spacingNodeNode ?? 20,
                plans,
              );
      }
      leaves.add(sizedLeaf(child, cw, ch));
    }
    final inner = const Elk().layout(
      ElkGraph(
        id: node.id,
        width: node.width,
        height: node.height,
        children: leaves,
        layoutOptions: _localOptions(o),
        edges: node.edges,
      ),
    );
    plans[node] = inner;
    (width, height) = _childArea(inner);
  } else if (kind != null && kind != 'NONE') {
    throw UnsupportedError('Unsupported top-down size approximator: $kind');
  }
  return (
    math.max(node.width, width + p.left + p.right),
    math.max(node.height, height + p.top + p.bottom),
  );
}

/// Places one hierarchy level before its descendants, preserving each local
/// scale factor and exporting routed edges in the root coordinate space.
ElkResult layoutTopdownHierarchy(ElkGraph graph) {
  if (graph.children.isNotEmpty &&
      graph.layoutOptions.option('topdown.nodeType') == null) {
    throw ArgumentError(
      '${graph.id} has not been assigned a top-down node type.',
    );
  }
  return _topdown(graph, {}, null);
}

ElkResult _topdown(
  ElkGraph graph,
  Map<ElkNode, ElkResult> plans,
  ElkResult? measured,
) {
  if (graph.children.isEmpty) {
    return ElkResult(
      width: graph.width,
      height: graph.height,
      children: [],
      edges: [],
    );
  }
  final o = graph.layoutOptions, p = o.resolvedPadding;
  if (o.providerName == 'layered' &&
      o.option('hierarchyHandling')?.toString() == 'INCLUDE_CHILDREN') {
    throw UnsupportedError(
      'Top-down layout cannot include descendants in the same layered layout.',
    );
  }
  final type = _nodeType(o);
  final hierarchy = type == 'HIERARCHICAL_NODE', root = type == 'ROOT_NODE';
  final availableW = graph.width - p.left - p.right,
      availableH = graph.height - p.top - p.bottom;
  if (hierarchy && (availableW < 0 || availableH < 0)) {
    throw ArgumentError('The top-down child area is smaller than its padding.');
  }
  final options = _localOptions(
    o,
    aspectRatio: availableH != 0 ? availableW / availableH : o.aspectRatio,
  );
  final flat = <ElkNode>[];
  for (final n in graph.children) {
    final local = n.layoutOptions ?? ElkLayoutOptions.fromElkJson({});
    final (w, h) = (root || hierarchy) && n.isCompound
        ? _preSize(n, local, graph.children, o.spacingNodeNode ?? 20, plans)
        : (n.width, n.height);
    flat.add(sizedLeaf(n, w, h));
  }
  final result =
      measured ??
      const Elk().layout(
        ElkGraph(
          id: graph.id,
          width: graph.width,
          height: graph.height,
          layoutOptions: options,
          children: flat,
          edges: graph.edges,
        ),
      );
  final (cw, ch) = _childArea(result);
  double scale = 1, shiftX = 0, shiftY = 0;
  if (hierarchy) {
    final sx = cw == 0 ? double.infinity : availableW / cw,
        sy = ch == 0 ? double.infinity : availableH / ch;
    scale = math.min(sx, math.min(sy, _positive(o, 'topdown.scaleCap', 1)));
    if (scale <= 0 || !scale.isFinite) {
      throw ArgumentError(
        'Top-down contents require a positive drawing scale.',
      );
    }
    final alignment = '${o.option('contentAlignment')}';
    double align(
      double available,
      double desired,
      double limit,
      String center,
      String end,
    ) {
      if (scale >= limit) return 0;
      final extra = available - desired * scale;
      return alignment.contains(center)
          ? extra / 2 / scale
          : alignment.contains(end)
          ? extra / scale
          : 0;
    }

    shiftX =
        align(availableW, cw, sx, 'H_CENTER', 'H_RIGHT') +
        p.left / scale -
        p.left;
    shiftY =
        align(availableH, ch, sy, 'V_CENTER', 'V_BOTTOM') +
        p.top / scale -
        p.top;
  }
  final placed = <ElkPositionedNode>[];
  final edges = [
    for (final e in result.edges)
      _transformEdge(e, scale, shiftX * scale, shiftY * scale),
  ];
  final inputs = {for (final n in graph.children) n.id: n};
  for (final n in result.children) {
    final source = inputs[n.id]!;
    final x = n.x + shiftX, y = n.y + shiftY;
    ElkResult? inside;
    if (source.isCompound) {
      final childGraph = ElkGraph(
        id: n.id,
        width: n.width,
        height: n.height,
        layoutOptions: source.layoutOptions ?? ElkLayoutOptions.fromElkJson({}),
        children: source.children,
        edges: source.edges,
      );
      inside = '${childGraph.layoutOptions.option('topdownLayout')}' == 'true'
          ? _topdown(childGraph, plans, plans[source])
          : plans[source] ?? const Elk().layout(childGraph);
      for (final e in inside.edges) {
        edges.add(_transformEdge(e, scale, x * scale, y * scale));
      }
    }
    placed.add(
      ElkPositionedNode(
        id: n.id,
        x: x,
        y: y,
        width: inside?.width ?? n.width,
        height: inside?.height ?? n.height,
        labels: n.labels,
        ports: n.ports,
        children: inside?.children ?? n.children,
        topdownScaleFactor: inside?.topdownScaleFactor ?? 1,
      ),
    );
  }
  final fixed = hierarchy && '${o.option('nodeSize.fixedGraphSize')}' == 'true';
  return ElkResult(
    width: root
        ? cw + p.left + p.right
        : fixed
        ? graph.width
        : result.width,
    height: root
        ? ch + p.top + p.bottom
        : fixed
        ? graph.height
        : result.height,
    topdownScaleFactor: scale,
    children: placed,
    edges: edges,
  );
}
