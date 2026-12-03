import '../api/graph.dart';
import '../api/options.dart';
import '../api/result.dart';
import 'core_layouts.dart';
import 'disco.dart';
import 'elk_layered.dart';
import 'force_stress.dart';
import 'rectpacking.dart';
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
  ElkResult layout(ElkGraph graph) {
    final o = graph.layoutOptions;
    final id = o.providerName;
    if (o.option('topdownLayout').toString() == 'true') {
      return layoutTopdownHierarchy(graph);
    }
    if (id == 'layered' && !_hasCustomProvider(graph.children)) {
      return const ElkLayered().layout(graph);
    }
    if (graph.children.any((n) => n.isCompound)) {
      return _layoutHierarchy(graph);
    }
    final run = switch (id) {
      'fixed' => layoutFixed,
      'box' => layoutBox,
      'random' => layoutRandom,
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
        final first = layout(
          ElkGraph(
            id: graph.id,
            width: graph.width,
            height: graph.height,
            children: graph.children,
            edges: graph.edges,
            layoutOptions: options,
            allowMixedHierarchyDirections: graph.allowMixedHierarchyDirections,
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
    final outer = <ElkEdge>[];
    for (final e in graph.edges) {
      final endpoints = [...e.sources, ...e.targets];
      if (endpoints.every(direct.contains)) {
        outer.add(e);
      } else {
        final parents = endpoints.map((id) => owner[id]).toSet();
        if (parents.length != 1 ||
            parents.single == null ||
            endpoints.any(direct.contains)) {
          throw UnsupportedError(
            'Edge ${e.id} crosses separately laid-out graphs',
          );
        }
        (local[parents.single!] ??= []).add(e);
      }
    }
    final nested = <String, ElkResult>{};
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
      final inner = layout(
        ElkGraph(
          id: n.id,
          children: n.children,
          edges: [...n.edges, ...?local[n.id]],
          width: n.width,
          height: n.height,
          layoutOptions: options,
          allowMixedHierarchyDirections: graph.allowMixedHierarchyDirections,
        ),
      );
      nested[n.id] = inner;
      sized.add(sizedLeaf(n, inner.width, inner.height));
    }
    final top = layout(
      ElkGraph(
        id: graph.id,
        width: graph.width,
        height: graph.height,
        layoutOptions: graph.layoutOptions,
        allowMixedHierarchyDirections: graph.allowMixedHierarchyDirections,
        children: sized,
        edges: outer,
      ),
    );
    final children = <ElkPositionedNode>[], edges = [...top.edges];
    for (final n in top.children) {
      final inner = nested[n.id];
      if (inner == null) {
        children.add(n);
        continue;
      }
      children.add(
        ElkPositionedNode(
          id: n.id,
          x: n.x,
          y: n.y,
          width: n.width,
          height: n.height,
          labels: n.labels,
          ports: n.ports,
          children: inner.children,
          topdownScaleFactor: inner.topdownScaleFactor,
        ),
      );
      ElkPoint translate(ElkPoint p) => ElkPoint(n.x + p.x, n.y + p.y);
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
                  x: n.x + l.x,
                  y: n.y + l.y,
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
      children: children,
      edges: edges,
    );
  }
}
