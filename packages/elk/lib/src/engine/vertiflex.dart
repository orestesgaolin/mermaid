// Copyright (c) Kiel University and others. SPDX-License-Identifier: EPL-2.0
import 'dart:math' as math;
import '../api/graph.dart';
import '../api/options.dart';
import '../api/result.dart';
import 'flat_layout.dart';
import 'node_micro_layout.dart';

part 'vertiflex.g.dart';

class _Outline {
  _Outline(this.relativeX, this.absoluteY, this.next);
  final double relativeX, absoluteY;
  _Outline? next;
  bool get isLast => next == null;
}

class _Node {
  _Node(this.input, this._modelOrder, this.margins);
  final ElkNode input;
  final int? _modelOrder;
  int get nodeModelOrder =>
      _modelOrder ??
      (throw UnsupportedError(
        'VertiFlex cannot compare model order outside its container',
      ));
  final children = <_Node>[];
  _Node? parent;
  double x = 0, y = 0;
  double get width => input.width;
  double get height => input.height;
  double? get constraint => double.tryParse(
    '${input.layoutOptions?.option("vertiflex.verticalConstraint")}',
  );
  bool get considerOrder =>
      '${input.layoutOptions?.option("vertiflex.considerNodeModelOrder")}' !=
      'false';
  final ElkPadding margins;
  late _Outline leftOutline, rightOutline;
  double outlineMaxDepth = 0,
      minX = 0,
      maxX = 0,
      minY = 0,
      maxY = 0,
      edgeBendHeight = 0;
}

ElkPadding _margins(ElkNode node) {
  final raw = node.layoutOptions?.option('margins');
  if (raw == null) return const ElkPadding();
  return ElkLayoutOptions.fromElkJson({'padding': raw}).resolvedPadding;
}

void _sort(List<_Node> nodes, bool descending) {
  nodes.sort((a, b) {
    final y = descending ? b.y.compareTo(a.y) : a.y.compareTo(b.y);
    return y == 0 ? a.nodeModelOrder.compareTo(b.nodeModelOrder) : y;
  });
}

/// Layout an acyclic directed tree with optional per-node vertical constraints.
ElkResult layoutVertiFlex(
  ElkGraph graph, {
  List<ElkNode> externalNodes = const [],
  Map<String, ElkPoint>? externalPositions,
}) {
  if (graph.children.isEmpty) {
    return const ElkResult(children: [], edges: [], width: 0, height: 0);
  }
  final options = graph.layoutOptions;
  final spacing = options.spacingNodeNode ?? 20;
  final omitShapes = options.option('omitNodeMicroLayout').toString() == 'true';
  final children = [
    for (final n in graph.children)
      omitShapes ? n : layoutNodeShapes(n, options),
  ];
  final endLabels = edgeEndLabels(graph.edges);
  final labelSpacing =
      double.tryParse('${options.option("spacing.labelNode")}') ?? 5.0;
  final byId = {
    for (final (i, n) in children.indexed)
      n.id: _Node(
        n,
        i,
        omitShapes
            ? _margins(n)
            : nodeShapeMargins(
                n,
                endLabels: endLabels,
                labelSpacing: labelSpacing,
              ),
      ),
  };
  final allNodes = {
    ...byId,
    for (final n in externalNodes) n.id: _Node(n, null, const ElkPadding()),
  };
  final endpoints = {
    ...allNodes,
    for (final n in allNodes.values)
      for (final p in n.input.ports) p.id: n,
  };
  final incoming = <_Node>{}, directIncoming = <_Node>{};
  final outgoing = <_Node, List<ElkEdge>>{}, directEdgesToPort = <_Node>{};
  for (final e in graph.edges) {
    if (e.sources.isEmpty || e.targets.isEmpty) {
      throw ArgumentError('VertiFlex requires an edge source and target');
    }
    for (final id in e.targets) {
      final owner = endpoints[id];
      if (owner == null) throw ArgumentError('Unknown VertiFlex edge endpoint');
      incoming.add(owner);
      if (byId.containsKey(id) && !directIncoming.add(owner)) {
        throw UnsupportedError('VertiFlex expects one parent per child');
      }
    }
    final to = endpoints[e.target]!;
    for (final source in e.sources) {
      final from = endpoints[source];
      if (from == null) throw ArgumentError('Unknown VertiFlex edge endpoint');
      (outgoing[from] ??= []).add(e);
      if (allNodes.containsKey(source)) {
        if (allNodes.containsKey(e.target)) {
          from.children.add(to);
          to.parent = from;
        } else {
          directEdgesToPort.add(from);
        }
      }
    }
  }
  final root = byId.values.where((n) => !incoming.contains(n)).firstOrNull;
  if (root == null || byId.length != children.length) {
    throw UnsupportedError('VertiFlex requires a root');
  }
  final visited = <_Node>{};
  void check(_Node n, double min) {
    if (!visited.add(n)) {
      throw UnsupportedError('VertiFlex expects an acyclic tree');
    }
    if (directEdgesToPort.contains(n)) {
      throw UnsupportedError(
        'VertiFlex placement requires direct node targets',
      );
    }
    final base = n.constraint ?? min;
    final next = base + n.height + math.max(n.margins.bottom, spacing);
    for (final child in n.children) {
      final constrained = child.constraint;
      if (constrained != null && next > constrained + child.margins.top) {
        throw ArgumentError(
          'Vertical constraint for ${child.input.id} is too low for its ancestors',
        );
      }
      check(child, next);
    }
  }

  check(root, 0);
  final reached = <_Node>{}, active = <_Node>{};
  final routedFrom = <ElkEdge, _Node>{};
  void routeReachable(_Node n) {
    if (active.contains(n)) {
      throw UnsupportedError('VertiFlex cannot route cyclic graphs');
    }
    if (!reached.add(n)) return;
    active.add(n);
    for (final e in outgoing[n] ?? const <ElkEdge>[]) {
      routedFrom[e] = n;
      routeReachable(endpoints[e.target]!);
    }
    active.remove(n);
  }

  routeReachable(root);
  final placer = _Placement(
    double.tryParse('${options.option("vertiflex.layerDistance")}') ?? 50,
    spacing,
    '${options.option("vertiflex.considerNodeModelOrder")}' != 'false',
  );
  placer.setYLevels(root, 0);
  final bent = options.option('vertiflex.layoutStrategy') == 'BEND';
  if (bent) {
    placer.recursiveBentlinePlacement(root);
  } else {
    placer.recursiveStraightlinePlacement(root);
  }
  root.x -= placer.findMinimalX(root);
  placer.absoluteTreeCoords(root);
  for (final n in visited) {
    if (!byId.containsKey(n.input.id)) {
      externalPositions?[n.input.id] = ElkPoint(n.x, n.y);
    }
  }
  final geometry = finishFlatLayout(
    ElkGraph(children: children, edges: graph.edges, layoutOptions: options),
    [for (final n in byId.values) ElkPoint(n.x, n.y)],
    normalize: false,
    route: false,
  );
  final padding = options.resolvedPadding;
  double right = 0, bottom = 0;
  for (final n in byId.values) {
    right = math.max(right, n.x + n.width + n.margins.right);
    bottom = math.max(bottom, n.y + n.height + n.margins.bottom);
  }
  return ElkResult(
    width: right + padding.right,
    height: bottom + padding.bottom,
    children: geometry.children,
    edges: [
      for (final e in graph.edges)
        if (routedFrom[e] case final from?)
          _route(e, from, endpoints[e.target]!, bent, spacing)
        else
          ElkPositionedEdge(
            id: e.id,
            sections: e.sections,
            labels: [for (final l in e.labels) positionedLabel(l)],
          ),
    ],
  );
}

ElkPositionedEdge _route(
  ElkEdge edge,
  _Node from,
  _Node to,
  bool bent,
  double spacing,
) {
  final targetX = to.x + to.width / 2;
  return ElkPositionedEdge(
    id: edge.id,
    labels: [for (final label in edge.labels) positionedLabel(label)],
    sections: [
      ElkEdgeSection(
        startPoint: ElkPoint(from.x + from.width / 2, from.y + from.height),
        endPoint: ElkPoint(targetX, to.y),
        bendPoints: [
          if (bent && (to.edgeBendHeight - (to.y - spacing / 2)).abs() > .0001)
            ElkPoint(targetX, to.edgeBendHeight),
        ],
      ),
    ],
  );
}
