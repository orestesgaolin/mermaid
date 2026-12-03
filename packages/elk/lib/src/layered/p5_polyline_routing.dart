// Copyright (c) Kiel University and others.
// SPDX-License-Identifier: EPL-2.0 OR GPL-3.0-or-later
//
// Translated from ELK 0.12.2 PolylineEdgeRouter.java.
part of 'p5_orthogonal_routing.dart';

class PolylineEdgeRouter implements ILayoutProcessor {
  const PolylineEdgeRouter(this.options);

  final ElkLayoutOptions options;

  @override
  void process(LGraph graph) {
    graph.setProperty(routedAsPolyline, true);
    final nodeSpacing = graph.getProperty(nodeNodeBetweenLayersSpacing);
    final edgeSpacing = graph.getProperty(_edgeEdgeProp);
    final slopeSpacing = 0.4 * math.min(1.0, edgeSpacing / nodeSpacing);
    final slopedZone =
        double.tryParse(
          '${options.option('layered.edgeRouting.polyline.slopedEdgeZoneWidth')}',
        ) ??
        2;
    final junctions = <(double, double)>{};
    var x = graph.layers.isEmpty
        ? 0.0
        : slopeSpacing * _westSpan(graph.layers.first);

    for (final (i, layer) in graph.layers.indexed) {
      final external = layer.nodes.every(_externalHorizontal);
      if (external && x > 0) x -= nodeSpacing;
      _placeNodesHorizontally(layer, x);
      final next = i + 1 < graph.layers.length ? graph.layers[i + 1] : null;
      var maxSpan = next == null ? 0.0 : _westSpan(next);
      for (final node in layer.nodes) {
        for (final edge in node.outgoingEdges) {
          final source = edge.source!, target = edge.target!;
          final sy = source.absoluteAnchor.y, ty = target.absoluteAnchor.y;
          final span = (ty - sy).abs();
          if (target.node.layer == layer && !edge.isSelfLoop) {
            final offset = slopeSpacing * span;
            final bx = source.side == PortSide.east
                ? x + layer.size.x + offset
                : x - offset;
            edge.bendPoints.points.insert(0, KVector(bx, (sy + ty) / 2));
            if (source.side == PortSide.west) continue;
          }
          maxSpan = math.max(maxSpan, span);
        }
        if (node.type != NodeType.externalPort) {
          _routeNode(node, x, slopedZone, junctions);
        }
      }
      final gap =
          slopeSpacing * maxSpan +
          (!external && next != null ? nodeSpacing : 0);
      x += layer.size.x + gap;
    }
    graph.size.x = x;
  }

  double _westSpan(Layer layer) {
    var maxSpan = 0.0;
    for (final node in layer.nodes) {
      for (final edge in node.outgoingEdges) {
        final source = edge.source!, target = edge.target!;
        if (source.side == PortSide.west && target.node.layer == layer) {
          maxSpan = math.max(
            maxSpan,
            (source.absoluteAnchor.y - target.absoluteAnchor.y).abs(),
          );
        }
      }
    }
    return maxSpan;
  }

  void _routeNode(
    LNode node,
    double left,
    double zone,
    Set<(double, double)> junctions,
  ) {
    final inLayerDummy =
        node.type == NodeType.longEdge &&
        node.connectedEdges.any((e) => e.isInLayerEdge);
    for (final port in node.ports) {
      final anchor = port.absoluteAnchor;
      if (node.type == NodeType.northSouthPort) {
        anchor.x = port.getProperty(northSouthOriginPort)!.absoluteAnchor.x;
        node.position.x = anchor.x;
      }
      final x = switch (port.side) {
        PortSide.east => left + node.layer!.size.x,
        PortSide.west => left,
        _ => null,
      };
      if (x == null || ((anchor.x - x).abs() <= zone && !inLayerDummy)) {
        continue;
      }
      final y = anchor.y;
      final shared = port.outgoingEdges.length + port.incomingEdges.length > 1;
      for (final edge in port.connectedEdges) {
        final source = edge.source == port;
        final other = source ? edge.target! : edge.source!;
        if ((other.absoluteAnchor.y - y).abs() <= 1 || edge.isSelfLoop) {
          continue;
        }
        final actual = port.absoluteAnchor;
        if (!edge.isInLayerEdge && actual.x == x && actual.y == y) continue;
        if (source) {
          edge.bendPoints.points.insert(0, KVector(x, y));
        } else {
          edge.bendPoints.add(KVector(x, y));
        }
        if (shared && junctions.add((x, y))) {
          final points = edge.getProperty(junctionPoints) ?? KVectorChain();
          points.add(KVector(x, y));
          edge.setProperty(junctionPoints, points);
        }
      }
    }
  }
}
