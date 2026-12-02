/*******************************************************************************
 * Copyright (c) 2016 Kiel University and others.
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
 * Copyright (c) 2016, 2017 Kiel University and others.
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
// Generated from ELK 0.12.2 NetworkSimplex.java.

import 'dart:collection';
import 'dart:math' as math;

class NGraph {
  final nodes = <NNode>[];
  NNode? makeConnected() {
    int id = 0;
    for (var n in nodes) {
      n._internalId = id++;
    }
    List<NNode> ccRep = findConCompRepresentatives();
    NNode? root;
    if (ccRep.length > 1) {
      root = createArtificialRootAndConnect(ccRep);
    }
    return root;
  }

  NNode createArtificialRootAndConnect(List<NNode> nodesToConnect) {
    NNode root = NNode(this, null);
    for (var src in nodesToConnect) {
      NEdge(root, src, delta: 0, weight: 0);
    }
    return root;
  }

  List<NNode> findConCompRepresentatives() {
    List<NNode> ccRep = [];
    List<bool> mark = List<bool>.filled(nodes.length, false);

    for (var node in nodes) {
      if (!mark[node._internalId]) {
        ccRep.add(node);
        dfs(node, mark);
      }
    }
    return ccRep;
  }

  void dfs(NNode node, List<bool> mark) {
    if (mark[node._internalId]) {
      return;
    }
    mark[node._internalId] = true;
    for (var edge in node._connected) {
      NNode other = edge._other(node);
      dfs(other, mark);
    }
  }
}

class NNode {
  NNode(NGraph graph, this.origin) {
    graph.nodes.add(this);
  }
  final Object? origin;
  int layer = 0;
  int _internalId = 0;
  bool _treeNode = false;
  final _unknownCutvalues = <NEdge>[];
  final _incoming = <NEdge>[];
  final _outgoing = <NEdge>[];
  List<NEdge>? _cachedEdges;

  List<NEdge> get _connected => _cachedEdges ??= [..._incoming, ..._outgoing];
  void _attachIncoming(NEdge e) {
    _incoming.add(e);
    _cachedEdges = null;
  }

  void _attachOutgoing(NEdge e) {
    _outgoing.add(e);
    _cachedEdges = null;
  }

  void _detachIncoming(NEdge e) {
    _incoming.remove(e);
    _cachedEdges = null;
  }

  void _detachOutgoing(NEdge e) {
    _outgoing.remove(e);
    _cachedEdges = null;
  }
}

class NEdge {
  NEdge(this.source, this.target, {this.delta = 1, num weight = 1})
    : weight = weight.toDouble() {
    if (identical(source, target)) {
      throw ArgumentError('Network simplex does not accept self-loops');
    }
    source._attachOutgoing(this);
    target._attachIncoming(this);
  }
  final NNode source, target;
  final int delta;
  double weight;
  int _internalId = 0;
  bool _treeEdge = false;
  NNode _other(NNode some) {
    if (some == source) {
      return target;
    } else if (some == target) {
      return source;
    } else {
      throw ArgumentError('Node is not part of this edge');
    }
  }
}

class NetworkSimplex {
  NetworkSimplex(
    this.graph, {
    this.iterationLimit = 0x7fffffff,
    this.previousLayering,
    this.balance = false,
  });
  final NGraph graph;
  final int iterationLimit;
  final List<int>? previousLayering;
  final bool balance;
  List<NEdge> _edges = [];
  Set<NEdge> _treeEdges = {};
  List<NNode> _sources = [];
  List<bool> _edgeVisited = [];
  List<double> _cutvalue = [];
  List<int> _poID = [], _lowestPoID = [];
  int _postOrder = 0;
  List<(NNode, NEdge)> _subtreeNodesStack = [];
  static const int _removeSubtreesThreshold = 40;
  static const double _fuzzySmallerThanZero = -1e-10;
  void _initialize() {
    // initialize node attributes
    int numNodes = graph.nodes.length;
    for (var n in graph.nodes) {
      n._treeNode = false;
    }
    _poID = List<int>.filled(numNodes, 0);
    _lowestPoID = List<int>.filled(numNodes, 0);
    _sources = [];

    // determine _edges and re-index nodes
    int index = 0;
    List<NEdge> theEdges = [];
    for (var node in graph.nodes) {
      node._internalId = index++;
      // add node to sinks, resp. _sources
      if (node._incoming.length == 0) {
        _sources.add(node);
      }
      theEdges.addAll(node._outgoing);
    }
    // re-index _edges
    int counter = 0;
    for (var edge in theEdges) {
      edge._internalId = counter++;
      edge._treeEdge = false;
    }
    // initialize edge attributes
    int numEdges = theEdges.length;
    if (_cutvalue.length < numEdges) {
      _cutvalue = List<double>.filled(numEdges, 0);
      _edgeVisited = List<bool>.filled(numEdges, false);
    } else {
      _edgeVisited.fillRange(0, _edgeVisited.length, false);
    }
    _edges = theEdges;
    // we iterate over this set, thus we have to use a linked hash set
    // to get a deterministic iteration order
    _treeEdges = <NEdge>{};
    _postOrder = 1;
  }

  void _dispose() {
    _cutvalue = [];
    _edges = [];
    _treeEdges = {};
    _edgeVisited = [];
    _lowestPoID = [];
    _poID = [];
    _sources = [];
    _subtreeNodesStack = [];
  }

  void execute() {
    if (graph.nodes.length < 1) {
      return;
    }

    // reset any old layering
    for (var node in graph.nodes) {
      node.layer = 0;
    }

    // remove leafs
    bool pruneLeaves = graph.nodes.length >= _removeSubtreesThreshold;
    if (pruneLeaves) {
      _removeSubtrees();
    }

    // init all the data structures we use
    _initialize();
    // determine an initial feasible layering
    _feasibleTree();
    // improve the initial layering until it is optimal
    NEdge? e = _leaveEdge();
    int iter = 0;
    while (e != null && iter < iterationLimit) {
      // current layering is not optimal
      _exchange(e, _enterEdge(e));
      e = _leaveEdge();
      iter++;
    }

    // re-attach leafs
    if (pruneLeaves) {
      _reattachSubtrees();
    }

    // normalize and, if desired, balance
    //   both methods must work on the NNode#layer field
    if (balance) {
      _balance(_normalize());
    } else {
      _normalize();
    }

    // release the created resources
    _dispose();
  }

  void _removeSubtrees() {
    _subtreeNodesStack = [];

    // find initial leafs
    Queue<NNode> leafs = Queue<NNode>();
    for (var node in graph.nodes) {
      if (node._connected.length == 1) {
        leafs.add(node);
      }
    }

    // remove them from the graph like there's no tomorrow
    while (leafs.isNotEmpty) {
      NNode node = leafs.removeFirst();
      // was the edge already removed?
      if (node._connected.length == 0) {
        continue;
      }
      final edge = node._connected.first;
      bool isOutEdge = node._outgoing.length > 0;

      NNode other = edge._other(node);
      if (isOutEdge) {
        other._detachIncoming(edge);
      } else {
        other._detachOutgoing(edge);
      }

      if (other._connected.length == 1) {
        leafs.add(other);
      }

      (NNode, NEdge) leafy = (node, edge);
      _subtreeNodesStack.add(leafy);
      // remove the node from the graph's nodes
      graph.nodes.remove(node);
    }
  }

  void _reattachSubtrees() {
    while (_subtreeNodesStack.isNotEmpty) {
      (NNode, NEdge) leafy = _subtreeNodesStack.removeLast();
      NNode node = leafy.$1;
      final edge = leafy.$2;

      NNode placed = edge._other(node);

      if (edge.target == node) {
        placed._attachOutgoing(edge);
        node.layer = placed.layer + edge.delta;
      } else {
        placed._attachIncoming(edge);
        node.layer = placed.layer - edge.delta;
      }

      graph.nodes.add(node);
    }
  }

  void _feasibleTree() {
    // determine initial layering
    _layeringTopologicalNumbering(_sources);

    if (_edges.length > 0) {
      _edgeVisited.fillRange(0, _edgeVisited.length, false);
      while (_tightTreeDFS(graph.nodes.first) < graph.nodes.length) {
        // some nodes are still not part of the tree
        NEdge e = _minimalSlack();
        int slack = e.target.layer - e.source.layer - e.delta;
        if (e.target._treeNode) {
          slack = -slack;
        }

        // update tree
        for (var node in graph.nodes) {
          if (node._treeNode) {
            node.layer += slack;
          }
        }
        _edgeVisited.fillRange(0, _edgeVisited.length, false);
      }
      // update tree-related attributes
      _edgeVisited.fillRange(0, _edgeVisited.length, false);
      _postorderTraversal(graph.nodes.first);
      _cutvalues();
    }
  }

  void _layeringTopologicalNumbering(List<NNode> initialRootNodes) {
    // initialize the number of incident _edges for each node
    List<int> incident = List<int>.filled(graph.nodes.length, 0);
    for (var node in graph.nodes) {
      incident[node._internalId] += node._incoming.length;
    }

    Queue<NNode> roots = Queue<NNode>.of(initialRootNodes);
    while (roots.isNotEmpty) {
      NNode node = roots.removeFirst();

      for (var edge in node._outgoing) {
        NNode target = edge.target;
        target.layer = math.max(target.layer, node.layer + edge.delta);
        incident[target._internalId]--;
        if (incident[target._internalId] == 0) {
          roots.add(target);
        }
      }
    }
  }

  (int, int) _minimalSpan(NNode node) {
    int minSpanOut = 0x7fffffff;
    int minSpanIn = 0x7fffffff;
    int currentSpan;

    for (var edge in node._connected) {
      currentSpan = edge.target.layer - edge.source.layer;
      if (edge.target == node && currentSpan < minSpanIn) {
        minSpanIn = currentSpan;
      } else if (currentSpan < minSpanOut) {
        minSpanOut = currentSpan;
      }
    }

    if (minSpanIn == 0x7fffffff) {
      minSpanIn = -1;
    }
    if (minSpanOut == 0x7fffffff) {
      minSpanOut = -1;
    }

    return (minSpanIn, minSpanOut);
  }

  int _tightTreeDFS(NNode node) {
    int nodeCount = 1;
    node._treeNode = true;
    NNode opposite;
    for (var edge in node._connected) {
      if (!_edgeVisited[edge._internalId]) {
        _edgeVisited[edge._internalId] = true;
        opposite = edge._other(node);
        if (edge._treeEdge) {
          // edge is a tree edge already: follow this path
          nodeCount += _tightTreeDFS(opposite);
        } else if (!opposite._treeNode &&
            edge.delta == edge.target.layer - edge.source.layer) {
          // edge is a tight non-tree edge
          edge._treeEdge = true;
          _treeEdges.add(edge);
          nodeCount += _tightTreeDFS(opposite);
        }
      }
    }
    return nodeCount;
  }

  NEdge _minimalSlack() {
    int minSlack = 0x7fffffff;
    NEdge? minSlackEdge;
    int curSlack;
    for (var edge in _edges) {
      if (edge.source._treeNode != edge.target._treeNode) {
        // edge is non-tree edge and incident on the tree
        curSlack = edge.target.layer - edge.source.layer - edge.delta;
        if (curSlack < minSlack) {
          minSlack = curSlack;
          minSlackEdge = edge;
        }
      }
    }
    return minSlackEdge!;
  }

  int _postorderTraversal(NNode node) {
    int lowest = 0x7fffffff;
    for (var edge in node._connected) {
      if (edge._treeEdge && !_edgeVisited[edge._internalId]) {
        _edgeVisited[edge._internalId] = true;
        lowest = math.min(lowest, _postorderTraversal(edge._other(node)));
      }
    }
    _poID[node._internalId] = _postOrder;
    _lowestPoID[node._internalId] = math.min(lowest, _postOrder++);
    return _lowestPoID[node._internalId];
  }

  bool _isInHead(NNode node, NEdge edge) {
    NNode source = edge.source;
    NNode target = edge.target;

    if (_lowestPoID[source._internalId] <= _poID[node._internalId] &&
        _poID[node._internalId] <= _poID[source._internalId] &&
        _lowestPoID[target._internalId] <= _poID[node._internalId] &&
        _poID[node._internalId] <= _poID[target._internalId]) {
      // node is in a descending path in the DFS-Tree
      if (_poID[source._internalId] < _poID[target._internalId]) {
        // root is in the head component
        return false;
      }
      return true;
    }
    if (_poID[source._internalId] < _poID[target._internalId]) {
      // root is in the head component
      return true;
    }
    return false;
  }

  void _cutvalues() {
    // determine incident tree _edges for each node
    List<NNode> leafs = [];
    int treeEdgeCount;
    for (var node in graph.nodes) {
      treeEdgeCount = 0;
      node._unknownCutvalues.clear();
      for (var edge in node._connected) {
        if (edge._treeEdge) {
          node._unknownCutvalues.add(edge);
          treeEdgeCount++;
        }
      }
      if (treeEdgeCount == 1) {
        leafs.add(node);
      }
    }

    // determine cut values
    NEdge toDetermine;
    NNode source, target;
    for (var node in leafs) {
      while (node._unknownCutvalues.length == 1) {
        // one tree edge with undetermined cut value is incident
        toDetermine = node._unknownCutvalues.first;
        _cutvalue[toDetermine._internalId] = toDetermine.weight;
        source = toDetermine.source;
        target = toDetermine.target;
        for (var edge in node._connected) {
          if (edge != toDetermine) {
            if (edge._treeEdge) {
              // edge is tree edge
              if ((source == edge.source) || (target == edge.target)) {
                // edge has not the same direction as toDetermine
                _cutvalue[toDetermine._internalId] -=
                    _cutvalue[edge._internalId] - edge.weight;
              } else {
                _cutvalue[toDetermine._internalId] +=
                    _cutvalue[edge._internalId] - edge.weight;
              }
            } else {
              // edge is non-tree edge
              if (node == source) {
                if (edge.source == node) {
                  _cutvalue[toDetermine._internalId] += edge.weight;
                } else {
                  _cutvalue[toDetermine._internalId] -= edge.weight;
                }
              } else {
                if (edge.source == node) {
                  _cutvalue[toDetermine._internalId] -= edge.weight;
                } else {
                  _cutvalue[toDetermine._internalId] += edge.weight;
                }
              }
            }
          }
        }

        // remove edge from '_unknownCutvalues'
        source._unknownCutvalues.remove(toDetermine);
        target._unknownCutvalues.remove(toDetermine);

        // proceed with next node
        if (source == node) {
          node = toDetermine.target;
        } else {
          node = toDetermine.source;
        }
      }
    }
  }

  NEdge? _leaveEdge() {
    for (var edge in _treeEdges) {
      if (edge._treeEdge &&
          _cutvalue[edge._internalId] < _fuzzySmallerThanZero) {
        return edge;
      }
    }
    return null;
  }

  NEdge _enterEdge(NEdge leave) {
    if (!leave._treeEdge) {
      throw ArgumentError("The input edge is not a tree edge.");
    }

    NEdge? replace;
    int repSlack = 0x7fffffff;
    int slack;
    NNode source, target;
    for (var edge in _edges) {
      source = edge.source;
      target = edge.target;
      if (_isInHead(source, leave) && !_isInHead(target, leave)) {
        // edge is to consider
        slack = target.layer - source.layer - edge.delta;
        if (slack < repSlack) {
          repSlack = slack;
          replace = edge;
        }
      }
    }
    return replace!;
  }

  void _exchange(NEdge leave, NEdge enter) {
    if (!leave._treeEdge) {
      throw ArgumentError("Given leave edge is no tree edge.");
    }
    if (enter._treeEdge) {
      throw ArgumentError("Given enter edge is a tree edge already.");
    }

    // update tree
    leave._treeEdge = false;
    _treeEdges.remove(leave);
    enter._treeEdge = true;
    _treeEdges.add(enter);
    int delta = enter.target.layer - enter.source.layer - enter.delta;
    if (!_isInHead(enter.target, leave)) {
      delta = -delta;
    }
    for (var node in graph.nodes) {
      if (!_isInHead(node, leave)) {
        node.layer += delta;
      }
    }

    // TODO it should be possible to do this incrementally right?
    // update tree-based values
    _postOrder = 1;
    _edgeVisited.fillRange(0, _edgeVisited.length, false);
    _postorderTraversal(graph.nodes.first);
    _cutvalues();
  }

  List<int> _normalize() {
    // determine lowest assigned layer and layer count
    int highest = -0x80000000;
    int lowest = 0x7fffffff;
    for (var node in graph.nodes) {
      lowest = math.min(lowest, node.layer);
      highest = math.max(highest, node.layer);
    }
    // normalize and determine layer filling
    List<int> filling = List<int>.filled(highest - lowest + 1, 0);
    for (var node in graph.nodes) {
      node.layer -= lowest;
      filling[node.layer]++;
    }

    // also consider nodes of already layered connected components
    int layerID = 0;
    if (previousLayering != null) {
      for (var nodeCntInLayer in previousLayering!) {
        filling[layerID++] += nodeCntInLayer;
        if (filling.length == layerID) {
          break;
        }
      }
    }
    return filling;
  }

  void _balance(List<int> filling) {
    // determine possible layers
    int newLayer;
    (int, int) range;
    for (var node in graph.nodes) {
      if (node._incoming.length == node._outgoing.length) {
        // node might get shifted
        newLayer = node.layer;
        range = _minimalSpan(node);
        for (
          int i = node.layer - range.$1 + 1;
          i < node.layer + range.$2;
          i++
        ) {
          if (filling[i] < filling[newLayer]) {
            newLayer = i;
          }
        }
        // assign new layer
        if (filling[newLayer] < filling[node.layer]) {
          filling[node.layer]--;
          filling[newLayer]++;
          node.layer = newLayer;
        }
      }
    }
  }
}
