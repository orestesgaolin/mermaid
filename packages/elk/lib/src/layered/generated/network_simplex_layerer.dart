/*******************************************************************************
 * Copyright (c) 2010, 2020 Kiel University and others.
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
// Generated from ELK Layered 0.12.2 NetworkSimplexLayerer.java.

import 'dart:math' as math;

import '../lgraph.dart';
import '../phase.dart';
import '../property.dart';
import 'network_simplex.dart';

const layerThoroughness = Property<int>('layered.thoroughness', 7);
const layerPriorityShortness = Property<int>('layered.priority.shortness', 0);

// LNode.setLayer() in Java maintains both ends of the node/layer association.
void _setLayer(LNode node, Layer layer) {
  node.layer?.nodes.remove(node);
  node.layer = layer;
  layer.nodes.add(node);
}

class GeneratedNetworkSimplexLayerer implements ILayoutProcessor {
  List<bool> _nodeVisited = const [];
  List<LNode> _componentNodes = const [];
  static const _iterLimitFactor = 4;
  @override
  void process(LGraph theLayeredGraph) {
    final layeredGraph = theLayeredGraph;
    int thoroughness =
        (theLayeredGraph.getProperty(layerThoroughness) * _iterLimitFactor)
            .toSigned(32);

    List<LNode> theNodes = layeredGraph.layerlessNodes;
    if (theNodes.length < 1) {
      return;
    }

    final components = _connectedComponents(theNodes);
    List<int>? previousLayeringNodeCounts;
    for (final connComp in components) {
      int iterLimit = (thoroughness * math.sqrt(connComp.length).floor())
          .toSigned(32);

      NGraph graph = _initialize(connComp);

      NetworkSimplex(
        graph,
        iterationLimit: iterLimit,
        previousLayering: previousLayeringNodeCounts,
        balance: true,
      ).execute();

      List<Layer> layers = layeredGraph.layers;
      for (final nNode in graph.nodes) {
        while (layers.length <= nNode.layer) {
          layers.add(Layer(layeredGraph));
        }
        LNode lNode = nNode.origin as LNode;
        _setLayer(lNode, layers[nNode.layer]);
      }

      if (components.length > 1) {
        previousLayeringNodeCounts = List<int>.filled(
          layeredGraph.layers.length,
          0,
        );
        int layerIdx = 0;
        for (final l in layeredGraph.layers) {
          previousLayeringNodeCounts[layerIdx++] = l.nodes.length;
        }
      }
    }

    theNodes.clear();

    _dispose();
  }

  List<List<LNode>> _connectedComponents(List<LNode> theNodes) {
    if (_nodeVisited.length < theNodes.length) {
      _nodeVisited = List<bool>.filled(theNodes.length, false);
    } else {
      _nodeVisited.fillRange(0, _nodeVisited.length, false);
    }
    _componentNodes = <LNode>[];

    int counter = 0;
    for (final node in theNodes) {
      node.id = counter++;
    }

    final components = <List<LNode>>[];
    for (final node in theNodes) {
      if (!_nodeVisited[node.id]) {
        _connectedComponentsDFS(node);

        if (components.isEmpty ||
            components.first.length < _componentNodes.length) {
          components.insert(0, _componentNodes);
        } else {
          components.add(_componentNodes);
        }
        _componentNodes = <LNode>[];
      }
    }
    return components;
  }

  void _connectedComponentsDFS(LNode node) {
    _nodeVisited[node.id] = true;

    _componentNodes.add(node);
    LNode opposite;

    for (final port in node.ports) {
      for (final edge in port.connectedEdges) {
        opposite = _getOpposite(port, edge).node;
        if (!_nodeVisited[opposite.id]) {
          _connectedComponentsDFS(opposite);
        }
      }
    }
  }

  NGraph _initialize(List<LNode> theNodes) {
    Map<LNode, NNode> nodeMap = <LNode, NNode>{};

    NGraph graph = NGraph();
    for (final lNode in theNodes) {
      NNode nNode = NNode(graph, lNode);
      nodeMap[lNode] = nNode;
    }

    for (final lNode in theNodes) {
      for (final lEdge in lNode.outgoingEdges) {
        if (lEdge.isSelfLoop) {
          continue;
        }

        NEdge(
          nodeMap[lEdge.source!.node]!,
          nodeMap[lEdge.target!.node]!,
          weight: math.max(1, lEdge.getProperty(layerPriorityShortness)),
          delta: 1,
        );
      }
    }

    return graph;
  }

  LPort _getOpposite(LPort port, LEdge edge) {
    if (edge.source == port) {
      return edge.target!;
    } else if (edge.target == port) {
      return edge.source!;
    }
    throw ArgumentError("Input edge is not connected to the input port.");
  }

  void _dispose() {
    _componentNodes = const [];

    _nodeVisited = const [];
  }
}
