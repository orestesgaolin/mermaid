// SPDX-License-Identifier: EPL-2.0 OR GPL-3.0-or-later
// Adapted from ELK's HorizontalGraphCompactor, EdgeAwareScanlineConstraintCalculation,
// LGraphToCGraphTransformer and LongestPathCompaction.
import 'dart:collection';
import 'dart:math' as math;

import '../api/options.dart';
import 'intermediate_edges.dart';
import 'generated/network_simplex.dart';
import 'lgraph.dart';
import 'phase.dart';

class _Hitbox {
  _Hitbox(this.x, this.y, this.w, this.h, {this.node}) : initialX = x;
  double x, y, w, h;
  final double initialX;
  final LNode? node;
  final bends = <KVector>{}, edges = <LEdge>{};
  final left = <_Hitbox>{}, right = <_Hitbox>{};
  bool ignoreTop = false, ignoreBottom = false;
}

/// Bounds of one ranked, non-straight spline segment before Bezier conversion.
class SplineCompactionBox {
  SplineCompactionBox(this.x, this.y, this.w, this.h, this.edge);
  double x;
  final double y, w, h;
  final LEdge edge;
}

class HorizontalGraphCompactor implements ILayoutProcessor {
  const HorizontalGraphCompactor(this.options);
  final ElkLayoutOptions options;

  @override
  void process(LGraph graph) => _compact(graph, null);
  void compactSplines(LGraph graph, List<SplineCompactionBox> segments) =>
      _compact(graph, segments);

  void _compact(LGraph graph, List<SplineCompactionBox>? splineBoxes) {
    final nodes = <LNode, _Hitbox>{};
    for (final l in graph.layers) {
      for (final n in l.nodes) {
        if (splineBoxes != null &&
            (n.type == NodeType.longEdge ||
                n.type == NodeType.northSouthPort)) {
          continue;
        }
        final m = n.margin;
        nodes[n] = _Hitbox(
          n.position.x - m.left,
          n.position.y - m.top,
          n.size.x + m.left + m.right,
          n.size.y + m.top + m.bottom,
          node: n,
        );
      }
    }
    if (nodes.isEmpty) return;
    final segments = <_Hitbox>[];
    final splinePositions = <SplineCompactionBox, (double, KVector)>{};
    if (splineBoxes != null) {
      for (final box in splineBoxes) {
        final x = KVector(box.x, box.y);
        final s = _Hitbox(box.x, box.y, box.w, box.h)
          ..edges.add(box.edge)
          ..bends.add(x);
        splinePositions[box] = (box.x, x);
        segments.add(s);
      }
    } else {
      for (final n in nodes.keys) {
        for (final e in n.outgoingEdges) {
          final bends = e.bendPoints.points;
          final local = <_Hitbox>[];
          for (var i = 1; i < bends.length; i++) {
            final a = bends[i - 1], b = bends[i];
            if ((a.y - b.y).abs() <= 1e-6) continue;
            final s = _Hitbox(
              math.min(a.x, b.x),
              math.min(a.y, b.y),
              (a.x - b.x).abs(),
              (a.y - b.y).abs(),
            );
            s.bends.addAll([a, b]);
            s.edges.add(e);
            for (final j
                in e.getProperty(junctionPoints)?.points ?? const <KVector>[]) {
              if ((j.x - a.x).abs() < 1e-6) s.bends.add(j);
            }
            if (local.isEmpty) _ignore(s, nodes[n]!, b.y);
            local.add(s);
          }
          if (local.isNotEmpty) {
            _ignore(
              local.last,
              nodes[e.target!.node]!,
              bends[bends.length - 2].y,
            );
            segments.addAll(local);
          }
        }
      }
    }
    segments.sort((a, b) {
      final cmp = a.x.compareTo(b.x);
      return cmp == 0 ? a.y.compareTo(b.y) : cmp;
    });
    final merged = <_Hitbox>[];
    for (final s in segments) {
      final prev = merged.lastOrNull;
      if (prev != null &&
          (prev.x - s.x).abs() < 1e-6 &&
          prev.y + prev.h >= s.y - 1e-6) {
        prev.h = math.max(prev.h, s.y + s.h - prev.y);
        prev.bends.addAll(s.bends);
        prev.edges.addAll(s.edges);
        prev.ignoreBottom |= s.ignoreBottom;
        prev.ignoreTop |= s.ignoreTop;
      } else {
        merged.add(s);
      }
    }
    final all = [...nodes.values, ...merged];
    if (options.option('layered.compaction.postCompaction.constraints') ==
        'QUADRATIC') {
      for (final a in all) {
        for (final b in all) {
          if (a.x > b.x || (a.x == b.x && a.w >= b.w)) continue;
          final gap = _spacing(a, b, false);
          if (a.y + a.h + gap > b.y + 1e-6 && b.y + b.h + gap > a.y + 1e-6) {
            _link(a, b);
          }
        }
      }
    } else if (splineBoxes != null) {
      _sweep(merged, 0, splines: true);
      final minMargin = math.max(
        0.0,
        (merged.isEmpty
                    ? options.resolvedNodeNode
                    : math.min(
                        options.resolvedEdgeEdge,
                        options.resolvedNodeNode,
                      )) /
                2 -
            .5,
      );
      _sweep(all, minMargin, splines: true);
    } else {
      final edgeMargin = math.max(0.0, options.resolvedEdgeEdge / 2 - .5);
      _sweep(merged, edgeMargin);
      _sweep(nodes.values, edgeMargin);
      final minMargin = math.max(
        0.0,
        (merged.isEmpty
                    ? options.resolvedNodeNode
                    : math.min(
                        options.resolvedEdgeEdge,
                        options.resolvedNodeNode,
                      )) /
                2 -
            .5,
      );
      _sweep(all, minMargin);
    }
    final mode = options
        .option('layered.compaction.postCompaction.strategy')
        .toString();
    if (mode == 'EDGE_LENGTH') {
      _minimizeEdgeLength(all, nodes);
    } else {
      if (mode != 'RIGHT') _place(all, false, mode);
      if (mode != 'LEFT') _place(all, true, mode);
    }
    for (final b in all) {
      final delta = b.x - b.initialX;
      if (b.node case final n?) {
        n.position.x += delta;
        for (final edge in n.outgoingEdges.where((e) => e.isSelfLoop)) {
          for (final l in edge.labels) {
            l.position.x += delta;
          }
        }
      }
      for (final p in b.bends) {
        p.x += delta;
      }
    }
    for (final entry in splinePositions.entries) {
      entry.key.x = entry.value.$2.x;
    }
    final minX = all.map((b) => b.x).reduce(math.min),
        minY = all.map((b) => b.y).reduce(math.min);
    graph.offset
      ..x = -minX
      ..y = -minY;
    graph.size
      ..x = all.map((b) => b.x + b.w).reduce(math.max) - minX
      ..y = all.map((b) => b.y + b.h).reduce(math.max) - minY;
  }

  void _ignore(_Hitbox segment, _Hitbox node, double endY) {
    if (endY < node.y) {
      segment.ignoreBottom = true;
    } else if (endY > node.y + node.h) {
      segment.ignoreTop = true;
    } else {
      segment.ignoreTop = segment.ignoreBottom = true;
    }
  }

  void _link(_Hitbox a, _Hitbox b) {
    a.right.add(b);
    b.left.add(a);
  }

  void _sweep(Iterable<_Hitbox> boxes, double margin, {bool splines = false}) {
    final events = <({double y, bool insert, _Hitbox box, int i})>[];
    for (final (i, b) in boxes.indexed) {
      final top =
          b.y -
          (b.node != null
              ? margin
              : splines || b.ignoreTop
              ? 0
              : margin + .01);
      final bottom =
          b.y +
          b.h +
          (b.node != null
              ? margin
              : !splines && b.ignoreTop && !b.ignoreBottom
              ? margin + .01
              : 0);
      events.add((y: top, insert: true, box: b, i: i));
      events.add((y: bottom, insert: false, box: b, i: i));
    }
    events.sort((a, b) {
      final cmp = a.y.compareTo(b.y);
      if (cmp != 0) return cmp;
      return a.insert == b.insert
          ? a.i.compareTo(b.i)
          : a.insert
          ? 1
          : -1;
    });
    final active = SplayTreeMap<double, _Hitbox>(),
        candidate = <_Hitbox, _Hitbox?>{};
    for (final e in events) {
      final b = e.box, key = b.x + b.w / 2;
      if (e.insert) active.putIfAbsent(key, () => b);
      final left = active[active.lastKeyBefore(key)],
          right = active[active.firstKeyAfter(key)];
      if (e.insert) {
        candidate[b] = left;
        if (right != null) candidate[right] = b;
      } else {
        if (left != null && candidate[b] == left) _link(left, b);
        if (right != null && candidate[right] == b) _link(b, right);
        active.remove(key);
      }
    }
  }

  double _spacing(_Hitbox a, _Hitbox b, bool horizontal) {
    if (a.edges.isNotEmpty && a.edges.any(b.edges.contains)) {
      return horizontal ? 0 : 1;
    }
    if (a.node?.type == NodeType.externalPort ||
        b.node?.type == NodeType.externalPort) {
      return 0;
    }
    if (a.node == null && b.node == null) {
      return horizontal
          ? options.resolvedEdgeEdgeBetweenLayers
          : options.resolvedEdgeEdge;
    }
    if (a.node == null || b.node == null) {
      return horizontal
          ? options.resolvedEdgeNodeBetweenLayers
          : options.resolvedEdgeNode;
    }
    return horizontal
        ? options.resolvedNodeNodeBetweenLayers
        : options.resolvedNodeNode;
  }

  void _minimizeEdgeLength(List<_Hitbox> boxes, Map<LNode, _Hitbox> nodeBoxes) {
    final graph = NGraph();
    final vertices = {for (final b in boxes) b: NNode(graph, b)};
    final targets = <NNode>{};
    void connect(NNode a, NNode b, int distance, int weight) {
      NEdge(a, b, delta: distance, weight: weight);
      targets.add(b);
    }

    for (final a in boxes) {
      for (final b in a.right) {
        if (a.edges.isNotEmpty && a.edges.any(b.edges.contains)) {
          final helper = NNode(graph, null);
          connect(helper, vertices[a]!, 0, 1);
          connect(helper, vertices[b]!, 0, 1);
        } else {
          final distance = math.max(0, (a.w + _spacing(a, b, true)).ceil());
          connect(
            vertices[a]!,
            vertices[b]!,
            distance,
            (a.node == null) != (b.node == null) ? 2 : 1,
          );
        }
      }
    }
    final segmentsByEdge = <LEdge, List<_Hitbox>>{};
    for (final box in boxes) {
      for (final e in box.edges) {
        (segmentsByEdge[e] ??= []).add(box);
      }
    }
    for (final entry in nodeBoxes.entries) {
      final a = entry.value;
      for (final edge in entry.key.outgoingEdges) {
        if (edge.isSelfLoop) continue;
        final src = edge.source!, tgt = edge.target!;
        bool northSouth(LPort p) =>
            p.side == PortSide.north || p.side == PortSide.south;
        if (northSouth(src) && northSouth(tgt)) continue;
        var last = tgt.node;
        final seen = <LNode>{};
        while (!nodeBoxes.containsKey(last) &&
            seen.add(last) &&
            last.outgoingEdges.isNotEmpty) {
          last = last.outgoingEdges.first.target!.node;
        }
        final other = nodeBoxes[last];
        if (other == null || other == a) continue;
        connect(vertices[a]!, vertices[other]!, 0, 100);
        for (final segment in segmentsByEdge[edge] ?? const <_Hitbox>[]) {
          if (src.side == PortSide.west && segment.x < a.x) {
            connect(vertices[segment]!, vertices[a]!, 1, 100);
          }
          if (tgt.side == PortSide.east && segment.x > a.x) {
            connect(vertices[a]!, vertices[segment]!, 1, 100);
          }
        }
      }
    }
    final sources = graph.nodes.where((n) => !targets.contains(n)).toList();
    if (sources.length > 1) {
      final root = NNode(graph, null);
      for (final n in sources) {
        connect(root, n, 1, 0);
      }
    }
    NetworkSimplex(graph).execute();
    for (final b in boxes) {
      b.x = vertices[b]!.layer.toDouble();
    }
  }

  void _place(List<_Hitbox> boxes, bool right, String mode) {
    final bound = right
        ? boxes.map((b) => b.x + b.w).reduce(math.max)
        : boxes.map((b) => b.x).reduce(math.min);
    final remaining = {
      for (final b in boxes) b: right ? b.right.length : b.left.length,
    };
    final queue = Queue<_Hitbox>.of(boxes.where((b) => remaining[b] == 0));
    for (; queue.isNotEmpty;) {
      final b = queue.removeFirst(),
          previous = right ? b.right : b.left,
          next = right ? b.left : b.right;
      var x = right ? bound - b.w : bound;
      for (final p in previous) {
        final gap = _spacing(b, p, true);
        x = right ? math.min(x, p.x - gap - b.w) : math.max(x, p.x + p.w + gap);
      }
      if (right) {
        final incoming =
            b.node?.incomingEdges.length ??
            b.edges.map((e) => e.source).toSet().length;
        final outgoing =
            b.node?.outgoingEdges.length ??
            b.edges.map((e) => e.target).toSet().length;
        if ((mode == 'LEFT_RIGHT_CONSTRAINT_LOCKING' && previous.isEmpty) ||
            (mode == 'LEFT_RIGHT_CONNECTION_LOCKING' && incoming > outgoing)) {
          x = math.min(b.x, x);
        }
      }
      b.x = x;
      for (final n in next) {
        if ((remaining[n] = remaining[n]! - 1) == 0) queue.add(n);
      }
    }
  }
}
