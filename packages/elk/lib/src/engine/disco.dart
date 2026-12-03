// Copyright (c) 2017 Kiel University and others.
// SPDX-License-Identifier: EPL-2.0 OR GPL-3.0-or-later
//
// Translated from ELK 0.12.2 DisCoPolyominoCompactor, DCPolyomino and
// PolyominoCompactor. Work in a sparse, center-relative integer grid.
import 'dart:math' as math;

import '../api/graph.dart';
import '../api/result.dart';
import 'elk_engine.dart';
import 'flat_layout.dart';

part 'disco.g.dart';

typedef _Cell = (int, int);
typedef _Rect = math.Rectangle<double>;

// ELK wraps each edge in a mitered contour. Keeping the polygon here lets
// other components use the empty corners of a diagonal edge's bounding box.
class _Shape {
  _Shape(this.bounds, [this.polygon]);
  final _Rect bounds;
  final List<ElkPoint>? polygon;

  factory _Shape.stroke(List<ElkPoint> points, double radius) {
    final normals = <ElkPoint>[];
    for (var i = 1; i < points.length; i++) {
      final dx = points[i].x - points[i - 1].x,
          dy = points[i].y - points[i - 1].y;
      final length = math.sqrt(dx * dx + dy * dy);
      normals.add(
        length == 0
            ? const ElkPoint(1, 0)
            : ElkPoint(dy / length, -dx / length),
      );
    }
    final left = <ElkPoint>[], right = <ElkPoint>[];
    for (var i = 0; i < points.length; i++) {
      final a = normals[math.max(i - 1, 0)],
          b = normals[math.min(i, normals.length - 1)];
      final divisor = 1 + a.x * b.x + a.y * b.y;
      final dx = radius * (divisor.abs() < 1e-12 ? a.x : (a.x + b.x) / divisor);
      final dy = radius * (divisor.abs() < 1e-12 ? a.y : (a.y + b.y) / divisor);
      left.add(ElkPoint(points[i].x + dx, points[i].y + dy));
      right.add(ElkPoint(points[i].x - dx, points[i].y - dy));
    }
    final polygon = [...left, ...right.reversed];
    final xs = polygon.map((p) => p.x), ys = polygon.map((p) => p.y);
    final xmin = xs.reduce(math.min), ymin = ys.reduce(math.min);
    return _Shape(
      _Rect(xmin, ymin, xs.reduce(math.max) - xmin, ys.reduce(math.max) - ymin),
      polygon,
    );
  }

  bool intersects(_Rect cell) {
    final contour =
        polygon ??
        [
          ElkPoint(bounds.left, bounds.top),
          ElkPoint(bounds.right, bounds.top),
          ElkPoint(bounds.right, bounds.bottom),
          ElkPoint(bounds.left, bounds.bottom),
        ];
    bool inside(ElkPoint p) =>
        cell.left < p.x &&
        p.x < cell.right &&
        cell.top < p.y &&
        p.y < cell.bottom;
    if (contour.every(inside)) return true;
    const epsilon = 0.00001;
    bool strictlyBetween(double fraction) =>
        fraction > epsilon && fraction < 1 - epsilon;
    for (var i = 0; i < contour.length; i++) {
      final a = contour[i], b = contour[(i + 1) % contour.length];
      final dx = b.x - a.x, dy = b.y - a.y;
      if ((dx * cell.height).abs() > epsilon) {
        for (final x in [cell.left, cell.right]) {
          final t = (x - a.x) / dx;
          if (strictlyBetween(t) &&
              strictlyBetween((a.y + t * dy - cell.top) / cell.height)) {
            return true;
          }
        }
      }
      if ((dy * cell.width).abs() > epsilon) {
        for (final y in [cell.top, cell.bottom]) {
          final t = (y - a.y) / dy;
          if (strictlyBetween(t) &&
              strictlyBetween((a.x + t * dx - cell.left) / cell.width)) {
            return true;
          }
        }
      }
    }
    return false;
  }
}

class _Component {
  _Component(this.nodes, this.shapes, this.order, List<_Rect> extents)
    : bounds = [
        ...shapes.map((s) => s.bounds),
        ...extents,
      ].reduce((a, b) => a.boundingBox(b));
  final List<ElkNode> nodes;
  final List<_Shape> shapes;
  final int order;
  final _Rect bounds;
  final cells = <_Cell>{};
  int width = 0, height = 0, x = 0, y = 0;
  double offsetX = 0, offsetY = 0;

  void rasterize(double cellWidth, double cellHeight) {
    width = math.max(1, (bounds.width / cellWidth).ceil());
    height = math.max(1, (bounds.height / cellHeight).ceil());
    offsetX = (width * cellWidth - bounds.width) / 2;
    offsetY = (height * cellHeight - bounds.height) / 2;
    // Only visit cells in the individual shapes. Empty space between nodes
    // remains available for another connected component.
    for (final shape in shapes) {
      final r = shape.bounds;
      final left = ((r.left - bounds.left + offsetX) / cellWidth).floor().clamp(
        0,
        width - 1,
      );
      final right = ((r.right - bounds.left + offsetX) / cellWidth)
          .floor()
          .clamp(0, width - 1);
      final top = ((r.top - bounds.top + offsetY) / cellHeight).floor().clamp(
        0,
        height - 1,
      );
      final bottom = ((r.bottom - bounds.top + offsetY) / cellHeight)
          .floor()
          .clamp(0, height - 1);
      for (var y = top; y <= bottom; y++) {
        for (var x = left; x <= right; x++) {
          final cell = _Rect(
            bounds.left - offsetX + x * cellWidth,
            bounds.top - offsetY + y * cellHeight,
            cellWidth,
            cellHeight,
          );
          if (shape.intersects(cell)) cells.add((x, y));
        }
      }
    }
  }

  void fillHoles() {
    final north = List.filled(width, height), south = List.filled(width, -1);
    final west = List.filled(height, width), east = List.filled(height, -1);
    for (final (x, y) in cells) {
      north[x] = math.min(north[x], y);
      south[x] = math.max(south[x], y);
      west[y] = math.min(west[y], x);
      east[y] = math.max(east[y], x);
    }
    for (var x = 0; x < width; x++) {
      for (var y = north[x] + 1; y < south[x]; y++) {
        if (x > west[y] && x < east[y]) cells.add((x, y));
      }
    }
  }

  int get shapeScore {
    final shortSide = math.min(width, height);
    return shortSide * shortSide + math.max(width, height);
  }
}

/// Imports DisCo extensions in the scope that moves the local endpoint.
class HierarchyDiscoLayout {
  HierarchyDiscoLayout(this.children);
  final List<ElkNode> children;
  final edges = <String, ElkPositionedEdge>{};
  late final _nodes = _index();
  Map<String, ElkNode> _index() {
    final nodes = <String, ElkNode>{};
    void index(ElkNode n) {
      nodes[n.id] = n;
      for (final p in n.ports) {
        nodes[p.id] = n;
      }
      for (final child in n.children) {
        index(child);
      }
    }

    for (final n in children) {
      index(n);
    }
    return nodes;
  }

  ElkResult? layout(ElkGraph scope, Iterable<ElkEdge> candidates) {
    if (scope.layoutOptions.providerName != 'disco' ||
        candidates.isEmpty ||
        scope.children.any((n) => n.isCompound)) {
      return null;
    }
    final ids = {
      for (final n in scope.children) n.id,
      for (final n in scope.children)
        for (final p in n.ports) p.id,
    };
    final extensions = <_DiscoExtension>[];
    for (final e in candidates) {
      final source = _nodes[e.source]!, target = _nodes[e.target]!;
      final incoming = source.id == scope.id && ids.contains(e.target);
      if (!incoming &&
          (!ids.contains(e.source) ||
              source.children.any((n) => n.id == target.id))) {
        continue;
      }
      final external = incoming ? source : target;
      extensions.add(
        _DiscoExtension(e, incoming, external, external.id == scope.id),
      );
    }
    if (extensions.isEmpty) return null;
    final result = _layoutDisco(scope, extensions);
    final local = {for (final e in scope.edges) e.id};
    for (final edge in result.edges.where((e) => !local.contains(e.id))) {
      edges[edge.id] = edge;
    }
    return ElkResult(
      width: result.width,
      height: result.height,
      children: result.children,
      edges: result.edges.where((e) => local.contains(e.id)).toList(),
    );
  }
}

/// A short hierarchical edge reaches the border of an external endpoint.
class _DiscoExtension {
  _DiscoExtension(this.edge, this.incoming, this.external, this.parent);
  final ElkEdge edge;
  final bool incoming, parent;
  final ElkNode external;
  List<ElkPoint> get points =>
      edge.sections.firstOrNull?.points ??
      const [ElkPoint(0, 0), ElkPoint(0, 0)];
  ElkPoint get outer => incoming ? points.first : points.last;
  ElkPoint get inner => incoming ? points[1] : points[points.length - 2];
  ElkPortSide get side {
    final distances = {
      ElkPortSide.north: outer.y.abs(),
      ElkPortSide.south: (external.height - outer.y).abs(),
      ElkPortSide.west: outer.x.abs(),
      ElkPortSide.east: (external.width - outer.x).abs(),
    };
    return distances.entries.reduce((a, b) => a.value <= b.value ? a : b).key;
  }

  String get endpoint => incoming ? edge.target : edge.source;
}

ElkResult layoutDisco(ElkGraph graph) => _layoutDisco(graph, const []);

ElkResult _layoutDisco(ElkGraph graph, List<_DiscoExtension> extensions) {
  final opts = graph.layoutOptions;
  final requested = opts.option(
    'disco.componentCompaction.componentLayoutAlgorithm',
  );
  ElkResult? prelayout;
  if (requested != null) {
    final id = requested.toString().split('.').last;
    if (id == 'disco') {
      throw ArgumentError('DisCo cannot use itself for component layout.');
    }
    prelayout = const Elk().layout(
      ElkGraph(
        children: graph.children,
        edges: graph.edges,
        layoutOptions: opts.copyWith(algorithm: id),
      ),
    );
  }
  final before = prelayout?.nodesById ?? const <String, ElkPositionedNode>{};
  final routes = {
    for (final e in prelayout?.edges ?? const <ElkPositionedEdge>[])
      e.id: e.sections,
  };
  double xOf(ElkNode n) => before[n.id]?.x ?? n.x ?? 0;
  double yOf(ElkNode n) => before[n.id]?.y ?? n.y ?? 0;
  final spacing = opts.spacingComponentComponent ?? 20;
  final aspect = opts.aspectRatio;
  if (!spacing.isFinite || spacing < 0 || !aspect.isFinite || aspect <= 0) {
    throw ArgumentError(
      'DisCo requires nonnegative component spacing and a positive aspect ratio.',
    );
  }
  final half = spacing / 2;
  final owners = {
    for (final n in graph.children) n.id: n,
    for (final n in graph.children)
      for (final p in n.ports) p.id: n,
  };
  final neighbors = <ElkNode, List<ElkNode>>{};
  final outgoing = <ElkNode, List<ElkEdge>>{};
  for (final e in graph.edges) {
    if (e.sources.length != 1 || e.targets.length != 1) {
      throw UnsupportedError('DisCo requires binary edges.');
    }
    final u = owners[e.source], v = owners[e.target];
    if (u == null || v == null) {
      throw ArgumentError('Unknown endpoint on ${e.id}');
    }
    (neighbors[u] ??= []).add(v);
    (neighbors[v] ??= []).add(u);
    (outgoing[u] ??= []).add(e);
  }
  List<ElkEdgeSection> sections(ElkEdge e) {
    final s = routes[e.id] ?? e.sections;
    return s.isEmpty
        ? const [
            ElkEdgeSection(
              startPoint: ElkPoint(0, 0),
              endPoint: ElkPoint(0, 0),
            ),
          ]
        : s;
  }

  final components = <_Component>[];
  final visited = <ElkNode>{};
  for (final root in graph.children) {
    if (!visited.add(root)) continue;
    final nodes = [root], shapes = <_Shape>[];
    void add(double x, double y, double w, double h) =>
        shapes.add(_Shape(_Rect(x - half, y - half, w + spacing, h + spacing)));
    for (var i = 0; i < nodes.length; i++) {
      final u = nodes[i], x = xOf(u), y = yOf(u);
      add(x, y, u.width, u.height);
      for (final l in u.labels) {
        add(x + l.x, y + l.y, l.width, l.height);
      }
      for (final p in u.ports) {
        add(x + p.x, y + p.y, p.width, p.height);
        for (final l in p.labels) {
          add(x + p.x + l.x, y + p.y + l.y, l.width, l.height);
        }
      }
      for (final v in neighbors[u] ?? const <ElkNode>[]) {
        if (visited.add(v)) nodes.add(v);
      }
      for (final e in outgoing[u] ?? const <ElkEdge>[]) {
        for (final l in e.labels) {
          add(
            l.preservedPosition?.$1 ?? l.x,
            l.preservedPosition?.$2 ?? l.y,
            l.width,
            l.height,
          );
        }
        final radius = (spacing + e.thickness) / 2;
        shapes.add(_Shape.stroke(sections(e).first.points, radius));
      }
    }
    final extents = <_Rect>[];
    for (final ext in extensions.where(
      (e) => nodes.contains(owners[e.endpoint]),
    )) {
      if (ext.points.length > 2) {
        final fixed = ext.incoming
            ? ext.points.skip(1)
            : ext.points.reversed.skip(1);
        shapes.add(
          _Shape.stroke(fixed.toList(), (spacing + ext.edge.thickness) / 2),
        );
      }
      for (final l in ext.edge.labels) {
        add(
          l.preservedPosition?.$1 ?? l.x,
          l.preservedPosition?.$2 ?? l.y,
          l.width,
          l.height,
        );
      }
      final horizontal =
          ext.side == ElkPortSide.west || ext.side == ElkPortSide.east;
      final rad = (spacing + ext.edge.thickness) / 2;
      if (horizontal) {
        extents.add(
          _Rect(
            ext.inner.x,
            math.min(ext.inner.y, ext.outer.y) - rad,
            0,
            (ext.inner.y - ext.outer.y).abs() + 2 * rad,
          ),
        );
      } else {
        extents.add(
          _Rect(
            math.min(ext.inner.x, ext.outer.x) - rad,
            ext.inner.y,
            (ext.inner.x - ext.outer.x).abs() + 2 * rad,
            0,
          ),
        );
      }
    }
    components.add(_Component(nodes, shapes, components.length, extents));
  }
  if (components.isEmpty) return finishFlatLayout(graph, []);
  var sum = 0.0, product = 0.0;
  for (final c in components) {
    sum += c.bounds.width + c.bounds.height;
    product += c.bounds.width * c.bounds.height;
  }
  final step = _computeCellSize(sum, product, components.length);
  final cellWidth = math.max(step, 1e-12) * math.max(1.0, aspect);
  final cellHeight = math.max(step, 1e-12) / math.min(1.0, aspect);
  for (final c in components) {
    c.rasterize(cellWidth, cellHeight);
    if ('${opts.option('polyomino.fill')}' != 'false') c.fillHoles();
  }
  // Java DisCo constructs a fresh Polyominoes holder without forwarding
  // the traversal or sorting options from the parent graph.
  components.sort((a, b) {
    final cmp = b.shapeScore.compareTo(a.shapeScore);
    return cmp != 0 ? cmp : a.order.compareTo(b.order);
  });
  final occupied = <_Cell>{};
  for (final c in components) {
    var centerX = 0, centerY = 0;
    while (true) {
      c.x = centerX - ((c.width - 1) ~/ 2);
      c.y = centerY - ((c.height - 1) ~/ 2);
      if (!c.cells.any((p) => occupied.contains((p.$1 + c.x, p.$2 + c.y)))) {
        break;
      }
      (centerX, centerY) = _successor(centerX, centerY);
    }
    for (final p in c.cells) {
      occupied.add((p.$1 + c.x, p.$2 + c.y));
    }
  }
  final minX = occupied.map((p) => p.$1).reduce(math.min),
      minY = occupied.map((p) => p.$2).reduce(math.min);
  final maxX = occupied.map((p) => p.$1).reduce(math.max),
      maxY = occupied.map((p) => p.$2).reduce(math.max);
  final offsets = <ElkNode, ElkPoint>{};
  for (final c in components) {
    final offset = ElkPoint(
      (c.x - minX) * cellWidth + c.offsetX - c.bounds.left,
      (c.y - minY) * cellHeight + c.offsetY - c.bounds.top,
    );
    for (final n in c.nodes) {
      offsets[n] = offset;
    }
  }
  final padding = opts.resolvedPadding;
  final result = finishFlatLayout(
    graph,
    [
      for (final n in graph.children)
        ElkPoint(xOf(n) + offsets[n]!.x, yOf(n) + offsets[n]!.y),
    ],
    normalize: false,
    route: false,
    width: (maxX - minX + 1) * cellWidth + padding.left + padding.right,
    height: (maxY - minY + 1) * cellHeight + padding.top + padding.bottom,
  );
  final edges = <ElkPositionedEdge>[];
  for (final e in graph.edges) {
    final chain = sections(e);
    final first = chain.first;
    final offset = offsets[owners[e.source]]!;
    ElkPoint translate(ElkPoint p) => ElkPoint(p.x + offset.x, p.y + offset.y);
    edges.add(
      ElkPositionedEdge(
        id: e.id,
        sections: [
          ElkEdgeSection(
            startPoint: translate(first.startPoint),
            endPoint: translate(first.endPoint),
            bendPoints: first.bendPoints.map(translate).toList(),
          ),
          ...chain.skip(1),
        ],
        labels: [
          for (final l in e.labels)
            ElkPositionedLabel(
              text: l.text,
              width: l.width,
              height: l.height,
              x: (l.preservedPosition?.$1 ?? l.x) + offset.x,
              y: (l.preservedPosition?.$2 ?? l.y) + offset.y,
            ),
        ],
      ),
    );
  }
  for (final ext in extensions) {
    final offset = offsets[owners[ext.endpoint]]!;
    final points = [
      for (final p in ext.points) ElkPoint(p.x + offset.x, p.y + offset.y),
    ];
    final index = ext.incoming ? 0 : points.length - 1;
    final p = points[index];
    points[index] = switch (ext.side) {
      ElkPortSide.north => ElkPoint(p.x, 0),
      ElkPortSide.south => ElkPoint(
        p.x,
        ext.parent ? result.height : ext.external.height,
      ),
      ElkPortSide.west => ElkPoint(0, p.y),
      _ => ElkPoint(ext.parent ? result.width : ext.external.width, p.y),
    };
    edges.add(
      ElkPositionedEdge(
        id: ext.edge.id,
        sections: [
          ElkEdgeSection(
            startPoint: points.first,
            endPoint: points.last,
            bendPoints: points.sublist(1, points.length - 1),
          ),
          ...ext.edge.sections.skip(1),
        ],
        labels: [
          for (final l in ext.edge.labels)
            ElkPositionedLabel(
              text: l.text,
              width: l.width,
              height: l.height,
              x: (l.preservedPosition?.$1 ?? l.x) + offset.x,
              y: (l.preservedPosition?.$2 ?? l.y) + offset.y,
            ),
        ],
      ),
    );
  }
  return ElkResult(
    width: result.width,
    height: result.height,
    children: result.children,
    edges: edges,
  );
}
