// Copyright (c) Kiel University and others. SPDX-License-Identifier: EPL-2.0
import 'dart:math' as math;

import 'intermediate_edges.dart' show junctionPoints;
import 'lgraph.dart';
import 'phase.dart';
import 'property.dart';

const hypernode = Property<bool>('hypernode', false);

/// Moves a two-port orthogonal hypernode onto its nearest branch junction
/// and reattaches vertical branches to the upper or lower node border.
class HypernodesProcessor implements ILayoutProcessor {
  @override
  void process(LGraph graph) {
    for (final layer in graph.layers) {
      for (final node in layer.nodes) {
        if (!node.getProperty(hypernode) || node.ports.length > 2) continue;
        if (node.ports.any(
          (p) => p.side == PortSide.north || p.side == PortSide.south,
        )) {
          continue;
        }
        final left = node.ports.where((p) => p.side == PortSide.west).length;
        final right = node.ports.where((p) => p.side == PortSide.east).length;
        _move(graph, node, left <= right);
      }
    }
  }

  void _move(LGraph graph, LNode node, bool right) {
    const limit = 2147483647.0;
    var x = right ? graph.size.x : limit, dx = limit, dy = limit;
    final bends = <LEdge>[];
    for (final port in node.ports) {
      for (final edge in right ? port.outgoingEdges : port.incomingEdges) {
        final points = edge.bendPoints.points;
        if (points.isEmpty) continue;
        final point = right ? points.first : points.last;
        if (right ? point.x < x : point.x > x) {
          dx = (x - point.x).abs();
          dy = limit;
          bends.clear();
          x = point.x;
        }
        if (right ? point.x <= x : point.x >= x) {
          bends.add(edge);
          if (points.length > 1) {
            final adjacent = right ? points[1] : points[points.length - 2];
            dy = math.min(dy, (adjacent.y - point.y).abs());
          }
        }
      }
    }
    if (bends.isEmpty || dx <= node.size.x / 2 || dy <= node.size.y / 2) return;
    LPort branch(PortSide side, double y) {
      final port = LPort(node)..setSide(side);
      port.position.x = node.size.x / 2;
      port.position.y = y;
      node.ports.add(port);
      return port;
    }

    final north = branch(PortSide.north, 0),
        south = branch(PortSide.south, node.size.y);
    for (final edge in bends) {
      final points = edge.bendPoints.points;
      final point = right ? points.removeAt(0) : points.removeLast();
      final next = right
          ? (points.firstOrNull ?? edge.target!.absoluteAnchor)
          : (points.lastOrNull ?? edge.source!.absoluteAnchor);
      final port = next.y >= point.y ? south : north;
      if (right) {
        edge.source = port;
      } else {
        edge.target = port;
      }
      edge
          .getProperty(junctionPoints)
          ?.points
          .removeWhere((p) => p.x == point.x && p.y == point.y);
    }
    node.position.x = x - node.size.x / 2;
  }
}
