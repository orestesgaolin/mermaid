// Copyright (c) Kiel University and others.
// SPDX-License-Identifier: EPL-2.0
// Port of ELK 0.12.2 radial sorting, optimization and intermediate processors.
part of 'tree_layouts.dart';

ElkPoint _center(_Vertex v) =>
    ElkPoint(v.origin.x + v.node.width / 2, v.origin.y + v.node.height / 2);
double _length(double x, double y) => math.sqrt(x * x + y * y);

class _RadialOrder {
  _RadialOrder(this.tree, this.strategy) {
    for (final v in tree.byId.values) {
      final p = inputPoints(
        v.node.layoutOptions?.option('position'),
      ).firstOrNull;
      if (p != null) positions[v] = p;
      ids[v] =
          int.tryParse('${v.node.layoutOptions?.option('radial.orderId')}') ??
          0;
      v.origin = ElkPoint(v.node.x ?? 0, v.node.y ?? 0);
    }
  }
  final _Tree tree;
  final Object? strategy;
  final positions = <_Vertex, ElkPoint>{};
  final ids = <_Vertex, int>{};

  List<_Vertex> sorted(List<_Vertex> nodes) {
    if (strategy == null || strategy == 'NONE') return nodes;
    return _stable(nodes, (a, b) => ids[a]!.compareTo(ids[b]!));
  }

  List<_Vertex> successors(_Vertex v, {bool initialize = false}) {
    if (initialize) this.initialize();
    return sorted(v.children);
  }

  List<_Vertex> _stable(List<_Vertex> nodes, Comparator<_Vertex> cmp) {
    final ordered = nodes.indexed.toList()
      ..sort((a, b) {
        final diff = cmp(a.$2, b.$2);
        return diff == 0 ? a.$1.compareTo(b.$1) : diff;
      });
    return [for (final item in ordered) item.$2];
  }

  void initialize() {
    if (strategy != 'POLAR_COORDINATE') return;
    double polar(_Vertex node, double offset) {
      final p =
          positions[node] ??
          (throw ArgumentError(
            'Polar sorting requires elk.position on children',
          ));
      var arc = math.atan2(p.y, p.x);
      if (arc < 0) arc += 2 * math.pi;
      arc += offset;
      if (arc > 2 * math.pi) arc -= 2 * math.pi;
      return arc;
    }

    List<_Vertex> byAngle(List<_Vertex> list, double offset) =>
        _stable(list, (a, b) {
          final diff = polar(a, offset) - polar(b, offset);
          return diff.abs() <= 1e-10 ? 0 : diff.sign.toInt();
        });
    int assign(List<_Vertex> list, int id) {
      var next = 0;
      for (final node in list) {
        ids[node] = id++;
        final p = _center(node);
        var arc = math.atan2(p.y, p.x);
        if (arc < 0) arc += 2 * math.pi;
        final double offset = arc < math.pi / 4 || arc > 7 * math.pi / 4
            ? math.pi
            : arc > 5 * math.pi / 4
            ? 1.5 * math.pi
            : arc > 3 * math.pi / 4
            ? 0
            : math.pi / 2;
        next = assign(byAngle(node.children, offset), next);
      }
      return id;
    }

    assign(byAngle(tree.root.children, 0), 0);
  }
}

bool _radialOverlap(_Vertex a, _Vertex b, double spacing) {
  final x = b.origin.x - a.origin.x, y = b.origin.y - a.origin.y;
  return x != 0 &&
      y != 0 &&
      x > -b.node.width - spacing &&
      x < a.node.width + spacing &&
      y > -b.node.height - spacing &&
      y < a.node.height + spacing;
}

bool _layerOverlap(List<_Vertex> nodes, double spacing) =>
    nodes.length > 1 &&
    nodes.indexed.any(
      (e) => _radialOverlap(e.$2, nodes[(e.$1 + 1) % nodes.length], spacing),
    );

void _moveRadial(_Vertex v, double step) {
  final c = _center(v), length = _length(c.x, c.y);
  if (length == 0) return;
  final x = c.x + c.x * (step / length), y = c.y + c.y * (step / length);
  v.origin = ElkPoint(x - v.node.width / 2, y - v.node.height / 2);
}

List<_Vertex> _nextRadial(List<_Vertex> nodes) => [
  for (final v in nodes) ...v.children,
];

void _expandRadialLayers(_Vertex root, double spacing) {
  var layer = root.children;
  while (layer.isNotEmpty) {
    final before = layer.first.origin;
    while (_layerOverlap(layer, spacing)) {
      for (final v in layer) {
        _moveRadial(v, 1);
      }
    }
    final after = layer.first.origin;
    final movement = _length(after.x - before.x, after.y - before.y);
    layer = _nextRadial(layer);
    for (final v in layer) {
      final c = _center(v), length = _length(c.x, c.y);
      if (length > 0) {
        v.origin = ElkPoint(
          v.origin.x + c.x / length * movement,
          v.origin.y + c.y / length * movement,
        );
      }
    }
  }
}

void _compactRadial(
  _Vertex root,
  Object? mode,
  double spacing,
  double step,
  _RadialOrder order,
) {
  void contract(List<_Vertex> nodes, bool Function() overlapping) {
    var contracted = false;
    while (!overlapping()) {
      // A discrete step larger than the remaining radius can oscillate across
      // the origin. Stop before an iteration that cannot reduce the radius.
      if (nodes.any((v) {
        final c = _center(v);
        return _length(c.x, c.y) <= step / 2;
      })) {
        break;
      }
      for (final v in nodes) {
        _moveRadial(v, -step);
      }
      contracted = true;
    }
    if (contracted) {
      for (final v in nodes) {
        _moveRadial(v, step);
      }
    }
  }

  final children = order.successors(root);
  if (mode == 'RADIAL_COMPACTION') {
    var lastRadius = 0.0, layer = children;
    double radius(_Vertex v) =>
        _length(v.origin.x - root.origin.x, v.origin.y - root.origin.y);
    while (layer.isNotEmpty) {
      contract(
        layer,
        () =>
            _layerOverlap(layer, spacing) ||
            layer.any(
              (v) =>
                  _radialOverlap(v, v.parent!, spacing) ||
                  radius(v) - spacing <= lastRadius,
            ),
      );
      lastRadius = radius(layer.first);
      layer = order.sorted(_nextRadial(layer));
    }
    return;
  }
  final left = <_Vertex, List<_Vertex>>{}, right = <_Vertex, List<_Vertex>>{};
  for (final child in children) {
    left[child] = [];
    right[child] = [];
    var layer = [child];
    while (layer.isNotEmpty) {
      left[child]!.add(layer.first);
      right[child]!.add(layer.last);
      layer = order.sorted(_nextRadial(layer));
    }
  }
  for (var pass = 0; pass < 2; pass++) {
    for (final (i, child) in children.indexed) {
      var layer = [child], previous = [root];
      final previousContour =
          right[children[(i + children.length - 1) % children.length]]!;
      final nextContour = left[children[(i + 1) % children.length]]!;
      while (layer.isNotEmpty) {
        contract(
          layer,
          () =>
              previousContour.any(
                (v) => _radialOverlap(v, layer.first, spacing),
              ) ||
              nextContour.any((v) => _radialOverlap(v, layer.last, spacing)) ||
              _layerOverlap(layer, spacing) ||
              layer.any(
                (v) => previous.any((p) => _radialOverlap(v, p, spacing)),
              ),
        );
        previous = layer;
        layer = order.sorted(_nextRadial(layer));
      }
    }
  }
}

void _rotateRadial(_Tree tree, ElkLayoutOptions opts) {
  var angle =
      double.tryParse('${opts.option('radial.rotation.targetAngle')}') ?? 0;
  final children = tree.root.children;
  if ('${opts.option('radial.rotation.computeAdditionalWedgeSpace')}' ==
          'true' &&
      children.isNotEmpty) {
    final a = _center(children.last), b = _center(children.first);
    double positive(double value) => value <= 0 ? value + 2 * math.pi : value;
    final wedge = math.acos(
      ((a.x * b.x + a.y * b.y) / (_length(a.x, a.y) * _length(b.x, b.y))).clamp(
        -1,
        1,
      ),
    );
    angle =
        math.pi -
        (positive(math.atan2(a.y, a.x)) -
            positive(angle) +
            positive(wedge) / 2);
  }
  final cos = math.cos(angle), sin = math.sin(angle);
  for (final v in tree.byId.values) {
    final p = _center(v);
    v.origin = ElkPoint(
      cos * p.x - sin * p.y - v.node.width / 2,
      sin * p.x + cos * p.y - v.node.height / 2,
    );
  }
}

double _radialScore(
  _Vertex root,
  Object strategy,
  Map<_Vertex, ElkPoint> positions,
) {
  final rc = _center(root);
  final children = root.children;
  double score = 0;
  ElkPoint position(_Vertex n) =>
      positions[n] ??
      (throw ArgumentError('Position optimization requires elk.position'));
  if (strategy == 'CROSSING_MINIMIZATION_BY_POSITION') {
    for (var i = 0; i < children.length; i++) {
      for (var j = i + 1; j < children.length; j++) {
        final a = children[i], b = children[j];
        final ca = _center(a), cb = _center(b);
        final pa = position(a), pb = position(b);
        final ma = (ca.y - pa.y) / (ca.x - pa.x),
            mb = (cb.y - pb.y) / (cb.x - pb.x);
        final cut = ((ca.y - ma * ca.x) - (cb.y - mb * cb.x)) / (mb - ma);
        bool outside(double p, double q) =>
            (p < cut && q < cut) || (p > cut && q > cut);
        if (!outside(ca.x, pa.x) && !outside(cb.x, pb.x)) score++;
      }
    }
    return score;
  }
  for (final child in children) {
    final c = _center(child);
    var x = c.x - rc.x, y = c.y - rc.y;
    if (strategy == 'EDGE_LENGTH_BY_POSITION') {
      final p = position(child);
      x -= p.x;
      y -= p.y + root.node.height / 2;
    } else {
      final clipped = _clippedEdge(root.node, child.node, x, y);
      x = clipped.x;
      y = clipped.y;
    }
    score += _length(x, y);
  }
  return score;
}

ElkResult _finishRadial(
  ElkGraph graph,
  _Tree tree,
  _RadialOrder order,
  bool omitShapes,
) {
  final opts = graph.layoutOptions, padding = opts.resolvedPadding;
  final vertices = tree.byId.values;
  var minX = double.infinity,
      minY = double.infinity,
      maxX = double.minPositive,
      maxY = double.minPositive;
  final endLabels = edgeEndLabels(graph.edges);
  final labelSpacing =
      double.tryParse('${opts.option('spacing.labelNode')}') ?? 5;
  ElkPadding margins(_Vertex v) {
    if (!omitShapes) {
      return nodeShapeMargins(
        v.node,
        endLabels: endLabels,
        labelSpacing: labelSpacing,
      );
    }
    final raw = v.node.layoutOptions?.option('margins');
    return raw == null
        ? const ElkPadding()
        : ElkLayoutOptions.fromElkJson({'padding': raw}).resolvedPadding;
  }

  for (final v in vertices) {
    final m = margins(v);
    minX = math.min(minX, v.origin.x - m.left);
    minY = math.min(minY, v.origin.y - m.top);
    maxX = math.max(maxX, v.origin.x + v.node.width + m.right);
    maxY = math.max(maxY, v.origin.y + v.node.height + m.bottom);
  }
  var dx = padding.left - minX, dy = padding.top - minY;
  var width = maxX - minX + padding.left + padding.right,
      height = maxY - minY + padding.top + padding.bottom;
  if ('${opts.option('radial.centerOnRoot')}' == 'true') {
    final c = _center(tree.root);
    final m = margins(tree.root);
    final cx = c.x + dx + (m.left + m.right) / 2,
        cy = c.y + dy + (m.top + m.bottom) / 2;
    if (width - cx < width / 2) dx += width - 2 * cx;
    width -= (width - 2 * cx).abs();
    if (height - cy < height / 2) dy += height - 2 * cy;
    height -= (height - 2 * cy).abs();
  }
  final fixed = '${opts.option('nodeSize.fixedGraphSize')}' == 'true';
  final writeAngles =
      opts.option('radial.rotation.outgoingEdgeAngles').toString() == 'true';
  final polar = order.strategy == 'POLAR_COORDINATE';
  final metadata = <String, Map<String, Object>>{};
  if (polar) {
    for (final v in vertices.where((v) => v != tree.root)) {
      metadata[v.node.id] = {'radial.orderId': order.ids[v]!};
    }
  }
  if (writeAngles) {
    final center = _center(tree.root);
    for (final child in tree.root.children) {
      final childCenter = _center(child);
      final x = childCenter.x - center.x, y = childCenter.y - center.y;
      final clipped = _clippedEdge(tree.root.node, child.node, x, y);
      (metadata[child.node.id] ??= {})['radial.rotation.targetAngle'] = math
          .atan2(clipped.y, clipped.x);
    }
  }
  final result = finishFlatLayout(
    graph,
    [for (final v in vertices) ElkPoint(v.origin.x + dx, v.origin.y + dy)],
    normalize: false,
    route: false,
    computedNodeOptions: metadata,
    width: fixed ? graph.width : width,
    height: fixed ? graph.height : height,
  );
  return ElkResult(
    width: result.width,
    height: result.height,
    children: result.children,
    edges: [
      for (final edge in graph.edges)
        ElkPositionedEdge(
          id: edge.id,
          labels: [for (final l in edge.labels) positionedLabel(l)],
          sections: [
            if (tree.radialTargets[edge] case final target?
                when tree.reachable.contains(tree.byId[edge.sources.first]))
              _radialSection(tree.byId[edge.sources.first]!, target, dx, dy),
          ],
        ),
    ],
  );
}

ElkPoint _clippedEdge(ElkNode source, ElkNode target, double x, double y) {
  for (final node in [source, target]) {
    final scale = _clipScale(node, x, y);
    x -= x * scale;
    y -= y * scale;
  }
  return ElkPoint(x, y);
}

ElkEdgeSection _radialSection(
  _Vertex source,
  _Vertex target,
  double dx,
  double dy,
) {
  final a = _center(source), b = _center(target);
  var x = b.x - a.x, y = b.y - a.y;
  final sourceScale = _clipScale(source.node, x, y);
  x -= x * sourceScale;
  y -= y * sourceScale;
  final start = ElkPoint(b.x - x + dx, b.y - y + dy);
  final targetScale = _clipScale(target.node, x, y);
  return ElkEdgeSection(
    startPoint: start,
    endPoint: ElkPoint(
      start.x + (x - x * targetScale),
      start.y + (y - y * targetScale),
    ),
  );
}

double _clipScale(ElkNode node, double x, double y) {
  final xs = x.abs() > node.width / 2 ? node.width / 2 / x.abs() : 1.0;
  final ys = y.abs() > node.height / 2 ? node.height / 2 / y.abs() : 1.0;
  return math.min(xs, ys);
}
