// SPDX-License-Identifier: EPL-2.0
// Based on ELK MrTree NodePlacer (Walker) and radial EadesRadial.
import 'dart:collection';
import 'dart:math' as math;

import '../api/graph.dart';
import '../api/input_geometry.dart';
import '../api/options.dart';
import '../api/result.dart';
import 'flat_layout.dart';
import 'node_micro_layout.dart';
import 'sized_leaf.dart';

part 'tree_layouts.g.dart';
part 'radial_phases.dart';
part 'mrtree_graph.dart';
part 'mrtree_phases.dart';

class _Vertex {
  _Vertex(this.node);
  final ElkNode node;
  final children = <_Vertex>[];
  _Vertex? parent, leftSibling, leftNeighbor;
  int level = 0;
  double prelim = 0, modifier = 0, wedge = 0;
  ElkPoint origin = const ElkPoint(0, 0);
}

/// Constructs the rooted, ordered tree used by both placement algorithms.
class _Tree {
  _Tree(ElkGraph graph) {
    for (final node in graph.children) {
      if (byId.containsKey(node.id)) {
        throw ArgumentError('Duplicate node ${node.id}');
      }
      byId[node.id] = _Vertex(node);
    }
    for (final edge in graph.edges) {
      if (edge.sources.length != 1 || edge.targets.length != 1) {
        throw UnsupportedError('Tree layout requires single-endpoint edges');
      }
      final source = byId[edge.sources.single],
          target = byId[edge.targets.single];
      if (source == null || target == null || target.parent != null) {
        throw UnsupportedError(
          'Tree layout requires one incoming edge per non-root node',
        );
      }
      target.parent = source;
      target.leftSibling = source.children.lastOrNull;
      source.children.add(target);
    }
    final roots = byId.values.where((v) => v.parent == null).toList();
    if (roots.length != 1) throw UnsupportedError('Expected one rooted tree');
    root = roots.single;
    _orderMrTree(
      root,
      graph.layoutOptions.option('mrtree.weighting').toString(),
    );
    final queue = [root];
    final previous = <int, _Vertex>{};
    for (var i = 0; i < queue.length; i++) {
      final v = queue[i];
      v.leftNeighbor = previous[v.level];
      previous[v.level] = v;
      for (final child in v.children) {
        child.level = v.level + 1;
        queue.add(child);
      }
    }
    if (queue.length != byId.length) {
      throw UnsupportedError('Tree contains a disconnected cycle');
    }
  }
  // The radial provider starts at the first node without incoming edges.
  // Disconnected nodes retain their input origins. Incoming port endpoints
  // resolve to their owner; outgoing port edges do not participate in the tree.
  _Tree.radial(ElkGraph graph, List<ElkNode> externalNodes) {
    final owners = <String, _Vertex>{};
    for (final n in [...graph.children, ...externalNodes]) {
      final v = _Vertex(n);
      if (!externalNodes.contains(n)) byId[n.id] = v;
      owners[n.id] = v;
      for (final p in n.ports) {
        owners[p.id] = v;
      }
    }
    for (final edge in graph.edges) {
      final src = edge.sources.first, dst = edge.targets.first;
      final a = owners[src], b = owners[dst];
      if (a == null || b == null) {
        throw ArgumentError('Unknown radial endpoint in ${edge.id}');
      }
      b.parent ??= a;
      if (src == a.node.id) {
        a.children.add(b);
        radialTargets[edge] = b;
      }
    }
    root = byId.values.firstWhere(
      (v) => v.parent == null,
      orElse: () => throw UnsupportedError('Radial layout requires a root'),
    );
    final visiting = <_Vertex>{};
    void visit(_Vertex v) {
      if (!visiting.add(v)) {
        throw UnsupportedError('Cycle in rooted radial component');
      }
      if (reachable.add(v)) {
        for (final child in v.children) {
          visit(child);
        }
      }
      visiting.remove(v);
    }

    visit(root);
  }
  final radialTargets = <ElkEdge, _Vertex>{};
  final reachable = <_Vertex>{};
  final byId = <String, _Vertex>{};
  late final _Vertex root;
}

ElkResult layoutRadial(
  ElkGraph graph, {
  List<ElkNode> externalNodes = const [],
}) {
  if (graph.children.isEmpty) return finishFlatLayout(graph, []);
  final opts = graph.layoutOptions;
  final omitShapes = opts.option('omitNodeMicroLayout').toString() == 'true';
  if (!omitShapes) {
    graph = ElkGraph(
      id: graph.id,
      width: graph.width,
      height: graph.height,
      layoutOptions: opts,
      edges: graph.edges,
      children: [for (final n in graph.children) layoutNodeShapes(n, opts)],
    );
  }
  final tree = _Tree.radial(graph, externalNodes);
  final leaves =
      opts.option('radial.wedgeCriteria')?.toString().toUpperCase() ==
      'LEAF_NUMBER';
  var radius = double.tryParse('${opts.option('radial.radius')}') ?? 0;
  var largest = 0.0;
  double measure(_Vertex vertex) {
    final node = vertex.node;
    final diagonal = math.sqrt(
      node.width * node.width + node.height * node.height,
    );
    if (tree.byId.containsKey(node.id)) largest = math.max(largest, diagonal);
    final children = vertex.children.fold<double>(
      0,
      (sum, child) => sum + measure(child),
    );
    return vertex.wedge = leaves
        ? math.max(children, 1)
        : math.max(diagonal, children);
  }

  measure(tree.root);
  if (radius == 0) {
    for (final n in graph.children) {
      largest = math.max(largest, _length(n.width, n.height));
    }
    radius = largest;
  }
  final order = _RadialOrder(tree, opts.option('radial.sorter'));
  final opt = opts.option('radial.optimizationCriteria');
  var angle = 0.0;
  if (opt != null && opt != 'NONE') {
    var best = double.infinity;
    for (var degrees = 0; degrees < 360; degrees++) {
      final offset = degrees * (math.pi / 180);
      _positionNodes(tree.root, order, radius, 0, 0, 2 * math.pi, offset);
      final score = _radialScore(tree.root, opt, order.positions);
      if (score < best) {
        best = score;
        angle = offset;
      }
    }
  }
  _positionNodes(tree.root, order, radius, 0, 0, 2 * math.pi, angle);
  final spacing = opts.spacingNodeNode ?? 20;
  if (radius > 0) {
    _expandRadialLayers(tree.root, spacing);
    final mode = opts.option('radial.compactor');
    if (mode == 'RADIAL_COMPACTION' || mode == 'WEDGE_COMPACTION') {
      order.initialize();
      final step =
          int.tryParse('${opts.option('radial.compactionStepSize')}') ?? 1;
      if (step <= 0) {
        throw ArgumentError('radial.compactionStepSize must be positive');
      }
      _compactRadial(tree.root, mode, spacing, step.toDouble(), order);
    }
  }
  if ('${opts.option('radial.rotate')}' == 'true') {
    _rotateRadial(tree, opts);
  }
  return _finishRadial(graph, tree, order, omitShapes);
}

ElkResult _placeMrTree(ElkGraph graph) {
  if (graph.children.isEmpty) return finishFlatLayout(graph, []);
  final tree = _Tree(graph);
  final opts = graph.layoutOptions;
  final orientation = opts.direction ?? ElkDirection.down;
  final horizontal =
      orientation == ElkDirection.left || orientation == ElkDirection.right;
  final spacing = opts.spacingNodeNode ?? 20;
  double breadth(_Vertex v) => horizontal ? v.node.height : v.node.width;
  final heights = <int, double>{};
  for (final v in tree.byId.values) {
    heights[v.level] = math.max(
      heights[v.level] ?? 0,
      horizontal ? v.node.width : v.node.height,
    );
  }

  _Vertex? leftmost(_Vertex v, int depth) {
    if (depth == 0) return v;
    for (final child in v.children) {
      final found = leftmost(child, depth - 1);
      if (found != null) return found;
    }
    return null;
  }

  void apportion(_Vertex v) {
    for (var depth = 1; ; depth++) {
      final left = leftmost(v, depth);
      final neighbor = left?.leftNeighbor;
      if (left == null || neighbor == null) return;
      var ancestor = neighbor, current = left;
      var delta =
          neighbor.prelim +
          spacing +
          (breadth(neighbor) + breadth(left)) / 2 -
          left.prelim;
      for (var i = 0; i < depth; i++) {
        ancestor = ancestor.parent!;
        current = current.parent!;
        delta += ancestor.modifier - current.modifier;
      }
      if (delta <= 0) continue;
      final siblings = <_Vertex>[];
      _Vertex? next = v;
      while (next != null && next != ancestor) {
        siblings.add(next);
        next = next.leftSibling;
      }
      if (next == null) return;
      final portion = delta / siblings.length;
      for (final sibling in siblings) {
        sibling.prelim += delta;
        sibling.modifier += delta;
        delta -= portion;
      }
    }
  }

  void secondWalk(_Vertex v, double levelStart, double modifier) {
    final cross = (v.prelim + modifier + 0.5).floorToDouble();
    var along = (levelStart + heights[v.level]! / 2 + 0.5).floorToDouble();
    if (orientation == ElkDirection.up || orientation == ElkDirection.left) {
      along = -along;
    }
    v.origin = ElkPoint(
      (horizontal ? along : cross) - v.node.width / 2,
      (horizontal ? cross : along) - v.node.height / 2,
    );
    for (final child in v.children) {
      secondWalk(
        child,
        levelStart + heights[v.level]! + spacing,
        modifier + v.modifier,
      );
    }
  }

  _firstWalk(
    tree.root,
    spacing,
    (left, right) => (breadth(left) + breadth(right)) / 2,
    apportion,
  );
  secondWalk(tree.root, -heights[0]! / 2, 0);
  if (opts.option('mrtree.compaction').toString() == 'true') {
    _compactMrTree(
      tree,
      orientation,
      spacing,
      (opts.option('mrtree.edgeRoutingMode') ?? 'AVOID_OVERLAP') ==
          'AVOID_OVERLAP',
    );
  }
  return _mrResult(graph, tree, orientation);
}

ElkResult _mrResult(ElkGraph graph, _Tree tree, ElkDirection dir) {
  final vertices = tree.byId.values;
  final rootPadding =
      graph.layoutOptions.padding ??
      const ElkPadding(left: 20, right: 20, top: 20, bottom: 20);
  final dx =
      rootPadding.left - vertices.map((v) => v.origin.x).reduce(math.min);
  final dy = rootPadding.top - vertices.map((v) => v.origin.y).reduce(math.min);
  final children = <ElkPositionedNode>[];
  for (final v in vertices) {
    final n = v.node;
    children.add(
      ElkPositionedNode(
        id: n.id,
        x: v.origin.x + dx,
        y: v.origin.y + dy,
        width: n.width,
        height: n.height,
      ),
    );
  }
  return ElkResult(
    children: children,
    edges: const [],
    width:
        children.map((n) => n.x + n.width / 2).reduce(math.max) -
        children.map((n) => n.x - n.width / 2).reduce(math.min) +
        rootPadding.left +
        rootPadding.right,
    height:
        children.map((n) => n.y + n.height / 2).reduce(math.max) -
        children.map((n) => n.y - n.height / 2).reduce(math.min) +
        rootPadding.top +
        rootPadding.bottom,
  );
}
