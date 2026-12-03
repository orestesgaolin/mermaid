// SPDX-License-Identifier: EPL-2.0 OR GPL-3.0-or-later
// Adapted from ELK 0.12.2 AlternatingLayerUnzipper.
import 'dart:math' as math;

import '../api/options.dart';
import 'intermediate_edges.dart';
import 'lgraph.dart';
import 'phase.dart';
import 'property.dart';

const _split = Property<int?>('layerUnzipping.layerSplit');
const _reset = Property<bool>('layerUnzipping.resetOnLongEdges', true);
const _minimize = Property<bool>('layerUnzipping.minimizeEdgeLength', false);

void importUnzippingOptions(LNode n, ElkLayoutOptions? options) {
  final split = int.tryParse(
    '${options?.option("layered.layerUnzipping.layerSplit")}',
  );
  if (split != null) n.setProperty(_split, split);
  if (options?.option('layered.layerUnzipping.resetOnLongEdges').toString() ==
      'false') {
    n.setProperty(_reset, false);
  }
  if (options?.option('layered.layerUnzipping.minimizeEdgeLength').toString() ==
      'true') {
    n.setProperty(_minimize, true);
  }
}

class AlternatingLayerUnzipper implements ILayoutProcessor {
  const AlternatingLayerUnzipper(this.options);
  final ElkLayoutOptions options;

  @override
  void process(LGraph graph) {
    final newLayers = <Layer>[],
        emptySlots = <LNode>{},
        nonshifting = <LNode>{};
    final splitter = LongEdgeSplitter();
    for (final layer in graph.layers) {
      newLayers.add(layer);
      final count = layer.nodes.length;
      final divisions = layer.nodes
          .map((n) => n.getProperty(_split))
          .whereType<int>();
      final split = divisions.isEmpty ? 2 : divisions.reduce(math.min);
      if (split <= 1 || count < split) continue;
      if (layer.nodes.any((n) => n.getProperty(_minimize))) {
        final maxWidth =
            layer.nodes.map((n) => n.size.x).reduce(math.max) +
            math.max(
              2 * options.resolvedEdgeNodeBetweenLayers,
              math.max(
                count * options.resolvedEdgeEdgeBetweenLayers,
                options.resolvedNodeNodeBetweenLayers,
              ),
            );
        final averageHeight =
            layer.nodes.fold(0.0, (a, n) => a + n.size.y) / count +
            math.max(options.resolvedNodeNode, options.resolvedEdgeNode);
        if (maxWidth / averageHeight >= count / 4) continue;
      }
      final reset = layer.nodes.every((n) => n.getProperty(_reset));
      final layers = [layer, for (var i = 1; i < split; i++) Layer(graph)];
      newLayers.addAll(layers.skip(1));
      void insert(Layer into, LNode n, int index) {
        n.layer = into;
        into.nodes.insert(math.min(index, into.nodes.length), n);
      }

      var index = 0, target = 0;
      for (var handled = 0; handled < count; index++) {
        final node = layer.nodes[index];
        if (nonshifting.contains(node)) continue;
        handled++;
        if (target != 0) {
          layer.nodes.removeAt(index);
          node.layer = layers[target];
          layers[target].nodes.add(node);
        }
        var extra = 0;
        final incoming = node.incomingEdges.toList().reversed.toList();
        for (final edge in incoming) {
          var next = edge;
          for (var l = 0; l < target; l++) {
            final dummy = splitter.createDummyNode(graph, layers[l], next);
            layers[l].nodes.removeLast();
            insert(layers[l], dummy, index + extra);
            next = LongEdgeSplitter.splitEdge(next, dummy);
          }
          if (target > 0) extra++;
        }
        if (incoming.isEmpty) {
          for (var l = 0; l < target; l++) {
            final slot = LNode(graph);
            emptySlots.add(slot);
            insert(layers[l], slot, index);
          }
          if (target > 0) extra++;
        }
        for (final (i, edge) in node.outgoingEdges.toList().indexed) {
          var next = edge;
          for (var l = target + 1; l < split; l++) {
            next = LongEdgeSplitter.splitEdge(
              next,
              splitter.createDummyNode(graph, layers[l], next),
            );
          }
          if (i > 0) {
            for (var l = 0; l <= target; l++) {
              final slot = LNode(graph);
              nonshifting.add(slot);
              insert(layers[l], slot, index + 1);
            }
            extra++;
          }
        }
        if (extra > 0) index += extra - 1;
        target = reset && node.type == NodeType.longEdge
            ? 0
            : (target + 1) % split;
      }
    }
    for (final layer in newLayers) {
      layer.nodes.removeWhere(
        (n) => emptySlots.contains(n) || nonshifting.contains(n),
      );
    }
    graph.layers
      ..clear()
      ..addAll(newLayers);
  }
}
