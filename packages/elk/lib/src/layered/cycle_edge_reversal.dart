import '../api/graph.dart';
import 'intermediate_labels.dart' show labelPlacement;
import 'intermediate_ports.dart' show reversedProperty;
import 'lgraph.dart';
import 'property.dart';

const cycleInputCollect = Property<bool>('inputCollect', false);
const cycleOutputCollect = Property<bool>('outputCollect', false);

// Mirrors LEdge.reverse and LGraphUtil.provideCollectorPort in ELK 0.12.2.
void reverseCycleEdge(LGraph graph, LEdge edge, {bool adaptPorts = true}) {
  final oldSource = edge.source!;
  final oldTarget = edge.target!;
  edge.source = null;
  edge.target = null;
  edge.source = adaptPorts && oldTarget.getProperty(cycleInputCollect)
      ? provideCycleCollector(oldTarget.node, PortSide.east, output: true)
      : oldTarget;
  edge.target = adaptPorts && oldSource.getProperty(cycleOutputCollect)
      ? provideCycleCollector(oldSource.node, PortSide.west, output: false)
      : oldSource;
  for (final label in edge.labels) {
    switch (label.getProperty(labelPlacement)) {
      case ElkEdgeLabelPlacement.tail:
        label.setProperty(labelPlacement, ElkEdgeLabelPlacement.head);
      case ElkEdgeLabelPlacement.head:
        label.setProperty(labelPlacement, ElkEdgeLabelPlacement.tail);
      case ElkEdgeLabelPlacement.center:
        break;
    }
  }
  edge.reversed = !edge.reversed;
  edge.setProperty(reversedProperty, edge.reversed);
  final points = edge.bendPoints.points;
  for (var i = 0, j = points.length - 1; i < j; i++, j--) {
    final point = points[i];
    points[i] = points[j];
    points[j] = point;
  }
}

LPort provideCycleCollector(LNode node, PortSide side, {required bool output}) {
  final property = output ? cycleOutputCollect : cycleInputCollect;
  for (final port in node.ports) {
    if (port.getProperty(property)) return port;
  }
  final port = LPort(node)..side = side;
  port.setProperty(property, true);
  final (x, y) = switch (side) {
    PortSide.east => (node.size.x, node.size.y / 2),
    PortSide.west => (0.0, node.size.y / 2),
    PortSide.north => (node.size.x / 2, 0.0),
    PortSide.south => (node.size.x / 2, node.size.y),
    PortSide.undefined => (0.0, 0.0),
  };
  port.position.x = x;
  port.position.y = y;
  node.ports.add(port);
  return port;
}
