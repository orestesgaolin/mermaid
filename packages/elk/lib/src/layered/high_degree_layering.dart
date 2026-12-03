// Copyright (c) Kiel University and others.
// SPDX-License-Identifier: EPL-2.0 OR GPL-3.0-or-later
//
// Translated from ELK 0.12.2 HighDegreeNodeLayeringProcessor.
import 'dart:math' as math;

import '../api/options.dart';
import 'lgraph.dart';
import 'phase.dart';

class HighDegreeNodeLayering implements ILayoutProcessor {
  HighDegreeNodeLayering(ElkLayoutOptions options)
    : threshold =
          int.tryParse(
            '${options.option('layered.highDegreeNodes.threshold')}',
          ) ??
          16,
      treeHeight =
          int.tryParse(
            '${options.option('layered.highDegreeNodes.treeHeight')}',
          ) ??
          5;
  final int threshold, treeHeight;

  Iterable<LNode> _neighbors(LNode n, bool forward) => forward
      ? n.outgoingEdges.map((e) => e.target!.node)
      : n.incomingEdges.map((e) => e.source!.node);

  int _height(LNode root, bool forward) {
    if (root.connectedEdges.length >= threshold ||
        _neighbors(root, !forward).toSet().length > 1) {
      return -1;
    }
    var height = 0;
    for (final child in _neighbors(root, forward)) {
      final childHeight = _height(child, forward);
      if (childHeight < 0 || (treeHeight != 0 && childHeight >= treeHeight)) {
        return -1;
      }
      height = math.max(height, childHeight);
    }
    return height + 1;
  }

  void _move(LNode n, bool forward, List<Layer> layers, int depth) {
    n.layer!.nodes.remove(n);
    n.layer = layers[depth];
    layers[depth].nodes.add(n);
    for (final next in _neighbors(n, forward)) {
      _move(next, forward, layers, depth + 1);
    }
  }

  @override
  void process(LGraph graph) {
    final original = List.of(graph.layers);
    final result = <Layer>[];
    for (final layer in original) {
      final roots = <bool, List<LNode>>{false: [], true: []};
      final height = <bool, int>{false: 0, true: 0};
      for (final n in layer.nodes) {
        if (n.connectedEdges.length < threshold) continue;
        for (final forward in [false, true]) {
          for (final root in _neighbors(n, forward)) {
            if (root == n) continue;
            final h = _height(root, forward);
            if (h >= 0) {
              roots[forward]!.add(root);
              height[forward] = math.max(height[forward]!, h);
            }
          }
        }
      }
      final before = List.generate(height[false]!, (_) => Layer(graph));
      final after = List.generate(height[true]!, (_) => Layer(graph));
      result.addAll([...before.reversed, layer, ...after]);
      for (final root in roots[false]!) {
        _move(root, false, before, 0);
      }
      for (final root in roots[true]!) {
        _move(root, true, after, 0);
      }
    }
    graph.layers
      ..clear()
      ..addAll(result.where((l) => l.nodes.isNotEmpty));
  }
}
