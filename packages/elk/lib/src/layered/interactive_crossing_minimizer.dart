// SPDX-License-Identifier: EPL-2.0 OR GPL-3.0-or-later
// Adapted from ELK's InteractiveCrossingMinimizer and SemiInteractiveCrossMinProcessor.
import 'generated/forster_constraint_resolver.dart';
import 'generated/port_ranks.dart';
import 'intermediate_edges.dart';
import 'lgraph.dart';
import 'port_distribution.dart';
import 'phase.dart';
import 'property.dart';

const semiInteractivePosition = Property<double?>('semiInteractivePosition');
const originalDummyPosition = Property<double?>('originalDummyPosition');
const originalSection = Property<List<KVector>?>('originalSection');

class SemiInteractiveCrossMinProcessor implements ILayoutProcessor {
  @override
  void process(LGraph graph) {
    for (final layer in graph.layers) {
      final positioned = <LNode>[];
      for (final node in layer.nodes) {
        if (node.type == NodeType.normal &&
            node.hasProperty(semiInteractivePosition)) {
          node.id = positioned.length;
          positioned.add(node);
        }
      }
      if (positioned.isEmpty) continue;
      graph.setProperty(betweenNonDummyNodes, true);
      positioned.sort((a, b) {
        final result = a
            .getProperty(semiInteractivePosition)!
            .compareTo(b.getProperty(semiInteractivePosition)!);
        return result == 0 ? a.id.compareTo(b.id) : result;
      });
      for (var i = 1; i < positioned.length; i++) {
        final previous = positioned[i - 1];
        previous.setProperty(inLayerSuccessors, [
          ...?previous.getProperty(inLayerSuccessors),
          positioned[i],
        ]);
      }
    }
  }
}

void sortByInteractivePosition(LGraph graph, {required bool center}) {
  final order = [for (final layer in graph.layers) List<LNode>.of(layer.nodes)];
  var ports = 0;
  for (final (i, layer) in graph.layers.indexed) {
    layer.id = i;
    for (final (index, node) in layer.nodes.indexed) {
      node.id = index;
      for (final port in node.ports) {
        port.id = ports++;
      }
    }
  }
  final distributor = PortDistributor(
    PortRanker(List.filled(ports, 0), nodeRelative: true),
    order,
  );
  for (final layer in graph.layers) {
    final positioned = layer.nodes.where((n) => n.position.x > 0);
    final x = positioned.isEmpty
        ? 0.0
        : positioned.fold<double>(
                0,
                (sum, n) => sum + n.position.x + n.size.x / 2,
              ) /
              positioned.length;
    final positions = <double>[];
    for (final node in layer.nodes) {
      final y = _position(node, x, center);
      positions.add(y);
      if (node.type == NodeType.longEdge) {
        node.setProperty(originalDummyPosition, y);
      }
    }
    layer.nodes.sort((a, b) {
      final delta = positions[a.id].compareTo(positions[b.id]);
      if (delta != 0) return delta;
      if (a.getProperty(inLayerSuccessors)?.contains(b) ?? false) return -1;
      if (b.getProperty(inLayerSuccessors)?.contains(a) ?? false) return 1;
      return a.id.compareTo(b.id);
    });
    distributor.distributePortsWhileSweeping(order, layer.id, true);
  }
}

double _position(LNode node, double x, bool center) {
  if (node.type == NodeType.longEdge) {
    final source = node.getProperty(longEdgeSource)?.absoluteAnchor;
    final target = node.getProperty(longEdgeTarget)?.absoluteAnchor;
    if (source != null && x <= source.x) return source.y;
    if (target != null && target.x <= x) return target.y;
    final edge = node.getProperty(longEdgeOrigin);
    final bends = edge?.getProperty(originalSection) ?? const <KVector>[];
    final points = [
      ?source,
      ...(edge?.reversed == true ? bends.reversed : bends),
      ?target,
    ];
    if (points.length >= 2) {
      var index = 1;
      while (index < points.length - 1 && points[index].x < x) {
        index++;
      }
      final a = points[index - 1], b = points[index];
      return a.y + (x - a.x) / (b.x - a.x) * (b.y - a.y);
    }
  } else if (node.type == NodeType.northSouthPort) {
    final port = node.ports.first.getProperty(northSouthOriginPort);
    if (port?.side == PortSide.north) return port!.node.position.y;
    if (port?.side == PortSide.south) {
      return port!.node.position.y + port.node.size.y;
    }
  }
  return node.position.y + (center ? node.size.y / 2 : 0);
}
