import '../api/graph.dart';
import '../api/result.dart';

/// Expand public multi-endpoint edges into shared-port branches for the layered
/// pipeline, then restore the public identity and sections in its result.
class HyperedgeExpansion {
  /// Ordinary binary graphs enter the layered pipeline unchanged.
  static HyperedgeExpansion? expandIfNeeded(ElkGraph input) {
    bool containsBranches(List<ElkNode> nodes, List<ElkEdge> edges) =>
        edges.any(
          (edge) => edge.sources.length > 1 || edge.targets.length > 1,
        ) ||
        nodes.any(
          (node) =>
              node.isCompound && containsBranches(node.children, node.edges),
        );
    if (!containsBranches(input.children, input.edges)) return null;
    if (!input.expandLayeredHyperedges) {
      throw ArgumentError(
        'Layered layout requires a single source and target.',
      );
    }
    return HyperedgeExpansion._(input);
  }

  HyperedgeExpansion._(ElkGraph input) {
    final nodes = <String, ElkNode>{};
    final declaredPorts = <String>{};
    final used = <String>{};
    void scan(List<ElkNode> values, List<ElkEdge> edges) {
      for (final e in edges) {
        used.add(e.id);
      }
      for (final n in values) {
        nodes[n.id] = n;
        used.add(n.id);
        for (final p in n.ports) {
          declaredPorts.add(p.id);
          used.add(p.id);
        }
        scan(n.children, n.edges);
      }
    }

    scan(input.children, input.edges);
    var next = 0;
    String fresh() {
      String id;
      do {
        id = '__elk_hyper_${next++}';
      } while (used.contains(id));
      used.add(id);
      return id;
    }

    final extraPorts = <String, List<ElkPort>>{};
    final shared = <String, String>{};
    String port(ElkEdge edge, String endpoint, bool source) {
      if (declaredPorts.contains(endpoint) || !nodes.containsKey(endpoint)) {
        return endpoint;
      }
      final key = '${edge.id}\u0000$endpoint\u0000$source';
      return shared.putIfAbsent(key, () {
        final id = fresh();
        syntheticPorts.add(id);
        (extraPorts[endpoint] ??= []).add(ElkPort(id: id));
        return id;
      });
    }

    List<ElkEdge> expand(List<ElkEdge> edges) => [
      for (final edge in edges)
        if (edge.sources.length <= 1 && edge.targets.length <= 1)
          edge
        else
          ...(() {
            final branches = <ElkEdge>[];
            for (final source in edge.sources) {
              for (final target in edge.targets) {
                final id = fresh();
                _branches[id] = (edge.id, source, target);
                branches.add(
                  ElkEdge(
                    id: id,
                    sources: [port(edge, source, true)],
                    targets: [port(edge, target, false)],
                    labels: branches.isEmpty ? edge.labels : const [],
                    thickness: edge.thickness,
                    crossingGroupId: edge.crossingGroupId,
                  ),
                );
              }
            }
            return branches;
          })(),
    ];
    // Expand all edge scopes before cloning nodes so descendants can receive
    // ports requested by an edge declared at an ancestor or sibling scope.
    final rootEdges = expand(input.edges);
    final nestedEdges = <String, List<ElkEdge>>{};
    for (final n in nodes.values) {
      nestedEdges[n.id] = expand(n.edges);
    }
    List<ElkNode> clone(List<ElkNode> values) => [
      for (final n in values)
        ElkNode(
          id: n.id,
          x: n.x,
          y: n.y,
          width: n.width,
          height: n.height,
          children: clone(n.children),
          edges: nestedEdges[n.id]!,
          labels: n.labels,
          ports: [...n.ports, ...?extraPorts[n.id]],
          layoutOptions: n.layoutOptions,
          labelPlacement: n.labelPlacement,
          fixedSize: n.fixedSize,
          selfLoopOrdering: n.selfLoopOrdering,
          selfLoopDistribution: n.selfLoopDistribution,
          portConstraints: n.portConstraints,
          priority: n.priority,
          nodeFlexibility: n.nodeFlexibility,
          sizeForLabels: n.sizeForLabels,
          sizeForPorts: n.sizeForPorts,
          sizeForPortLabels: n.sizeForPortLabels,
          preserveMinimumSize: n.preserveMinimumSize,
          inLayerSuccessors: n.inLayerSuccessors,
          barycenterAssociates: n.barycenterAssociates,
        ),
    ];
    graph = ElkGraph(
      allowMixedHierarchyDirections: input.allowMixedHierarchyDirections,
      expandLayeredHyperedges: input.expandLayeredHyperedges,
      id: input.id,
      width: input.width,
      height: input.height,
      layoutOptions: input.layoutOptions,
      children: clone(input.children),
      edges: rootEdges,
    );
  }
  late final ElkGraph graph;
  final _branches = <String, (String, String, String)>{};
  final syntheticPorts = <String>{};

  ElkResult restore(ElkResult result) {
    final groups = <String, List<ElkPositionedEdge>>{};
    for (final edge in result.edges) {
      (groups[_branches[edge.id]?.$1 ?? edge.id] ??= []).add(edge);
    }
    List<ElkPositionedNode> clean(List<ElkPositionedNode> nodes) => [
      for (final n in nodes)
        ElkPositionedNode(
          id: n.id,
          x: n.x,
          y: n.y,
          width: n.width,
          height: n.height,
          children: clean(n.children),
          computedLayoutOptions: n.computedLayoutOptions,
          labels: n.labels,
          ports: n.ports.where((p) => !syntheticPorts.contains(p.id)).toList(),
        ),
    ];
    return ElkResult(
      width: result.width,
      height: result.height,
      children: clean(result.children),
      edges: [
        for (final entry in groups.entries)
          ElkPositionedEdge(
            id: entry.key,
            sections: [
              for (final edge in entry.value)
                for (final section in edge.sections)
                  if (_branches[edge.id] case (_, final source, final target))
                    ElkEdgeSection(
                      incomingShape: source,
                      outgoingShape: target,
                      startPoint: section.startPoint,
                      endPoint: section.endPoint,
                      bendPoints: section.bendPoints,
                    )
                  else
                    section,
            ],
            labels: [for (final edge in entry.value) ...edge.labels],
            junctionPoints: uniquePoints([
              for (final edge in entry.value) ...edge.junctionPoints,
            ]),
          ),
      ],
    );
  }
}

List<ElkPoint> uniquePoints(Iterable<ElkPoint> points) {
  final result = <ElkPoint>[];
  for (final p in points) {
    if (!result.any(
      (q) => (q.x - p.x).abs() < 1e-8 && (q.y - p.y).abs() < 1e-8,
    )) {
      result.add(p);
    }
  }
  return result;
}
