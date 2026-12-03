// Ported from Eclipse ELK 0.12.2 core/util layout providers.
// Copyright Kiel University and others. SPDX-License-Identifier: EPL-2.0
import 'dart:math' as math;
import 'dart:typed_data';

import '../api/graph.dart';
import '../api/input_geometry.dart';
import '../api/result.dart';
import '../layered/java_random.dart';
import 'flat_layout.dart';
import 'provider_geometry.g.dart';

export 'box.dart' show layoutBox;

ElkResult layoutFixed(ElkGraph graph) {
  final nodes = <ElkPositionedNode>[];
  final p = graph.layoutOptions.resolvedPadding;
  var right = 0.0, bottom = 0.0;
  void include(double x, double y) {
    right = math.max(right, x);
    bottom = math.max(bottom, y);
  }

  List<ElkPositionedLabel> labels(List<ElkLabel> values, double x, double y) {
    final positioned = <ElkPositionedLabel>[];
    for (final l in values) {
      final left = l.fixedPosition?.x ?? l.x, top = l.fixedPosition?.y ?? l.y;
      include(x + left + l.width, y + top + l.height);
      positioned.add(
        ElkPositionedLabel(
          text: l.text,
          x: left,
          y: top,
          width: l.width,
          height: l.height,
        ),
      );
    }
    return positioned;
  }

  for (final n in graph.children) {
    final o = n.layoutOptions;
    final position = inputPoints(o?.option('position')).firstOrNull;
    final x = position?.x ?? n.x ?? 0.0, y = position?.y ?? n.y ?? 0.0;
    var w = n.width, h = n.height;
    if (position != null &&
        o?.option('nodeSize.constraints').toString().contains('MINIMUM_SIZE') ==
            true) {
      final size = inputPoints(o?.option('nodeSize.minimum')).firstOrNull;
      if (size != null && size.x > 0 && size.y > 0) {
        w = size.x;
        h = size.y;
      }
    }
    include(x + w, y + h);
    final ports = <ElkPositionedPort>[];
    for (final port in n.ports) {
      final px = port.fixedPosition?.x ?? port.x,
          py = port.fixedPosition?.y ?? port.y;
      include(x + px + port.width, y + py + port.height);
      ports.add(
        ElkPositionedPort(
          id: port.id,
          x: px,
          y: py,
          width: port.width,
          height: port.height,
          labels: labels(port.labels, x + px, y + py),
        ),
      );
    }
    nodes.add(
      ElkPositionedNode(
        id: n.id,
        x: x,
        y: y,
        width: w,
        height: h,
        ports: ports,
        labels: labels(n.labels, x, y),
      ),
    );
  }
  final edges = <ElkPositionedEdge>[];
  for (final e in graph.edges) {
    if (e.sources.length != 1 || e.targets.length != 1) {
      throw ArgumentError('Fixed layout requires a single source and target.');
    }
    final bends = e.fixedBendPoints;
    final sections = bends.length >= 2
        ? [
            ElkEdgeSection(
              startPoint: bends.first,
              endPoint: bends.last,
              bendPoints: bends.sublist(1, bends.length - 1),
            ),
          ]
        : e.sections;
    for (final section in sections) {
      for (final pt in section.bendPoints) {
        include(pt.x, pt.y);
      }
    }
    edges.add(
      ElkPositionedEdge(
        id: e.id,
        sections: sections,
        labels: labels(e.labels, 0, 0),
      ),
    );
  }
  final fixedSize =
      graph.layoutOptions.option('nodeSize.fixedGraphSize').toString() ==
      'true';
  return ElkResult(
    width: fixedSize ? graph.width : right + p.left + p.right,
    height: fixedSize ? graph.height : bottom + p.top + p.bottom,
    children: nodes,
    edges: edges,
  );
}

ElkResult layoutRandom(ElkGraph graph, {int? outgoingEdgeCount}) {
  final o = graph.layoutOptions, nodes = graph.children, p = o.resolvedPadding;
  final seed = int.tryParse('${o.option("randomSeed")}') ?? 0;
  final rng = JavaRandom(seed == 0 ? math.Random().nextInt(0x7fffffff) : seed);
  final spacing = o.spacingNodeNode ?? 15;
  final aspect = Float32List.fromList([o.aspectRatio]).first;
  final area = nodes.fold(0.0, (s, n) => s + n.width * n.height);
  final outgoing = <String, List<ElkEdge>>{};
  for (final edge in graph.edges) {
    for (final id in edge.sources.toSet()) {
      (outgoing[id] ??= []).add(edge);
    }
  }
  final (width, height) = randomDrawingSize(
    area,
    nodes.fold(0.0, (v, n) => math.max(v, n.width)),
    nodes.fold(0.0, (v, n) => math.max(v, n.height)),
    aspect,
    spacing,
    1 +
        (outgoingEdgeCount ??
            outgoing.values.fold<int>(0, (sum, edges) => sum + edges.length)),
    nodes.length,
  );
  final points = [
    for (final n in nodes)
      ElkPoint(
        p.left + rng.nextDouble() * (width - n.width),
        p.left + rng.nextDouble() * (height - n.height),
      ),
  ];
  final result = finishFlatLayout(
    graph,
    points,
    normalize: false,
    route: false,
    width: width + 2 * (p.left + p.right),
    height: height + 2 * (p.top + p.bottom),
  );
  final routes = <String, ElkEdgeSection>{};
  final sourceNodes = {
    for (final n in result.children)
      for (final id in [n.id, ...n.ports.map((p) => p.id)]) id: n,
  };
  for (final n in result.children) {
    for (final id in [n.id, ...n.ports.map((p) => p.id)]) {
      for (final e in outgoing[id] ?? const <ElkEdge>[]) {
        if (e.sections.length > 1) {
          throw UnsupportedError(
            'Random layout expects one section on ${e.id}',
          );
        }
        // Upstream RandomLayoutProvider uses the first source for both
        // endpoints. Keep this behavior so seeded drawings are reproducible.
        final source = sourceNodes[e.sources.first]!;
        final ports = source.ports.where((p) => p.id == e.sources.first);
        final port = ports.firstOrNull;
        final x = port == null ? source.x : port.x + 2 * source.x,
            y = port?.y ?? source.y;
        final w = port?.width ?? source.width,
            h = port?.height ?? source.height;
        final start = ElkPoint(x + w, y + h / 2),
            end = ElkPoint(x + w / 2, y + h);
        final bends = rng.nextInt(5) + 1;
        final vx = end.x - start.x, vy = end.y - start.y;
        final spread =
            math.sqrt(vx * vx + vy * vy) * Float32List.fromList([.2]).first;
        double clip(double value, double limit) => value < 0
            ? 1
            : value > limit
            ? limit - 1
            : value;
        routes[e.id] = ElkEdgeSection(
          startPoint: start,
          endPoint: end,
          bendPoints: [
            for (var j = 1; j <= bends; j++)
              ElkPoint(
                clip(
                  start.x +
                      j * vx / (bends + 1) +
                      (rng.nextFloat() - .5) * spread,
                  width + p.left + p.right,
                ),
                clip(
                  start.y +
                      j * vy / (bends + 1) +
                      (rng.nextFloat() - .5) * spread,
                  height + p.top + p.bottom,
                ),
              ),
          ],
        );
      }
    }
  }
  return ElkResult(
    width: result.width,
    height: result.height,
    children: result.children,
    edges: [
      for (final e in result.edges)
        ElkPositionedEdge(
          id: e.id,
          labels: e.labels,
          sections: [?routes[e.id]],
        ),
    ],
  );
}
