// ELK's importer skips elements marked noLayout. The public graph still owns
// those elements, so restore their original geometry after laying out the rest.
import '../api/graph.dart';
import '../api/result.dart';
import '../engine/flat_layout.dart' show positionedLabel;
import '../engine/sized_leaf.dart';

bool _skipNode(ElkNode n) =>
    n.layoutOptions?.option('noLayout').toString() == 'true';

bool hasLayoutExclusions(ElkGraph graph) {
  bool node(ElkNode n) =>
      _skipNode(n) ||
      n.ports.any((p) => p.noLayout || p.labels.any((l) => l.noLayout)) ||
      n.labels.any((l) => l.noLayout) ||
      n.edges.any((e) => e.noLayout) ||
      n.children.any(node);
  return graph.layoutOptions.option('noLayout').toString() == 'true' ||
      graph.edges.any((e) => e.noLayout) ||
      graph.children.any(node);
}

ElkResult layoutWithExclusions(
  ElkGraph input,
  ElkResult Function(ElkGraph) layout,
) {
  final skipped = <String>{};
  final implicitEndpoints = <String, String>{};
  final rootSkipped =
      input.layoutOptions.option('noLayout').toString() == 'true';
  void index(ElkNode n, bool hidden) {
    hidden = hidden || _skipNode(n);
    if (hidden) skipped.add(n.id);
    for (final p in n.ports) {
      if (hidden) skipped.add(p.id);
      if (p.noLayout) implicitEndpoints[p.id] = n.id;
    }
    for (final c in n.children) {
      index(c, hidden);
    }
  }

  for (final n in input.children) {
    index(n, rootSkipped);
  }

  ElkEdge eligibleEdge(ElkEdge e) {
    final ids = [...e.sources, ...e.targets];
    if (ids.any(skipped.contains)) {
      throw ArgumentError(
        'An endpoint of ${e.id} is excluded from layered layout.',
      );
    }
    if (!ids.any(implicitEndpoints.containsKey)) return e;
    String owner(String id) => implicitEndpoints[id] ?? id;
    return ElkEdge(
      id: e.id,
      sources: e.sources.map(owner).toList(),
      targets: e.targets.map(owner).toList(),
      labels: e.labels,
      thickness: e.thickness,
      sections: e.sections,
      fixedBendPoints: e.fixedBendPoints,
      repulsivePower: e.repulsivePower,
      desiredEdgeLength: e.desiredEdgeLength,
      forcePriority: e.forcePriority,
      crossingGroupId: e.crossingGroupId,
      labelSpacing: e.labelSpacing,
    );
  }

  ElkPort cleanPort(ElkPort p) {
    if (!p.labels.any((l) => l.noLayout)) return p;
    return ElkPort(
      id: p.id,
      side: p.side,
      x: p.x,
      y: p.y,
      width: p.width,
      height: p.height,
      index: p.index,
      anchor: p.anchor,
      crossingGroupId: p.crossingGroupId,
      fixedPosition: p.fixedPosition,
      borderOffset: p.borderOffset,
      labels: p.labels.where((l) => !l.noLayout).toList(),
    );
  }

  ElkNode clean(ElkNode n) => sizedLeaf(
    n,
    n.width,
    n.height,
    children: [
      for (final c in n.children)
        if (!skipped.contains(c.id)) clean(c),
    ],
    edges: [
      for (final e in n.edges)
        if (!e.noLayout) eligibleEdge(e),
    ],
    labels: n.labels.where((l) => !l.noLayout).toList(),
    ports: [
      for (final p in n.ports)
        if (!p.noLayout) cleanPort(p),
    ],
  );

  final drawing = rootSkipped
      ? ElkResult(
          width: input.width,
          height: input.height,
          children: [],
          edges: [],
        )
      : layout(
          ElkGraph(
            id: input.id,
            width: input.width,
            height: input.height,
            layoutOptions: input.layoutOptions,
            allowMixedHierarchyDirections: input.allowMixedHierarchyDirections,
            expandLayeredHyperedges: input.expandLayeredHyperedges,
            children: [
              for (final n in input.children)
                if (!skipped.contains(n.id)) clean(n),
            ],
            edges: [
              for (final e in input.edges)
                if (!e.noLayout) eligibleEdge(e),
            ],
          ),
        );
  final edges = [...drawing.edges];
  void restoreEdge(ElkEdge e, double x, double y) {
    ElkPoint point(ElkPoint p) => ElkPoint(p.x + x, p.y + y);
    edges.add(
      ElkPositionedEdge(
        id: e.id,
        sections: [
          for (final s in e.sections)
            ElkEdgeSection(
              startPoint: point(s.startPoint),
              endPoint: point(s.endPoint),
              bendPoints: s.bendPoints.map(point).toList(),
            ),
        ],
        labels: [for (final l in e.labels) positionedLabel(l, dx: x, dy: y)],
      ),
    );
  }

  List<ElkPositionedLabel> restoreLabels(
    List<ElkLabel> original,
    List<ElkPositionedLabel>? placed,
  ) {
    final output = placed?.iterator;
    return [
      for (final l in original)
        if (!l.noLayout && output != null && output.moveNext())
          output.current
        else
          positionedLabel(l),
    ];
  }

  ElkPositionedNode restore(
    ElkNode n,
    ElkPositionedNode? placed,
    double parentX,
    double parentY,
  ) {
    final x = placed?.x ?? n.x ?? 0, y = placed?.y ?? n.y ?? 0;
    for (final e in n.edges) {
      if (placed == null || e.noLayout) {
        restoreEdge(e, parentX + x, parentY + y);
      }
    }
    final ports = {
      for (final p in placed?.ports ?? const <ElkPositionedPort>[]) p.id: p,
    };
    final children = {
      for (final c in placed?.children ?? const <ElkPositionedNode>[]) c.id: c,
    };
    ElkPositionedPort port(ElkPort p) {
      final result = ports[p.id];
      return ElkPositionedPort(
        id: p.id,
        x: result?.x ?? p.x,
        y: result?.y ?? p.y,
        width: result?.width ?? p.width,
        height: result?.height ?? p.height,
        labels: restoreLabels(p.labels, result?.labels),
      );
    }

    return ElkPositionedNode(
      id: n.id,
      x: x,
      y: y,
      width: placed?.width ?? n.width,
      computedLayoutOptions: placed?.computedLayoutOptions ?? const {},
      height: placed?.height ?? n.height,
      labels: restoreLabels(n.labels, placed?.labels),
      ports: n.ports.map(port).toList(),
      children: [
        for (final c in n.children)
          restore(c, children[c.id], parentX + x, parentY + y),
      ],
    );
  }

  final nodes = {for (final n in drawing.children) n.id: n};
  final children = [
    for (final n in input.children) restore(n, nodes[n.id], 0, 0),
  ];
  for (final e in input.edges) {
    if (rootSkipped || e.noLayout) restoreEdge(e, 0, 0);
  }
  return ElkResult(
    width: drawing.width,
    height: drawing.height,
    children: children,
    edges: edges,
  );
}
