/// Phase 3 — faithful port of ELK's `LayerSweepCrossingMinimizer` with the
/// `BarycenterHeuristic` (default strategy).
///
/// Reference Java sources:
///   p3order/LayerSweepCrossingMinimizer.java
///   p3order/BarycenterHeuristic.java
///   p3order/AbstractBarycenterPortDistributor.java
///   p3order/counting/CrossingsCounter.java
///   p3order/counting/AllCrossingsCounter.java
///   p3order/counting/BinaryIndexedTree.java
///   p3order/GraphInfoHolder.java
///   p3order/SweepCopy.java
///
/// Scope: default config only — barycenter heuristic, forward/backward sweeps,
/// per-layer port distribution, between-layer and in-layer crossing counting.
///
/// Omissions (all marked TODO(elk-faithful)):
///   - Hierarchical / compound-graph sweep (nested graphs)
///   - Creation of north/south dummy layout units and their crossing counts
///   - HyperedgeCrossingsCounter (multi-edge hyperedge variant)
///   - Greedy-switch heuristic, median heuristic (non-default CrossMinTypes)
///   - Model-order influence on the crossing counter (the soft considerModelOrder
///     node/port influence terms); the deterministic model-order *ordering* path
///     is ported.
///
/// Randomization IS faithful: ELK's barycenter heuristic is non-deterministic
/// (it randomizes the first layer and perturbs barycenters), and the driver
/// runs `thoroughness` (default 7) randomized restarts keeping the order with
/// the fewest crossings (`compareDifferentRandomizedLayouts`). We replicate the
/// algorithm with a faithful `java.util.Random` port (see `java_random.dart`).
/// Exact bit-parity with elkjs is not claimed (the RNG call sequence over the
/// whole computation would have to match), but the multi-restart keep-best
/// behaviour finds crossing-free layouts where they exist, as ELK does.
library;

import 'generated/greedy_switch.dart';
import 'barycenter_calculation.dart';
import 'generated/binary_indexed_tree.dart';
import 'generated/crossing_count.dart';
import 'generated/forster_constraint_resolver.dart';
import 'generated/model_order_sort.dart';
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

/// ELK option `org.eclipse.elk.layered.thoroughness` — number of randomized
/// restarts in `compareDifferentRandomizedLayouts`. Default 7.
const int _thoroughness = 7;

/// ELK option `org.eclipse.elk.randomSeed` — default 1. ELK builds
/// `new Random(randomSeed)` for the minimizer.
const int _randomSeed = 1;
const _useGeneratedPortDistribution = bool.fromEnvironment(
  'elk.experimental.portDistribution',
);

typedef _DistributePorts = void Function(List<List<LNode>>, int, bool);

// ---------------------------------------------------------------------------
// Property constants defined here (not in shared files)
// ---------------------------------------------------------------------------

/// Whether port order is fixed on a node. ELK: `LayeredOptions.PORT_CONSTRAINTS`
/// mapped to the `isOrderFixed()` notion — here a simple bool: true = fixed order.
const _portOrderFixed = Property<bool>('p3.portOrderFixed', false);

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
  LayerSweepCrossingMinimizer({
    this.generated = const bool.fromEnvironment(
      'elk.experimental.layerSweep',
      defaultValue: true,
    ),
    this.onSweepDecision,
  });
  final void Function(bool)? onSweepDecision;
  final bool generated;

  /// ELK's separate two-sided postprocessor, run only on nonhierarchical graphs.
  void processGreedy(LGraph graph) {
    final order = _buildOrder(graph.layers);
    if (order.every((layer) => layer.isEmpty) ||
        (order.length == 1 && order.first.length == 1))
      return;
    _assignIds(order);
    final random =
        graph.getProperty(cycleBreakingRandom) ?? JavaRandom(_randomSeed);
    graph.setProperty(cycleBreakingRandom, random);
    random.nextLongSeed();
    onSweepDecision?.call(true);
    TwoSidedGreedy(order, _countPorts(order)).run(random);
    _SweepCopy(order).transferToGraph(graph, fixPortOrder: true);
  }

  @override
  void process(LGraph graph) {
    final layers = graph.layers;
    if (layers.isEmpty) return;
    if (layers.every((l) => l.nodes.isEmpty)) return;
    if (layers.length == 1 &&
        layers[0].nodes.length == 1 &&
        !(generated && graph.getProperty(sweepHierarchy)))
      return;
    if (generated) {
      _processHierarchy(graph);
      return;
    }

    // Build the working node-order matrix  [layer][position]
    final order = _buildOrder(layers);

    _applyInitialModelOrder(
      order,
      graph.getProperty(forceNodeModelOrder)
          ? ModelOrderStrategy.preferNodes
          : graph.getProperty(considerModelOrder),
    );

    // Assign stable IDs for layers, nodes and ports (used as array indices).
    _assignIds(order);

    // Initialise port-rank and barycenter state arrays.
    final nPorts = _countPorts(order);
    final portRanks = List<double>.filled(nPorts, 0);
    final portPositions = List<int>.filled(nPorts, 0);
    final bary = _initBarycenterState(order);

    // One seeded java.util.Random drives the whole minimizer (ELK uses an
    // additional nextLong()/setSeed() reseed to decorrelate hierarchical copies;
    // we seed directly — there are no shared hierarchical copies here, and a
    // 64-bit nextLong is not web-safe). Deterministic and reproducible.
    final random = JavaRandom(_randomSeed);
    final ranker = _useGeneratedPortDistribution
        ? PortRanker(portRanks, nodeRelative: random.nextBoolean())
        : null;
    final _DistributePorts distributePorts = ranker == null
        ? _PortDistributor(portRanks, order).distributePortsWhileSweeping
        : PortDistributor(ranker, order).distributePortsWhileSweeping;
    final crossMin = _BarycenterHeuristic(
      portRanks,
      bary,
      graph,
      random,
      ranker,
      generated,
      ForsterConstraintResolver(
        order,
        bary,
        constraintsBetweenNonDummies: graph.getProperty(betweenNonDummyNodes),
      ),
    );
    final crossCount = _AllCrossingsCounter(portPositions, order, generated);

    // ELK's chooseMinimizingMethod: the barycenter heuristic is *not*
    // deterministic (it randomizes the first layer and perturbs barycenters),
    // so the driver is compareDifferentRandomizedLayouts — `thoroughness`
    // randomized restarts, keeping the order with the fewest crossings. The
    // model-order path is deterministic (FIRST_TRY_WITH_INITIAL_ORDER), so we
    // run it once.
    final _SweepCopy best;
    if (crossMin.useModelOrder) {
      final initial = _SweepCopy(order);
      final initialCrossings = crossCount.countAllCrossings(order);
      final minimized = _minimizeCrossingsWithCounter(
        order,
        crossMin,
        distributePorts,
        crossCount,
      );
      // ELK's FIRST_TRY_WITH_INITIAL_ORDER keeps the model-derived order when
      // crossing minimization cannot improve its crossing count.
      best = initialCrossings <= minimized.crossings
          ? initial
          : minimized.bestCopy;
    } else {
      best = _compareDifferentRandomizedLayouts(
        order,
        crossMin,
        distributePorts,
        crossCount,
      );
    }

    // Apply the best found order back to the graph.
    best.transferToGraph(graph);
  }

  // The graph list is breadth-first, while independent subgraphs are minimized
  // in reverse order. Child orders participate in their parent's snapshots.
  void _processHierarchy(LGraph root) {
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
      final ranks = List<double>.filled(totalPorts, 0);
      final states = _initBarycenterState(order);
      final local = graph.getProperty(cycleBreakingRandom) ?? random;
      graph.setProperty(cycleBreakingRandom, local);
      final ranker = PortRanker(ranks, nodeRelative: local.nextBoolean());
      final heuristic = _BarycenterHeuristic(
        ranks,
        states,
        graph,
        local,
        ranker,
        true,
        ForsterConstraintResolver(
          order,
          states,
          constraintsBetweenNonDummies: graph.getProperty(betweenNonDummyNodes),
        ),
      );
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
        heuristic,
        PortDistributor(ranker, order).distributePortsWhileSweeping,
        _AllCrossingsCounter(List<int>.filled(totalPorts, 0), order, true),
        children,
        useBottomUp(
          graph,
          order,
          identical(graph, root) ? null : graph.parentNode,
        ),
      );
      onSweepDecision?.call(data[graph]!.bottomUp);
      work.addAll(children);
    }

    int count(_GraphSweep graph) {
      var result = graph.counter.countAllCrossings(graph.order);
      for (final child in graph.children) {
        final nested = data[child]!;
        if (!nested.bottomUp) result = (result + count(nested)).toSigned(32);
      }
      return result;
    }

    void sweep(_GraphSweep graph, bool forward, bool first) {
      void visit(List<LNode> layer) {
        for (final node in layer) {
          final nested = data[node.nestedGraph];
          if (nested == null || nested.bottomUp || nested.order.isEmpty)
            continue;
          final start = _firstIndex(forward, nested.order.length);
          final outer = nested.order[start];
          if (outer.isNotEmpty && outer.first.type == NodeType.externalPort) {
            nested.order[start] = sortedPortDummies(
              node,
              outer,
              forward ? PortSide.west : PortSide.east,
            );
          } else {
            _setFirstLayerOrder(nested.order, forward, nested.heuristic);
          }
          sweep(nested, forward, first);
          sortParentPorts(nested.order, node, forward);
        }
      }

      final driver = graph.driver;
      _sweepReducingCrossings(
        graph.order,
        forward,
        first && !(driver?.firstTry ?? false) && !(driver?.secondTry ?? false),
        graph.heuristic,
        graph.distribute,
        onLayer: visit,
      );
      changed.add(graph);
    }

    for (final graph in data.values.toList().reversed) {
      if (!graph.bottomUp || graph.order.isEmpty) continue;
      random.setSeed(seed);
      changed.clear();
      final driver = SweepDriver(
        random: random,
        thoroughness: graph.graph.getProperty(layerThoroughness),
        useModelOrder: graph.heuristic.useModelOrder,
        count: () => count(graph),
        setFirstLayer: (forward) =>
            _setFirstLayerOrder(graph.order, forward, graph.heuristic),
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
      driver.run();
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
      graph.best?.transferToGraph(graph.graph, fixPortOrder: true);
    }
  }

  /// Mirrors `LayerSweepCrossingMinimizer.compareDifferentRandomizedLayouts`:
  /// run up to `thoroughness` randomized restarts and keep the order with the
  /// fewest total crossings, stopping early at zero.
  _SweepCopy _compareDifferentRandomizedLayouts(
    List<List<LNode>> order,
    _BarycenterHeuristic crossMin,
    _DistributePorts distributePorts,
    _AllCrossingsCounter crossCount,
  ) {
    // Track the best run by crossing count. Use a null-first-iteration check
    // rather than a large sentinel: `1 << 62` would be 0 on Dart web (32-bit
    // shifts), making the comparison always fail and bestCopy stay null.
    var bestCrossings = 0;
    _SweepCopy? bestCopy;
    for (var i = 0; i < _thoroughness; i++) {
      final run = _minimizeCrossingsWithCounter(
        order,
        crossMin,
        distributePorts,
        crossCount,
      );
      if (bestCopy == null || run.crossings < bestCrossings) {
        bestCrossings = run.crossings;
        bestCopy = run.bestCopy;
        if (bestCrossings == 0) break;
      }
    }
    return bestCopy!;
  }

  /// Mirrors `LayerSweepCrossingMinimizer.minimizeCrossingsWithCounter`: one
  /// randomized restart. Randomizes the first layer, sweeps forward, then keeps
  /// alternating direction while crossings strictly decrease. Returns the best
  /// order reached in this run and its crossing count.
  ({int crossings, _SweepCopy bestCopy}) _minimizeCrossingsWithCounter(
    List<List<LNode>> order,
    _BarycenterHeuristic crossMin,
    _DistributePorts distributePorts,
    _AllCrossingsCounter crossCount,
  ) {
    // Model-order path is deterministic and starts forward; otherwise the
    // initial sweep direction is random (ELK: random.nextBoolean()).
    var forward = crossMin.useModelOrder ? true : crossMin.random.nextBoolean();

    _setFirstLayerOrder(order, forward, crossMin);
    _sweepReducingCrossings(order, forward, true, crossMin, distributePorts);

    var crossingsInGraph = crossCount.countAllCrossings(order);
    var currentlyBest = _SweepCopy(order);
    int oldCrossings;
    do {
      // Capture the current (best-so-far) order before the next sweep.
      currentlyBest = _SweepCopy(order);
      if (crossingsInGraph == 0) {
        return (crossings: 0, bestCopy: currentlyBest);
      }
      forward = !forward;
      oldCrossings = crossingsInGraph;
      _sweepReducingCrossings(order, forward, false, crossMin, distributePorts);
      crossingsInGraph = crossCount.countAllCrossings(order);
    } while (oldCrossings > crossingsInGraph);

    return (crossings: oldCrossings, bestCopy: currentlyBest);
  }

  // -------------------------------------------------------------------------
  // Initialisation helpers
  // -------------------------------------------------------------------------

  /// Builds the [layer][position] working matrix from the graph's layers.
  List<List<LNode>> _buildOrder(List<Layer> layers) {
    return [for (final layer in layers) List<LNode>.from(layer.nodes)];
  }

  void _applyInitialModelOrder(
    List<List<LNode>> order,
    ModelOrderStrategy strategy,
  ) {
    if (strategy == ModelOrderStrategy.none) return;
    for (final layer in order) {
      if (strategy != ModelOrderStrategy.preferNodes) {
        int edgeRank(LNode node) {
          var result = 0x7fffffff;
          for (final port in node.ports) {
            for (final edge in port.incomingEdges) {
              if (edge.hasProperty(edgeModelOrder)) {
                final rank = edge.getProperty(edgeModelOrder);
                if (rank < result) result = rank;
              }
            }
          }
          return result == 0x7fffffff
              ? (node.hasProperty(modelOrder)
                    ? node.getProperty(modelOrder)
                    : result)
              : result;
        }

        layer.sort((a, b) {
          final comparison = edgeRank(a).compareTo(edgeRank(b));
          if (comparison != 0) return comparison;
          return _nodeModelOrder(a).compareTo(_nodeModelOrder(b));
        });
      } else {
        layer.sort((a, b) => _nodeModelOrder(a).compareTo(_nodeModelOrder(b)));
      }
      for (final node in layer) {
        node.ports.sort((a, b) {
          final comparison = _portModelRank(
            a,
            strategy,
          ).compareTo(_portModelRank(b, strategy));
          return comparison != 0 ? comparison : a.side.index - b.side.index;
        });
      }
    }
  }

  static int _nodeModelOrder(LNode node) =>
      node.hasProperty(modelOrder) ? node.getProperty(modelOrder) : 0x7fffffff;

  static int _portModelRank(LPort port, ModelOrderStrategy strategy) {
    final edges = [...port.incomingEdges, ...port.outgoingEdges];
    if (edges.isEmpty) return 0x7fffffff;
    if (strategy == ModelOrderStrategy.preferNodes) {
      var rank = 0x7fffffff;
      for (final edge in edges) {
        final other = identical(edge.source, port)
            ? edge.target?.node
            : edge.source?.node;
        if (other != null) {
          final candidate = _nodeModelOrder(other);
          if (candidate < rank) rank = candidate;
        }
      }
      return rank;
    }
    var rank = 0x7fffffff;
    for (final edge in edges) {
      if (edge.hasProperty(edgeModelOrder)) {
        final candidate = edge.getProperty(edgeModelOrder);
        if (candidate < rank) rank = candidate;
      }
    }
    return rank;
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

  /// Allocate a [BarycenterState] for every node, indexed by [layer][node].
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
    // ELK: setFirstLayerOrder → minimizeCrossings(randomize=true) →
    //   randomizeBarycenters: barycenter = random.nextDouble() per node.
    // When considerModelOrder is active we instead seed by each node's
    // model-order index so the first layer starts in declaration order
    // (the FIRST_TRY_WITH_INITIAL_ORDER behaviour).
    final layer = order[startIdx];
    if (!generated && crossMin.useModelOrder) {
      final states = crossMin.bary[startIdx];
      for (var i = 0; i < layer.length; i++) {
        final node = layer[i];
        final seed = crossMin.preferNodeOrder && node.hasProperty(modelOrder)
            ? node.getProperty(modelOrder).toDouble()
            : i.toDouble();
        states[node.id]
          ..barycenter = seed
          ..summedWeight = seed
          ..degree = 1;
      }
    } else {
      crossMin.calculation(startIdx).randomizeBarycenters(layer);
    }
    crossMin.sortAndResolve(layer, startIdx);
  }

  void _sweepReducingCrossings(
    List<List<LNode>> order,
    bool forward,
    bool firstSweep,
    _BarycenterHeuristic crossMin,
    _DistributePorts distributePorts, {
    void Function(List<LNode>)? onLayer,
  }) {
    final length = order.length;
    // Distribute ports for the first (fixed) layer.
    distributePorts(order, _firstIndex(forward, length), forward);
    onLayer?.call(order[_firstIndex(forward, length)]);

    // Sweep through the free layers.
    for (
      var i = _firstFree(forward, length);
      _notEnd(length, i, forward);
      i += _next(forward)
    ) {
      crossMin.minimizeCrossings(order, i, forward, firstSweep);
      distributePorts(order, i, forward);
      onLayer?.call(order[i]);
    }
  }
}

// ---------------------------------------------------------------------------
// Barycenter heuristic
// (BarycenterHeuristic.java — inner calculation methods)
// ---------------------------------------------------------------------------

class _GraphSweep {
  _GraphSweep(
    this.graph,
    this.order,
    this.heuristic,
    this.distribute,
    this.counter,
    this.children,
    this.bottomUp,
  );
  final LGraph graph;
  final List<List<LNode>> order;
  final _BarycenterHeuristic heuristic;
  final _DistributePorts distribute;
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
    this._generatedRanker,
    this.generated,
    this._resolver,
  ) : strategy = graph.getProperty(considerModelOrder),
      _forceModelOrder = graph.getProperty(forceNodeModelOrder);

  final PortRanker? _generatedRanker;
  final bool generated;
  final ForsterConstraintResolver _resolver;

  /// Shared port-ranks array (written by `_PortDistributor.calculatePortRanks`).
  final List<double> _portRanks;

  /// The seeded RNG (faithful `java.util.Random`) used for barycenter
  /// perturbation and first-layer randomization.
  final JavaRandom random;

  /// Per-layer per-node barycenter state; indexed [layer][node.id].
  final List<List<BarycenterState>> bary;

  /// Selected model-order preprocessing strategy.
  final ModelOrderStrategy strategy;

  bool get useModelOrder => strategy != ModelOrderStrategy.none;
  bool get preferNodeOrder =>
      strategy == ModelOrderStrategy.nodesAndEdges ||
      strategy == ModelOrderStrategy.preferNodes;

  /// True when `forceNodeModelOrder` is set on the graph — insertion sort is
  /// used instead of stable sort so that model order dominates for real nodes.
  final bool _forceModelOrder;

  late final _ordering = ModelOrderSort(
    modelOrder,
    preferNodeOrder: generated ? _forceModelOrder : preferNodeOrder,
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
      if (_generatedRanker != null) {
        _generatedRanker.calculate(order[fixedLayerIndex], forwardSweep);
      } else {
        final portType = forwardSweep ? _PortType.output : _PortType.input;
        _calculatePortRanks(order[fixedLayerIndex], portType, _portRanks);
      }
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
      if (generated) {
        final positions = <LNode, int>{
          for (var i = 0; i < layer.length; i++) layer[i]: i,
        };
        layer.sort((a, b) {
          final result = _ordering.compare(a, b, states);
          return result == 0 ? positions[a]!.compareTo(positions[b]!) : result;
        });
      } else {
        layer.sort((a, b) => _ordering.compare(a, b, states));
      }
      _resolver.processConstraints(layer);
    }
  }
}

// ---------------------------------------------------------------------------
// Port distributor
// (AbstractBarycenterPortDistributor.java — concrete logic inlined)
// ---------------------------------------------------------------------------

enum _PortType { input, output }

/// Port-rank calculator and port distributor.
/// Mirrors `AbstractBarycenterPortDistributor` with the concrete subclass
/// logic for the "barycenter" variant (ranks = position within layer).
class _PortDistributor {
  _PortDistributor(this._portRanks, List<List<LNode>> initialOrder) {
    _nodePositions = List<List<int>>.generate(
      initialOrder.length,
      (l) => List<int>.filled(initialOrder[l].length, 0),
    );
    for (var l = 0; l < initialOrder.length; l++) {
      for (var n = 0; n < initialOrder[l].length; n++) {
        _nodePositions[l][n] = n;
      }
    }
  }

  final List<double> _portRanks;
  late List<List<int>> _nodePositions;
  final List<LPort> _inLayerPorts = [];
  final List<double> _portBarycenter = [];

  // Grow _portBarycenter lazily to cover any port id.
  void _ensurePortBary(int portId) {
    while (_portBarycenter.length <= portId) {
      _portBarycenter.add(0);
    }
  }

  /// Mirrors `AbstractBarycenterPortDistributor.distributePortsWhileSweeping`.
  void distributePortsWhileSweeping(
    List<List<LNode>> nodeOrder,
    int currentIndex,
    bool isForwardSweep,
  ) {
    _updateNodePositions(nodeOrder, currentIndex);
    final freeLayer = nodeOrder[currentIndex];
    final side = isForwardSweep ? PortSide.west : PortSide.east;
    final isFirst = isForwardSweep
        ? currentIndex == 0
        : currentIndex == nodeOrder.length - 1;

    if (!isFirst) {
      final fixedIdx = isForwardSweep ? currentIndex - 1 : currentIndex + 1;
      final fixedLayer = nodeOrder[fixedIdx];
      final ptFree = isForwardSweep ? _PortType.output : _PortType.input;
      _calculatePortRanks(fixedLayer, ptFree, _portRanks);
      for (final node in freeLayer) {
        _distributePorts(node, side, nodeOrder[currentIndex]);
      }
      // Calculate ranks from the free layer for the fixed layer's other side.
      final ptFixed = isForwardSweep ? _PortType.input : _PortType.output;
      _calculatePortRanks(freeLayer, ptFixed, _portRanks);
      for (final node in fixedLayer) {
        if (node.nestedGraph == null) {
          _distributePorts(node, _opposedSide(side), fixedLayer);
        }
      }
    } else {
      for (final node in freeLayer) {
        _distributePorts(node, side, nodeOrder[currentIndex]);
      }
    }
  }

  PortSide _opposedSide(PortSide side) {
    switch (side) {
      case PortSide.east:
        return PortSide.west;
      case PortSide.west:
        return PortSide.east;
      case PortSide.north:
        return PortSide.south;
      case PortSide.south:
        return PortSide.north;
      default:
        return PortSide.undefined;
    }
  }

  void _updateNodePositions(List<List<LNode>> nodeOrder, int currentIndex) {
    final layer = nodeOrder[currentIndex];
    // Ensure _nodePositions is large enough for this layer.
    while (_nodePositions.length <= currentIndex) {
      _nodePositions.add([]);
    }
    if (_nodePositions[currentIndex].length < layer.length) {
      _nodePositions[currentIndex] = List<int>.filled(layer.length, 0);
    }
    for (var i = 0; i < layer.length; i++) {
      final node = layer[i];
      // nodePositions indexed by [layerId][nodeId]; nodeId = position in layer.
      // We store per-layer position of each node by its id.
      final layerIdx = node.layer!.index;
      while (_nodePositions.length <= layerIdx) {
        _nodePositions.add([]);
      }
      while (_nodePositions[layerIdx].length <= node.id) {
        _nodePositions[layerIdx].add(0);
      }
      _nodePositions[layerIdx][node.id] = i;
    }
  }

  int _positionOf(LNode node) {
    final layerIdx = node.layer!.index;
    if (layerIdx < _nodePositions.length &&
        node.id < _nodePositions[layerIdx].length) {
      return _nodePositions[layerIdx][node.id];
    }
    return 0;
  }

  /// Distributes ports on the given side using barycenter values.
  void _distributePorts(LNode node, PortSide side, List<LNode> currentLayer) {
    if (node.getProperty(_portOrderFixed)) return;
    _distributePortsOnSide(node, _portsOnSide(node, side), currentLayer);
    _distributePortsOnSide(
      node,
      _portsOnSide(node, PortSide.south),
      currentLayer,
    );
    _distributePortsOnSide(
      node,
      _portsOnSide(node, PortSide.north),
      currentLayer,
    );
    _sortPorts(node);
  }

  List<LPort> _portsOnSide(LNode node, PortSide side) =>
      node.ports.where((p) => p.side == side).toList();

  void _distributePortsOnSide(
    LNode node,
    List<LPort> ports,
    List<LNode> layer,
  ) {
    _inLayerPorts.clear();
    double minBary = 0, maxBary = 0;

    for (final port in ports) {
      _ensurePortBary(port.id);
      final isNS = port.side == PortSide.north || port.side == PortSide.south;
      double sum = 0;

      if (isNS) {
        // North/south ports do not have a separate dummy in this port. Use the
        // connected node's current within-layer position as their barycenter,
        // which preserves the ordering decision made by ELK's dummy path.
        for (final edge in port.outgoingEdges) {
          final connected = edge.target;
          if (connected != null) sum += _positionOf(connected.node);
        }
        for (final edge in port.incomingEdges) {
          final connected = edge.source;
          if (connected != null) sum += _positionOf(connected.node);
        }
      } else {
        bool isInLayer = false;
        for (final edge in port.outgoingEdges) {
          final connected = edge.target;
          if (connected == null) continue;
          if (connected.node.layer == node.layer) {
            _inLayerPorts.add(port);
            isInLayer = true;
            break;
          } else {
            sum += _portRanks[connected.id];
          }
        }
        if (isInLayer) continue;
        for (final edge in port.incomingEdges) {
          final connected = edge.source;
          if (connected == null) continue;
          if (connected.node.layer == node.layer) {
            _inLayerPorts.add(port);
            isInLayer = true;
            break;
          } else {
            sum -= _portRanks[connected.id];
          }
        }
        if (isInLayer) continue;
      }

      if (port.degree > 0) {
        _portBarycenter[port.id] = sum / port.degree;
        if (_portBarycenter[port.id] < minBary)
          minBary = _portBarycenter[port.id];
        if (_portBarycenter[port.id] > maxBary)
          maxBary = _portBarycenter[port.id];
      }
    }

    if (_inLayerPorts.isNotEmpty) {
      _calculateInLayerPortBarycenters(node, layer, minBary, maxBary);
    }
  }

  void _calculateInLayerPortBarycenters(
    LNode node,
    List<LNode> layer,
    double minBary,
    double maxBary,
  ) {
    final nodeIndexInLayer = _positionOf(node) + 1;
    final layerSize = layer.length + 1;

    for (final port in _inLayerPorts) {
      _ensurePortBary(port.id);
      int sum = 0;
      int inLayerConnections = 0;
      for (final edge in port.connectedEdges) {
        final other = edge.source == port ? edge.target : edge.source;
        if (other != null && other.node.layer == node.layer) {
          sum += _positionOf(other.node) + 1;
          inLayerConnections++;
        }
      }
      if (inLayerConnections == 0) continue;

      final barycenter = sum / inLayerConnections;
      final side = port.side;
      if (side == PortSide.east) {
        _portBarycenter[port.id] = barycenter < nodeIndexInLayer
            ? minBary - barycenter
            : maxBary + (layerSize - barycenter);
      } else if (side == PortSide.west) {
        _portBarycenter[port.id] = barycenter < nodeIndexInLayer
            ? maxBary + barycenter
            : minBary - (layerSize - barycenter);
      }
    }
  }

  /// Sorts ports clockwise by side ordinal then by barycenter value.
  void _sortPorts(LNode node) {
    node.ports.sort((p1, p2) {
      final s1 = p1.side.index;
      final s2 = p2.side.index;
      if (s1 != s2) return s1 - s2;
      _ensurePortBary(p1.id);
      _ensurePortBary(p2.id);
      final b1 = _portBarycenter[p1.id];
      final b2 = _portBarycenter[p2.id];
      if (b1 == 0 && b2 == 0) return 0;
      if (b1 == 0) return -1;
      if (b2 == 0) return 1;
      return b1.compareTo(b2);
    });
  }
}

/// Assign port ranks for one layer's ports of the given type.
/// Mirrors `AbstractBarycenterPortDistributor.calculatePortRanks`.
void _calculatePortRanks(
  List<LNode> layer,
  _PortType portType,
  List<double> portRanks,
) {
  double consumedRank = 0;
  for (final node in layer) {
    consumedRank += _calculateNodePortRanks(
      node,
      consumedRank,
      portType,
      portRanks,
    );
  }
}

/// Returns the rank consumed by this node (= number of relevant ports).
double _calculateNodePortRanks(
  LNode node,
  double rankSum,
  _PortType portType,
  List<double> portRanks,
) {
  // For fixed port order: assign ranks in the order the ports appear.
  // For free port order: same behaviour (ELK subclass GreedyPortDistributor
  // uses the same approach for the barycenter case).
  final relevant = portType == _PortType.output
      ? node.ports.where(
          (p) => p.outgoingEdges.isNotEmpty || p.side == PortSide.east,
        )
      : node.ports.where(
          (p) => p.incomingEdges.isNotEmpty || p.side == PortSide.west,
        );

  final ports = relevant.toList();
  if (ports.isEmpty) {
    // Still consume one unit of rank so nodes without relevant ports are spaced.
    return 1;
  }
  for (var i = 0; i < ports.length; i++) {
    portRanks[ports[i].id] = rankSum + i + 1;
  }
  return ports.length.toDouble();
}

// ---------------------------------------------------------------------------
// Crossings counter
// (AllCrossingsCounter + CrossingsCounter + BinaryIndexedTree)
// ---------------------------------------------------------------------------

class _AllCrossingsCounter {
  _AllCrossingsCounter(
    this._portPositions,
    List<List<LNode>> initialOrder,
    this.generated,
  ) : _hyperedges = List<bool>.filled(initialOrder.length, false),
      _hasNorthSouthPorts = List<bool>.filled(initialOrder.length, false) {
    // Detect north/south-port dummy layers for later use.
    for (var l = 0; l < initialOrder.length; l++) {
      for (final node in initialOrder[l]) {
        if (generated) {
          for (final p in node.ports) {
            if (p.degree > 1 && p.side == PortSide.east) _hyperedges[l] = true;
            if (p.degree > 1 && p.side == PortSide.west && l > 0)
              _hyperedges[l - 1] = true;
          }
        }
        if (node.type == NodeType.northSouthPort ||
            !generated &&
                node.ports.any(
                  (p) => p.side == PortSide.north || p.side == PortSide.south,
                )) {
          _hasNorthSouthPorts[l] = true;
        }
      }
    }
  }

  final List<int> _portPositions;
  final List<bool> _hasNorthSouthPorts;
  final bool generated;
  final List<bool> _hyperedges;

  /// Mirrors `AllCrossingsCounter.countAllCrossings`.
  int countAllCrossings(List<List<LNode>> order) {
    if (order.isEmpty) return 0;
    int crossings = 0;
    // In-layer crossings on the west side of the leftmost layer.
    crossings += _crossingCounter().countInLayerCrossingsOnSide(
      order[0],
      order[0],
      PortSide.west,
    );
    // In-layer crossings on the east side of the rightmost layer.
    crossings += _crossingCounter().countInLayerCrossingsOnSide(
      order[order.length - 1],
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
      // Between-layer crossings (no hyperedge variant in scope).
      if (_hyperedges[layerIndex]) {
        final left = order[layerIndex], right = order[layerIndex + 1];
        total += countHyperedgeCrossings(left, right, _portPositions);
        total += _crossingCounter().countInLayerCrossingsOnSide(
          left,
          left,
          PortSide.east,
        );
        total += _crossingCounter().countInLayerCrossingsOnSide(
          right,
          right,
          PortSide.west,
        );
      } else {
        total += _crossingCounter().countCrossingsBetweenLayers(
          order[layerIndex],
          order[layerIndex + 1],
        );
      }
    }
    if (_hasNorthSouthPorts[layerIndex]) {
      total += generated
          ? NorthSouthCrossings(_portPositions).count(order[layerIndex])
          : _countNorthSouthPortCrossings(order[layerIndex]);
    }
    return total;
  }

  /// Counts inversions between the order of north/south ports on a node and
  /// the within-layer order of their opposite endpoints. ELK normally models
  /// these with north/south dummy nodes; this direct form is equivalent for
  /// the explicit-side ports represented by this implementation.
  int _countNorthSouthPortCrossings(List<LNode> layer) {
    var crossings = 0;
    for (final node in layer) {
      for (final side in [PortSide.north, PortSide.south]) {
        final ends = <(int, int)>[];
        var portOrder = 0;
        for (final port in node.ports.where((p) => p.side == side)) {
          for (final edge in port.connectedEdges) {
            final opposite = identical(edge.source, port)
                ? edge.target?.node
                : edge.source?.node;
            if (opposite != null) ends.add((portOrder, opposite.index));
          }
          portOrder++;
        }
        for (var i = 0; i < ends.length; i++) {
          for (var j = i + 1; j < ends.length; j++) {
            if ((ends[i].$1 - ends[j].$1) * (ends[i].$2 - ends[j].$2) < 0) {
              crossings++;
            }
          }
        }
      }
    }
    return crossings;
  }

  _CrossingsCounter _crossingCounter() => _CrossingsCounter(_portPositions);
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
    // Assign port positions in counter-clockwise order.
    final ports = _initPortPositionsCounterClockwise(
      leftLayerNodes,
      rightLayerNodes,
    );
    final tree = _BinaryIndexedTree(ports.length);
    return countCrossingsOnPorts(ports, tree);
  }

  /// Mirrors `CrossingsCounter.countInLayerCrossingsOnSide`.
  int countInLayerCrossingsOnSide(
    List<LNode> nodes,
    List<LNode> layerNodes,
    PortSide side,
  ) {
    final ports = _initPortPositionsForInLayerCrossings(nodes, side);
    final tree = _BinaryIndexedTree(ports.length);
    return countInLayerCrossingsOnPorts(ports, tree);
  }

  // ---- Position initialisation ----

  /// Mirrors `CrossingsCounter.initPortPositionsCounterClockwise`:
  /// left layer east ports top-to-bottom, right layer west ports bottom-to-top.
  List<LPort> _initPortPositionsCounterClockwise(
    List<LNode> leftLayerNodes,
    List<LNode> rightLayerNodes,
  ) {
    final ports = <LPort>[];
    _initPositions(leftLayerNodes, ports, PortSide.east, topDown: true);
    _initPositions(rightLayerNodes, ports, PortSide.west, topDown: false);
    return ports;
  }

  List<LPort> _initPortPositionsForInLayerCrossings(
    List<LNode> nodes,
    PortSide side,
  ) {
    final ports = <LPort>[];
    _initPositions(nodes, ports, side, topDown: true);
    return ports;
  }

  void _initPositions(
    List<LNode> nodes,
    List<LPort> ports,
    PortSide side, {
    required bool topDown,
  }) {
    final start = topDown ? 0 : nodes.length - 1;
    final step = topDown ? 1 : -1;
    int numPorts = ports.length;
    for (var i = start; topDown ? i < nodes.length : i >= 0; i += step) {
      final node = nodes[i];
      final nodePorts = _getPortsOnSide(node, side, topDown);
      for (final port in nodePorts) {
        portPositions[port.id] = numPorts++;
      }
      ports.addAll(nodePorts);
    }
  }

  /// Mirrors `CrossingsCounter.getPorts`:
  /// east = top-to-bottom (topDown) or bottom-to-top (!topDown).
  /// west = reversed of east.
  List<LPort> _getPortsOnSide(LNode node, PortSide side, bool topDown) {
    final all = node.ports.where((p) => p.side == side).toList();
    if (side == PortSide.east) {
      return topDown ? all : all.reversed.toList();
    } else {
      return topDown ? all.reversed.toList() : all;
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
  void transferToGraph(LGraph graph, {bool fixPortOrder = false}) {
    final updatePortOrder = <LNode>{};
    for (var i = 0; i < graph.layers.length; i++) {
      final layer = graph.layers[i];
      final savedNodes = _nodeOrder[i];
      final savedPorts = _portOrders[i];
      for (var j = 0; j < savedNodes.length; j++) {
        final node = savedNodes[j];
        if (fixPortOrder && !node.getProperty(portConstraints).isOrderFixed) {
          node.setProperty(portConstraints, PortConstraints.fixedOrder);
        }
        layer.nodes[j] = node;
        node.id = j;
        node.ports
          ..clear()
          ..addAll(savedPorts[j]);
      }
      if (fixPortOrder) {
        for (final node in savedNodes) {
          if (node.type == NodeType.northSouthPort) {
            updatePortOrder.add(correctPortSides(node));
            updatePortOrder.add(node);
          }
        }
      }
    }
    for (final node in updatePortOrder) {
      PortListSorter.sortFixedPorts(node);
    }
  }
}
