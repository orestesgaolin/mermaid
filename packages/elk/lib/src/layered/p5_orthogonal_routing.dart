/// Phase 5 — faithful port of ELK's `OrthogonalRoutingGenerator`
/// (`p5edges/orthogonal/OrthogonalRoutingGenerator.java`) plus its supporting
/// classes: [_HyperEdgeSegment], [_HyperEdgeSegmentDependency],
/// [_GeneratedRoutingCycles], and the west-to-east routing strategy
/// [_WestToEastRoutingStrategy].
///
/// Algorithm outline (for each pair of adjacent layers):
///   1. Create [_HyperEdgeSegment]s for source-side EAST ports and target-side
///      WEST ports, grouping connected ports into one segment.
///   2. Build ordering dependencies between segments (critical = would overlap,
///      regular = weighted by crossings).
///   3. Break critical dependency cycles by splitting a selected segment into
///      two trunks joined through a free routing area.
///   4. Break non-critical cycles by reversing / removing the minimum-weight
///      dependency.
///   5. Topological slot assignment (BFS-based numbering).
///   6. Emit [LEdge.bendPoints] for each non-straight edge.
///
/// Faithfulness notes:
///   - The generated cycle detector resolves ties with the layout RNG.
///   - Hyperedge junction points are emitted through the `junctionPoints`
///     property and propagated to the public layout result.
///
/// The engine normalizes every requested direction into this west-to-east
/// routing frame and converts the completed graph back into its parent frame.
library;

import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import '../api/options.dart' show ElkLayoutOptions;
import 'intermediate_ports.dart' show extPortSide, reversedProperty;
import 'port_distribution.dart' show northSouthOriginPort;

import 'generated/greedy_cycle_breaker.dart' show cycleBreakingRandom;
import 'java_random.dart';
import 'lgraph.dart';
import 'intermediate_edges.dart' show junctionPoints, routedAsPolyline;
import 'phase.dart';
import 'horizontal_graph_compactor.dart';
import 'property.dart';

part 'p5_polyline_routing.dart';
part 'p5_spline_routing.dart';
part 'generated/spline_ranking.dart';
part 'generated/routing_cycles.dart';
part 'generated/orthogonal_router.dart';

// ---------------------------------------------------------------------------
// Property constants defined in this file
// ---------------------------------------------------------------------------

/// Edge-to-edge spacing inside a routing channel (ELK `SPACING_EDGE_EDGE_BETWEEN_LAYERS`).
/// Default 10; the engine overrides it (from `spacingBaseValue`) via the graph
/// property below.
const edgeEdgeSpacing = 10.0;
const _edgeEdgeProp = Property<double>('p5.spacing.edgeEdge', edgeEdgeSpacing);

/// Spacing between an edge and a node across a layer gap
/// (ELK `SPACING_EDGE_NODE_BETWEEN_LAYERS`, default 10). This is the offset of
/// the first routing slot from the node border — i.e. the length of the stub by
/// which every edge leaves its node before turning.
const edgeNodeSpacing = 10.0;
const _edgeNodeProp = Property<double>('p5.spacing.edgeNode', edgeNodeSpacing);

/// Node-to-node spacing between adjacent layers (ELK
/// `SPACING_NODE_NODE_BETWEEN_LAYERS`, default 20). The engine sets it on the
/// graph; node placement, label placement and the edge router read it. This
/// is the only declaration of the `bk.spacing.layer` id.
const nodeNodeBetweenLayersSpacing = Property<double>('bk.spacing.layer', 20.0);
const _nodeNodeBetweenLayers = nodeNodeBetweenLayersSpacing;

// ---------------------------------------------------------------------------
// Public processor
// ---------------------------------------------------------------------------

/// Routes edges orthogonally between every pair of adjacent layers.
///
/// Pre-conditions:
///   - The graph has been layered and nodes placed (positions set).
///   - Long edges have been split into adjacent-layer hops via dummy nodes.
///
/// Post-conditions:
///   - Every [LEdge] that spans adjacent layers has [LEdge.bendPoints]
///     populated with the axis-aligned route.
class OrthogonalRoutingGenerator implements ILayoutProcessor {
  @override
  void process(LGraph graph) => _routeOrthogonal(graph);
}

/// Routes the upper or lower channel for edges that meet a compound node.
int routeHierarchyChannel(
  LGraph graph,
  Iterable<LNode> source,
  Iterable<LNode> target,
  double start,
  double spacing, {
  required bool northToSouth,
}) {
  final strategy = northToSouth
      ? _NorthToSouthRoutingStrategy()
      : _SouthToNorthRoutingStrategy();
  return _Channel(
    spacing,
    graph.getProperty(cycleBreakingRandom) ?? JavaRandom(1),
    strategy,
  ).routeEdges(source, target, start);
}

const _routingAlignment = Property<int>('p5.alignment', 0);
final _floatStorage = Float32List(1);
double _float32(double value) => (_floatStorage..[0] = value)[0];

/// The self-loop slot assigner uses the orthogonal router's weighted cycle breaker.
class LoopRoutingSegment {
  final _segment = _HyperEdgeSegment(_WestToEastRoutingStrategy());
  final incoming = <LoopRoutingSegment>[], outgoing = <LoopRoutingSegment>[];
  static void link(LoopRoutingSegment from, LoopRoutingSegment to, int weight) {
    _HyperEdgeSegmentDependency.createRegular(
      from._segment,
      to._segment,
      weight,
    );
  }

  int getRoutingSlot() => _segment.routingSlot;
  void setRoutingSlot(int value) => _segment.routingSlot = value;
  void setInWeight(int value) => _segment.inWeight = value;
  void setOutWeight(int value) => _segment.outWeight = value;
  int getOutWeight() => _segment.outWeight;
}

void breakLoopRoutingCycles(List<LoopRoutingSegment> segments, LGraph graph) {
  final bySegment = {for (final wrapper in segments) wrapper._segment: wrapper};
  final random = graph.getProperty(cycleBreakingRandom) ?? JavaRandom(1);
  _Channel(0, random).breakNonCriticalCycles(bySegment.keys.toList(), random);
  for (final wrapper in segments) {
    wrapper.incoming.addAll(
      wrapper._segment.incomingDeps.map((dep) => bySegment[dep.source!]!),
    );
    wrapper.outgoing.addAll(
      wrapper._segment.outgoingDeps.map((dep) => bySegment[dep.target!]!),
    );
  }
}
