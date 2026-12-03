// SPDX-License-Identifier: EPL-2.0
// Based on ELK MrTree NodePlacer (Walker) and radial EadesRadial.
import 'dart:math' as math;

import '../api/graph.dart';
import '../api/options.dart';
import '../api/result.dart';
import 'flat_layout.dart';

part 'tree_layouts.g.dart';
part 'mrtree_graph.dart';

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
  final byId = <String, _Vertex>{};
  late final _Vertex root;
}

ElkResult layoutRadial(ElkGraph graph) {
  if (graph.children.isEmpty) return finishFlatLayout(graph, []);
  final tree = _Tree(graph);
  final opts = graph.layoutOptions;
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
    largest = math.max(largest, diagonal);
    final children = vertex.children.fold<double>(
      0,
      (sum, child) => sum + measure(child),
    );
    return vertex.wedge = leaves
        ? math.max(children, 1)
        : math.max(diagonal, children);
  }

  measure(tree.root);
  if (radius == 0) radius = largest;
  _positionNodes(tree.root, radius, 0, 0, 2 * math.pi, 0);
  if (radius > 0) _expandRadialLayers(tree.root, opts.spacingNodeNode ?? 20);
  return finishFlatLayout(graph, [for (final v in tree.byId.values) v.origin]);
}

/// ELK RadiusExtensionOverlapRemoval expands adjacent rectangles in ring order
/// and propagates the current ring's displacement to the following ring.
void _expandRadialLayers(_Vertex root, double spacing) {
  void move(_Vertex vertex, double distance) {
    final x = vertex.origin.x + vertex.node.width / 2;
    final y = vertex.origin.y + vertex.node.height / 2;
    final length = math.sqrt(x * x + y * y);
    if (length > 0) {
      vertex.origin = ElkPoint(
        vertex.origin.x + distance * x / length,
        vertex.origin.y + distance * y / length,
      );
    }
  }

  bool overlaps(_Vertex a, _Vertex b) {
    final x = b.origin.x - a.origin.x, y = b.origin.y - a.origin.y;
    return x != 0 &&
        y != 0 &&
        x > -b.node.width - spacing &&
        x < a.node.width + spacing &&
        y > -b.node.height - spacing &&
        y < a.node.height + spacing;
  }

  var ring = root.children;
  while (ring.isNotEmpty) {
    var distance = 0.0;
    while (ring.length > 1 &&
        ring.indexed.any(
          (item) => overlaps(item.$2, ring[(item.$1 + 1) % ring.length]),
        )) {
      for (final v in ring) {
        move(v, 1);
      }
      distance++;
    }
    ring = [for (final vertex in ring) ...vertex.children];
    for (final v in ring) {
      move(v, distance);
    }
  }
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
        labels: [
          for (final label in n.labels)
            ElkPositionedLabel(
              text: label.text,
              x: 0,
              y: 0,
              width: label.width,
              height: label.height,
            ),
        ],
      ),
    );
  }
  final byId = {for (final n in children) n.id: n};
  final edges = <ElkPositionedEdge>[];
  final clearance =
      double.tryParse(
        '${graph.layoutOptions.option('mrtree.edgeEndTextureLength')}',
      ) ??
      7;
  final gap = graph.layoutOptions.spacingEdgeNode ?? 3;
  for (final e in graph.edges) {
    final parent = tree.byId[e.sources.single]!,
        child = tree.byId[e.targets.single]!;
    final from = byId[parent.node.id]!, to = byId[child.node.id]!;
    final fraction =
        (1 + parent.children.indexOf(child)) / (1 + parent.children.length);
    final (start, bend, end) = switch (dir) {
      ElkDirection.down => (
        ElkPoint(from.x + fraction * from.width, from.y + from.height),
        ElkPoint(0, gap),
        ElkPoint(to.x + to.width / 2, to.y),
      ),
      ElkDirection.up => (
        ElkPoint(from.x + fraction * from.width, from.y),
        ElkPoint(0, -gap),
        ElkPoint(to.x + to.width / 2, to.y + to.height),
      ),
      ElkDirection.right => (
        ElkPoint(from.x + from.width, from.y + fraction * from.height),
        ElkPoint(gap, 0),
        ElkPoint(to.x, to.y + to.height / 2),
      ),
      ElkDirection.left => (
        ElkPoint(from.x, from.y + fraction * from.height),
        ElkPoint(-gap, 0),
        ElkPoint(to.x + to.width, to.y + to.height / 2),
      ),
    };
    final firstBend = ElkPoint(start.x + bend.x, start.y + bend.y);
    final horizontal = dir == ElkDirection.left || dir == ElkDirection.right;
    final vx = to.x + to.width / 2 - firstBend.x;
    final vy = to.y + to.height / 2 - firstBend.y;
    final cross = horizontal ? vy : vx;
    final along = horizontal ? vx : vy;
    final steep = cross.abs() * 40 > along.abs() * 50;
    final endShift = -cross.sign * clearance / 2;
    final approach =
        (dir == ElkDirection.left || dir == ElkDirection.up ? 1 : -1) *
        clearance /
        5.3;
    edges.add(
      ElkPositionedEdge(
        id: e.id,
        sections: [
          ElkEdgeSection(
            startPoint: start,
            endPoint: end,
            bendPoints: [
              firstBend,
              if (clearance > 0 && steep)
                ElkPoint(
                  end.x + (horizontal ? approach : endShift),
                  end.y + (horizontal ? endShift : approach),
                ),
            ],
          ),
        ],
      ),
    );
  }
  return ElkResult(
    children: children,
    edges: edges,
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
