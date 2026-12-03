import 'dart:math' show Random;

import '../api/graph.dart';
import '../api/options.dart';
import '../api/result.dart';

/// The ELK JSON exporter assigns section IDs in preorder of edge containers.
/// The result keeps its original edge order, independently of ID allocation.
ElkResult assignSectionIdentifiers(
  ElkGraph input,
  ElkResult result,
  String provider,
) {
  if (!result.edges.any((e) => e.sections.isNotEmpty)) return result;
  final output = {for (final e in result.edges) e.id: e};
  final used = <String>{};
  var next = 0;
  for (final (algorithm, edges) in _containerEdges(input, provider)) {
    for (final e in edges) {
      final positioned = output[e.id];
      if (positioned == null || positioned.sections.isEmpty) continue;
      final layered = algorithm == 'layered' && !e.noLayout;
      final sections = <ElkEdgeSection>[];
      for (final (index, s) in positioned.sections.indexed) {
        final original = index < e.sections.length ? e.sections[index] : null;
        final preferred = original?.id ?? 's${next++}';
        var id = preferred;
        // ELK appends a random six-digit suffix on collisions.
        while (!used.add(id)) {
          id =
              '${preferred}_g${Random().nextInt(1000000).toString().padLeft(6, '0')}';
        }
        sections.add(
          ElkEdgeSection(
            id: id,
            incomingShape: layered
                ? (s.incomingShape ?? e.sources.first)
                : original?.incomingShape,
            outgoingShape: layered
                ? (s.outgoingShape ?? e.targets.first)
                : original?.outgoingShape,
            startPoint: s.startPoint,
            endPoint: s.endPoint,
            bendPoints: s.bendPoints,
          ),
        );
      }
      output[e.id] = ElkPositionedEdge(
        id: e.id,
        sections: sections,
        labels: positioned.labels,
        junctionPoints: positioned.junctionPoints,
      );
    }
  }
  return ElkResult(
    width: result.width,
    height: result.height,
    topdownScaleFactor: result.topdownScaleFactor,
    children: result.children,
    labels: result.labels,
    ports: result.ports,
    edges: [for (final e in result.edges) output[e.id]!],
  );
}

/// Containers are visited in declaration order. A self-loop belongs to the
/// node's parent. Other edges belong to their endpoints' common ancestor.
Iterable<(String, List<ElkEdge>)> _containerEdges(
  ElkGraph graph,
  String provider,
) sync* {
  // SPOrE reuses a layered prelayout's sections when it straightens the routes.
  String sectionProvider(String id, ElkLayoutOptions? options) =>
      (id == 'sporeOverlap' || id == 'sporeCompaction') &&
          const {
            'layered',
            'elk.layered',
            'org.eclipse.elk.layered',
          }.contains(options?.option('underlyingLayoutAlgorithm'))
      ? 'layered'
      : id;

  final rootProvider = sectionProvider(provider, graph.layoutOptions);
  if (!graph.children.any((n) => n.isCompound)) {
    yield (rootProvider, graph.edges);
    return;
  }
  final root = _Owner.root();
  final owners = {
    graph.id: root,
    for (final port in graph.ports) port.id: root,
  };
  final containers = [(root, rootProvider)];
  final declared = <ElkEdge>[];
  void index(_Owner scope, List<ElkNode> nodes, List<ElkEdge> edges) {
    declared.addAll(edges);
    for (final node in nodes) {
      final owner = _Owner.child(scope);
      owners[node.id] = owner;
      for (final port in node.ports) {
        owners[port.id] = owner;
      }
      if (node.isCompound) {
        final options = node.layoutOptions;
        containers.add((
          owner,
          sectionProvider(options?.providerName ?? 'layered', options),
        ));
        index(owner, node.children, node.edges);
      }
    }
  }

  index(root, graph.children, graph.edges);
  final grouped = <_Owner, List<ElkEdge>>{};
  for (final edge in declared) {
    _Owner? first, common;
    var sameOwner = true;
    for (final endpoint in [...edge.sources, ...edge.targets]) {
      final owner = owners[endpoint] ?? root;
      first ??= owner;
      if (owner != first) sameOwner = false;
      common = common == null ? owner : _commonAncestor(common, owner);
    }
    if (common == null) continue;
    final scope = sameOwner ? common.parent ?? root : common;
    (grouped[scope] ??= []).add(edge);
  }
  for (final (scope, algorithm) in containers) {
    if (grouped[scope] case final edges?) yield (algorithm, edges);
  }
}

/// Track the actual node ancestry. A child can share the input graph's ID.
class _Owner {
  _Owner.root() : parent = null, depth = 0;
  _Owner.child(_Owner owner) : parent = owner, depth = owner.depth + 1;
  final _Owner? parent;
  final int depth;
}

_Owner _commonAncestor(_Owner left, _Owner right) {
  while (left.depth > right.depth) {
    left = left.parent!;
  }
  while (right.depth > left.depth) {
    right = right.parent!;
  }
  while (left != right) {
    left = left.parent!;
    right = right.parent!;
  }
  return left;
}
