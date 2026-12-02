/*******************************************************************************
 * Copyright (c) 2016, 2018 Kiel University and others.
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
// Generated from ELK Layered 0.12.2 CrossingsCounter.java.
import '../lgraph.dart';
import 'binary_indexed_tree.dart';

class CrossingCount {
  CrossingCount(this.portPositions);
  final List<int> portPositions;
  final _ends = <int>[];

  // Most layered ports have edges in one direction. Reuse that list when
  // counting crossings. Mixed ports retain incoming-then-outgoing ordering.
  Iterable<LEdge> _edgesOf(LPort port) {
    if (port.incomingEdges.isEmpty) return port.outgoingEdges;
    if (port.outgoingEdges.isEmpty) return port.incomingEdges;
    return port.connectedEdges;
  }

  int countCrossingsOnPorts(
    Iterable<LPort> ports,
    BinaryIndexedTree indexTree,
  ) {
    int crossings = 0;
    for (final port in ports) {
      indexTree.removeAll(_positionOf(port));
      // First get crossings for all edges.
      for (final edge in _edgesOf(port)) {
        int endPosition = _positionOf(_otherEndOf(edge, port));
        if (endPosition > _positionOf(port)) {
          crossings += indexTree.rank(endPosition);
          _ends.add(endPosition);
        }
      }
      // Then add end points.
      while (_ends.isNotEmpty) {
        indexTree.add(_ends.removeLast());
      }
    }

    return crossings.toSigned(32);
  }

  int countInLayerCrossingsOnPorts(
    Iterable<LPort> ports,
    BinaryIndexedTree indexTree,
  ) {
    int crossings = 0;
    for (final port in ports) {
      indexTree.removeAll(_positionOf(port));
      int numBetweenLayerEdges = 0;
      // First get crossings for all edges.
      for (final edge in _edgesOf(port)) {
        if (_isInLayer(edge)) {
          int endPosition = _positionOf(_otherEndOf(edge, port));
          if (endPosition > _positionOf(port)) {
            crossings += indexTree.rank(endPosition);
            _ends.add(endPosition);
          }
        } else {
          numBetweenLayerEdges++;
        }
      }
      crossings += indexTree.size() * numBetweenLayerEdges;
      // Then add end points.
      while (_ends.isNotEmpty) {
        indexTree.add(_ends.removeLast());
      }
    }
    return crossings.toSigned(32);
  }

  bool _isInLayer(LEdge edge) {
    final sourceLayer = edge.source!.node.layer;
    final targetLayer = edge.target!.node.layer;
    return sourceLayer == targetLayer;
  }

  int _positionOf(LPort port) {
    return portPositions[port.id];
  }

  LPort _otherEndOf(LEdge edge, LPort fromPort) {
    return fromPort == edge.source! ? edge.target! : edge.source!;
  }
}
