import 'dart:math' as math;

import '../api/graph.dart';
import '../api/result.dart';

/// Convert flat node positions to padded bounds and straight edge sections.
ElkResult finishFlatLayout(
  ElkGraph graph,
  List<ElkPoint> origins, {
  bool normalize = true,
  bool route = true,
  double? width,
  double? height,
}) {
  final padding = graph.layoutOptions.resolvedPadding;
  final dx = normalize && origins.isNotEmpty
      ? padding.left - origins.map((p) => p.x).reduce(math.min)
      : 0.0;
  final dy = normalize && origins.isNotEmpty
      ? padding.top - origins.map((p) => p.y).reduce(math.min)
      : 0.0;
  final nodes = <ElkPositionedNode>[];
  final endpoints = <String, ElkPositionedNode>{};
  var right = 0.0, bottom = 0.0;
  for (var i = 0; i < origins.length; i++) {
    final n = graph.children[i];
    final node = ElkPositionedNode(
      id: n.id,
      x: origins[i].x + dx,
      y: origins[i].y + dy,
      width: n.width,
      height: n.height,
      labels: [for (final l in n.labels) positionedLabel(l)],
      ports: [
        for (final p in n.ports)
          ElkPositionedPort(
            id: p.id,
            x: p.x,
            y: p.y,
            width: p.width,
            height: p.height,
            labels: [for (final l in p.labels) positionedLabel(l)],
          ),
      ],
    );
    nodes.add(node);
    endpoints[n.id] = node;
    for (final p in node.ports) {
      endpoints[p.id] = ElkPositionedNode(
        id: p.id,
        x: node.x + p.x,
        y: node.y + p.y,
        width: p.width,
        height: p.height,
      );
    }
    right = math.max(right, node.x + node.width);
    bottom = math.max(bottom, node.y + node.height);
  }
  ElkPoint border(ElkPositionedNode a, ElkPoint target) {
    final x = a.x + a.width / 2, y = a.y + a.height / 2;
    final vx = target.x - x, vy = target.y - y;
    if (vx == 0 && vy == 0) return ElkPoint(x, y);
    final t = math.min(
      vx == 0 ? double.infinity : a.width / (2 * vx.abs()),
      vy == 0 ? double.infinity : a.height / (2 * vy.abs()),
    );
    return ElkPoint(x + math.min(1, t) * vx, y + math.min(1, t) * vy);
  }

  ElkPositionedNode endpoint(String id) =>
      endpoints[id] ?? (throw ArgumentError('Unknown endpoint $id'));
  ElkEdgeSection connect(String source, String target) {
    final a = endpoint(source), b = endpoint(target);
    final start = border(a, ElkPoint(b.x + b.width / 2, b.y + b.height / 2));
    return ElkEdgeSection(startPoint: start, endPoint: border(b, start));
  }

  return ElkResult(
    width: width ?? right + padding.right,
    height: height ?? bottom + padding.bottom,
    children: nodes,
    edges: [
      for (final e in graph.edges)
        ElkPositionedEdge(
          id: e.id,
          labels: [for (final l in e.labels) positionedLabel(l)],
          sections: [
            if (route)
              for (final source in e.sources)
                for (final target in e.targets) connect(source, target),
          ],
        ),
    ],
  );
}

ElkPositionedLabel positionedLabel(ElkLabel l) => ElkPositionedLabel(
  text: l.text,
  x: l.preservedPosition?.$1 ?? l.x,
  y: l.preservedPosition?.$2 ?? l.y,
  width: l.width,
  height: l.height,
);
