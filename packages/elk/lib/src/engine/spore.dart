// Adapted from Eclipse ELK SPOrE, GrowTreePhase and DepthFirstCompaction.
// Copyright Kiel University and others. SPDX-License-Identifier: EPL-2.0
import 'dart:math' as math;

import '../api/graph.dart';
import '../api/result.dart';
import '../layered/java_random.dart';
import 'flat_layout.dart';
import 'provider_geometry.g.dart';

typedef _Vector = math.Point<double>;

ElkResult layoutSporeOverlap(ElkGraph graph) => _Spore(graph).layout(true);
ElkResult layoutSporeCompaction(ElkGraph graph) => _Spore(graph).layout(false);

class _Spore {
  _Spore(this.graph);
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
  double hx(int a, int b) => (nodes[a].width + nodes[b].width) / 2 + spacing;
  double hy(int a, int b) => (nodes[a].height + nodes[b].height) / 2 + spacing;
  double radius(int i) =>
      _Vector(nodes[i].width + spacing, nodes[i].height + spacing).magnitude /
      2;

  double stretch(int a, int b) {
    final d = centers[b] - centers[a];
    return math.min(
      d.x == 0 ? double.infinity : hx(a, b) / d.x.abs(),
      d.y == 0 ? double.infinity : hy(a, b) / d.y.abs(),
    );
  }

  late final bounds = [
    for (final (i, n) in nodes.indexed)
      _Vector(
        centers[i].x - n.width / 2 - spacing / 2,
        centers[i].y - n.height / 2 - spacing / 2,
      ),
  ];
  double width(int i) => nodes[i].width + spacing;
  double height(int i) => nodes[i].height + spacing;
  _Vector rectCenter(int i) =>
      _Vector(bounds[i].x + width(i) / 2, bounds[i].y + height(i) / 2);

  // ELK measures overlap using rectangle edges and translates both the
  // rectangle and its vertex. Keeping both avoids changing equal-cost MSTs
  // through floating-point reassociation on later passes.
  double overlap(int a, int b) {
    final v = rectCenter(b) - rectCenter(a);
    final dx = v.x.abs(), dy = v.y.abs();
    if (dx > width(a) / 2 + width(b) / 2 || dy > height(a) / 2 + height(b) / 2) {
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
          return distance * math.max(0, 1 - stretch(a, b));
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
          active.removeWhere(
            (j) => top(j) + nodes[j].height + spacing <= top(i),
          );
          active.sort((a, b) {
            final c = left(a).compareTo(left(b));
            return c != 0 ? c : centers[a].x.compareTo(centers[b].x);
          });
          for (final j in active) {
            if ((centers[i].x - centers[j].x).abs() < hx(i, j) - .0001) {
              neighbors.add(_edge(i, j));
            }
          }
          active.add(i);
        }
        if (neighbors.isEmpty) break;
      }
      neighbors.addAll(_triangulate(centers));
      final ranked =
          [
            for (final (i, e) in neighbors.indexed)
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
            var travel = math.max(0.0, 1 - stretch(child, node));
            if ('${_option("compaction.orthogonal")}' == 'true') {
              final alongX = delta.x.abs() >= delta.y.abs();
              final distance = alongX ? delta.x : delta.y;
              final transverse = alongX ? delta.y : delta.x;
              final extent = alongX ? hx(node, child) : hy(node, child);
              final transverseExtent = alongX
                  ? hy(node, child)
                  : hx(node, child);
              final amount = transverse.abs() < transverseExtent
                  ? distance.sign * (distance.abs() - extent)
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
            }
          }
        }

        compact(root);
      }
    }
    return finishFlatLayout(graph, [
      for (var i = 0; i < nodes.length; i++)
        ElkPoint(
          centers[i].x - nodes[i].width / 2,
          centers[i].y - nodes[i].height / 2,
        ),
    ]);
  }

  // First point where the moving rectangle enters the stationary rectangle
  // expanded by the configured spacing, along a normalized translation.
  double _collision(int a, int b, _Vector delta) {
    final gap = centers[b] - centers[a];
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
    var enter = double.negativeInfinity, leave = double.infinity;
    for (final (distance, extent, speed) in [
      (gap.x, hx(a, b), delta.x),
      (gap.y, hy(a, b), delta.y),
    ]) {
      if (speed == 0) {
        if (distance.abs() >= extent) return double.infinity;
      } else {
        final t0 = (distance - extent) / speed,
            t1 = (distance + extent) / speed;
        enter = math.max(enter, math.min(t0, t1));
        leave = math.min(leave, math.max(t0, t1));
      }
    }
    return leave > math.max(0.0, enter)
        ? math.max(0.0, enter)
        : double.infinity;
  }
}

(int, int) _edge(int a, int b) => a < b ? (a, b) : (b, a);

/// Bowyer-Watson construction from ELK's common geometry package.
Set<(int, int)> _triangulate(List<_Vector> centers) {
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
  for (var i = 0; i < n; i++) {
    final boundary = <(int, int), int>{};
    final oriented = <(int, int), (int, int)>{};
    triangles.removeWhere((triangle) {
      final (ia, ib, ic) = triangle;
      final a = points[ia];
      final center = circumcenter(a, points[ib], points[ic]);
      if (!center.x.isFinite || !center.y.isFinite) return false;
      if (center.distanceTo(points[i]) >= center.distanceTo(a) - 0.0001) {
        return false;
      }
      for (final pair in [(ia, ib), (ib, ic), (ic, ia)]) {
        final edge = _edge(pair.$1, pair.$2);
        oriented[edge] = pair;
        boundary.update(edge, (count) => count + 1, ifAbsent: () => 1);
      }
      return true;
    });
    for (final entry in boundary.entries) {
      if (entry.value == 1) {
        final (a, b) = oriented[entry.key]!;
        triangles.add((i, a, b));
      }
    }
  }
  return {
    for (final (a, b, c) in triangles)
      for (final edge in [_edge(a, b), _edge(b, c), _edge(c, a)])
        if (edge.$2 < n) edge,
  };
}
