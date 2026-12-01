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

import 'intermediate_ports.dart' show extPortSide;

import 'generated/greedy_cycle_breaker.dart' show cycleBreakingRandom;
import 'java_random.dart';
import 'lgraph.dart';
import 'intermediate_edges.dart' show junctionPoints;
import 'phase.dart';
import 'property.dart';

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
/// `SPACING_NODE_NODE_BETWEEN_LAYERS`). The engine stores this on the graph as
/// `bk.spacing.layer` (default 20); the edge router falls back to that default.
const _nodeNodeBetweenLayers = Property<double>('bk.spacing.layer', 20.0);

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

const _routingAlignment = Property<int>('p5.alignment', 0);
final _floatStorage = Float32List(1);
double _float32(double value) => (_floatStorage..[0] = value)[0];
