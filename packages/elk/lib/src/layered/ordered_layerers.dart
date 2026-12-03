// Copyright (c) Kiel University and others.
// SPDX-License-Identifier: EPL-2.0 OR GPL-3.0-or-later
//
// Translated from ELK 0.12.2 InteractiveLayerer, BreadthFirstModelOrderLayerer
// and DepthFirstModelOrderLayerer.
import 'dart:math' as math;

import 'lgraph.dart';
import 'p3_layer_sweep_crossing_minimizer.dart' show modelOrder;
import 'phase.dart';

void _assign(LNode node, Layer layer) {
  node.layer?.nodes.remove(node);
  node.layer = layer;
  layer.nodes.add(node);
}

Layer _ensure(LGraph graph, int index) {
  while (graph.layers.length <= index) {
    graph.layers.add(Layer(graph)..id = graph.layers.length);
  }
  return graph.layers[index];
}

class _Span {
  _Span(this.start, this.end, LNode node) : nodes = [node];
  double start, end;
  final List<LNode> nodes;
}

class InteractiveLayerer implements ILayoutProcessor {
  @override
  void process(LGraph graph) {
    final spans = <_Span>[];
    for (final node in graph.layerlessNodes) {
      final left = node.position.x;
      final right = left + math.max(1.0, node.size.x);
      var index = 0;
      while (index < spans.length && spans[index].end <= left) {
        index++;
      }
      if (index == spans.length || spans[index].start >= right) {
        spans.insert(index, _Span(left, right, node));
      } else {
        final span = spans[index];
        span.nodes.add(node);
        span.start = math.min(left, span.start);
        span.end = math.max(right, span.end);
        while (index + 1 < spans.length && spans[index + 1].start < right) {
          final next = spans.removeAt(index + 1);
          span.nodes.addAll(next.nodes);
          span.end = math.max(span.end, next.end);
        }
      }
    }
    for (final (index, span) in spans.indexed) {
      final layer = _ensure(graph, index);
      for (final node in span.nodes) {
        _assign(node, layer);
        node.id = 0;
      }
    }
    for (final node in graph.layerlessNodes) {
      if (node.id != 0) continue;
      final pending = {node};
      while (pending.isNotEmpty) {
        final source = pending.first;
        pending.remove(source);
        source.id = 1;
        for (final edge in source.outgoingEdges) {
          final next = edge.target!.node;
          if (next != source && next.layer!.id <= source.layer!.id) {
            _assign(next, _ensure(graph, source.layer!.id + 1));
            pending.add(next);
          }
        }
      }
    }
    graph.layers.removeWhere((layer) => layer.nodes.isEmpty);
    graph.layerlessNodes.clear();
  }
}

class ModelOrderLayerer implements ILayoutProcessor {
  ModelOrderLayerer({required this.depthFirst});
  final bool depthFirst;

  @override
  void process(LGraph graph) {
    final nodes =
        graph.layerlessNodes.where((n) => n.type == NodeType.normal).toList()
          ..sort(
            (a, b) =>
                a.getProperty(modelOrder).compareTo(b.getProperty(modelOrder)),
          );
    if (nodes.isNotEmpty) {
      _assign(nodes.first, _ensure(graph, 0));
      if (depthFirst) {
        _depthFirst(graph, nodes.skip(1));
      } else {
        var index = 0;
        for (final node in nodes.skip(1)) {
          if (_predecessors(node).any((n) => n.layer?.id == index)) index += 2;
          _assignWithLabels(graph, node, index);
        }
      }
    }
    graph.layerlessNodes.clear();
    graph.layers.removeWhere((layer) => layer.nodes.isEmpty);
    for (final (index, layer) in graph.layers.indexed) {
      layer.id = index;
    }
    for (final node in graph.layers.expand((layer) => layer.nodes)) {
      for (final edge in node.outgoingEdges) {
        final target = edge.target!.node;
        if (node != target &&
            target.layer != null &&
            target.layer!.id <= node.layer!.id) {
          throw UnsupportedError(
            'Model-order layering requires edges to follow model order.',
          );
        }
      }
    }
  }

  Iterable<LNode> _predecessors(LNode node) sync* {
    for (final edge in node.incomingEdges) {
      final source = edge.source!.node;
      if (source.type == NodeType.normal) yield source;
      if (source.type == NodeType.label) {
        yield source.incomingEdges.first.source!.node;
      }
    }
  }

  Iterable<LNode> _labels(LNode node) => node.incomingEdges
      .map((edge) => edge.source!.node)
      .where((n) => n.layer == null && n.type == NodeType.label);

  void _assignWithLabels(LGraph graph, LNode node, int index) {
    _assign(node, _ensure(graph, index));
    for (final label in _labels(node)) {
      if (index > 0) _assign(label, graph.layers[index - 1]);
    }
  }

  void _depthFirst(LGraph graph, Iterable<LNode> nodes) {
    var current = 0, highestPending = 0;
    final pending = <LNode>[];
    void flush() {
      for (final node in pending) {
        _assign(node, _ensure(graph, node.id));
      }
      pending.clear();
      highestPending = 0;
    }

    for (final node in nodes) {
      final connected = _predecessors(
        node,
      ).any((p) => (pending.isEmpty ? p.layer?.id : p.id) == current);
      if (!connected) flush();
      final highest = node.incomingEdges.fold(
        connected ? current : 0,
        (value, edge) => math.max(value, edge.source!.node.layer?.id ?? 0),
      );
      if (!connected && node.incomingEdges.isEmpty) {
        current = node.id = 0;
        pending.add(node);
        continue;
      }
      final desired = highest + 2;
      if (connected && pending.isNotEmpty && highest == current) {
        node.id = desired;
        highestPending = math.max(highestPending, desired);
        pending.add(node);
        for (final label in _labels(node)) {
          label.id = desired - 1;
          pending.add(label);
        }
      } else {
        if (pending.isNotEmpty) {
          for (final p in pending) {
            p.id += highest - highestPending;
          }
          flush();
        }
        _assignWithLabels(graph, node, desired);
      }
      current = desired;
    }
    flush();
  }
}
