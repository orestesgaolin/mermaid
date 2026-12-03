// Copyright (c) Kiel University and others. SPDX-License-Identifier: EPL-2.0
// Port of ELK 0.12.2 SplineEdgeRouter and FinalSplineBendpointsCalculator.
part of 'p5_orthogonal_routing.dart';

class SplineEdgeRouter implements ILayoutProcessor {
  SplineEdgeRouter({
    this.mode = 'SLOPPY',
    this.sloppyLayerSpacingFactor = 0.2,
    this.compactor,
  });
  final HorizontalGraphCompactor? compactor;
  final String mode;
  final double sloppyLayerSpacingFactor;

  @override
  void process(LGraph graph) {
    final nodeGap = graph.getProperty(_nodeNodeBetweenLayers);
    final edgeGap = graph.getProperty(_edgeEdgeProp);
    final borderGap = graph.getProperty(_edgeNodeProp);
    final random = graph.getProperty(cycleBreakingRandom) ?? JavaRandom(1);
    final routes = <_SplineSegment>[];
    var x = 0.0;
    for (var i = 0; i <= graph.layers.length; i++) {
      final left = i == 0 ? null : graph.layers[i - 1];
      final right = i == graph.layers.length ? null : graph.layers[i];
      final segments = _splineSegments(left, right);
      for (var a = 0; a < segments.length; a++) {
        for (var b = a + 1; b < segments.length; b++) {
          _createDependency(segments[a], segments[b]);
        }
      }
      _breakCycles(segments, random);
      _topologicalNumbering(segments);
      final slots = segments
          .where((s) => !s.straight)
          .fold(0, (n, s) => math.max(n, s.rank + 1));
      final exterior =
          left == null ||
          right == null ||
          (i == 1 && left.nodes.every(_externalHorizontal)) ||
          (i == graph.layers.length - 1 &&
              right.nodes.every(_externalHorizontal));
      var gap = 0.0, adjust = 0.0;
      if (slots > 0) {
        gap =
            (slots - 1) * edgeGap +
            (left == null ? 0 : borderGap) +
            (right == null ? 0 : borderGap);
        if (mode == 'SLOPPY' && right != null) {
          var maxDiff = 0.0;
          for (final n in right.nodes) {
            for (final e in n.incomingEdges) {
              maxDiff = math.max(
                maxDiff,
                (e.source!.absoluteAnchor.y - e.target!.absoluteAnchor.y).abs(),
              );
            }
          }
          gap = math.max(
            gap,
            sloppyLayerSpacingFactor *
                math.min(1.0, edgeGap / nodeGap) *
                maxDiff,
          );
        }
        if (!exterior && gap < nodeGap) {
          adjust = (nodeGap - gap) / 2;
          gap = nodeGap;
        }
      } else if (!exterior) {
        gap = nodeGap;
      }
      if (right != null) _placeNodesHorizontally(right, x + gap);
      for (final s in segments) {
        s.start = x;
        s.end = x + gap;
        s.slotX =
            x + (left == null ? 0 : borderGap) + adjust + s.rank * edgeGap;
      }
      routes.addAll(segments);
      x += gap + (right?.size.x ?? 0);
    }
    graph.size.x = x;
    if (compactor != null) {
      final boxes = <_SplineSegment, SplineCompactionBox>{};
      for (final s in routes.where((s) => !s.straight)) {
        final ys = [
          for (final p in [...s.leftPorts, ...s.rightPorts]) p.absoluteAnchor.y,
        ];
        final top = ys.reduce(math.min);
        boxes[s] = SplineCompactionBox(
          s.start,
          top,
          s.end - s.start,
          ys.reduce(math.max) - top,
          s.edges.first,
        );
      }
      compactor!.compactSplines(graph, boxes.values.toList());
      for (final (s, box) in boxes.entries.map((e) => (e.key, e.value))) {
        final delta = box.x - s.start;
        s.start += delta;
        s.end += delta;
        s.slotX += delta;
      }
      // Straight chains fill the gap between the moved nodes or nonstraight segments.
      final byEdge = {
        for (final s in routes)
          for (final e in s.edges) e: s,
      };
      for (final first in byEdge.keys.where(
        (e) => _splineStart(e.source!.node),
      )) {
        final chain = <_SplineSegment>[];
        LEdge? e = first;
        while (e != null && byEdge[e] != null && !chain.contains(byEdge[e])) {
          chain.add(byEdge[e]!);
          if (_splineNormal(e.target!.node)) break;
          e = e.target!.node.outgoingEdges.firstOrNull;
        }
        final last = e?.target?.node;
        if (last == null || chain.isEmpty) continue;
        for (var i = 0; i < chain.length;) {
          if (!chain[i].straight) {
            i++;
            continue;
          }
          final begin = i;
          while (i < chain.length && chain[i].straight) {
            i++;
          }
          final src = first.source!.node;
          final left = begin == 0
              ? src.position.x + src.size.x + src.margin.right
              : chain[begin - 1].end;
          final right = i == chain.length
              ? last.position.x - last.margin.left
              : chain[i].start;
          final step = (right - left) / math.max(2, i - begin + 1);
          for (var j = begin; j < i; j++) {
            final seg = chain[j];
            final dx =
                left + (j - begin + 1) * step - (seg.start + seg.end) / 2;
            seg.start += dx;
            seg.end += dx;
            seg.slotX += dx;
          }
        }
      }
    }
    final control = <LEdge, List<KVector>>{};
    for (final s in routes) {
      for (final e in s.edges) {
        final a = e.source!.node, b = e.target!.node;
        final conservative =
            compactor != null &&
            ((_splineNormal(a) &&
                    s.start - a.position.x - a.size.x >
                        a.layer!.size.x - a.size.x / 2) ||
                (_splineNormal(b) &&
                    b.position.x - s.end > b.layer!.size.x - b.size.x / 2));
        control[e] = _splineControls(
          s,
          e,
          conservative ? 'CONSERVATIVE' : mode,
        );
      }
    }
    for (final first in control.keys) {
      if (!_splineStart(first.source!.node) ||
          first.source!.node.type == NodeType.northSouthPort) {
        continue;
      }
      final chain = <LEdge>[];
      LEdge? e = first;
      while (e != null && control.containsKey(e) && !chain.contains(e)) {
        chain.add(e);
        final target = e.target!.node;
        e = _splineNormal(target) ? null : target.outgoingEdges.firstOrNull;
      }
      final last = chain.last;
      final source = first.source!, target = last.target!;
      final controls = [for (final e in chain) control[e]!];
      for (final e in chain) {
        e.bendPoints.clear();
      }
      if (source.node.type == NodeType.breakingPoint ||
          target.node.type == NodeType.breakingPoint) {
        first.setProperty(_wrappedSpline, controls);
      }
      first.bendPoints.addAll(_finishSpline(controls, source, target, mode));
    }
  }
}

const _wrappedSpline = Property<List<List<KVector>>?>(
  'wrapping.splineSections',
);

/// Merge the three parts of a wrapped edge in their original traversal order.
void joinWrappedSpline(LEdge prefix, LEdge bridge, LEdge suffix, String mode) {
  final sections = <List<KVector>>[
    ...?prefix.getProperty(_wrappedSpline),
    for (final part
        in bridge.getProperty(_wrappedSpline)?.reversed ?? <List<KVector>>[])
      part.reversed.toList(),
    ...?suffix.getProperty(_wrappedSpline),
  ];
  suffix.setProperty(_wrappedSpline, sections);
  suffix.bendPoints
    ..clear()
    ..addAll(_finishSpline(sections, prefix.source!, suffix.target!, mode));
}

List<KVector> _finishSpline(
  List<List<KVector>> sections,
  LPort source,
  LPort target,
  String mode,
) {
  final points = [source.absoluteAnchor];
  var mid = false;
  for (final controls in sections) {
    if (controls.isEmpty) continue;
    if (mid) points.add(_blend(points.last, controls.first, 0.5));
    mid = !mid;
    points.addAll(controls);
  }
  final restoredTarget = target.getProperty(northSouthOriginPort);
  if (restoredTarget != null) {
    points.add(
      KVector(restoredTarget.absoluteAnchor.x, target.node.position.y),
    );
  }
  points.add((restoredTarget ?? target).absoluteAnchor);
  if (mode == 'CONSERVATIVE') {
    points.insert(1, _straighten(points.first, points[1], source.side));
    points.insert(
      points.length - 1,
      _straighten(
        points.last,
        points[points.length - 2],
        (restoredTarget ?? target).side,
      ),
    );
  }
  return splineBezierControls(points);
}

bool _splineNormal(LNode node) =>
    node.type == NodeType.normal || node.type == NodeType.breakingPoint;
bool _splineStart(LNode node) =>
    _splineNormal(node) ||
    node.type == NodeType.externalPort ||
    node.type == NodeType.northSouthPort;
bool _between(double v, double a, double b) =>
    v >= math.min(a, b) - 1e-8 && v <= math.max(a, b) + 1e-8;
KVector _blend(KVector a, KVector b, double weight) => KVector(
  a.x * (1 - weight) + b.x * weight,
  a.y * (1 - weight) + b.y * weight,
);

class _SplineDependency {
  _SplineDependency(this.source, this.target, this.weight) {
    source.outgoing.add(this);
    target.incoming.add(this);
  }
  _SplineSegment source, target;
  final int weight;
}

class _SplineSegment {
  _SplineSegment(this.edges, LPort anchor, Set<LPort> left) {
    final ys = <double>[];
    for (final edge in edges) {
      final a = edge.source!, b = edge.target!;
      for (final port in [a, b]) {
        (left.contains(port) ? leftPorts : rightPorts).add(port);
      }
      ys.add((a == anchor ? b : a).absoluteAnchor.y);
    }
    final y = anchor.absoluteAnchor.y,
        low = ys.reduce(math.min),
        high = ys.reduce(math.max);
    final far = y < low ? low : high;
    center = (y + far) / 2;
    hyperEdgeTopYPos = 0.1 * center + 0.9 * math.min(y, far);
    hyperEdgeBottomYPos = 0.1 * center + 0.9 * math.max(y, far);
    straight = edges.length == 1 && (y - far).abs() < 0.2;
  }
  final List<LEdge> edges;
  final leftPorts = <LPort>{}, rightPorts = <LPort>{};
  final incoming = <_SplineDependency>[], outgoing = <_SplineDependency>[];
  late double center, hyperEdgeTopYPos, hyperEdgeBottomYPos;
  late bool straight;
  int mark = 0, inweight = 0, outweight = 0, rank = 0;
  double start = 0, end = 0, slotX = 0;
}

List<_SplineSegment> _splineSegments(Layer? left, Layer? right) {
  final leftPorts = <LPort>{}, rightPorts = <LPort>{}, remaining = <LEdge>[];
  void collect(Layer? layer, PortSide side, Set<LPort> ports) {
    if (layer == null) return;
    for (final n in layer.nodes) {
      for (final p in n.ports.where((p) => p.side == side)) {
        ports.add(p);
        for (final e in p.outgoingEdges) {
          if (e.isSelfLoop) continue;
          final to = e.target!;
          if (to.node.layer == left) {
            leftPorts.add(to);
          } else if (to.node.layer == right) {
            rightPorts.add(to);
          } else {
            continue;
          }
          remaining.add(e);
        }
      }
    }
  }

  collect(left, PortSide.east, leftPorts);
  collect(right, PortSide.west, rightPorts);
  final result = <_SplineSegment>[];
  for (final side in [leftPorts, rightPorts]) {
    for (final reversed in [true, false]) {
      for (final port in side) {
        final up = <LEdge>[], down = <LEdge>[];
        for (final edge in port.connectedEdges) {
          if (!remaining.contains(edge) ||
              edge.getProperty(reversedProperty) != reversed) {
            continue;
          }
          final other = edge.source == port ? edge.target! : edge.source!;
          final diff = other.absoluteAnchor.y - port.absoluteAnchor.y;
          if (diff.abs() >= 0.2) (diff < 0 ? up : down).add(edge);
        }
        for (final group in [up, down]) {
          if (group.length > 1) {
            result.add(_SplineSegment(group, port, leftPorts));
            remaining.removeWhere(group.contains);
          }
        }
      }
    }
  }
  for (final e in remaining) {
    result.add(_SplineSegment([e], e.source!, leftPorts));
  }
  return result;
}

List<KVector> _splineControls(_SplineSegment s, LEdge edge, String mode) {
  final source = edge.source!,
      target = edge.target!,
      a = source.absoluteAnchor,
      b = target.absoluteAnchor;
  final midX = (s.start + s.end) / 2;
  if (s.straight) return [KVector(midX, s.center)];
  final invertedLeft = source.side == PortSide.west,
      invertedRight = target.side == PortSide.east;
  final src = KVector(invertedLeft ? s.end : s.start, a.y),
      tgt = KVector(invertedRight ? s.start : s.end, b.y);
  final srcNormal = _splineNormal(source.node),
      tgtNormal = _splineNormal(target.node);
  if (mode != 'SLOPPY' ||
      invertedLeft ||
      invertedRight ||
      s.edges.length > 1 ||
      !(srcNormal || tgtNormal)) {
    return [
      src,
      KVector(s.slotX, a.y),
      if (s.edges.length > 1) KVector(s.slotX, s.center),
      KVector(s.slotX, b.y),
      tgt,
    ];
  }
  final diff =
      (source.node.outgoingEdges.length - target.node.incomingEdges.length)
          .sign;
  final center = KVector(midX, (a.y + b.y) / 2 + (b.y - a.y) * 0.4 * diff);
  final half = _blend(_blend(a, center, 0.5), _blend(center, b, 0.5), 0.5);
  bool shortcut(LNode node, KVector endpoint, bool down) {
    // Multi-edge wrapping removes break markers before ELK's final control
    // calculation. A removed marker has no layer for neighbor shortcuts.
    if (!_splineNormal(node) ||
        node.type == NodeType.breakingPoint ||
        node.layer == null) {
      return false;
    }
    final idx = node.index + (down ? 1 : -1), nodes = node.layer!.nodes;
    if (idx < 0 || idx >= nodes.length) return true;
    final n = nodes[idx];
    // Clip the line segment to the neighboring node's margin rectangle.
    double lo = 0, hi = 1;
    bool intersects(double from, double to, double min, double max) {
      final d = to - from;
      if (d == 0) return from >= min && from <= max;
      final t0 = (min - from) / d, t1 = (max - from) / d;
      lo = math.max(lo, math.min(t0, t1));
      hi = math.min(hi, math.max(t0, t1));
      return lo <= hi;
    }

    return !(intersects(
          endpoint.x,
          half.x,
          n.position.x - n.margin.left,
          n.position.x + n.size.x + n.margin.right,
        ) &&
        intersects(
          endpoint.y,
          half.y,
          n.position.y - n.margin.top,
          n.position.y + n.size.y + n.margin.bottom,
        ));
  }

  final shortSrc = shortcut(source.node, a, a.y < b.y),
      shortTgt = shortcut(target.node, b, a.y >= b.y);
  return [
    if (shortSrc && shortTgt) center,
    if (!shortSrc) ...[src, KVector(midX, a.y)],
    if (!shortTgt) ...[KVector(midX, b.y), tgt],
  ];
}

KVector _straighten(KVector end, KVector neighbor, PortSide side) {
  final angle = switch (side) {
    PortSide.north => 1.5 * math.pi,
    PortSide.south => 0.5 * math.pi,
    PortSide.west => math.pi,
    _ => 0.0,
  };
  double absMin(double a, double b) => a.abs() < b.abs() ? a : b;
  return KVector(
    end.x + absMin(math.cos(angle) * 5, neighbor.x - end.x),
    end.y + absMin(math.sin(angle) * 5, neighbor.y - end.y),
  );
}

/// Insert each internal uniform knot twice. Every span of the resulting
/// clamped cubic B-spline is then a cubic Bezier segment (ELK NubSpline).
List<KVector> splineBezierControls(List<KVector> points) {
  while (points.length < 4) {
    points.insert(0, points.first);
  }
  final spans = points.length - 3;
  final knots = <double>[
    0,
    0,
    0,
    0,
    for (var i = 1; i < spans; i++) i.toDouble(),
    for (var i = 0; i < 4; i++) spans.toDouble(),
  ];
  var cps = points;
  for (var i = 1; i < spans; i++) {
    final t = i.toDouble();
    for (var repeat = 0; repeat < 2; repeat++) {
      final k = knots.lastIndexOf(t), multi = repeat + 1;
      final next = [...cps.sublist(0, k - 2)];
      for (var j = k - 2; j <= k - multi; j++) {
        next.add(
          _blend(
            cps[j - 1],
            cps[j],
            (t - knots[j]) / (knots[j + 3] - knots[j]),
          ),
        );
      }
      next.addAll(cps.skip(k - multi));
      knots.insert(k + 1, t);
      cps = next;
    }
  }
  return cps.sublist(1, cps.length - 1);
}

/// Reconnect the original north and south ports after ELK spline routing. The
/// curve already includes the control points for the approach to each port.
class SplineNorthSouthPortPostprocessor implements ILayoutProcessor {
  @override
  void process(LGraph graph) {
    for (final layer in graph.layers) {
      for (final n in List.of(layer.nodes)) {
        if (n.type != NodeType.northSouthPort) continue;
        for (final p in n.ports) {
          final original = p.getProperty(northSouthOriginPort);
          if (original == null) continue;
          for (final e in List.of(p.incomingEdges)) {
            e.target = original;
          }
          for (final e in List.of(p.outgoingEdges)) {
            e.source = original;
          }
        }
        layer.nodes.remove(n);
        n.layer = null;
      }
    }
  }
}
