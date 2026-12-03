// Copyright (c) Kiel University and others. SPDX-License-Identifier: EPL-2.0
import 'dart:math' as math;
import '../api/graph.dart';
import '../api/options.dart';
import '../api/result.dart';
import 'flat_layout.dart';

part 'vertiflex.g.dart';

class _Outline {
  _Outline(this.relativeX, this.absoluteY, this.next);
  final double relativeX, absoluteY;
  _Outline? next;
  bool get isLast => next == null;
}

class _Node {
  _Node(this.input, this.nodeModelOrder);
  final ElkNode input;
  final int nodeModelOrder;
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
  late final ElkPadding margins = _margins(input);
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
ElkResult layoutVertiFlex(ElkGraph graph) {
  if (graph.children.isEmpty) {
    return const ElkResult(children: [], edges: [], width: 0, height: 0);
  }
  final options = graph.layoutOptions;
  final spacing = options.spacingNodeNode ?? 20;
  final byId = {for (final (i, n) in graph.children.indexed) n.id: _Node(n, i)};
  for (final edge in graph.edges) {
    if (edge.sources.length != 1 || edge.targets.length != 1) {
      throw UnsupportedError(
        'VertiFlex expects one source and one target per edge',
      );
    }
    final from = byId[edge.sources.single], to = byId[edge.targets.single];
    if (from == null || to == null || to.parent != null) {
      throw UnsupportedError(
        'VertiFlex expects node endpoints and one parent per child',
      );
    }
    from.children.add(to);
    to.parent = from;
  }
  final roots = byId.values.where((n) => n.parent == null).toList();
  if (roots.length != 1 || byId.length != graph.children.length) {
    throw UnsupportedError('VertiFlex expects a single rooted tree');
  }
  final root = roots.single;
  var count = 0;
  void check(_Node n, double min) {
    count++;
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
  if (count != byId.length) {
    throw UnsupportedError('VertiFlex expects an acyclic tree');
  }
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
  final geometry = finishFlatLayout(
    graph,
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
        _route(
          e,
          byId[e.sources.single]!,
          byId[e.targets.single]!,
          bent,
          spacing,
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
