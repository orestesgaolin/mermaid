import '../api/graph.dart';
import '../api/options.dart';
import '../api/result.dart';
import '../layered/layered_shape_layout.dart' show inferredPortSide;
import 'tree_layouts.dart' show layoutRadial;
import 'flat_layout.dart' show positionedLabel, straightNodeSection;

/// ELK's providers choose independently whether resizing the root moves its
/// ports and labels. These coordinates stay relative to the root.
ElkResult layoutRootShapes(
  ElkGraph graph,
  ElkResult Function(ElkGraph) layout,
  String provider,
) {
  final ids = {graph.id, for (final p in graph.ports) p.id};
  final childEdges = <ElkEdge>[], boundaryEdges = <ElkEdge>[];
  for (final e in graph.edges) {
    final boundary = [...e.sources, ...e.targets].any(ids.contains);
    (boundary ? boundaryEdges : childEdges).add(e);
  }
  if (boundaryEdges.isNotEmpty &&
      (provider == 'layered' || provider == 'vertiflex')) {
    throw UnsupportedError('$provider cannot route edges incident to the root');
  }
  if (boundaryEdges.any((e) => ids.contains(e.source)) &&
      (provider == 'radial' || provider == 'disco')) {
    throw UnsupportedError('$provider cannot import edges from the root');
  }
  final radial = provider == 'radial' && boundaryEdges.isNotEmpty;
  final root = ElkNode(
    id: graph.id,
    width: graph.width,
    height: graph.height,
    ports: graph.ports,
  );
  final input = ElkGraph(
    id: graph.id,
    width: graph.width,
    height: graph.height,
    layoutOptions: graph.layoutOptions,
    children: graph.children,
    edges: radial ? graph.edges : childEdges,
    allowMixedHierarchyDirections: graph.allowMixedHierarchyDirections,
    expandLayeredHyperedges: graph.expandLayeredHyperedges,
  );
  final result = radial
      ? layoutRadial(input, externalNodes: [root])
      : layout(input);
  final disco = provider == 'disco';
  final spore = provider == 'sporeOverlap' || provider == 'sporeCompaction';
  final resizes = graph.children.isNotEmpty;
  final movePorts =
      resizes && (spore || provider == 'layered' || provider == 'fixed');
  final moveLabels =
      resizes &&
      !const {
        'mrtree',
        'radial',
        'vertiflex',
        'topdownpacking',
      }.contains(provider);
  final constraints = graph.layoutOptions.option('portConstraints');
  final fixed = constraints == 'FIXED_POS';
  final free =
      constraints == null ||
      constraints == 'FREE' ||
      constraints == 'UNDEFINED';
  final dx = result.width - graph.width, dy = result.height - graph.height;
  final rx = result.width / graph.width, ry = result.height / graph.height;

  final discoSections = <String, ElkEdgeSection>{};
  final adjustedPorts = <String, (ElkPortSide, ElkPoint)>{};
  if (disco && boundaryEdges.isNotEmpty) {
    final positions = result.nodesById;
    final sources = {
      for (final n in graph.children) n.id: n,
      for (final n in graph.children)
        for (final p in n.ports) p.id: n,
    };
    for (final e in boundaryEdges) {
      final child = sources[e.source];
      if (child == null) continue;
      final position = positions[child.id]!;
      final offsetX = position.x - (child.x ?? 0),
          offsetY = position.y - (child.y ?? 0);
      final original =
          e.sections.firstOrNull?.points ??
          const [ElkPoint(0, 0), ElkPoint(0, 0)];
      final last = original.last;
      final distances = {
        ElkPortSide.north: last.y.abs(),
        ElkPortSide.south: (graph.height - last.y).abs(),
        ElkPortSide.west: last.x.abs(),
        ElkPortSide.east: (graph.width - last.x).abs(),
      };
      final side = distances.entries
          .reduce((a, b) => a.value <= b.value ? a : b)
          .key;
      final end = ElkPoint(
        switch (side) {
          ElkPortSide.west => 0,
          ElkPortSide.east => result.width,
          _ => last.x + offsetX,
        },
        switch (side) {
          ElkPortSide.north => 0,
          ElkPortSide.south => result.height,
          _ => last.y + offsetY,
        },
      );
      ElkPoint translate(ElkPoint p) => ElkPoint(p.x + offsetX, p.y + offsetY);
      discoSections[e.id] = ElkEdgeSection(
        startPoint: translate(original.first),
        endPoint: end,
        bendPoints: original
            .skip(1)
            .take(original.length - 2)
            .map(translate)
            .toList(),
      );
      adjustedPorts.putIfAbsent(e.target, () => (side, end));
    }
  }

  ElkPositionedLabel label(ElkLabel l) {
    var x = l.x, y = l.y;
    if (moveLabels && disco) {
      x *= rx;
      y *= ry;
    } else if (moveLabels) {
      final mx = x + l.width / 2, my = y + l.height / 2;
      final px = mx / graph.width, py = my / graph.height;
      if (px + py >= 1) {
        if (px - py > 0 && my >= 0) {
          x += dx;
          y += dy * py;
        }
        if (px - py < 0 && mx >= 0) {
          x += dx * px;
          y += dy;
        }
      }
    }
    return ElkPositionedLabel(
      text: l.text,
      x: x,
      y: y,
      width: l.width,
      height: l.height,
    );
  }

  ElkPositionedPort port(ElkPort p) {
    var x = p.x, y = p.y;
    if (disco && resizes) {
      if (x > 0) x *= rx;
      if (y > 0) y *= ry;
      if (adjustedPorts[p.id] case (final side, final end)) {
        if (side == ElkPortSide.east || side == ElkPortSide.west) {
          y = end.y - p.height / 2;
        } else {
          x = end.x - p.width / 2;
        }
      }
    } else if (movePorts) {
      final direction = graph.layoutOptions.resolvedDirection;
      // A free port with zero incident edges has zero net flow. The layered
      // importer assigns the input side for the graph's direction.
      final side = provider == 'layered' && free
          ? switch (direction) {
              ElkDirection.right => ElkPortSide.west,
              ElkDirection.left => ElkPortSide.east,
              ElkDirection.down => ElkPortSide.north,
              ElkDirection.up => ElkPortSide.south,
            }
          : p.side ?? inferredPortSide(p, root, direction);
      if (side == ElkPortSide.east) x += dx;
      if (side == ElkPortSide.south) y += dy;
      if (!fixed && side != null) {
        if (side == ElkPortSide.east || side == ElkPortSide.west) {
          y *= ry;
        } else {
          x *= rx;
        }
      }
    }
    return ElkPositionedPort(
      id: p.id,
      x: x,
      y: y,
      width: p.width,
      height: p.height,
      labels: [for (final l in p.labels) positionedLabel(l)],
    );
  }

  final positionedRoot = ElkPositionedNode(
    id: graph.id,
    x: 0,
    y: 0,
    width: result.width,
    height: result.height,
  );
  final endpoints = {
    for (final n in result.nodesById.values) n.id: n,
    for (final n in result.nodesById.values)
      for (final p in n.ports) p.id: n,
    for (final id in ids) id: positionedRoot,
  };
  return ElkResult(
    width: result.width,
    height: result.height,
    children: result.children,
    topdownScaleFactor: result.topdownScaleFactor,
    labels: graph.labels.map(label).toList(),
    ports: graph.ports.map(port).toList(),
    edges: [
      for (final e in result.edges)
        if (!radial || !boundaryEdges.any((b) => b.id == e.id)) e,
      for (final e in boundaryEdges)
        ElkPositionedEdge(
          id: e.id,
          labels: [for (final l in e.labels) positionedLabel(l)],
          sections: spore
              ? [
                  straightNodeSection(
                    endpoints[e.source]!,
                    endpoints[e.target]!,
                  ),
                ]
              : discoSections.containsKey(e.id)
              ? [discoSections[e.id]!]
              : e.sections,
        ),
    ],
  );
}
