import '../api/graph.dart';
import '../api/options.dart';
import '../api/result.dart';
import 'core_layouts.dart';
import 'disco.dart';
import '../layered/elk_layered_engine.dart' show layeredLayout;
import 'section_identifiers.dart';
import 'force_stress.dart';
import 'flat_layout.dart' show positionedLabel, straightNodeSection;
import 'rectpacking.dart';
import 'hierarchy_tree.dart';
import 'root_shapes.dart';
import 'spore.dart';
import 'sized_leaf.dart';
import 'tree_layouts.dart';
import 'topdownpacking.dart';
import 'vertiflex.dart';

/// Selects a native layout provider from the graph's ELK algorithm option.
class Elk {
  const Elk();

  /// Positions nodes and routes edges synchronously using the graph's provider.
  /// Throws [UnsupportedError] for an unknown provider.
  ElkResult layout(ElkGraph graph) => assignSectionIdentifiers(
    graph,
    _ProviderLayout(graph)._layout(graph),
    graph.layoutOptions.providerName,
  );
}

class _ProviderLayout {
  _ProviderLayout(this.input);
  final ElkGraph input;

  // ELK counts all outgoing edges of a child, even when the other endpoint
  // is outside this provider's layout scope. Only simple local edges are routed.
  late final _outgoing = _countOutgoing();
  Map<String, int> _countOutgoing() {
    final counts = <String, int>{};
    void visit(List<ElkNode> nodes, List<ElkEdge> edges) {
      for (final edge in edges) {
        for (final id in edge.sources.toSet()) {
          counts[id] = (counts[id] ?? 0) + 1;
        }
      }
      for (final child in nodes) {
        visit(child.children, child.edges);
      }
    }

    visit(input.children, input.edges);
    return counts;
  }

  int _randomEdgeCount(ElkGraph scope) {
    var count = 0;
    for (final node in scope.children) {
      count += _outgoing[node.id] ?? 0;
      for (final port in node.ports) {
        count += _outgoing[port.id] ?? 0;
      }
    }
    return count;
  }

  ElkResult _layout(ElkGraph graph) {
    if (graph.labels.isNotEmpty || graph.ports.isNotEmpty) {
      return layoutRootShapes(graph, _layout, graph.layoutOptions.providerName);
    }
    final o = graph.layoutOptions;
    final id = o.providerName;
    if (o.option('topdownLayout').toString() == 'true') {
      return layoutTopdownHierarchy(graph);
    }
    if (id == 'layered' && !_hasCustomProvider(graph.children)) {
      return layeredLayout(graph);
    }
    if (graph.children.any((n) => n.isCompound)) {
      return _layoutHierarchy(graph);
    }
    final run = switch (id) {
      'fixed' => layoutFixed,
      'box' => layoutBox,
      'random' => (ElkGraph scope) => layoutRandom(
        scope,
        outgoingEdgeCount: identical(scope, input)
            ? null
            : _randomEdgeCount(scope),
      ),
      'force' => layoutForce,
      'stress' => layoutStress,
      'radial' => layoutRadial,
      'vertiflex' => layoutVertiFlex,
      'mrtree' => layoutMrTree,
      'rectpacking' => layoutRectPacking,
      'topdownpacking' => layoutTopdownPacking,
      'disco' => layoutDisco,
      'sporeOverlap' => layoutSporeOverlap,
      'sporeCompaction' => layoutSporeCompaction,
      _ => throw UnsupportedError('Unknown ELK algorithm: ${o.algorithm}'),
    };
    if (graph.children.isEmpty) {
      return ElkResult(
        width: graph.width,
        height: graph.height,
        children: const [],
        edges: const [],
      );
    }
    if (id == 'sporeOverlap' || id == 'sporeCompaction') {
      final underlying = o.option('underlyingLayoutAlgorithm')?.toString();
      if (underlying != null) {
        final raw = {
          for (final entry in o.rawOptions.entries)
            if (!const {
              'underlyingLayoutAlgorithm',
              'elk.underlyingLayoutAlgorithm',
              'org.eclipse.elk.underlyingLayoutAlgorithm',
            }.contains(entry.key))
              entry.key: entry.value,
          'org.eclipse.elk.algorithm': underlying,
        };
        final options = ElkLayoutOptions.fromElkJson(raw).copyWith(
          padding: o.padding,
          spacingNodeNode: o.spacingNodeNode,
          direction: o.direction,
        );
        if (options.providerName == id) {
          throw ArgumentError(
            '$id cannot use itself as the underlying provider',
          );
        }
        final first = _layout(
          ElkGraph(
            id: graph.id,
            width: graph.width,
            height: graph.height,
            children: graph.children,
            edges: graph.edges,
            layoutOptions: options,
            allowMixedHierarchyDirections: graph.allowMixedHierarchyDirections,
            expandLayeredHyperedges: graph.expandLayeredHyperedges,
          ),
        );
        final positions = first.nodesById;
        return run(
          ElkGraph(
            id: graph.id,
            width: first.width,
            height: first.height,
            children: [
              for (final n in graph.children)
                sizedLeaf(
                  n,
                  positions[n.id]!.width,
                  positions[n.id]!.height,
                  x: positions[n.id]!.x,
                  y: positions[n.id]!.y,
                ),
            ],
            edges: graph.edges,
            layoutOptions: o.copyWith(padding: options.resolvedPadding),
          ),
        );
      }
    }
    return run(graph);
  }

  bool _hasCustomProvider(List<ElkNode> nodes) => nodes.any(
    (n) =>
        n.isCompound &&
        ((n.layoutOptions?.providerName ?? 'layered') != 'layered' ||
            _hasCustomProvider(n.children)),
  );

  // ELK runs separately scoped providers from the inside out. Without an
  // explicit provider on the compound node, its contents use layered.
  ElkResult _layoutHierarchy(ElkGraph graph) {
    final owner = <String, String>{};
    final direct = <String>{};
    void index(ElkNode n, String parent) {
      owner[n.id] = parent;
      for (final p in n.ports) {
        owner[p.id] = parent;
      }
      for (final c in n.children) {
        index(c, parent);
      }
    }

    for (final n in graph.children) {
      index(n, n.id);
      direct.add(n.id);
      direct.addAll(n.ports.map((p) => p.id));
    }
    final local = <String, List<ElkEdge>>{};
    final outer = <ElkEdge>[], unplaced = <ElkEdge>[];
    final compoundIds = {
      for (final n in graph.children.where((n) => n.isCompound)) n.id,
    };
    final preservedBoundary = <String, List<ElkEdge>>{};
    final containedNodeEdges = <String, List<ElkEdge>>{};
    // A JSON edge can be declared above or inside its true container. ELK
    // determines that container from endpoints before recursive layout.
    final scopeEdges = List.of(graph.edges);
    for (final n in graph.children.where((n) => n.isCompound)) {
      final boundary = {n.id, for (final p in n.ports) p.id};
      for (final e in n.edges) {
        if ([...e.sources, ...e.targets].any(boundary.contains)) {
          scopeEdges.add(e);
        } else {
          (containedNodeEdges[n.id] ??= []).add(e);
        }
      }
    }
    for (final e in scopeEdges) {
      final endpoints = [...e.sources, ...e.targets];
      if (endpoints.any((id) => !owner.containsKey(id))) {
        throw ArgumentError('Unknown endpoint on edge ${e.id}');
      }
      if (endpoints.every(direct.contains)) {
        outer.add(e);
        continue;
      }
      final parents = endpoints.map((id) => owner[id]!).toSet();
      if (parents.length == 1 && compoundIds.contains(parents.single)) {
        final id = parents.single;
        if (!endpoints.any(direct.contains)) {
          (local[id] ??= []).add(e);
          continue;
        }
        final provider =
            graph.children
                .firstWhere((n) => n.id == id)
                .layoutOptions
                ?.providerName ??
            'layered';
        if (const {'layered', 'vertiflex'}.contains(provider)) {
          throw UnsupportedError(
            'Edge ${e.id} connects the $provider layout container to its child',
          );
        }
        (preservedBoundary[id] ??= []).add(e);
        continue;
      }
      // A separate layered run ignores edges outside its own hierarchy.
      // INCLUDE_CHILDREN forwards those edges to the importer, which rejects
      // endpoints behind a compound laid out by a different algorithm.
      if (graph.layoutOptions.providerName == 'layered' &&
          graph.layoutOptions.resolvedHierarchyHandling ==
              ElkHierarchyHandling.includeChildren) {
        throw UnsupportedError(
          'Edge ${e.id} crosses separately laid-out graphs',
        );
      }
      unplaced.add(e);
    }
    ElkPositionedEdge preserveEdge(ElkEdge e) => ElkPositionedEdge(
      id: e.id,
      sections: e.sections,
      labels: [for (final l in e.labels) positionedLabel(l)],
    );
    bool isSpore(String id) => id == 'sporeOverlap' || id == 'sporeCompaction';
    // The SPOrE importer uses each endpoint's parent-relative rectangle,
    // including endpoints that have already been positioned by a nested run.
    Map<String, ElkPositionedNode> endpointRectangles(
      Iterable<ElkPositionedNode> nodes,
    ) {
      final result = <String, ElkPositionedNode>{};
      void add(ElkPositionedNode n) {
        result[n.id] = n;
        for (final p in n.ports) {
          result[p.id] = n;
        }
        for (final c in n.children) {
          add(c);
        }
      }

      for (final n in nodes) {
        add(n);
      }
      return result;
    }

    ElkPositionedEdge sporeEdge(
      ElkEdge e,
      Map<String, ElkPositionedNode> positions,
    ) => ElkPositionedEdge(
      id: e.id,
      labels: preserveEdge(e).labels,
      sections: [
        straightNodeSection(positions[e.source]!, positions[e.target]!),
      ],
    );
    final disco = HierarchyDiscoLayout(graph.children);
    final trees = HierarchyTreeLayout(graph.children);
    final nested = <String, ElkResult>{};
    final contentAlignments = <String, Object?>{};
    final sized = <ElkNode>[];
    for (final n in graph.children) {
      if (!n.isCompound) {
        sized.add(n);
        continue;
      }
      var options = n.layoutOptions ?? ElkLayoutOptions.fromElkJson({});
      if (options.providerName == 'layered' &&
          options.direction == null &&
          !graph.allowMixedHierarchyDirections) {
        options = options.copyWith(direction: ElkDirection.right);
      }
      final innerGraph = ElkGraph(
        id: n.id,
        children: n.children,
        edges: [...?containedNodeEdges[n.id], ...?local[n.id]],
        width: n.width,
        height: n.height,
        layoutOptions: options,
        allowMixedHierarchyDirections: graph.allowMixedHierarchyDirections,
        expandLayeredHyperedges: graph.expandLayeredHyperedges,
      );
      final inner =
          disco.layout(innerGraph, [
            ...?preservedBoundary[n.id],
            ...unplaced,
          ]) ??
          trees.layout(innerGraph, scopeEdges) ??
          _layout(innerGraph);
      final sporePositions =
          isSpore(options.providerName) && preservedBoundary.containsKey(n.id)
          ? endpointRectangles([
              ElkPositionedNode(
                id: n.id,
                x: n.x ?? 0,
                y: n.y ?? 0,
                width: inner.width,
                height: inner.height,
              ),
              ...inner.children,
            ])
          : null;
      if (sporePositions != null) {
        for (final p in n.ports) {
          sporePositions[p.id] = sporePositions[n.id]!;
        }
      }
      nested[n.id] = preservedBoundary.containsKey(n.id)
          ? ElkResult(
              width: inner.width,
              height: inner.height,
              topdownScaleFactor: inner.topdownScaleFactor,
              children: inner.children,
              edges: [
                ...inner.edges,
                for (final e in preservedBoundary[n.id]!)
                  if (sporePositions == null)
                    disco.edges[e.id] ?? preserveEdge(e)
                  else
                    sporeEdge(e, sporePositions),
              ],
            )
          : inner;
      if (graph.layoutOptions.providerName == 'rectpacking') {
        contentAlignments[n.id] = options.option('contentAlignment');
      }
      sized.add(sizedLeaf(n, inner.width, inner.height));
    }
    final outerGraph = ElkGraph(
      id: graph.id,
      width: graph.width,
      height: graph.height,
      layoutOptions: graph.layoutOptions,
      allowMixedHierarchyDirections: graph.allowMixedHierarchyDirections,
      expandLayeredHyperedges: graph.expandLayeredHyperedges,
      children: sized,
      edges: outer,
    );
    final top =
        disco.layout(outerGraph, unplaced) ??
        trees.layout(outerGraph, scopeEdges) ??
        _layout(outerGraph);
    final sporePositions =
        isSpore(graph.layoutOptions.providerName) && unplaced.isNotEmpty
        ? endpointRectangles([
            ...top.children,
            for (final inner in nested.values) ...inner.children,
          ])
        : null;
    final children = <ElkPositionedNode>[],
        edges = [
          ...top.edges,
          for (final e in unplaced)
            if (sporePositions == null)
              disco.edges[e.id] ?? preserveEdge(e)
            else
              sporeEdge(e, sporePositions),
        ];
    for (final n in top.children) {
      final inner = nested[n.id];
      if (inner == null) {
        children.add(n);
        continue;
      }
      final delta = rectPackingAlignmentOffset(
        contentAlignments[n.id],
        n.width - inner.width,
        n.height - inner.height,
      );
      final alignChildren = delta.x != 0 || delta.y != 0;
      children.add(
        ElkPositionedNode(
          id: n.id,
          x: n.x,
          y: n.y,
          width: n.width,
          height: n.height,
          labels: n.labels,
          ports: n.ports,
          computedLayoutOptions: n.computedLayoutOptions,
          children: alignChildren
              ? [
                  for (final child in inner.children)
                    ElkPositionedNode(
                      id: child.id,
                      x: child.x + delta.x,
                      y: child.y + delta.y,
                      width: child.width,
                      height: child.height,
                      labels: child.labels,
                      ports: child.ports,
                      children: child.children,
                      topdownScaleFactor: child.topdownScaleFactor,
                      computedLayoutOptions: child.computedLayoutOptions,
                    ),
                ]
              : inner.children,
          topdownScaleFactor: inner.topdownScaleFactor,
        ),
      );
      final dx = n.x + delta.x, dy = n.y + delta.y;
      ElkPoint translate(ElkPoint p) => ElkPoint(dx + p.x, dy + p.y);
      for (final e in inner.edges) {
        edges.add(
          ElkPositionedEdge(
            id: e.id,
            sections: [
              for (final s in e.sections)
                ElkEdgeSection(
                  startPoint: translate(s.startPoint),
                  endPoint: translate(s.endPoint),
                  bendPoints: s.bendPoints.map(translate).toList(),
                ),
            ],
            junctionPoints: e.junctionPoints.map(translate).toList(),
            labels: [
              for (final l in e.labels)
                ElkPositionedLabel(
                  text: l.text,
                  x: dx + l.x,
                  y: dy + l.y,
                  width: l.width,
                  height: l.height,
                ),
            ],
          ),
        );
      }
    }
    return ElkResult(
      width: top.width,
      height: top.height,
      children: trees.positions.isEmpty
          ? children
          : children.map(trees.applyPositions).toList(),
      edges: [for (final e in edges) trees.routes[e.id] ?? e],
    );
  }
}
