/*******************************************************************************
 * Copyright (c) 2021 Kiel University and others.
 *
 * This program and the accompanying materials are made available under the
 * terms of the Eclipse Public License 2.0 which is available at
 * http://www.eclipse.org/legal/epl-2.0.

 * This Source Code may also be made available under the following Secondary
 * Licenses when the conditions for such availability set forth in the Eclipse
 * Public License v. 2.0 are satisfied: GPL-3.0 which is available at
 * https://www.gnu.org/licenses/gpl-3.0-standalone.html.
 *
 * SPDX-License-Identifier: EPL-2.0 OR GPL-3.0-or-later
 *******************************************************************************/
/*******************************************************************************
 * Copyright (c) 2025 Kiel University and others.
 *
 * This program and the accompanying materials are made available under the
 * terms of the Eclipse Public License 2.0 which is available at
 * http://www.eclipse.org/legal/epl-2.0.

 * This Source Code may also be made available under the following Secondary
 * Licenses when the conditions for such availability set forth in the Eclipse
 * Public License v. 2.0 are satisfied: GPL-3.0 which is available at
 * https://www.gnu.org/licenses/gpl-3.0-standalone.html.
 *
 * SPDX-License-Identifier: EPL-2.0 OR GPL-3.0-or-later
 *******************************************************************************/
// GENERATED from ELK 0.12.2 with ordering/generate_typed.py.
import '../barycenter_calculation.dart';
import '../model_order_groups.dart';
import '../intermediate_constraints.dart' show LayerConstraint, layerConstraint;
import '../lgraph.dart' show LNode;
import '../property.dart' show Property;

/// Applies the node model index and barycenter strategies exposed by ElkLayoutOptions.
class ModelOrderSort {
  ModelOrderSort(this.modelOrder, {required this.preferNodeOrder});
  final Property<int> modelOrder;
  final bool preferNodeOrder;
  final Map<LNode, Set<LNode>> _biggerThan = {};
  final Map<LNode, Set<LNode>> _smallerThan = {};

  int compare(LNode n1, LNode n2, List<BarycenterState> states) {
    if (!preferNodeOrder) return _compareBarycenter(n1, n2, states);
    if (n1.hasProperty(layerConstraint) &&
            (n1.getProperty(layerConstraint) == LayerConstraint.firstSeparate ||
                n1.getProperty(layerConstraint) ==
                    LayerConstraint.lastSeparate) ||
        n2.hasProperty(layerConstraint) &&
            (n2.getProperty(layerConstraint) == LayerConstraint.firstSeparate ||
                n2.getProperty(layerConstraint) ==
                    LayerConstraint.lastSeparate)) {
      return 0;
    }

    int transitiveComparison = _compareTransitive(n1, n2);
    if (transitiveComparison != 0) {
      return transitiveComparison;
    }

    if (n1.hasProperty(modelOrder) && n2.hasProperty(modelOrder)) {
      final graph = n1.graph;
      final offset = graph.getProperty(maximumNodeOrder);
      final id = n1.getProperty(crossingGroupId);
      final otherId = n2.getProperty(crossingGroupId);
      // The Java heuristic compares boxed Integer ids by identity.
      final onlyWithin =
          graph.getProperty(crossingGroupStrategy) == 'ONLY_WITHIN_GROUP';
      final separateGroups = id != otherId || id < -128 || id > 127;
      final value = onlyWithin && separateGroups
          ? 0
          : groupedModelOrder(
              n1,
              n2,
              graph,
              offset,
              n1.getProperty(modelOrder),
            ).compareTo(
              groupedModelOrder(
                n2,
                n1,
                graph,
                offset,
                n2.getProperty(modelOrder),
              ),
            );
      if (value < 0) {
        _updateOrdering(n1, n2);
        return value;
      } else if (value > 0) {
        _updateOrdering(n2, n1);
        return value;
      }
    }

    return _compareBarycenter(n1, n2, states);
  }

  int _compareTransitive(LNode n1, LNode n2) {
    if (!_biggerThan.containsKey(n1)) {
      _biggerThan[n1] = <LNode>{};
    } else if (_biggerThan[n1]!.contains(n2)) {
      return 1;
    }
    if (!_biggerThan.containsKey(n2)) {
      _biggerThan[n2] = <LNode>{};
    } else if (_biggerThan[n2]!.contains(n1)) {
      return -1;
    }
    if (!_smallerThan.containsKey(n1)) {
      _smallerThan[n1] = <LNode>{};
    } else if (_smallerThan[n1]!.contains(n2)) {
      return -1;
    }
    if (!_smallerThan.containsKey(n2)) {
      _smallerThan[n2] = <LNode>{};
    } else if (_smallerThan[n2]!.contains(n1)) {
      return 1;
    }
    return 0;
  }

  int _compareBarycenter(LNode n1, LNode n2, List<BarycenterState> states) {
    final s1 = states[n1.id];
    final s2 = states[n2.id];
    if (s1.barycenter != null && s2.barycenter != null) {
      int value = s1.barycenter!.compareTo(s2.barycenter!);
      if (value < 0) {
        _updateOrdering(n1, n2);
      } else if (value > 0) {
        _updateOrdering(n2, n1);
      }
      return value;
    } else if (s1.barycenter != null) {
      _updateOrdering(n1, n2);
      return -1;
    } else if (s2.barycenter != null) {
      _updateOrdering(n2, n1);
      return 1;
    }
    return 0;
  }

  void _updateOrdering(LNode bigger, LNode smaller) {
    if (!preferNodeOrder) return;
    Set<LNode> biggerNodeBiggerThan = _biggerThan[bigger]!;
    Set<LNode> smallerNodeBiggerThan = _biggerThan[smaller]!;
    Set<LNode> biggerNodeSmallerThan = _smallerThan[bigger]!;
    Set<LNode> smallerNodeSmallerThan = _smallerThan[smaller]!;
    biggerNodeBiggerThan.add(smaller);
    smallerNodeSmallerThan.add(bigger);
    for (LNode verySmall in smallerNodeBiggerThan) {
      biggerNodeBiggerThan.add(verySmall);
      _smallerThan[verySmall]!.add(bigger);
      _smallerThan[verySmall]!.addAll(biggerNodeSmallerThan);
    }

    for (LNode veryBig in biggerNodeSmallerThan) {
      smallerNodeSmallerThan.add(veryBig);
      _biggerThan[veryBig]!.add(smaller);
      _biggerThan[veryBig]!.addAll(smallerNodeBiggerThan);
    }
  }

  void sort(List<LNode> layer, List<BarycenterState> states) {
    LNode temp;
    for (int i = 1; i < layer.length; i++) {
      temp = layer[i];
      int j = i;
      while (j > 0 && compare(layer[j - 1], temp, states) > 0) {
        layer[j] = layer[j - 1];
        j--;
      }
      layer[j] = temp;
    }
    _clearOrdering();
  }

  void _clearOrdering() {
    _biggerThan.clear();
    _smallerThan.clear();
  }
}
