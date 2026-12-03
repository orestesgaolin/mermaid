import '../api/graph.dart';
import '../api/result.dart';
import 'tree_layouts.dart';
import 'vertiflex.dart';

/// Native tree providers follow incident edges on nodes even when those edges
/// are owned by another container. Only local children determine the bounds.
class HierarchyTreeLayout {
  HierarchyTreeLayout(List<ElkNode> roots) {
    void index(ElkNode n) {
      owners[n.id] = n;
      for (final p in n.ports) {
        owners[p.id] = n;
      }
      for (final c in n.children) {
        index(c);
      }
    }

    for (final n in roots) {
      index(n);
    }
  }

  final owners = <String, ElkNode>{};
  final positions = <String, ElkPoint>{};
  final routes = <String, ElkPositionedEdge>{};

  ElkResult? layout(ElkGraph input, List<ElkEdge> candidates) {
    final provider = input.layoutOptions.providerName;
    if (provider != 'radial' && provider != 'vertiflex') return null;
    final direct = {for (final n in input.children) n.id};
    final external = <ElkNode>{}, boundaryEdges = <ElkEdge>[];
    for (final e in candidates) {
      final a = owners[e.source], b = owners[e.target];
      if (a == null ||
          b == null ||
          direct.contains(a.id) == direct.contains(b.id)) {
        continue;
      }
      // RadialUtil excludes outgoing edges to the node's own children.
      if (provider == 'radial' &&
          direct.contains(a.id) &&
          a.children.contains(b)) {
        continue;
      }
      external.add(direct.contains(a.id) ? b : a);
      boundaryEdges.add(e);
    }
    if (boundaryEdges.isEmpty) return null;
    final allEdges = {...input.edges, ...boundaryEdges};
    // JSON import registers enclosing edges before locally declared edges.
    // Successor order determines which angular sector a radial child gets.
    final ordered = {
      for (final e in candidates)
        if (allEdges.contains(e)) e,
      ...input.edges,
    };
    final graph = ElkGraph(
      id: input.id,
      width: input.width,
      height: input.height,
      children: input.children,
      edges: ordered.toList(),
      layoutOptions: input.layoutOptions,
    );
    final layout = provider == 'radial'
        ? layoutRadial(graph, externalNodes: external.toList())
        : layoutVertiFlex(
            graph,
            externalNodes: external.toList(),
            externalPositions: positions,
          );
    final boundaryIds = {for (final e in boundaryEdges) e.id};
    for (final e in layout.edges) {
      if (provider == 'vertiflex' &&
          boundaryIds.contains(e.id) &&
          e.sections.isNotEmpty) {
        routes[e.id] = e;
      }
    }
    return ElkResult(
      children: layout.children,
      width: layout.width,
      height: layout.height,
      edges: [
        for (final e in layout.edges)
          if (!boundaryIds.contains(e.id)) e,
      ],
    );
  }

  ElkPositionedNode applyPositions(ElkPositionedNode n) {
    final pos = positions[n.id];
    return ElkPositionedNode(
      id: n.id,
      x: pos?.x ?? n.x,
      y: pos?.y ?? n.y,
      width: n.width,
      height: n.height,
      labels: n.labels,
      ports: n.ports,
      computedLayoutOptions: n.computedLayoutOptions,
      topdownScaleFactor: n.topdownScaleFactor,
      children: n.children.map(applyPositions).toList(),
    );
  }
}
