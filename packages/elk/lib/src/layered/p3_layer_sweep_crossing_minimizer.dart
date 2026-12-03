/// ELK layered crossing minimization with hierarchical barycenter sweeps and
/// the one-sided and two-sided greedy postprocessors.
library;

import 'generated/greedy_switch.dart';
import 'barycenter_calculation.dart';
import 'generated/binary_indexed_tree.dart';
import 'generated/crossing_count.dart';
import 'generated/forster_constraint_resolver.dart';
import 'generated/model_order_sort.dart';
import 'generated/sort_by_input.dart' show modelOrderCost;
import 'generated/port_ranks.dart';
import 'generated/greedy_cycle_breaker.dart' show cycleBreakingRandom;
import 'generated/network_simplex_layerer.dart' show layerThoroughness;
import 'generated/sweep_driver.dart';
import 'generated/sweep_copy.dart';
import 'generated/sweep_hierarchy.dart';
import 'generated/north_south_crossings.dart';
import 'generated/hyperedge_crossings.dart';
import 'intermediate_ports.dart'
    show portConstraints, PortConstraints, PortListSorter;
import 'java_random.dart';
import 'lgraph.dart';
import 'phase.dart';
import 'port_distribution.dart';
import 'property.dart';

export 'generated/forster_constraint_resolver.dart' show inLayerSuccessors;

// ---------------------------------------------------------------------------
// ELK default option values (default-config port)
// ---------------------------------------------------------------------------

/// ELK option `org.eclipse.elk.randomSeed` — default 1. ELK builds
/// `new Random(randomSeed)` for the minimizer.
const int _randomSeed = 1;
const firstTryWithInitialOrder = Property<bool>(
  'firstTryWithInitialOrder',
  false,
);

// ---------------------------------------------------------------------------
// Property constants defined here (not in shared files)
// ---------------------------------------------------------------------------

/// Internal form of ELK's model-order preprocessing strategy.
enum ModelOrderStrategy { none, nodesAndEdges, preferEdges, preferNodes }

// ---------------------------------------------------------------------------
// Model-order properties (public — wired by elk_layered_engine.dart)
// ---------------------------------------------------------------------------

/// Per-node model-order index (declaration order in the input graph).
/// ELK internal property id: `"modelOrder"`.
/// Set by the engine on every LNode before P3 runs.
const modelOrder = Property<int>('modelOrder');

/// Graph-level flag: bias barycenter tie-breaking toward input-model order.
/// ELK option id: `"org.eclipse.elk.layered.considerModelOrder.strategy"`
/// The engine maps the public enum to this property before P3 runs.
const considerModelOrder = Property<ModelOrderStrategy>(
  'considerModelOrder',
  ModelOrderStrategy.none,
);

/// Declaration index of an edge within its input scope.
const edgeModelOrder = Property<int>('edgeModelOrder');

/// Graph-level flag: model order dominates — no reordering that violates it.
/// ELK option id: `"org.eclipse.elk.layered.crossingMinimization.forceNodeModelOrder"`.
/// When `true`, insertion sort is used so no real node ever moves past another
/// real node against their model-order index.
const forceNodeModelOrder = Property<bool>('forceNodeModelOrder', false);

/// Nodes whose incident-edge weights contribute to this node's barycenter.
const barycenterAssociates = Property<List<LNode>?>('barycenterAssociates');

// ---------------------------------------------------------------------------
// Public processor
// ---------------------------------------------------------------------------

/// Minimizes edge crossings by sweeping left→right then right→left through
/// the layers, applying the barycenter heuristic to reorder nodes within each
/// free layer, and keeping the arrangement with the fewest crossings.
///
/// Postcondition: `Layer.nodes` lists are reordered; port lists within each
/// node are also reordered (when port order is not fixed).
class LayerSweepCrossingMinimizer implements ILayoutProcessor {
  LayerSweepCrossingMinimizer({this.onSweepDecision});
  final void Function(bool)? onSweepDecision;

  void processGreedy(LGraph graph, {bool oneSided = false}) =>
      _process(graph, oneSided ? _SweepMode.oneSided : _SweepMode.twoSided);

  @override
  void process(LGraph graph) => _process(
    graph,
    graph.getProperty(medianSweep) ? _SweepMode.median : _SweepMode.barycenter,
  );

  void _process(LGraph graph, _SweepMode mode) {
    final layers = graph.layers;
    if (layers.isEmpty) return;
    if (layers.every((l) => l.nodes.isEmpty)) return;
    if (layers.length == 1 &&
        layers[0].nodes.length == 1 &&
        !graph.getProperty(sweepHierarchy)) {
      return;
    }
    _processHierarchy(graph, mode);
  }

  // The graph list is breadth-first, while independent subgraphs are minimized
  // in reverse order. Child orders participate in their parent's snapshots.
  void _processHierarchy(LGraph root, _SweepMode mode) {
    final random =
        root.getProperty(cycleBreakingRandom) ?? JavaRandom(_randomSeed);
    final seed = random.nextLongSeed();
    final work = <LGraph>[root];
    final data = <LGraph, _GraphSweep>{};
    final changed = <_GraphSweep>{};
    for (var i = 0; i < work.length; i++) {
      final graph = work[i];
      graph.id = i;
      final order = _buildOrder(graph.layers);
      _assignIds(order);
      final totalPorts = _countPorts(order);
      final local = graph.getProperty(cycleBreakingRandom) ?? random;
      graph.setProperty(cycleBreakingRandom, local);
      final parent = identical(graph, root) ? null : graph.parentNode;
      final bottomUp = useBottomUp(
        graph,
        order,
        parent,
        deterministic: mode != _SweepMode.barycenter,
      );
      final PortRanker? ranker = mode == _SweepMode.twoSided
          ? null
          : PortRanker(
              List.filled(totalPorts, 0),
              nodeRelative: local.nextBoolean(),
            );
      final portDistributor = ranker == null
          ? null
          : PortDistributor(ranker, order);
      late bool Function(int, bool) distribute;
      late bool Function(bool) firstLayer;
      late bool Function(int, bool, bool) minimize;
      if (mode == _SweepMode.median) {
        final median = _MedianHeuristic(order, local);
        firstLayer = median.first;
        minimize = median.minimize;
        distribute = (i, f) =>
            portDistributor!.distributePortsWhileSweeping(order, i, f);
      } else if (mode != _SweepMode.barycenter) {
        final greedy = GreedySwitch(
          order,
          totalPorts,
          oneSided: mode == _SweepMode.oneSided,
          parentOrder: bottomUp ? null : data[parent?.graph]?.order,
          parentNode: parent,
        );
        firstLayer = greedy.setFirstLayerOrder;
        minimize = (i, forward, _) => greedy.minimizeLayer(i, forward);
        distribute = portDistributor == null
            ? greedy.distribute
            : (i, f) =>
                  portDistributor.distributePortsWhileSweeping(order, i, f);
      } else {
        final states = _initBarycenterState(order);
        final heuristic = _BarycenterHeuristic(
          ranker!.ranks,
          states,
          graph,
          local,
          ranker,
          ForsterConstraintResolver(
            order,
            states,
            constraintsBetweenNonDummies: graph.getProperty(
              betweenNonDummyNodes,
            ),
          ),
        );
        firstLayer = (forward) {
          _setFirstLayerOrder(order, forward, heuristic);
          return false;
        };
        minimize = (i, forward, first) {
          heuristic.minimizeCrossings(order, i, forward, first);
          return false;
        };
        distribute = (i, f) =>
            portDistributor!.distributePortsWhileSweeping(order, i, f);
      }
      final children = <LGraph>[
        if (graph.getProperty(sweepHierarchy))
          for (final layer in order)
            for (final n in layer)
              if (n.nestedGraph?.getProperty(sweepHierarchy) ?? false)
                n.nestedGraph!,
      ];
      data[graph] = _GraphSweep(
        graph,
        order,
        firstLayer,
        minimize,
        distribute,
        _AllCrossingsCounter(List<int>.filled(totalPorts, 0), order),
        children,
        bottomUp,
      );
      onSweepDecision?.call(data[graph]!.bottomUp);
      work.addAll(children);
    }

    num count(_GraphSweep graph, {bool weighted = true}) {
      num result = graph.counter.countAllCrossings(graph.order);
      if (weighted) result += modelOrderCost(graph.graph, graph.order);
      for (final child in graph.children) {
        final nested = data[child]!;
        if (!nested.bottomUp) result += count(nested, weighted: false);
      }
      return result;
    }

    bool sweep(_GraphSweep graph, bool forward, bool first) {
      var improved = false;
      void visit(List<LNode> layer) {
        for (final node in layer) {
          final nested = data[node.nestedGraph];
          if (nested == null || nested.bottomUp || nested.order.isEmpty) {
            continue;
          }
          final start = _firstIndex(forward, nested.order.length);
          final outer = nested.order[start];
          if (outer.isNotEmpty && outer.first.type == NodeType.externalPort) {
            nested.order[start] = sortedPortDummies(
              node,
              outer,
              forward ? PortSide.west : PortSide.east,
            );
          } else {
            nested.firstLayer(forward);
          }
          improved = sweep(nested, forward, first) || improved;
          sortParentPorts(nested.order, node, forward);
        }
      }

      final driver = graph.driver;
      final length = graph.order.length;
      final start = _firstIndex(forward, length);
      improved = graph.distribute(start, forward);
      visit(graph.order[start]);
      for (
        var i = _firstFree(forward, length);
        _notEnd(length, i, forward);
        i += _next(forward)
      ) {
        improved =
            graph.minimize(
              i,
              forward,
              first &&
                  !(driver?.firstTry ?? false) &&
                  !(driver?.secondTry ?? false),
            ) ||
            improved;
        improved = graph.distribute(i, forward) || improved;
        visit(graph.order[i]);
      }
      changed.add(graph);
      return improved;
    }

    for (final graph in data.values.toList().reversed) {
      if (!graph.bottomUp || graph.order.isEmpty) continue;
      if (mode == _SweepMode.barycenter) {
        random.setSeed(seed);
        changed.clear();
      }
      final driver = SweepDriver(
        random: random,
        thoroughness: graph.graph.getProperty(layerThoroughness),
        useModelOrder:
            graph.graph.getProperty(considerModelOrder) !=
            ModelOrderStrategy.none,
        count: () => count(graph),
        setFirstLayer: graph.firstLayer,
        sweep: (forward, first) => sweep(graph, forward, first),
        saveCurrent: () {
          for (final g in changed) {
            g.current = _SweepCopy(g.order);
          }
        },
        saveBest: () {
          for (final g in changed) {
            g.best = g.current;
          }
        },
      );
      graph.driver = driver;
      driver.firstTry = graph.graph.getProperty(firstTryWithInitialOrder);
      if (mode == _SweepMode.barycenter) {
        driver.run();
      } else if (mode == _SweepMode.oneSided || mode == _SweepMode.median) {
        driver.runOnce();
      } else {
        driver.runNoCounter();
      }
      graph.graph.setProperty(firstTryWithInitialOrder, driver.firstTry);
      if (mode != _SweepMode.barycenter) {
        for (final g in changed) {
          g.best = g.current;
        }
      }
      final parent = identical(graph.graph, root)
          ? null
          : graph.graph.parentNode;
      if (parent != null &&
          graph.best != null &&
          parent.ports.any((p) => p.getProperty(insideConnections))) {
        sortParentPorts(graph.best!._nodeOrder, parent, true);
        sortParentPorts(graph.best!._nodeOrder, parent, false);
        parent.setProperty(portConstraints, PortConstraints.fixedOrder);
      }
    }
    for (final graph in data.values) {
      graph.best?.transferToGraph(graph.graph);
    }
  }

  /// Builds the `[layer][position]` working matrix from the graph's layers.
  List<List<LNode>> _buildOrder(List<Layer> layers) {
    return [for (final layer in layers) List<LNode>.from(layer.nodes)];
  }

  /// Assigns contiguous IDs needed as array indices.
  /// - `layer.id` = layer index
  /// - `node.id`  = position within its layer (node index)
  /// - `port.id`  = global port index
  void _assignIds(List<List<LNode>> order) {
    int portId = 0;
    for (var l = 0; l < order.length; l++) {
      final layer = order[l];
      for (var n = 0; n < layer.length; n++) {
        final node = layer[n];
        node.id = n;
        for (final port in node.ports) {
          port.id = portId++;
        }
      }
    }
  }

  int _countPorts(List<List<LNode>> order) {
    int count = 0;
    for (final layer in order) {
      for (final node in layer) {
        count += node.ports.length;
      }
    }
    return count;
  }

  /// Allocate a [BarycenterState] for every node, indexed by `[layer][node]`.
  List<List<BarycenterState>> _initBarycenterState(List<List<LNode>> order) {
    return [
      for (final layer in order)
        [for (final node in layer) BarycenterState(node)],
    ];
  }

  // -------------------------------------------------------------------------
  // Sweep orchestration (mirrors LayerSweepCrossingMinimizer.sweepReducingCrossings)
  // -------------------------------------------------------------------------

  int _firstIndex(bool forward, int length) => forward ? 0 : length - 1;
  int _firstFree(bool forward, int length) => forward ? 1 : length - 2;
  int _next(bool forward) => forward ? 1 : -1;
  bool _notEnd(int length, int i, bool forward) =>
      forward ? i < length : i >= 0;

  void _setFirstLayerOrder(
    List<List<LNode>> order,
    bool isForward,
    _BarycenterHeuristic crossMin,
  ) {
    final startIdx = _firstIndex(isForward, order.length);
    final layer = order[startIdx];
    crossMin.calculation(startIdx).randomizeBarycenters(layer);
    crossMin.sortAndResolve(layer, startIdx);
  }
}

// ---------------------------------------------------------------------------
// Barycenter heuristic
// (BarycenterHeuristic.java — inner calculation methods)
// ---------------------------------------------------------------------------

const medianSweep = Property<bool>('medianSweep', false);

// ELK 0.12.2 MedianHeuristic. A sweep propagates node weights across
// adjacent layers and keeps the previous order when the medians are equal.
class _MedianHeuristic {
  _MedianHeuristic(this.order, this.random);
  final List<List<LNode>> order;
  final JavaRandom random;
  final weights = <LNode, double>{};

  void _sort(List<LNode> nodes) {
    final prior = {for (final (i, n) in nodes.indexed) n: i};
    nodes.sort((a, b) {
      final comparison = weights[a]!.compareTo(weights[b]!);
      return comparison == 0 ? prior[a]!.compareTo(prior[b]!) : comparison;
    });
  }

  bool first(bool forward) {
    final nodes = forward ? order.first : order.last;
    for (final n in nodes) {
      weights[n] = random.nextDouble();
    }
    _sort(nodes);
    for (final (i, n) in nodes.indexed) {
      weights[n] = (i + 1).toDouble();
    }
    return false;
  }

  bool minimize(int index, bool forward, bool firstSweep) {
    final ref = order[index + (forward ? -1 : 1)].toSet();
    double maxWeight = double.maxFinite, minWeight = double.minPositive;
    final revisit = <LNode>[];
    for (final n in order[index]) {
      final neighbors = <double>[];
      for (final e in n.connectedEdges) {
        for (final v in [e.target!.node, e.source!.node]) {
          if (ref.contains(v)) neighbors.add(weights[v] ?? 0);
        }
      }
      if (neighbors.isEmpty) {
        revisit.add(n);
      } else {
        neighbors.sort();
        final weight = neighbors[neighbors.length ~/ 2];
        weights[n] = weight;
        if (weight < minWeight) minWeight = weight;
        if (weight > maxWeight) maxWeight = weight;
      }
    }
    for (final n in revisit) {
      weights[n] = (minWeight + maxWeight) / 2;
    }
    _sort(order[index]);
    return false;
  }
}

enum _SweepMode { barycenter, median, oneSided, twoSided }

class _GraphSweep {
  _GraphSweep(
    this.graph,
    this.order,
    this.firstLayer,
    this.minimize,
    this.distribute,
    this.counter,
    this.children,
    this.bottomUp,
  );
  final LGraph graph;
  final List<List<LNode>> order;
  final bool Function(bool) firstLayer;
  final bool Function(int, bool) distribute;
  final bool Function(int, bool, bool) minimize;
  final _AllCrossingsCounter counter;
  final List<LGraph> children;
  final bool bottomUp;
  SweepDriver? driver;
  _SweepCopy? current, best;
}

class _BarycenterHeuristic {
  _BarycenterHeuristic(
    this._portRanks,
    this.bary,
    LGraph graph,
    this.random,
    this._ranker,
    this._resolver,
  ) : strategy = graph.getProperty(considerModelOrder),
      _forceModelOrder = graph.getProperty(forceNodeModelOrder);

  final PortRanker _ranker;
  final ForsterConstraintResolver _resolver;

  /// Shared port-ranks array (written by `_PortDistributor.calculatePortRanks`).
  final List<double> _portRanks;

  /// The seeded RNG (faithful `java.util.Random`) used for barycenter
  /// perturbation and first-layer randomization.
  final JavaRandom random;

  /// Per-layer per-node barycenter state; indexed `[layer][node.id]`.
  final List<List<BarycenterState>> bary;

  /// Selected model-order preprocessing strategy.
  final ModelOrderStrategy strategy;

  /// True when `forceNodeModelOrder` is set on the graph — insertion sort is
  /// used instead of stable sort so that model order dominates for real nodes.
  final bool _forceModelOrder;

  late final _ordering = ModelOrderSort(
    modelOrder,
    preferNodeOrder: _forceModelOrder,
  );

  /// Mirrors `ICrossingMinimizationHeuristic.minimizeCrossings`.
  void minimizeCrossings(
    List<List<LNode>> order,
    int freeLayerIndex,
    bool forwardSweep,
    bool isFirstSweep,
  ) {
    // Calculate port ranks for the fixed (already-ordered) neighbour layer.
    final isFirst = freeLayerIndex == (forwardSweep ? 0 : order.length - 1);
    if (!isFirst) {
      final fixedLayerIndex = freeLayerIndex + (forwardSweep ? -1 : 1);
      _ranker.calculate(order[fixedLayerIndex], forwardSweep);
    }

    final firstNodeInLayer = order[freeLayerIndex].isEmpty
        ? null
        : order[freeLayerIndex][0];
    // preOrdered = not first sweep, or first node is an external-port dummy.
    final preOrdered =
        !isFirstSweep || (firstNodeInLayer?.type == NodeType.externalPort);

    final layer = order[freeLayerIndex];
    calculation(freeLayerIndex)
      ..calculateBarycenters(layer, forwardSweep)
      ..fillInUnknownBarycenters(layer, preOrdered);
    sortAndResolve(layer, freeLayerIndex);
  }

  BarycenterCalculation calculation(int layerIndex) => BarycenterCalculation(
    bary[layerIndex],
    _portRanks,
    random,
    barycenterAssociates,
  );

  void sortAndResolve(List<LNode> layer, int layerIndex) {
    if (layer.length < 2) return;
    final states = bary[layerIndex];
    if (_forceModelOrder) {
      _ordering.sort(layer, states);
    } else {
      for (var i = 0; i < layer.length; i++) {
        states[layer[i].id].priorIndex = i;
      }
      layer.sort((a, b) {
        final result = _ordering.compare(a, b, states);
        return result == 0
            ? states[a.id].priorIndex - states[b.id].priorIndex
            : result;
      });
      _resolver.processConstraints(layer);
    }
  }
}

// ---------------------------------------------------------------------------
// Crossings counter
// (AllCrossingsCounter + CrossingsCounter + BinaryIndexedTree)
// ---------------------------------------------------------------------------

class _AllCrossingsCounter {
  _AllCrossingsCounter(this._portPositions, List<List<LNode>> initialOrder)
    : _hyperedges = List<bool>.filled(initialOrder.length, false),
      _hasNorthSouthPorts = List<bool>.filled(initialOrder.length, false) {
    // Detect north/south-port dummy layers for later use.
    for (var l = 0; l < initialOrder.length; l++) {
      for (final node in initialOrder[l]) {
        for (final p in node.ports) {
          if (p.degree > 1 && p.side == PortSide.east) _hyperedges[l] = true;
          if (p.degree > 1 && p.side == PortSide.west && l > 0) {
            _hyperedges[l - 1] = true;
          }
        }
        if (node.type == NodeType.northSouthPort) {
          _hasNorthSouthPorts[l] = true;
        }
      }
    }
  }

  final List<int> _portPositions;
  final List<bool> _hasNorthSouthPorts;
  final List<bool> _hyperedges;

  /// Mirrors `AllCrossingsCounter.countAllCrossings`.
  int countAllCrossings(List<List<LNode>> order) {
    if (order.isEmpty) return 0;
    int crossings = 0;
    // In-layer crossings on the west side of the leftmost layer.
    crossings += _crossingCounter.countInLayerCrossingsOnSide(
      order[0],
      PortSide.west,
    );
    // In-layer crossings on the east side of the rightmost layer.
    crossings += _crossingCounter.countInLayerCrossingsOnSide(
      order[order.length - 1],
      PortSide.east,
    );
    for (var layerIndex = 0; layerIndex < order.length; layerIndex++) {
      crossings += _countCrossingsAt(layerIndex, order);
    }
    return crossings;
  }

  int _countCrossingsAt(int layerIndex, List<List<LNode>> order) {
    int total = 0;
    if (layerIndex < order.length - 1) {
      if (_hyperedges[layerIndex]) {
        final left = order[layerIndex], right = order[layerIndex + 1];
        total += countHyperedgeCrossings(left, right, _portPositions);
        total += _crossingCounter.countInLayerCrossingsOnSide(
          left,
          PortSide.east,
        );
        total += _crossingCounter.countInLayerCrossingsOnSide(
          right,
          PortSide.west,
        );
      } else {
        total += _crossingCounter.countCrossingsBetweenLayers(
          order[layerIndex],
          order[layerIndex + 1],
        );
      }
    }
    if (_hasNorthSouthPorts[layerIndex]) {
      total += NorthSouthCrossings(_portPositions).count(order[layerIndex]);
    }
    return total;
  }

  late final _crossingCounter = _CrossingsCounter(_portPositions);
}

/// Mirrors `CrossingsCounter` (the between-layer and in-layer algorithms).
class _CrossingsCounter extends CrossingCount {
  _CrossingsCounter(super.portPositions);

  // ---- Between-layer crossings ----

  /// Mirrors `CrossingsCounter.countCrossingsBetweenLayers`.
  int countCrossingsBetweenLayers(
    List<LNode> leftLayerNodes,
    List<LNode> rightLayerNodes,
  ) {
    _ports.clear();
    _initPositions(leftLayerNodes, PortSide.east, topDown: true);
    _initPositions(rightLayerNodes, PortSide.west, topDown: false);
    return countCrossingsOnPorts(_ports, _BinaryIndexedTree(_ports.length));
  }

  /// Mirrors `CrossingsCounter.countInLayerCrossingsOnSide`.
  int countInLayerCrossingsOnSide(List<LNode> nodes, PortSide side) {
    _ports.clear();
    _initPositions(nodes, side, topDown: true);
    return countInLayerCrossingsOnPorts(
      _ports,
      _BinaryIndexedTree(_ports.length),
    );
  }

  final _ports = <LPort>[];

  // Between layers ELK walks counterclockwise around both sets of ports. A west
  // side viewed top-down traverses each node's ports in reverse list order.
  void _initPositions(
    List<LNode> nodes,
    PortSide side, {
    required bool topDown,
  }) {
    final nodeStep = topDown ? 1 : -1;
    final nodeEnd = topDown ? nodes.length : -1;
    final forwardPorts = (side == PortSide.east) == topDown;
    final portStep = forwardPorts ? 1 : -1;
    for (var n = topDown ? 0 : nodes.length - 1; n != nodeEnd; n += nodeStep) {
      final ports = nodes[n].ports;
      final portEnd = forwardPorts ? ports.length : -1;
      for (
        var p = forwardPorts ? 0 : ports.length - 1;
        p != portEnd;
        p += portStep
      ) {
        final port = ports[p];
        if (port.side == side) {
          portPositions[port.id] = _ports.length;
          _ports.add(port);
        }
      }
    }
  }
}

// ---------------------------------------------------------------------------
// Binary indexed tree (Fenwick tree) — BinaryIndexedTree.java
// ---------------------------------------------------------------------------

// The Dart graph adapter can pass an out-of-range position for an edge
// outside the active port list. Preserve its existing add/remove semantics.
class _BinaryIndexedTree extends BinaryIndexedTree {
  _BinaryIndexedTree(this.capacity) : super(capacity);
  final int capacity;

  @override
  void add(int index) {
    if (index >= 0 && index < capacity) super.add(index);
  }

  @override
  void removeAll(int index) {
    if (index >= 0 && index < capacity) super.removeAll(index);
  }
}

// ---------------------------------------------------------------------------
// Sweep copy — stores best node + port order and restores it
// (SweepCopy.java — node/port snapshot and transfer)
// ---------------------------------------------------------------------------

class _SweepCopy {
  _SweepCopy(List<List<LNode>> order)
    : _nodeOrder = [for (final layer in order) List<LNode>.from(layer)],
      _portOrders = [
        for (final layer in order)
          [for (final node in layer) List<LPort>.from(node.ports)],
      ];

  final List<List<LNode>> _nodeOrder;
  final List<List<List<LPort>>> _portOrders;

  /// Applies saved node and port order back to `graph.layers`.
  void transferToGraph(LGraph graph) {
    final updatePortOrder = <LNode>{};
    for (var i = 0; i < graph.layers.length; i++) {
      final layer = graph.layers[i];
      final savedNodes = _nodeOrder[i];
      final savedPorts = _portOrders[i];
      for (var j = 0; j < savedNodes.length; j++) {
        final node = savedNodes[j];
        if (!node.getProperty(portConstraints).isOrderFixed) {
          node.setProperty(portConstraints, PortConstraints.fixedOrder);
        }
        layer.nodes[j] = node;
        node.id = j;
        node.ports
          ..clear()
          ..addAll(savedPorts[j]);
      }
      for (final node in savedNodes) {
        if (node.type == NodeType.northSouthPort) {
          updatePortOrder.add(correctPortSides(node));
          updatePortOrder.add(node);
        }
      }
    }
    for (final node in updatePortOrder) {
      PortListSorter.sortFixedPorts(node);
    }
  }
}
