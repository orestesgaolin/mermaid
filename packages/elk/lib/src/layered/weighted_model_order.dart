// Ported from ELK 0.12.2 LayerSweepCrossingMinimizer.
// Copyright Kiel University and others. SPDX-License-Identifier: EPL-2.0
part of 'generated/sort_by_input.dart';

const crossingNodeInfluence = Property<double>(
  'crossingCounterNodeInfluence',
  0,
);
const crossingPortInfluence = Property<double>(
  'crossingCounterPortInfluence',
  0,
);

double modelOrderCost(LGraph graph, List<List<LNode>> layers) {
  final strategy = graph.getProperty(considerModelOrder);
  if (strategy == ModelOrderStrategy.none) return 0;
  final nodeWeight = graph.getProperty(crossingNodeInfluence);
  final portWeight = graph.getProperty(crossingPortInfluence);
  if (nodeWeight == 0 && portWeight == 0) return 0;
  var nodes = 0, ports = 0;
  for (var index = 0; index < layers.length; index++) {
    final layer = layers[index];
    final previous = layers[index == 0 ? 0 : index - 1];
    if (nodeWeight != 0) {
      final comparator = _NodeComparator(
        graph,
        previous,
        strategy,
        false,
        missingOrder: 0,
      );
      nodes += _inversions(layer.where(_hasOrder).toList(), comparator.compare);
    }
    if (portWeight != 0) {
      for (final node in layer) {
        final comparator = _PortComparator(
          graph,
          previous,
          strategy,
          SortByInputModelProcessor._targets(node),
          graph.getProperty(portModelOrderEnabled),
        );
        ports += _inversions(node.ports, comparator.compare);
      }
    }
  }
  return nodeWeight * nodes + portWeight * ports;
}

int _inversions<T>(List<T> items, int Function(T, T) compare) {
  var count = 0;
  for (var i = 0; i < items.length; i++) {
    for (var j = i + 1; j < items.length; j++) {
      if (compare(items[i], items[j]) > 0) count++;
    }
  }
  return count;
}
