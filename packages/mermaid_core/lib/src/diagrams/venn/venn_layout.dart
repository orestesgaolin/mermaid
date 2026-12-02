/// Port of the `@upsetjs/venn.js` 2.0.0 layout that mermaid.js 12.4.1 uses
/// for `venn-beta`: greedy initial placement, Nelder-Mead refinement of the
/// pairwise and higher-order overlap loss, normalisation (largest circle
/// first, second one to its right, third one above), scaling into the view
/// box and the label centres of each area.
///
/// Not ported: the constrained-MDS initial layout that venn.js tries for 8 or
/// more areas. It starts from `Math.random`, so upstream output for those
/// diagrams changes from run to run; we always use the greedy layout.
library;

import 'dart:math' as math;

const _small = 1e-10;

/// A circle of the layout.
class VennCircle {
  VennCircle(this.x, this.y, this.radius);
  double x;
  double y;
  double radius;
}

/// An area of the diagram: the sets it belongs to and its size.
class VennArea {
  const VennArea(this.sets, this.size);
  final List<String> sets;
  final double size;
}

class _Point {
  _Point(this.x, this.y);
  final double x;
  final double y;
}

class _IntersectionPoint extends _Point {
  _IntersectionPoint(super.x, super.y, this.parentIndex);
  final List<int> parentIndex;
  double angle = 0;
}

class _Arc {
  _Arc(this.circle, this.width, this.p1);
  final VennCircle circle;
  final double width;
  final _Point p1;
}

/// Stable insertion sort: JavaScript `Array.prototype.sort` is stable, Dart's
/// `List.sort` is not, and the order of equal elements decides the layout.
void _stableSort<T>(List<T> list, int Function(T a, T b) compare) {
  for (var i = 1; i < list.length; i++) {
    final item = list[i];
    var j = i - 1;
    while (j >= 0 && compare(list[j], item) > 0) {
      list[j + 1] = list[j];
      j--;
    }
    list[j + 1] = item;
  }
}

int _sign(double v) => v < 0 ? -1 : (v > 0 ? 1 : 0);

double _distance(double x1, double y1, double x2, double y2) =>
    math.sqrt((x1 - x2) * (x1 - x2) + (y1 - y2) * (y1 - y2));

double _circleDistance(VennCircle a, VennCircle b) =>
    _distance(a.x, a.y, b.x, b.y);

/// Area of a circular segment of [width] in a circle of radius [r].
double _circleArea(double r, double width) =>
    r * r * math.acos(1 - width / r) -
    (r - width) * math.sqrt(width * (2 * r - width));

/// Overlap area of two circles whose centres are [d] apart.
double _circleOverlap(double r1, double r2, double d) {
  if (d >= r1 + r2) return 0;
  if (d <= (r1 - r2).abs()) {
    return math.pi * math.min(r1, r2) * math.min(r1, r2);
  }
  final w1 = r1 - (d * d - r2 * r2 + r1 * r1) / (2 * d);
  final w2 = r2 - (d * d - r1 * r1 + r2 * r2) / (2 * d);
  return _circleArea(r1, w1) + _circleArea(r2, w2);
}

List<_Point> _circleCircleIntersection(VennCircle p1, VennCircle p2) {
  final d = _circleDistance(p1, p2);
  final r1 = p1.radius;
  final r2 = p2.radius;
  if (d >= r1 + r2 || d <= (r1 - r2).abs()) return const [];
  final a = (r1 * r1 - r2 * r2 + d * d) / (2 * d);
  final h = math.sqrt(r1 * r1 - a * a);
  final x0 = p1.x + (a * (p2.x - p1.x)) / d;
  final y0 = p1.y + (a * (p2.y - p1.y)) / d;
  final rx = -(p2.y - p1.y) * (h / d);
  final ry = -(p2.x - p1.x) * (h / d);
  return [_Point(x0 + rx, y0 - ry), _Point(x0 - rx, y0 + ry)];
}

/// Intersection area of all [circles]; fills [arcs] with the boundary arcs.
double _intersectionArea(List<VennCircle> circles, [List<_Arc>? arcs]) {
  final intersectionPoints = <_IntersectionPoint>[];
  for (var i = 0; i < circles.length; ++i) {
    for (var j = i + 1; j < circles.length; ++j) {
      for (final p in _circleCircleIntersection(circles[i], circles[j])) {
        intersectionPoints.add(_IntersectionPoint(p.x, p.y, [i, j]));
      }
    }
  }
  final innerPoints = intersectionPoints
      .where(
        (p) => circles.every(
          (c) => _distance(p.x, p.y, c.x, c.y) < c.radius + _small,
        ),
      )
      .toList();

  var arcArea = 0.0;
  var polygonArea = 0.0;
  if (innerPoints.length > 1) {
    var cx = 0.0, cy = 0.0;
    for (final p in innerPoints) {
      cx += p.x;
      cy += p.y;
    }
    cx /= innerPoints.length;
    cy /= innerPoints.length;
    for (final p in innerPoints) {
      p.angle = math.atan2(p.x - cx, p.y - cy);
    }
    _stableSort<_IntersectionPoint>(
      innerPoints,
      (a, b) => _sign(b.angle - a.angle),
    );

    var p2 = innerPoints.last;
    for (final p1 in innerPoints) {
      polygonArea += (p2.x + p1.x) * (p1.y - p2.y);
      final midX = (p1.x + p2.x) / 2;
      final midY = (p1.y + p2.y) / 2;
      _Arc? arc;
      for (final index in p1.parentIndex) {
        if (!p2.parentIndex.contains(index)) continue;
        final circle = circles[index];
        final a1 = math.atan2(p1.x - circle.x, p1.y - circle.y);
        final a2 = math.atan2(p2.x - circle.x, p2.y - circle.y);
        var angleDiff = a2 - a1;
        if (angleDiff < 0) angleDiff += 2 * math.pi;
        final a = a2 - angleDiff / 2;
        var width = _distance(
          midX,
          midY,
          circle.x + circle.radius * math.sin(a),
          circle.y + circle.radius * math.cos(a),
        );
        if (width > circle.radius * 2) width = circle.radius * 2;
        if (arc == null || arc.width > width) arc = _Arc(circle, width, p1);
      }
      if (arc != null) {
        arcs?.add(arc);
        arcArea += _circleArea(arc.circle.radius, arc.width);
        p2 = p1;
      }
    }
  } else {
    var smallest = circles.first;
    for (final c in circles.skip(1)) {
      if (c.radius < smallest.radius) smallest = c;
    }
    var disjoint = false;
    for (final c in circles) {
      if (_circleDistance(c, smallest) > (smallest.radius - c.radius).abs()) {
        disjoint = true;
        break;
      }
    }
    if (!disjoint) {
      arcArea = smallest.radius * smallest.radius * math.pi;
      arcs?.add(
        _Arc(
          smallest,
          smallest.radius * 2,
          _Point(smallest.x, smallest.y + smallest.radius),
        ),
      );
    }
  }
  return arcArea + polygonArea / 2;
}

/// fmin `bisect`.
double _bisect(double Function(double) f, double a, double b) {
  const maxIterations = 100;
  const tolerance = 1e-10;
  final fA = f(a);
  final fB = f(b);
  var delta = b - a;
  if (fA * fB > 0) {
    throw StateError('Initial bisect points must have opposite signs');
  }
  if (fA == 0) return a;
  if (fB == 0) return b;
  for (var i = 0; i < maxIterations; ++i) {
    delta /= 2;
    final mid = a + delta;
    final fMid = f(mid);
    if (fMid * fA >= 0) a = mid;
    if (delta.abs() < tolerance || fMid == 0) return mid;
  }
  return a + delta;
}

class _Vertex {
  _Vertex(this.x, this.fx);
  final List<double> x;
  double fx;
}

/// fmin `nelderMead` (downhill simplex).
List<double> _nelderMead(
  double Function(List<double>) f,
  List<double> x0, {
  int? maxIterations,
  double minErrorDelta = 1e-6,
  double minTolerance = 1e-5,
}) {
  final iterations = maxIterations ?? x0.length * 200;
  const nonZeroDelta = 1.05;
  const zeroDelta = 0.001;
  const rho = 1.0, chi = 2.0, psi = -0.5, sigma = 0.5;

  final n = x0.length;
  final simplex = <_Vertex>[_Vertex(List.of(x0), f(x0))];
  for (var i = 0; i < n; ++i) {
    final point = List.of(x0);
    point[i] = point[i] != 0 ? point[i] * nonZeroDelta : zeroDelta;
    simplex.add(_Vertex(point, f(point)));
  }

  void update(List<double> value, double fx) {
    for (var i = 0; i < value.length; i++) {
      simplex[n].x[i] = value[i];
    }
    simplex[n].fx = fx;
  }

  List<double> weighted(
    double w1,
    List<double> v1,
    double w2,
    List<double> v2,
  ) => [for (var j = 0; j < v1.length; ++j) w1 * v1[j] + w2 * v2[j]];

  int byLoss(_Vertex a, _Vertex b) => _sign(a.fx - b.fx);

  final centroid = List<double>.filled(n, 0);
  for (var iteration = 0; iteration < iterations; ++iteration) {
    _stableSort(simplex, byLoss);

    var maxDiff = 0.0;
    for (var i = 0; i < n; ++i) {
      maxDiff = math.max(maxDiff, (simplex[0].x[i] - simplex[1].x[i]).abs());
    }
    if ((simplex[0].fx - simplex[n].fx).abs() < minErrorDelta &&
        maxDiff < minTolerance) {
      break;
    }

    for (var i = 0; i < n; ++i) {
      centroid[i] = 0;
      for (var j = 0; j < n; ++j) {
        centroid[i] += simplex[j].x[i];
      }
      centroid[i] /= n;
    }

    final worst = simplex[n];
    final reflected = weighted(1 + rho, centroid, -rho, worst.x);
    final reflectedFx = f(reflected);

    if (reflectedFx < simplex[0].fx) {
      final expanded = weighted(1 + chi, centroid, -chi, worst.x);
      final expandedFx = f(expanded);
      if (expandedFx < reflectedFx) {
        update(expanded, expandedFx);
      } else {
        update(reflected, reflectedFx);
      }
    } else if (reflectedFx >= simplex[n - 1].fx) {
      var shouldReduce = false;
      if (reflectedFx > worst.fx) {
        final contracted = weighted(1 + psi, centroid, -psi, worst.x);
        final contractedFx = f(contracted);
        if (contractedFx < worst.fx) {
          update(contracted, contractedFx);
        } else {
          shouldReduce = true;
        }
      } else {
        final contracted = weighted(
          1 - psi * rho,
          centroid,
          psi * rho,
          worst.x,
        );
        final contractedFx = f(contracted);
        if (contractedFx < reflectedFx) {
          update(contracted, contractedFx);
        } else {
          shouldReduce = true;
        }
      }
      if (shouldReduce) {
        for (var i = 1; i < simplex.length; ++i) {
          final reduced = weighted(
            1 - sigma,
            simplex[0].x,
            sigma,
            simplex[i].x,
          );
          for (var j = 0; j < n; j++) {
            simplex[i].x[j] = reduced[j];
          }
          simplex[i].fx = f(simplex[i].x);
        }
      }
    } else {
      update(reflected, reflectedFx);
    }
  }
  _stableSort(simplex, byLoss);
  return simplex[0].x;
}

double _distanceFromIntersectArea(double r1, double r2, double overlap) {
  if (math.min(r1, r2) * math.min(r1, r2) * math.pi <= overlap + _small) {
    return (r1 - r2).abs();
  }
  return _bisect((d) => _circleOverlap(r1, r2, d) - overlap, 0, r1 + r2);
}

/// venn.js `addMissingAreas`: a set pair without a declared intersection is
/// disjoint (size 0).
List<VennArea> _addMissingAreas(List<VennArea> areas) {
  final r = List.of(areas);
  final ids = <String>[];
  final pairs = <String>{};
  for (final area in areas) {
    if (area.sets.length == 1) {
      ids.add(area.sets.first);
    } else if (area.sets.length == 2) {
      pairs.add('${area.sets[0]};${area.sets[1]}');
      pairs.add('${area.sets[1]};${area.sets[0]}');
    }
  }
  _stableSort<String>(ids, (a, b) => a.compareTo(b));
  for (var i = 0; i < ids.length; ++i) {
    for (var j = i + 1; j < ids.length; ++j) {
      if (!pairs.contains('${ids[i]};${ids[j]}')) {
        r.add(VennArea([ids[i], ids[j]], 0));
      }
    }
  }
  return r;
}

/// venn.js `lossFunction`.
double _loss(Map<String, VennCircle> circles, List<VennArea> overlaps) {
  var output = 0.0;
  for (final area in overlaps) {
    if (area.sets.length == 1) continue;
    final double overlap;
    if (area.sets.length == 2) {
      final left = circles[area.sets[0]]!;
      final right = circles[area.sets[1]]!;
      overlap = _circleOverlap(
        left.radius,
        right.radius,
        _circleDistance(left, right),
      );
    } else {
      overlap = _intersectionArea([for (final s in area.sets) circles[s]!]);
    }
    output += (overlap - area.size) * (overlap - area.size);
  }
  return output;
}

class _Overlap {
  _Overlap(this.set, this.size, this.weight);
  final String set;
  final double size;
  final double weight;
}

/// venn.js `greedyLayout`.
Map<String, VennCircle> _greedyLayout(List<VennArea> areas) {
  final circles = <String, VennCircle>{};
  final sizes = <String, double>{};
  final setOverlaps = <String, List<_Overlap>>{};
  for (final area in areas) {
    if (area.sets.length == 1) {
      final set = area.sets.first;
      circles[set] = VennCircle(1e10, 1e10, math.sqrt(area.size / math.pi));
      sizes[set] = area.size;
      setOverlaps[set] = [];
    }
  }
  final pairs = areas.where((a) => a.sets.length == 2).toList();
  for (final current in pairs) {
    final left = current.sets[0];
    final right = current.sets[1];
    var weight = 1.0;
    if (current.size + _small >= math.min(sizes[left]!, sizes[right]!)) {
      weight = 0;
    }
    setOverlaps[left]!.add(_Overlap(right, current.size, weight));
    setOverlaps[right]!.add(_Overlap(left, current.size, weight));
  }

  final mostOverlapped = <(String, double)>[];
  for (final entry in setOverlaps.entries) {
    var size = 0.0;
    for (final o in entry.value) {
      size += o.size * o.weight;
    }
    mostOverlapped.add((entry.key, size));
  }
  _stableSort<(String, double)>(mostOverlapped, (a, b) => _sign(b.$2 - a.$2));

  final positioned = <String>{};
  void positionSet(double x, double y, String id) {
    circles[id]!
      ..x = x
      ..y = y;
    positioned.add(id);
  }

  positionSet(0, 0, mostOverlapped.first.$1);
  for (var i = 1; i < mostOverlapped.length; ++i) {
    final setIndex = mostOverlapped[i].$1;
    final overlap = setOverlaps[setIndex]!
        .where((o) => positioned.contains(o.set))
        .toList();
    final set = circles[setIndex]!;
    _stableSort<_Overlap>(overlap, (a, b) => _sign(b.size - a.size));
    if (overlap.isEmpty) {
      throw StateError('missing pairwise overlap information');
    }
    final points = <_Point>[];
    for (var j = 0; j < overlap.length; ++j) {
      final p1 = circles[overlap[j].set]!;
      final d1 = _distanceFromIntersectArea(
        set.radius,
        p1.radius,
        overlap[j].size,
      );
      points
        ..add(_Point(p1.x + d1, p1.y))
        ..add(_Point(p1.x - d1, p1.y))
        ..add(_Point(p1.x, p1.y + d1))
        ..add(_Point(p1.x, p1.y - d1));
      for (var k = j + 1; k < overlap.length; ++k) {
        final p2 = circles[overlap[k].set]!;
        final d2 = _distanceFromIntersectArea(
          set.radius,
          p2.radius,
          overlap[k].size,
        );
        points.addAll(
          _circleCircleIntersection(
            VennCircle(p1.x, p1.y, d1),
            VennCircle(p2.x, p2.y, d2),
          ),
        );
      }
    }
    var bestLoss = 1e50;
    var best = points.first;
    for (final point in points) {
      set
        ..x = point.x
        ..y = point.y;
      final localLoss = _loss(circles, pairs);
      if (localLoss < bestLoss) {
        bestLoss = localLoss;
        best = point;
      }
    }
    positionSet(best.x, best.y, setIndex);
  }
  return circles;
}

/// venn.js `venn`: circles whose overlaps approximate the area sizes.
Map<String, VennCircle> _venn(List<VennArea> sets) {
  final areas = _addMissingAreas(sets);
  final circles = _greedyLayout(areas);
  final setIds = circles.keys.toList();
  final initial = <double>[
    for (final id in setIds) ...[circles[id]!.x, circles[id]!.y],
  ];
  final solution = _nelderMead(
    (values) {
      final current = <String, VennCircle>{
        for (var i = 0; i < setIds.length; ++i)
          setIds[i]: VennCircle(
            values[2 * i],
            values[2 * i + 1],
            circles[setIds[i]]!.radius,
          ),
      };
      return _loss(current, areas);
    },
    initial,
    maxIterations: 500,
  );
  for (var i = 0; i < setIds.length; ++i) {
    circles[setIds[i]]!
      ..x = solution[2 * i]
      ..y = solution[2 * i + 1];
  }
  return circles;
}

class _Bounds {
  _Bounds(this.minX, this.maxX, this.minY, this.maxY);
  final double minX, maxX, minY, maxY;
}

_Bounds _boundingBox(Iterable<VennCircle> circles) {
  var minX = double.infinity, minY = double.infinity;
  var maxX = double.negativeInfinity, maxY = double.negativeInfinity;
  for (final c in circles) {
    minX = math.min(minX, c.x - c.radius);
    maxX = math.max(maxX, c.x + c.radius);
    minY = math.min(minY, c.y - c.radius);
    maxY = math.max(maxY, c.y + c.radius);
  }
  return _Bounds(minX, maxX, minY, maxY);
}

/// venn.js `orientateCircles`: the largest circle goes to the origin, the
/// second largest at [orientation] from it, the third one mirrored below
/// the line through the first two (above it on screen).
void _orientateCircles(List<VennCircle> circles, double orientation) {
  _stableSort<VennCircle>(circles, (a, b) => _sign(b.radius - a.radius));
  if (circles.isNotEmpty) {
    final largestX = circles.first.x;
    final largestY = circles.first.y;
    for (final c in circles) {
      c
        ..x -= largestX
        ..y -= largestY;
    }
  }
  if (circles.length == 2) {
    final dist = _circleDistance(circles[0], circles[1]);
    if (dist < (circles[1].radius - circles[0].radius).abs()) {
      circles[1]
        ..x = circles[0].x + circles[0].radius - circles[1].radius - 1e-10
        ..y = circles[0].y;
    }
  }
  if (circles.length > 1) {
    final rotation = math.atan2(circles[1].x, circles[1].y) - orientation;
    final c = math.cos(rotation);
    final s = math.sin(rotation);
    for (final circle in circles) {
      final x = circle.x;
      final y = circle.y;
      circle
        ..x = c * x - s * y
        ..y = s * x + c * y;
    }
  }
  if (circles.length > 2) {
    var angle = math.atan2(circles[2].x, circles[2].y) - orientation;
    while (angle < 0) {
      angle += 2 * math.pi;
    }
    while (angle > 2 * math.pi) {
      angle -= 2 * math.pi;
    }
    if (angle > math.pi) {
      final slope = circles[1].y / (1e-10 + circles[1].x);
      for (final circle in circles) {
        final d = (circle.x + slope * circle.y) / (1 + slope * slope);
        circle
          ..x = 2 * d - circle.x
          ..y = 2 * d * slope - circle.y;
      }
    }
  }
}

/// venn.js `disjointCluster`: groups of circles that overlap each other.
List<List<VennCircle>> _disjointClusters(List<VennCircle> circles) {
  final parent = <VennCircle, VennCircle>{for (final c in circles) c: c};
  VennCircle find(VennCircle c) {
    if (!identical(parent[c], c)) parent[c] = find(parent[c]!);
    return parent[c]!;
  }

  for (var i = 0; i < circles.length; ++i) {
    for (var j = i + 1; j < circles.length; ++j) {
      final maxDistance = circles[i].radius + circles[j].radius;
      if (_circleDistance(circles[i], circles[j]) + 1e-10 < maxDistance) {
        parent[find(circles[j])] = find(circles[i]);
      }
    }
  }
  final clusters = <VennCircle, List<VennCircle>>{};
  for (final c in circles) {
    clusters.putIfAbsent(find(c), () => []).add(c);
  }
  return clusters.values.toList();
}

/// venn.js `normalizeSolution` with the default orientation (pi / 2).
Map<String, VennCircle> _normalizeSolution(Map<String, VennCircle> solution) {
  const orientation = math.pi / 2;
  final ids = <VennCircle, String>{};
  final copies = <VennCircle>[];
  for (final e in solution.entries) {
    final c = VennCircle(e.value.x, e.value.y, e.value.radius);
    ids[c] = e.key;
    copies.add(c);
  }
  final clusters = _disjointClusters(copies);
  final bounds = <List<VennCircle>, _Bounds>{};
  final areas = <List<VennCircle>, double>{};
  for (final cluster in clusters) {
    _orientateCircles(cluster, orientation);
    final b = _boundingBox(cluster);
    bounds[cluster] = b;
    areas[cluster] = (b.maxX - b.minX) * (b.maxY - b.minY);
  }
  _stableSort<List<VennCircle>>(
    clusters,
    (a, b) => _sign(areas[b]! - areas[a]!),
  );

  final circles = clusters.first;
  var returnBounds = bounds[circles]!;
  final spacing = (returnBounds.maxX - returnBounds.minX) / 50;

  void addCluster(List<VennCircle>? cluster, bool right, bool bottom) {
    if (cluster == null) return;
    final b = bounds[cluster]!;
    double xOffset, yOffset;
    if (right) {
      xOffset = returnBounds.maxX - b.minX + spacing;
    } else {
      xOffset = returnBounds.maxX - b.maxX;
      final centreing =
          (b.maxX - b.minX) / 2 - (returnBounds.maxX - returnBounds.minX) / 2;
      if (centreing < 0) xOffset += centreing;
    }
    if (bottom) {
      yOffset = returnBounds.maxY - b.minY + spacing;
    } else {
      yOffset = returnBounds.maxY - b.maxY;
      final centreing =
          (b.maxY - b.minY) / 2 - (returnBounds.maxY - returnBounds.minY) / 2;
      if (centreing < 0) yOffset += centreing;
    }
    for (final c in cluster) {
      c
        ..x += xOffset
        ..y += yOffset;
      circles.add(c);
    }
  }

  List<VennCircle>? at(int i) => i < clusters.length ? clusters[i] : null;
  var index = 1;
  while (index < clusters.length) {
    addCluster(at(index), true, false);
    addCluster(at(index + 1), false, true);
    addCluster(at(index + 2), true, true);
    index += 3;
    returnBounds = _boundingBox(circles);
  }
  return {for (final c in circles) ids[c]!: c};
}

/// venn.js `scaleSolution`: fits the circles into [width] x [height] minus
/// [padding] on every side, centred.
Map<String, VennCircle> _scaleSolution(
  Map<String, VennCircle> solution,
  double width,
  double height,
  double padding,
) {
  width -= 2 * padding;
  height -= 2 * padding;
  final b = _boundingBox(solution.values);
  if (b.maxX == b.minX || b.maxY == b.minY) return solution;
  final scaling = math.min(
    height / (b.maxY - b.minY),
    width / (b.maxX - b.minX),
  );
  final xOffset = (width - (b.maxX - b.minX) * scaling) / 2;
  final yOffset = (height - (b.maxY - b.minY) * scaling) / 2;
  return {
    for (final e in solution.entries)
      e.key: VennCircle(
        padding + xOffset + (e.value.x - b.minX) * scaling,
        padding + yOffset + (e.value.y - b.minY) * scaling,
        scaling * e.value.radius,
      ),
  };
}

/// Circles for [areas], scaled into a [width] x [height] box with
/// [padding], as venn.js `VennDiagram` / `layout` compute them.
Map<String, VennCircle> vennLayout(
  List<VennArea> areas, {
  required double width,
  required double height,
  required double padding,
}) {
  // venn.js drops sets of size 0 and every area that touches them.
  final removed = {
    for (final a in areas)
      if (a.size == 0 && a.sets.length == 1) a.sets.first,
  };
  final data = [
    for (final a in areas)
      if (!a.sets.any(removed.contains)) a,
  ];
  if (data.isEmpty) return {};
  final solution = _normalizeSolution(_venn(data));
  return _scaleSolution(solution, width, height, padding);
}

double _circleMargin(
  double x,
  double y,
  List<VennCircle> interior,
  List<VennCircle> exterior,
) {
  var margin =
      interior.first.radius -
      _distance(interior.first.x, interior.first.y, x, y);
  for (final c in interior.skip(1)) {
    final m = c.radius - _distance(c.x, c.y, x, y);
    if (m <= margin) margin = m;
  }
  for (final c in exterior) {
    final m = _distance(c.x, c.y, x, y) - c.radius;
    if (m <= margin) margin = m;
  }
  return margin;
}

/// venn.js `computeTextCentre`: the point of the area farthest from its
/// borders. Returns null when the area is not on screen.
_Point? _textCentre(List<VennCircle> interior, List<VennCircle> exterior) {
  final points = <_Point>[
    for (final c in interior) ...[
      _Point(c.x, c.y),
      _Point(c.x + c.radius / 2, c.y),
      _Point(c.x - c.radius / 2, c.y),
      _Point(c.x, c.y + c.radius / 2),
      _Point(c.x, c.y - c.radius / 2),
    ],
  ];
  var initial = points.first;
  var margin = _circleMargin(initial.x, initial.y, interior, exterior);
  for (final p in points.skip(1)) {
    final m = _circleMargin(p.x, p.y, interior, exterior);
    if (m >= margin) {
      initial = p;
      margin = m;
    }
  }
  final solution = _nelderMead(
    (p) => -_circleMargin(p[0], p[1], interior, exterior),
    [initial.x, initial.y],
    maxIterations: 500,
    minErrorDelta: 1e-10,
    minTolerance: 1e-10,
  );
  final ret = _Point(solution[0], solution[1]);
  var valid = true;
  for (final c in interior) {
    if (_distance(ret.x, ret.y, c.x, c.y) > c.radius) valid = false;
  }
  for (final c in exterior) {
    if (_distance(ret.x, ret.y, c.x, c.y) < c.radius) valid = false;
  }
  if (valid) return ret;
  if (interior.length == 1) return _Point(interior.first.x, interior.first.y);
  final arcs = <_Arc>[];
  _intersectionArea(interior, arcs);
  if (arcs.isEmpty) return null;
  if (arcs.length == 1) return _Point(arcs.first.circle.x, arcs.first.circle.y);
  if (exterior.isNotEmpty) return _textCentre(interior, const []);
  var x = 0.0, y = 0.0;
  for (final a in arcs) {
    x += a.p1.x;
    y += a.p1.y;
  }
  return _Point(x / arcs.length, y / arcs.length);
}

/// venn.js `computeTextCentres`: the label point of each area, keyed by
/// `sets.join('|')`. Areas that are not on screen are left out.
Map<String, math.Point<double>> vennTextCentres(
  Map<String, VennCircle> circles,
  List<VennArea> areas,
) {
  // Circles that lie completely inside another circle.
  final overlapped = <String, List<String>>{
    for (final id in circles.keys) id: [],
  };
  final ids = circles.keys.toList();
  for (var i = 0; i < ids.length; i++) {
    final a = circles[ids[i]]!;
    for (var j = i + 1; j < ids.length; ++j) {
      final b = circles[ids[j]]!;
      final d = _circleDistance(a, b);
      if (d + b.radius <= a.radius + 1e-10) {
        overlapped[ids[j]]!.add(ids[i]);
      } else if (d + a.radius <= b.radius + 1e-10) {
        overlapped[ids[i]]!.add(ids[j]);
      }
    }
  }
  final result = <String, math.Point<double>>{};
  for (final area in areas) {
    if (!area.sets.every(circles.containsKey)) continue;
    final exclude = <String>{for (final s in area.sets) ...overlapped[s]!};
    final interior = <VennCircle>[];
    final exterior = <VennCircle>[];
    for (final e in circles.entries) {
      if (area.sets.contains(e.key)) {
        interior.add(e.value);
      } else if (!exclude.contains(e.key)) {
        exterior.add(e.value);
      }
    }
    final centre = _textCentre(interior, exterior);
    if (centre != null) {
      result[area.sets.join('|')] = math.Point(centre.x, centre.y);
    }
  }
  return result;
}
