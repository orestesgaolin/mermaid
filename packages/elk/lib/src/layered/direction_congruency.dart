// SPDX-License-Identifier: EPL-2.0 OR GPL-3.0-or-later
// ELK GraphTransformer's additional transverse reflection for ROTATION.
import 'dart:math' as math;

import 'interactive_crossing_minimizer.dart' show semiInteractivePosition;
import 'intermediate_edges.dart' show junctionPoints;
import 'intermediate_ports.dart' show portIndex;
import 'lgraph.dart';
import 'property.dart';

const rotateDirection = Property<bool>('rotateDirection', false);
const mirrorCrossAxis = Property<bool>('mirrorCrossAxis', false);

PortSide reflectedSide(PortSide side) => switch (side) {
  PortSide.north => PortSide.south,
  PortSide.south => PortSide.north,
  _ => side,
};

void mirrorCrossAxisGeometry(LGraph graph, {required bool beforeLayout}) {
  final nodes = [
    ...graph.layerlessNodes,
    for (final layer in graph.layers) ...layer.nodes,
  ];
  var axis = graph.size.y == 0
      ? nodes.fold<double>(
          0,
          (h, n) => math.max(h, n.position.y + n.size.y + n.margin.bottom),
        )
      : graph.size.y - graph.offset.y;
  axis -= graph.offset.y;
  final padding = graph.padding.top;
  graph.padding.top = graph.padding.bottom;
  graph.padding.bottom = padding;
  for (final n in nodes) {
    n.position.y = axis - n.size.y - n.position.y;
    final paddingTop = n.padding.top;
    n.padding.top = n.padding.bottom;
    n.padding.bottom = paddingTop;
    if ((beforeLayout ? n.getProperty(semiInteractivePosition) : null)
        case final double y) {
      n.setProperty(semiInteractivePosition, axis - n.size.y - y);
    }
    for (final label in n.labels) {
      label.position.y = n.size.y - label.size.y - label.position.y;
    }
    for (final port in n.ports) {
      port.position.y = n.size.y - port.size.y - port.position.y;
      port.anchor.y = port.size.y - port.anchor.y;
      port.side = reflectedSide(port.side);
      if (beforeLayout && port.hasProperty(portIndex)) {
        port.setProperty(portIndex, -port.getProperty(portIndex)!);
      }
      for (final label in port.labels) {
        label.position.y = port.size.y - label.size.y - label.position.y;
      }
    }
    for (final edge in n.outgoingEdges) {
      for (final point in [
        ...edge.bendPoints.points,
        ...?edge.getProperty(junctionPoints)?.points,
      ]) {
        point.y = axis - point.y;
      }
      for (final label in edge.labels) {
        label.position.y = axis - label.size.y - label.position.y;
      }
    }
  }
}
