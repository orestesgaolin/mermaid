import 'dart:math' show Random;

import '../api/graph.dart';
import '../api/result.dart';

/// The ELK JSON exporter assigns section IDs in preorder of edge containers.
/// The result keeps its original edge order, independently of ID allocation.
ElkResult assignSectionIdentifiers(
  ElkGraph input,
  ElkResult result,
  String provider,
) {
  if (!result.edges.any((e) => e.sections.isNotEmpty)) return result;
  final inputEdges = <ElkEdge>[],
      parents = <String, String>{},
      owners = <String, String>{input.id: input.id};
  final containers = <String, String>{input.id: provider};
  void index(String id, List<ElkNode> nodes, List<ElkEdge> edges) {
    inputEdges.addAll(edges);
    for (final n in nodes) {
      parents[n.id] = id;
      owners[n.id] = n.id;
      for (final p in n.ports) {
        owners[p.id] = n.id;
      }
      if (n.isCompound) {
        containers[n.id] = n.layoutOptions?.providerName ?? 'layered';
        index(n.id, n.children, n.edges);
      }
    }
  }

  for (final p in input.ports) {
    owners[p.id] = input.id;
  }
  index(input.id, input.children, input.edges);
  final grouped = <String, List<ElkEdge>>{};
  for (final e in inputEdges) {
    final ids = {
      for (final id in [...e.sources, ...e.targets]) owners[id] ?? input.id,
    };
    if (ids.isEmpty) continue;
    var common = ids.first;
    if (ids.length == 1) {
      common = parents[common] ?? input.id;
    } else {
      for (final id in ids.skip(1)) {
        final ancestors = <String>{};
        for (String? cursor = common; cursor != null; cursor = parents[cursor]) {
          ancestors.add(cursor);
        }
        var cursor = id;
        while (!ancestors.contains(cursor)) {
          cursor = parents[cursor] ?? input.id;
        }
        common = cursor;
      }
    }
    (grouped[common] ??= []).add(e);
  }
  final output = {for (final e in result.edges) e.id: e};
  final used = <String>{};
  var next = 0;
  for (final container in containers.entries) {
    for (final e in grouped[container.key] ?? const <ElkEdge>[]) {
      final positioned = output[e.id];
      if (positioned == null || positioned.sections.isEmpty) continue;
      final layered = container.value == 'layered' && !e.noLayout;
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
            incomingShape: layered ? e.sources.first : original?.incomingShape,
            outgoingShape: layered ? e.targets.first : original?.outgoingShape,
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
