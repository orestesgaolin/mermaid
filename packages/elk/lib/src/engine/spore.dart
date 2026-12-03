// Adapted from Eclipse ELK SPOrE, GrowTreePhase and DepthFirstCompaction.
// Copyright Kiel University and others. SPDX-License-Identifier: EPL-2.0
import 'dart:math' as math;
import 'dart:typed_data';

import '../api/graph.dart';
import '../api/result.dart';
import '../layered/java_random.dart';
import 'flat_layout.dart';
import 'node_micro_layout.dart' show edgeEndLabels, nodeShapeMargins;
import 'provider_geometry.g.dart';
import 'sized_leaf.dart';

typedef _Vector = math.Point<double>;

ElkResult layoutSporeOverlap(ElkGraph graph) => _Spore(graph).layout(true);
ElkResult layoutSporeCompaction(ElkGraph graph) => _Spore(graph).layout(false);

/// SPOrE moves nodes laid out by the first provider. Labels and ports keep
/// their measured geometry and participate in overlap and margin calculations.
ElkResult layoutSporeAfter(
  ElkGraph graph,
  ElkResult first, {
  required bool grow,
}) {
  final placed = {for (final node in first.children) node.id: node};
  final edges = {for (final edge in first.edges) edge.id: edge};
  ElkLabel label(
    ElkPositionedLabel l, [
    ElkEdgeLabelPlacement placement = ElkEdgeLabelPlacement.center,
  ]) => ElkLabel(
    text: l.text,
    x: l.x,
    y: l.y,
    width: l.width,
    height: l.height,
    placement: placement,
  );
  ElkNode node(ElkNode n) {
    final p = placed[n.id];
    if (p == null) return n;
    final sides = {for (final port in n.ports) port.id: port.side};
    return sizedLeaf(
      n,
      p.width,
      p.height,
      x: p.x,
      y: p.y,
      labels: p.labels.map((l) => label(l)).toList(),
      ports: [
        for (final port in p.ports)
          ElkPort(
            id: port.id,
            side: sides[port.id],
            x: port.x,
            y: port.y,
            width: port.width,
            height: port.height,
            labels: port.labels.map((l) => label(l)).toList(),
          ),
      ],
    );
  }

  List<ElkLabel> edgeLabels(ElkEdge edge) {
    final positioned = edges[edge.id]?.labels;
    if (positioned == null || positioned.length != edge.labels.length) {
      return edge.labels;
    }
    return [
      for (final (i, l) in positioned.indexed)
        label(l, edge.labels[i].placement),
    ];
  }

  final positioned = ElkGraph(
    id: graph.id,
    width: first.width,
    height: first.height,
    layoutOptions: graph.layoutOptions,
    children: graph.children.map(node).toList(),
    edges: [
      for (final e in graph.edges)
        ElkEdge(
          id: e.id,
          sources: e.sources,
          targets: e.targets,
          labels: edgeLabels(e),
        ),
    ],
  );
  return _Spore(positioned, {
    for (final n in first.children)
      if (n.computedLayoutOptions.isNotEmpty) n.id: n.computedLayoutOptions,
  }).layout(grow);
}

class _Spore {
  _Spore(this.graph, [this.computedNodeOptions = const {}]);
  final Map<String, Map<String, Object>> computedNodeOptions;
  final ElkGraph graph;
  late final spacing = graph.layoutOptions.spacingNodeNode ?? 8;
  late final nodes = graph.children;
  late final centers = [
    for (final n in nodes)
      _Vector((n.x ?? 0) + n.width / 2, (n.y ?? 0) + n.height / 2),
  ];
  Object? _option(String key) =>
      graph.layoutOptions.option(key) ??
      graph.layoutOptions.option('spore.$key');
  late final _endLabels = edgeEndLabels(graph.edges);
  late final margins = [
    for (final node in nodes)
      nodeShapeMargins(
        node,
        endLabels: _endLabels,
        labelSpacing:
            double.tryParse(
              '${graph.layoutOptions.option("spacing.labelNode")}',
            ) ??
            5,
      ),
  ];
  double hx(int a, int b) => (width(a) + width(b)) / 2;
  double hy(int a, int b) => (height(a) + height(b)) / 2;
  double radius(int i) => centers[i].distanceTo(bounds[i]);

  double stretch(int a, int b) {
    final d = rectCenter(b) - rectCenter(a);
    return math.min(
      d.x == 0 ? double.infinity : hx(a, b) / d.x.abs(),
      d.y == 0 ? double.infinity : hy(a, b) / d.y.abs(),
    );
  }

  late final bounds = [
    for (final (i, n) in nodes.indexed)
      _Vector(
        centers[i].x - n.width / 2 - spacing / 2 - margins[i].left,
        centers[i].y - n.height / 2 - spacing / 2 - margins[i].top,
      ),
  ];
  double width(int i) =>
      nodes[i].width + spacing + margins[i].left + margins[i].right;
  double height(int i) =>
      nodes[i].height + spacing + margins[i].top + margins[i].bottom;
  _Vector rectCenter(int i) =>
      _Vector(bounds[i].x + width(i) / 2, bounds[i].y + height(i) / 2);

  // ELK measures overlap using rectangle edges and translates both the
  // rectangle and its vertex. Keeping both avoids changing equal-cost MSTs
  // through floating-point reassociation on later passes.
  double overlap(int a, int b) {
    final v = rectCenter(b) - rectCenter(a);
    final dx = v.x.abs(), dy = v.y.abs();
    if (dx > width(a) / 2 + width(b) / 2 ||
        dy > height(a) / 2 + height(b) / 2) {
      return 1;
    }
    if (dx == 0 && dy == 0) return 0;
    final ox = math.min(
      (bounds[a].x - (bounds[b].x + width(b))).abs(),
      (bounds[a].x + width(a) - bounds[b].x).abs(),
    );
    final oy = math.min(
      (bounds[a].y - (bounds[b].y + height(b))).abs(),
      (bounds[a].y + height(a) - bounds[b].y).abs(),
    );
    if (dx == 0) return oy / dy + 1;
    if (dy == 0) return ox / dx + 1;
    return math.min(ox / dx, oy / dy) + 1;
  }

  double cost(int a, int b, bool grow, int root) {
    if (!grow) {
      final distance = centers[a].distanceTo(centers[b]);
      switch (_option('processingOrder.spanningTreeCostFunction')) {
        case 'CENTER_DISTANCE':
          return distance;
        case 'MINIMUM_ROOT_DISTANCE':
          return math.min(
            centers[a].distanceTo(centers[root]),
            centers[b].distanceTo(centers[root]),
          );
        case 'RECTANGLE_UNDERLAP':
          return rectCenter(a).distanceTo(rectCenter(b)) *
              math.max(0, 1 - stretch(a, b));
        case 'INVERTED_OVERLAP':
          break;
        default:
          return distance - radius(a) - radius(b);
      }
    }
    final h = math.max(
      bounds[a].x - (bounds[b].x + width(b)),
      bounds[b].x - (bounds[a].x + width(a)),
    );
    final v = math.max(
      bounds[a].y - (bounds[b].y + height(b)),
      bounds[b].y - (bounds[a].y + height(a)),
    );
    const epsilon = .00001;
    final distance = (h >= -epsilon) != (v >= -epsilon)
        ? math.max(h, v)
        : _Vector(h, v).magnitude * (h > epsilon ? 1 : -1);
    if (distance >= 0) return distance;
    return -(overlap(a, b) - 1) * rectCenter(a).distanceTo(rectCenter(b));
  }

  ElkResult layout(bool grow) {
    if (graph.edges.any(
      (e) => e.sources.length != 1 || e.targets.length != 1,
    )) {
      throw ArgumentError('SPOrE requires a single source and target per edge');
    }
    // Exact duplicate centers cannot define a direction for a tree edge.
    final seed =
        int.tryParse('${graph.layoutOptions.option("randomSeed")}') ?? 1;
    final random = JavaRandom(
      seed == 0 ? math.Random().nextInt(0x7fffffff) : seed,
    );
    final used = <_Vector>{};
    for (var i = 0; i < centers.length; i++) {
      while (!used.add(centers[i])) {
        centers[i] += _Vector(
          (random.nextDouble() - .5) * .001,
          (random.nextDouble() - .5) * .001,
        );
      }
    }
    final vertices = centers.toList();
    final limit =
        int.tryParse('${_option("overlapRemoval.maxIterations")}') ?? 64;
    final preferred = nodes.indexWhere(
      (node) => node.id == _option('processingOrder.preferredRoot'),
    );
    final root = !grow && _option('processingOrder.rootSelection') == 'FIXED'
        ? math.max(0, preferred)
        : List.generate(nodes.length, (i) => i).reduce(
            (a, b) =>
                centers[a].distanceTo(
                      _Vector(graph.width / 2, graph.height / 2),
                    ) <=
                    centers[b].distanceTo(
                      _Vector(graph.width / 2, graph.height / 2),
                    )
                ? a
                : b,
          );
    // SPOrE reuses the overlap HashSet after clearing it: Java keeps its
    // bucket count, which breaks ties between equal-cost spanning tree edges.
    var overlapCapacity = 16;
    for (var pass = 0; pass < (grow ? limit : 1); pass++) {
      final neighbors = <(int, int)>{};
      if (grow && '${_option("overlapRemoval.runScanline")}' != 'false') {
        // ScanlineOverlapCheck visits top borders from top to bottom and its
        // active set in left-edge order. Stable order breaks equal-cost MST ties.
        final indices = List.generate(nodes.length, (i) => i);
        double top(int i) => bounds[i].y;
        double left(int i) => bounds[i].x;
        final sorted = [...indices]
          ..sort((a, b) {
            final c = top(a).compareTo(top(b));
            return c != 0 ? c : a.compareTo(b);
          });
        final active = <int>[];
        for (final i in sorted) {
          active.removeWhere((j) => top(j) + height(j) <= top(i));
          active.sort((a, b) {
            final c = left(a).compareTo(left(b));
            return c != 0 ? c : centers[a].x.compareTo(centers[b].x);
          });
          for (final j in active) {
            if ((rectCenter(i).x - rectCenter(j).x).abs() < hx(i, j) - .0001) {
              neighbors.add(_edge(i, j));
            }
          }
          active.add(i);
        }
        if (neighbors.isEmpty) break;
      }
      final scan =
          grow && '${_option("overlapRemoval.runScanline")}' != 'false';
      final triangulated = _triangulate(centers);
      neighbors.addAll(triangulated);
      final hashes = centers.map(_vectorHash).toList();
      if (scan) overlapCapacity = _capacity(neighbors.length, overlapCapacity);
      final edgeOrder = scan
          ? _javaOrder(
              neighbors,
              overlapCapacity,
              (e) => hashes[e.$1] + hashes[e.$2],
            )
          : triangulated;
      final ranked =
          [
            for (final (i, e) in edgeOrder.indexed)
              (edge: e, weight: cost(e.$1, e.$2, grow, root), index: i),
          ]..sort((a, b) {
            final maximum =
                !grow &&
                _option('processingOrder.treeConstruction') ==
                    'MAXIMUM_SPANNING_TREE';
            final c = maximum
                ? b.weight.compareTo(a.weight)
                : a.weight.compareTo(b.weight);
            return c != 0 ? c : a.index.compareTo(b.index);
          });
      final parent = List.filled(nodes.length, root),
          order = [root],
          seen = {root};
      while (seen.length < nodes.length) {
        final next = ranked.indexWhere(
          (e) => seen.contains(e.edge.$1) != seen.contains(e.edge.$2),
        );
        if (next < 0) break;
        final (a, b) = ranked.removeAt(next).edge;
        final p = seen.contains(a) ? a : b, child = p == a ? b : a;
        parent[child] = p;
        order.add(child);
        seen.add(child);
      }
      if (grow) {
        void translate(int i, _Vector offset) {
          vertices[i] += offset;
          bounds[i] += offset;
        }

        var overlapped = false;
        for (final i in order.skip(1)) {
          final p = parent[i];
          translate(i, vertices[p] - centers[p]);
          final t = overlap(p, i);
          if (t > 1) overlapped = true;
          final target = vertices[p] + (centers[i] - centers[p]) * t;
          translate(i, target - vertices[i]);
        }
        used.clear();
        for (int i = 0; i < nodes.length; i++) {
          final previous = rectCenter(i);
          var unique = previous;
          while (!used.add(unique)) {
            unique += _Vector(
              (random.nextDouble() - .5) * .001,
              (random.nextDouble() - .5) * .001,
            );
          }
          if (unique != previous) translate(i, unique - previous);
          centers[i] = unique;
        }
        if (!overlapped) break;
      } else {
        final children = List.generate(nodes.length, (_) => <int>[]);
        for (final node in order.skip(1)) {
          children[parent[node]].add(node);
        }
        void compact(int node) {
          for (final child in children[node]) {
            compact(child);
          }
          for (final child in children[node]) {
            final moving = <int>[child];
            for (int i = 0; i < moving.length; i++) {
              moving.addAll(children[moving[i]]);
            }
            var delta = centers[node] - centers[child];
            var travel = delta.magnitude == 0
                ? 0.0
                : rectCenter(node).distanceTo(rectCenter(child)) *
                      math.max(0.0, 1 - stretch(child, node)) /
                      delta.magnitude;
            if ('${_option("compaction.orthogonal")}' == 'true') {
              final alongX = delta.x.abs() >= delta.y.abs();
              final distance = alongX ? delta.x : delta.y;
              final rectDelta = rectCenter(node) - rectCenter(child);
              final transverse = alongX ? rectDelta.y : rectDelta.x;
              final extent = alongX ? hx(node, child) : hy(node, child);
              final transverseExtent = alongX
                  ? hy(node, child)
                  : hx(node, child);
              final amount = transverse.abs() < transverseExtent
                  ? distance.sign *
                        ((alongX ? rectDelta.x : rectDelta.y).abs() - extent)
                  : distance;
              delta = alongX ? _Vector(amount, 0) : _Vector(0, amount);
              travel = 1;
            }
            for (final descendant in moving.skip(1)) {
              for (int other = 0; other < nodes.length; other++) {
                if (moving.contains(other)) continue;
                travel = math.min(travel, _collision(descendant, other, delta));
              }
            }
            for (final descendant in moving) {
              centers[descendant] += delta * travel;
              bounds[descendant] += delta * travel;
            }
          }
        }

        compact(root);
      }
    }
    return finishFlatLayout(
      graph,
      [
        for (var i = 0; i < nodes.length; i++)
          ElkPoint(bounds[i].x, bounds[i].y),
      ],
      computedNodeOptions: computedNodeOptions,
      routeToPortOwner: true,
      translateEdgeLabels: true,
    );
  }

  // First point where the moving rectangle enters the stationary rectangle
  // expanded by the configured spacing, along a normalized translation.
  double _collision(int a, int b, _Vector delta) {
    final gap = rectCenter(b) - rectCenter(a);
    const epsilon = 0.0001;
    if (gap.x.abs() <= hx(a, b) + epsilon &&
        gap.y.abs() <= hy(a, b) + epsilon) {
      final touchesX = (gap.x.abs() - hx(a, b)).abs() <= epsilon;
      final touchesY = (gap.y.abs() - hy(a, b)).abs() <= epsilon;
      if ((touchesX && gap.x * delta.x > 0) ||
          (touchesY && gap.y * delta.y > 0)) {
        return 0;
      }
      return double.infinity;
    }
    if (delta.magnitude == 0) return double.infinity;
    final moving = _sides(a), stationary = _sides(b);
    var shortest = double.infinity;
    for (final (p, q) in stationary) {
      for (final (r, s) in moving) {
        shortest = math.min(shortest, _trace(p, q, r, s, delta));
        shortest = math.min(shortest, _trace(r, s, p, q, delta * -1));
      }
    }
    return shortest / delta.magnitude;
  }

  List<(_Vector, _Vector)> _sides(int i) {
    final tl = bounds[i],
        tr = tl + _Vector(width(i), 0),
        bl = tl + _Vector(0, height(i)),
        br = tl + _Vector(width(i), height(i));
    return [(tl, tr), (tl, bl), (br, tr), (br, bl)];
  }

  // ElkMath.traceRays counts a ray that hits an endpoint only when the
  // second ray also hits, or the translated segment crosses the side.
  double _trace(_Vector a, _Vector b, _Vector c, _Vector d, _Vector v) {
    bool near(_Vector p, _Vector q) =>
        (p.x - q.x).abs() <= 0.05 && (p.y - q.y).abs() <= 0.05;
    final translated = _intersection(a, b - a, c + v, d - c);
    final interior =
        translated != null && !near(translated, a) && !near(translated, b);
    bool endpoint = false;
    var result = double.infinity;
    for (final p in [c, d]) {
      final hit = _intersection(a, b - a, p, v);
      if (hit == null) continue;
      if (endpoint || near(hit, a) == near(hit, b) || interior) {
        result = math.min(result, hit.distanceTo(p));
      } else {
        endpoint = true;
      }
    }
    return result;
  }

  _Vector? _intersection(_Vector p, _Vector r, _Vector q, _Vector s) {
    double cross(_Vector a, _Vector b) => a.x * b.y - a.y * b.x;
    final pq = q - p, det = cross(r, s);
    if (det == 0) {
      if (cross(pq, r) != 0) return null;
      final center = q + s * 0.5;
      final d1 = p.distanceTo(center),
          d2 = (p + r).distanceTo(center),
          half = s.magnitude * 0.5;
      if (d1 < d2 && d1 <= half) return p;
      return d2 <= half ? p + r : null;
    }
    final t = cross(pq, s) / det, u = cross(pq, r) / det;
    return t >= 0 && t <= 1 && u >= 0 && u <= 1 ? p + r * t : null;
  }
}

(int, int) _edge(int a, int b) => a < b ? (a, b) : (b, a);

/// Bowyer-Watson construction from ELK's common geometry package.
List<(int, int)> _triangulate(List<_Vector> centers) {
  final n = centers.length;
  final left = centers.map((p) => p.x).reduce(math.min);
  final right = centers.map((p) => p.x).reduce(math.max);
  final top = centers.map((p) => p.y).reduce(math.min);
  final bottom = centers.map((p) => p.y).reduce(math.max);
  final w = right - left, h = bottom - top;
  final points = [
    ...centers,
    _Vector(left - 50, top - w - 50),
    _Vector(left - 50, bottom + w + 50),
    _Vector(right + h / 2 + 50, top + h / 2),
  ];
  final triangles = <(int, int, int)>{(n, n + 1, n + 2)};
  final hashes = points.map(_vectorHash).toList();
  int triangleHash((int, int, int) t) =>
      hashes[t.$1] + hashes[t.$2] + hashes[t.$3];
  var capacity = 16;
  for (var i = 0; i < n; i++) {
    final boundary = <(int, int), int>{};
    final oriented = <(int, int), (int, int)>{};
    for (final triangle in _javaOrder(triangles, capacity, triangleHash)) {
      final (ia, ib, ic) = triangle;
      final a = points[ia];
      final center = circumcenter(a, points[ib], points[ic]);
      if (!center.x.isFinite || !center.y.isFinite) continue;
      if (center.distanceTo(points[i]) >= center.distanceTo(a) - 0.0001) {
        continue;
      }
      for (final pair in [(ia, ib), (ib, ic), (ic, ia)]) {
        final edge = _edge(pair.$1, pair.$2);
        oriented[edge] = pair;
        boundary.update(edge, (count) => count + 1, ifAbsent: () => 1);
      }
      triangles.remove(triangle);
    }
    for (final entry in boundary.entries) {
      if (entry.value == 1) {
        final (a, b) = oriented[entry.key]!;
        triangles.add((i, a, b));
      }
    }
    capacity = _capacity(triangles.length, capacity);
  }
  final edges = {
    for (final (a, b, c) in _javaOrder(triangles, capacity, triangleHash))
      for (final edge in [_edge(a, b), _edge(b, c), _edge(c, a)]) edge,
  };
  return [
    for (final e in _javaOrder(
      edges,
      _capacity(edges.length, 16),
      (e) => hashes[e.$1] + hashes[e.$2],
    ))
      if (e.$2 < n) e,
  ];
}

// ELK uses KVector.hashCode, TEdge.hashCode, and Java HashMap's bucket walk.
// They determine which equal-cost edge is first in NaiveMinST's stable sort.
int _capacity(int size, int capacity) {
  while (size > capacity * 3 ~/ 4) {
    capacity *= 2;
  }
  return capacity;
}

List<T> _javaOrder<T>(Iterable<T> values, int capacity, int Function(T) hash) {
  final entries = [
    for (final (index, value) in values.indexed)
      (value: value, index: index, bucket: _bucket(hash(value), capacity)),
  ];
  entries.sort((a, b) {
    final order = a.bucket.compareTo(b.bucket);
    return order == 0 ? a.index.compareTo(b.index) : order;
  });
  return [for (final e in entries) e.value];
}

int _bucket(int hash, int capacity) {
  final bits = hash.toUnsigned(32);
  return (bits ^ (bits >>> 16)) & (capacity - 1);
}

final _doubleBits = ByteData(8);
int _doubleHash(double v) {
  _doubleBits.setFloat64(0, v);
  return _doubleBits.getUint32(0) ^ _doubleBits.getUint32(4);
}

int _vectorHash(_Vector v) {
  var y = _doubleHash(v.y);
  y = ((y >>> 1) & 0x55555555) | ((y & 0x55555555) << 1);
  y = ((y >>> 2) & 0x33333333) | ((y & 0x33333333) << 2);
  y = ((y >>> 4) & 0x0f0f0f0f) | ((y & 0x0f0f0f0f) << 4);
  y = ((y >>> 8) & 0x00ff00ff) | ((y & 0x00ff00ff) << 8);
  return _doubleHash(v.x) + ((y >>> 16) | ((y & 0xffff) << 16));
}
