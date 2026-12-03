// SPDX-License-Identifier: EPL-2.0 OR GPL-3.0-or-later
//
// ELK 0.12.2 CMGroupModelOrderCalculator and its graph properties.
import '../api/options.dart';
import 'cycle_int.dart';
import 'lgraph.dart';
import 'property.dart';

const crossingGroupId = Property<int>('modelOrderGroups.cm.id', 0);
const crossingGroupStrategy = Property<String>(
  'modelOrderGroups.cm.strategy',
  'ONLY_WITHIN_GROUP',
);
const enforcedCrossingGroups = Property<List<int>>(
  'modelOrderGroups.cm.enforced',
  [1, 2, 6, 7, 10, 11],
);
const portModelOrderEnabled = Property<bool>('modelOrder.port.enabled', false);
const longEdgeMissingOrder = Property<int>(
  'modelOrder.longEdge.order',
  0x7fffffff,
);
const maximumNodeOrder = Property<int>('modelOrder.maximum', 0);

int groupedModelOrder(
  LGraphElement element,
  LGraphElement other,
  LGraph graph,
  int offset,
  int order,
) {
  if (graph.getProperty(crossingGroupStrategy) != 'ENFORCED') return order;
  final groups = graph.getProperty(enforcedCrossingGroups);
  final id = element.getProperty(crossingGroupId);
  if (!groups.contains(id) ||
      !groups.contains(other.getProperty(crossingGroupId))) {
    return order;
  }
  return (cycleIntProduct(offset, id) + order).toSigned(32);
}

// The Java importer calculates the maximum model order on the root graph
// of an INCLUDE_CHILDREN run. These strategies require a local maximum.
void checkNestedModelOrder(String node, ElkLayoutOptions? options) {
  if (options == null) return;
  final grouped =
      options.option(
        'layered.considerModelOrder.groupModelOrder.cbGroupOrderStrategy',
      ) ==
      'ENFORCED';
  final incompatibleCycle = switch (options.cycleBreaking) {
    ElkCycleBreaking.modelOrder ||
    ElkCycleBreaking.greedyModelOrder ||
    ElkCycleBreaking.sccConnectivity ||
    ElkCycleBreaking.sccNodeType => true,
    ElkCycleBreaking.bfsNodeOrder || ElkCycleBreaking.dfsNodeOrder => grouped,
    _ => false,
  };
  final sweep =
      options.option('layered.crossingMinimization.strategy') ?? 'LAYER_SWEEP';
  if (incompatibleCycle ||
      options.considerModelOrder != ElkConsiderModelOrder.none ||
      (options.forceNodeModelOrder && sweep == 'LAYER_SWEEP')) {
    throw UnsupportedError(
      'Node $node has a model-order strategy requiring a separate child layout',
    );
  }
}
