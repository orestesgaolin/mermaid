// SPDX-License-Identifier: EPL-2.0 OR GPL-3.0-or-later
// Adapted from ELK's CommentPreprocessor, CommentNodeMarginCalculator and
// CommentPostprocessor.
import 'dart:math' as math;

import 'cycle_edge_reversal.dart';
import 'intermediate_ports.dart' show portConstraints, portDummy;
import 'lgraph.dart';
import 'phase.dart';
import 'property.dart';

const commentBox = Property<bool>('commentBox', false);
const commentCommentSpacing = Property<double>('commentCommentSpacing', 10);
const commentNodeSpacing = Property<double>('commentNodeSpacing', 10);
const _attached = Property<_Comments?>('attachedComments');

class _Connection {
  _Connection(
    this.box,
    this.edge,
    this.boxPort,
    this.hostPort,
    this.boxIsSource,
  );
  final LNode box;
  final LEdge edge;
  final LPort boxPort, hostPort;
  final bool boxIsSource;
}

class _Comments {
  final above = <_Connection>[], below = <_Connection>[];
}

class CommentPreprocessor implements ILayoutProcessor {
  @override
  void process(LGraph graph) {
    for (final box in List.of(graph.layerlessNodes)) {
      if (!box.getProperty(commentBox)) continue;
      final edges = box.connectedEdges.toList();
      if (edges.length == 1) {
        final e = edges.single;
        final boxIsSource = e.source!.node == box;
        final port = (boxIsSource ? e.target : e.source)!;
        final host = port.node;
        if (port.degree == 1 && !host.getProperty(commentBox)) {
          final comments = host.getProperty(_attached) ?? _Comments();
          host.setProperty(_attached, comments);
          final boxPort = (boxIsSource ? e.source : e.target)!;
          port.setSide(port.side);
          boxPort.setSide(boxPort.side);
          _side(
            host,
            comments,
          ).add(_Connection(box, e, boxPort, port, boxIsSource));
          if (boxIsSource) {
            e.target = null;
            final dummy = port.getProperty(portDummy);
            if (dummy?.layer case final layer?) {
              layer.nodes.remove(dummy);
              if (layer.nodes.isEmpty) graph.layers.remove(layer);
            }
          } else {
            e.source = null;
          }
          e.bendPoints.clear();
          host.ports.remove(port);
          graph.layerlessNodes.remove(box);
          continue;
        }
      }
      final reverse = [
        for (final p in box.ports) ...[
          for (final e in p.outgoingEdges)
            if (e.target!.outgoingEdges.isNotEmpty) e,
          for (final e in p.incomingEdges)
            if (e.source!.incomingEdges.isNotEmpty) e,
        ],
      ];
      for (final e in reverse) {
        reverseCycleEdge(graph, e);
      }
    }
  }

  List<_Connection> _side(LNode host, _Comments comments) {
    if (host.getProperty(portConstraints).isSideFixed) {
      for (final port in host.ports) {
        for (final edge in port.connectedEdges) {
          final other = port == edge.source ? edge.target : edge.source;
          if (other == null || other.node.getProperty(commentBox)) continue;
          if (port.side == PortSide.north) return comments.below;
          if (port.side == PortSide.south) return comments.above;
        }
      }
    }
    final preferAbove =
        host.labels.isEmpty ||
        host.labels.fold<double>(
                  0,
                  (sum, l) => sum + l.position.y + l.size.y / 2,
                ) /
                host.labels.length >=
            host.size.y / 2;
    final preferred = preferAbove ? comments.above : comments.below;
    final other = preferAbove ? comments.below : comments.above;
    return preferred.length <= other.length ? preferred : other;
  }
}

double _width(List<_Connection> boxes, double gap) => boxes.fold<double>(
  (boxes.length - 1) * gap,
  (sum, conn) => sum + conn.box.size.x,
);
double _height(List<_Connection> boxes) =>
    boxes.fold<double>(0, (h, conn) => math.max(h, conn.box.size.y));

class CommentNodeMarginCalculator implements ILayoutProcessor {
  @override
  void process(LGraph graph) {
    for (final layer in graph.layers) {
      for (final host in layer.nodes) {
        final comments = host.getProperty(_attached);
        if (comments == null) continue;
        for (final (boxes, above) in [
          (comments.above, true),
          (comments.below, false),
        ]) {
          if (boxes.isEmpty) continue;
          final margin = host.margin;
          final h = _height(boxes) + host.getProperty(commentNodeSpacing);
          if (above) {
            margin.top += h;
          } else {
            margin.bottom += h;
          }
          final extra =
              (_width(boxes, host.getProperty(commentCommentSpacing)) -
                  host.size.x) /
              2;
          margin.left = math.max(margin.left, extra);
          margin.right = math.max(margin.right, extra);
        }
      }
    }
  }
}

class CommentPostprocessor implements ILayoutProcessor {
  @override
  void process(LGraph graph) {
    for (final layer in graph.layers) {
      final restored = <LNode>[];
      for (final host in layer.nodes) {
        final comments = host.getProperty(_attached);
        if (comments == null) continue;
        for (final (boxes, above) in [
          (comments.above, true),
          (comments.below, false),
        ]) {
          if (boxes.isEmpty) continue;
          final gap = host.getProperty(commentCommentSpacing);
          var x = host.position.x + (host.size.x - _width(boxes, gap)) / 2;
          final y = above
              ? host.position.y - host.margin.top + _height(boxes)
              : host.position.y +
                    host.size.y +
                    host.margin.bottom -
                    _height(boxes);
          final increment = host.size.x / (boxes.length + 1);
          var anchorX = increment;
          for (final conn in boxes) {
            final box = conn.box, opposite = conn.hostPort, p = conn.boxPort;
            box.position
              ..x = x
              ..y = above ? y - box.size.y : y;
            box.layer = layer;
            restored.add(box);
            if (conn.boxIsSource) {
              conn.edge.target = opposite;
            } else {
              conn.edge.source = opposite;
            }
            p.position
              ..x = box.size.x / 2 - p.anchor.x
              ..y = above ? box.size.y : 0;
            opposite.position
              ..x = anchorX - opposite.anchor.x
              ..y = above ? 0 : host.size.y;
            host.ports.add(opposite);
            x += box.size.x + gap;
            anchorX += increment;
          }
        }
      }
      layer.nodes.addAll(restored);
    }
  }
}
