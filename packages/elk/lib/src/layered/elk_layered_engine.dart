/// Builds the internal layered graph, runs the native ELK stages, and exports
/// public geometry in the requested direction. Separate child layouts finish
/// before parent component packing. Included child layouts share the crossing
/// minimization pass with their parent.
library;

import 'dart:math' as math;

import '../api/input_geometry.dart';
import 'interactive_crossing_minimizer.dart';
import 'comment_processors.dart';
import 'direction_congruency.dart';
import 'alternating_layer_unzipper.dart';
import 'horizontal_graph_compactor.dart';
import 'alternative_node_placement.dart'
    show
        nodePlacementStrategy,
        layoutNodePlacement,
        NodePlacementRepeater,
        placementDampening,
        placementFlexibility,
        NodeFlexibility;
import 'generated/component_packing.dart';

import 'attached_labels.dart';
import 'generated/greedy_cycle_breaker.dart' show cycleBreakingRandom;
import 'java_random.dart';
import 'graph_direction.dart';
import 'hyperedge_adapter.dart';
import 'hypernode_processor.dart';
import 'graph_wrapping.dart';
import 'implicit_port_merger.dart';
import '../api/graph.dart';
import '../api/options.dart';
import '../api/result.dart';
import '../api/result_padding.dart';
import 'intermediate_constraints.dart';
import 'intermediate_edges.dart';
import 'intermediate_labels.dart';
import 'intermediate_ports.dart' hide portConstraints, PortConstraints;
import 'intermediate_ports.dart' as intermediate_ports;
import 'intermediate_selfloops.dart';
import 'intermediate_sizing.dart';
import 'lgraph.dart';
import 'property.dart';
import 'cycle_stage.dart';
import 'generated/ordered_cycle_breakers.dart'
    show
        cycleMaxModelOrder,
        cycleEnforceGroupOrder,
        cycleModelOrderGroups,
        cycleGroupId;
import 'model_order_groups.dart';
import 'model_order_cycle_breakers.dart'
    show
        cyclePreferredSource,
        cyclePreferredTarget,
        cycleLayerId,
        StrongComponentCycleBreaker;
import 'longest_path_layerer.dart';
import 'ordered_layerers.dart';
import 'partition_processors.dart';
import 'layout_exclusions.dart';
import 'layered_shape_layout.dart';
import 'width_layerers.dart';
import 'high_degree_layering.dart';
import 'node_promotion.dart';
import 'p2_network_simplex_layerer.dart';
import 'generated/north_south_ports.dart';
import 'generated/hierarchy_ports.dart';
import 'generated/hierarchy_port_routing.dart';
import 'p3_layer_sweep_crossing_minimizer.dart';
import 'generated/sort_by_input.dart';
import 'generated/sweep_hierarchy.dart'
    show sweepHierarchy, sweepOrigin, insideConnections;
import 'p4_bk_node_placer.dart';
import 'p5_orthogonal_routing.dart';
import 'phase.dart';

/// Padding added around a compound node's nested content (ELK's default node
/// padding for a hierarchical node).
const _defaultCompoundPadding = ElkPadding(
  top: 12,
  right: 12,
  bottom: 12,
  left: 12,
);

/// Computes the public layout using the native layered engine.
ElkResult layeredLayout(ElkGraph graph) {
  if (hasLayoutExclusions(graph)) {
    return layoutWithExclusions(graph, _layeredLayout);
  }
  return _layeredLayout(graph);
}

ElkResult _layeredLayout(ElkGraph graph) {
  final expansion = HyperedgeExpansion.expandIfNeeded(graph);
  graph = expansion?.graph ?? graph;
  final dir = graph.layoutOptions.resolvedDirection;
  // Internal flow is always RIGHT; DOWN/UP transpose the axes, LEFT/UP mirror.
  final transpose = dir == ElkDirection.down || dir == ElkDirection.up;

  final engine = _Engine(
    graph.layoutOptions,
    transpose,
    dir,
    graph.allowMixedHierarchyDirections,
  );
  final rootHierarchy =
      graph.layoutOptions.resolvedHierarchyHandling ==
          ElkHierarchyHandling.includeChildren
      ? _HierarchyMode.includeChildren
      : _HierarchyMode.separateChildren;

  // Build the (possibly hierarchical) LGraph; lay it out.
  if (graph.children.any((node) => node.isCompound)) {
    engine.noteHierarchyCrossings(graph.children, graph.edges);
  }
  final root = engine.buildGraph(
    graph.children,
    graph.edges,
    dir,
    rootHierarchy,
  );
  engine.layoutHierarchy(root);

  // Extract the root graph into the result tree.
  final padded = padRootResult(
    engine.extractRoot(root),
    graph.layoutOptions.resolvedPadding,
  );
  final labeled = engine.restoreUnplacedEdgeLabels(padded);
  final result = expansion?.restore(labeled) ?? labeled;
  if (graph.layoutOptions.option('nodeSize.fixedGraphSize').toString() ==
      'true') {
    return ElkResult(
      width: graph.width,
      height: graph.height,
      children: result.children,
      edges: result.edges,
    );
  }
  return result;
}

/// Maps a declared [ElkPortSide] (in output space) to the internal [PortSide]
/// (in RIGHT-flow internal space) by applying the inverse of the output
/// transform.
///
/// The output transform is:
///   - `transpose` (DOWN/UP): internal-X → output-Y, internal-Y → output-X
///   - `dir == left`:  output-X is mirrored (large internal-X → small output-X)
///   - `dir == up`:    output-Y is mirrored (large internal-Y → small output-Y)
///
/// Inverse mapping:
///
///   DOWN:  output-EAST  (large output-X) → large internal-Y → internal-SOUTH
///          output-WEST  → internal-NORTH
///          output-SOUTH (large output-Y) → large internal-X → internal-EAST
///          output-NORTH → internal-WEST
///
///   RIGHT: no transpose, no mirror → sides are identical.
///
///   LEFT:  no transpose, X mirrored → EAST↔WEST flip.
///
///   UP:    transpose + Y mirror
///          output-EAST  → large internal-Y → internal-SOUTH
///          output-WEST  → internal-NORTH
///          output-SOUTH → internal-WEST
///          output-NORTH → internal-EAST
PortSide _outputSideToInternal(
  ElkPortSide side,
  bool transpose,
  ElkDirection dir,
) {
  if (transpose) {
    // DOWN and UP both swap X↔Y axes. UP additionally mirrors output Y, so
    // output NORTH/SOUTH map to the opposite internal flow-axis sides.
    return switch (side) {
      ElkPortSide.east => PortSide.south,
      ElkPortSide.west => PortSide.north,
      ElkPortSide.south =>
        dir == ElkDirection.up ? PortSide.west : PortSide.east,
      ElkPortSide.north =>
        dir == ElkDirection.up ? PortSide.east : PortSide.west,
    };
  }
  if (dir == ElkDirection.left) {
    // X is mirrored: EAST and WEST flip.
    return switch (side) {
      ElkPortSide.east => PortSide.west,
      ElkPortSide.west => PortSide.east,
      ElkPortSide.north => PortSide.north,
      ElkPortSide.south => PortSide.south,
    };
  }
  // RIGHT (default): output space == internal space.
  return switch (side) {
    ElkPortSide.east => PortSide.east,
    ElkPortSide.west => PortSide.west,
    ElkPortSide.north => PortSide.north,
    ElkPortSide.south => PortSide.south,
  };
}

/// A lightweight pipeline processor injected just before [PortSideProcessor].
///
/// It marks nodes in [fixedSideNodes] with `portConstraints = FIXED_SIDE`,
/// using [intermediate_ports.portConstraints] (the intermediate_ports type) so that
/// [PortSideProcessor] — which reads the same property with that type — will
/// respect the explicitly pre-set port sides and not override them.
///
/// This must run AFTER [EdgeAndLayerConstraintEdgeReverser] (which reads
/// portConstraints using intermediate_constraints' type; when the property is
/// unset at that point, it safely defaults to `free`).
class _MarkFixedSideConstraints implements ILayoutProcessor {
  _MarkFixedSideConstraints(this.fixedSideNodes, this.constraints);
  final Map<LNode, intermediate_ports.PortConstraints> constraints;
  final Set<LNode> fixedSideNodes;

  @override
  void process(LGraph graph) {
    for (final ln in fixedSideNodes) {
      if (ln.graph == graph) {
        ln.setProperty(
          intermediate_ports.portConstraints,
          constraints[ln] ?? intermediate_ports.PortConstraints.fixedSide,
        );
      }
    }
  }
}

/// ELK ConstraintsPostprocessor numbers real nodes and skips dummy-only layers.
class _AssignLayerPositions implements ILayoutProcessor {
  _AssignLayerPositions(this.positions);

  final Map<LNode, Map<String, Object>> positions;

  @override
  void process(LGraph graph) {
    var layerIndex = 0;
    for (final layer in graph.layers) {
      var index = 0;
      for (final node in layer.nodes.where((n) => n.type == NodeType.normal)) {
        positions[node] = {
          'layered.layering.layerId': layerIndex,
          'layered.crossingMinimization.positionId': index++,
        };
      }
      if (index > 0) layerIndex++;
    }
  }
}

/// Links a cluster's external [LPort] to the external-port dummy inside its
/// nested graph. After the nested graph is laid out, the dummy's resolved
/// cross-axis position is copied onto the port so the parent routes the outer
/// segment to the same border point. [east] = the port is on the cluster's east
/// (output) side; otherwise west (input).
class _PortLink {
  _PortLink(
    this.port,
    this.dummy,
    this.east, {
    this.declaredSide,
    this.borderOffset = 0,
  });
  final double borderOffset;
  final LPort port;
  final LNode dummy;
  final bool east;
  final PortSide? declaredSide;
}

class _DeclaredBoundaryRoute {
  const _DeclaredBoundaryRoute(this.owner, this.port, this.source);
  final LNode owner;
  final LPort port;
  final bool source;
}

enum _HierarchyMode { includeChildren, separateChildren }

/// Per-run layout engine. Holds the shared options/transform and the mapping
/// from input ids to [LNode]s so cross-references (edges) can be resolved
/// within each hierarchy level.
class _Engine {
  _Engine(
    this.options,
    this.transpose,
    this.dir,
    this.allowMixedHierarchyDirections,
  ) : _implicitPorts = ImplicitPortMerger(enabled: options.mergeEdges);

  final ImplicitPortMerger _implicitPorts;
  static const _hasCommentBoxes = Property<bool>('hasCommentBoxes', false);
  final _layerPositions = <LNode, Map<String, Object>>{};

  final bool allowMixedHierarchyDirections;
  final ElkLayoutOptions options;
  final bool transpose;
  final ElkDirection dir;

  /// Running model (declaration) order index assigned to each built [LNode].
  int _modelOrderCounter = 0;
  final _declaredEdgeOrder = <LGraph, Map<String, int>>{};
  final _compoundMinimum = <LNode, KVector>{};

  /// Per-graph: id → LNode for the nodes directly in that graph.
  final Map<LGraph, Map<String, LNode>> nodesByGraph = {};
  final Map<LGraph, ElkDirection> _directionByGraph = {};
  final Map<LGraph, _HierarchyMode> _hierarchyByGraph = {};

  /// Per-graph: edge id → LEdge for the edges directly in that graph.
  final Map<LGraph, Map<String, LEdge>> edgesByGraph = {};

  /// Per-node: declared port id → LPort (only for explicitly declared ports).
  /// Used both for edge resolution and for result extraction.
  final Map<LNode, Map<String, LPort>> declaredPortsById = {};

  /// Nodes that have at least one explicitly-declared port with a fixed side.
  /// Used by [_MarkFixedSideConstraints] to set portConstraints just before
  /// [PortSideProcessor] runs (so PortSideProcessor won't override explicit sides).
  final Set<LNode> _nodesWithFixedSides = {};
  final _scopeOptions = <LGraph, ElkLayoutOptions>{};
  final _componentPriority = <LNode, int>{};
  final _declaredConstraints = <LNode, intermediate_ports.PortConstraints>{};
  final _greedySwitchGraphs = <LGraph, ElkGreedySwitch>{};
  final Set<LGraph> _graphsWithNorthSouthPorts = {};

  /// Per-graph: this graph's direct-child input [ElkNode]s (for descent during
  /// cross-hierarchy edge splitting).
  final Map<LGraph, List<ElkNode>> _graphElkNodes = {};

  /// Per-graph: declared port id → owning [LNode] for that graph's direct
  /// children (mirror of buildGraph's local `portNodeById`).
  final Map<LGraph, Map<String, LNode>> _graphPortNode = {};

  /// Cross-hierarchy edges split into per-graph segments. Maps the original
  /// edge id to its ordered chain of [LEdge] segments (source→target). Each
  /// segment lives in some graph's edge map and is collected with root-absolute
  /// points during extraction; [_collectEdges] accumulates those points into
  /// [_crossSegmentPoints] keyed by segment instead of emitting them, and
  /// [extractRoot] concatenates them into one [ElkPositionedEdge].
  final Map<String, List<LEdge>> _crossSegments = {};
  final _sharedBoundary = <(LNode, LPort, bool), (LPort, LEdge)>{};
  final _crossLabelOwners = <int, String>{};
  final _parentEndpointSegments = <LEdge>{};

  /// Segment [LEdge]s that belong to a split cross-hierarchy edge — so
  /// [_collectEdges] knows to accumulate rather than emit them.
  final Set<LEdge> _crossSegmentEdges = {};

  /// Accumulated root-absolute polyline for each cross-hierarchy segment.
  final Map<LEdge, List<ElkPoint>> _crossSegmentPoints = {};

  final _edgesWithUnplacedLabels = <String, (ElkEdge, LGraph)>{};

  /// Positioned labels carried by cross-hierarchy segments.
  final Map<LEdge, List<(int, ElkPositionedLabel)>> _crossSegmentLabels = {};
  final Map<LLabel, int> _inputLabelOrder = {};
  final Map<LEdge, List<ElkPoint>> _crossSegmentJunctions = {};

  /// Edges crossing a SEPARATE_CHILDREN boundary remain in output but have no
  /// routed sections, matching the useful part of elkjs separate-hierarchy
  /// output without throwing for a nested explicit boundary.
  final Map<String, ElkEdge> _unroutedEdges = {};

  /// Deferred links: after a nested graph is laid out, copy each external-port
  /// dummy's resolved border position onto the cluster's external [LPort].
  final List<_PortLink> _portLinks = [];
  final Map<LEdge, _DeclaredBoundaryRoute> _declaredBoundaryRoutes = {};
  final Map<LEdge, ElkPoint> _declaredBoundaryPoints = {};
  final Map<LPort, ElkPortSide> _declaredOutputSides = {};

  /// Output-space band (height) reserved at the top of a compound node for its
  /// label (subgraph title). ELK upstream reserves this via node labels with
  /// `nodeLabels.placement = INSIDE V_TOP`; we model it as an empty band so
  /// edges/children never overlap the title. Keyed by the compound [LNode].
  final Map<LNode, double> _compoundBand = {};
  final Map<LNode, ElkPadding> _compoundPadding = {};

  /// Compounds with an edge through their border: one endpoint inside the
  /// compound and the other outside it or on the compound itself. ELK gives
  /// such a nested graph `EXTERNAL_PORTS`, and then every port of the
  /// compound gets an external-port dummy (`CompoundGraphPreprocessor`).
  final Set<String> _crossedCompounds = {};

  /// Fills [_crossedCompounds] from every edge of the input graph.
  void noteHierarchyCrossings(List<ElkNode> roots, List<ElkEdge> rootEdges) {
    final parentOf = <String, String>{};
    final portOwner = <String, String>{};
    final edges = [...rootEdges];
    void walk(ElkNode node) {
      for (final port in node.ports) {
        portOwner[port.id] = node.id;
      }
      edges.addAll(node.edges);
      for (final child in node.children) {
        parentOf[child.id] = node.id;
        walk(child);
      }
    }

    roots.forEach(walk);
    Set<String> ancestors(String endpoint) => {
      for (
        var p = parentOf[portOwner[endpoint] ?? endpoint];
        p != null;
        p = parentOf[p]
      )
        p,
    };

    for (final edge in edges) {
      for (final source in edge.sources) {
        for (final target in edge.targets) {
          final a = ancestors(source), b = ancestors(target);
          _crossedCompounds
            ..addAll(a.difference(b))
            ..addAll(b.difference(a));
        }
      }
    }
  }

  /// Builds an [LGraph] from a level's [nodes] and [edges]. Compound children
  /// recurse into a [LNode.nestedGraph]. Edges are placed in the graph that
  /// directly contains both endpoints; cross-hierarchy edges are split at each
  /// enclosing cluster boundary and stitched during result extraction.
  LGraph buildGraph(
    List<ElkNode> nodes,
    List<ElkEdge> edges,
    ElkDirection localDirection,
    _HierarchyMode hierarchyMode, [
    ElkLayoutOptions? scopedOptions,
  ]) {
    final options = scopedOptions ?? this.options;
    final lg = LGraph();
    _scopeOptions[lg] = options;
    _declaredEdgeOrder[lg] = {
      for (final (index, edge) in edges.indexed) edge.id: index,
    };
    const groupPrefix = 'layered.considerModelOrder.groupModelOrder.';
    if (int.tryParse('${options.option('${groupPrefix}cbPreferredSourceId')}')
        case final value?) {
      lg.setProperty(cyclePreferredSource, value);
    }
    if (int.tryParse('${options.option('${groupPrefix}cbPreferredTargetId')}')
        case final value?) {
      lg.setProperty(cyclePreferredTarget, value);
    }

    lg.setProperty(
      cycleEnforceGroupOrder,
      options.option('${groupPrefix}cbGroupOrderStrategy') == 'ENFORCED',
    );
    if (options.option('${groupPrefix}cmGroupOrderStrategy')
        case final strategy?) {
      lg.setProperty(crossingGroupStrategy, strategy.toString());
    }
    if (options.option('${groupPrefix}cmEnforcedGroupOrders')
        case final List groups) {
      lg.setProperty(enforcedCrossingGroups, groups.cast<int>());
    }
    lg.setProperty(longEdgeMissingOrder, switch (options.option(
      'layered.considerModelOrder.longEdgeStrategy',
    )) {
      'EQUAL' => 0,
      'DUMMY_NODE_UNDER' => -0x80000000,
      _ => 0x7fffffff,
    });
    lg.setProperty(
      portModelOrderEnabled,
      options.option('layered.considerModelOrder.portModelOrder').toString() ==
          'true',
    );
    _directionByGraph[lg] = localDirection;
    _hierarchyByGraph[lg] = hierarchyMode;
    lg.setProperty(
      sweepHierarchy,
      hierarchyMode == _HierarchyMode.includeChildren,
    );
    final localTranspose =
        localDirection == ElkDirection.down ||
        localDirection == ElkDirection.up;
    // Apply the resolved spacing from the public options. Each spacing that
    // is not set explicitly derives from `spacingBaseValue` as in ELK's
    // `LayeredSpacings` (ELK default × baseValue / 20). The BK placer reads
    // the node/layer props; the orthogonal router reads the edge props.
    lg.setProperty(
      medianSweep,
      options.option('layered.crossingMinimization.strategy') ==
          'MEDIAN_LAYER_SWEEP',
    );
    lg.setProperty(bkNodeNodeSpacing, options.resolvedNodeNode);
    final favorStraight = options.option(
      'layered.nodePlacement.favorStraightEdges',
    );
    lg.setProperty(
      bkFavorStraightEdges,
      favorStraight == null
          ? (options.option('edgeRouting') ?? 'ORTHOGONAL') == 'ORTHOGONAL'
          : favorStraight.toString() == 'true',
    );
    lg.setProperty(
      nodeNodeBetweenLayersSpacing,
      options.resolvedNodeNodeBetweenLayers,
    );
    // Spacing between adjacent long-edge dummy chains during Brandes–Köpf
    // placement.
    lg.setProperty(bkEdgeEdgeSpacing, options.resolvedEdgeEdge);
    // Spacing between a pass-by edge (long-edge dummy) and a real/compound node
    // in the same layer.
    lg.setProperty(bkNodeEdgeSpacing, options.resolvedEdgeNode);
    lg.setProperty(
      const Property<double>('p5.spacing.edgeEdge'),
      options.resolvedEdgeEdgeBetweenLayers,
    );
    lg.setProperty(
      const Property<double>('p5.spacing.edgeNode'),
      options.resolvedEdgeNodeBetweenLayers,
    );
    // Model order: the crossing minimizer reads these to keep nodes in input
    // declaration order (ELK's considerModelOrder / forceNodeModelOrder).
    lg.setProperty(considerModelOrder, switch (options.considerModelOrder) {
      ElkConsiderModelOrder.none => ModelOrderStrategy.none,
      ElkConsiderModelOrder.nodesAndEdges => ModelOrderStrategy.nodesAndEdges,
      ElkConsiderModelOrder.preferEdges => ModelOrderStrategy.preferEdges,
      ElkConsiderModelOrder.preferNodes => ModelOrderStrategy.preferNodes,
    });
    lg.setProperty(
      crossingNodeInfluence,
      double.tryParse(
            '${options.option('layered.considerModelOrder.crossingCounterNodeInfluence')}',
          ) ??
          0,
    );
    lg.setProperty(
      crossingPortInfluence,
      double.tryParse(
            '${options.option('layered.considerModelOrder.crossingCounterPortInfluence')}',
          ) ??
          0,
    );
    if (options.forceNodeModelOrder) {
      lg.setProperty(forceNodeModelOrder, true);
    }

    // LCA edge assignment (faithful to ELK, where an edge belongs to the
    // lowest common ancestor graph of its endpoints regardless of which graph
    // it was declared in). Partition the incoming edges: an edge whose *both*
    // endpoints lie inside a single compound child is owned by that child's
    // nested graph (push it down); everything else is owned at this level.
    final ownedHere = <ElkEdge>[];
    final perChild = <String, List<ElkEdge>>{};
    // Index descendants once per scope. The compound and its own ports
    // are boundary endpoints and belong to this scope.
    final compoundOwner = <String, ElkNode>{};
    void indexDescendants(ElkNode node, ElkNode owner) {
      compoundOwner[node.id] = owner;
      for (final port in node.ports) {
        compoundOwner[port.id] = owner;
      }
      for (final child in node.children) {
        indexDescendants(child, owner);
      }
    }

    for (final node in nodes) {
      for (final child in node.children) {
        indexDescendants(child, node);
      }
    }
    for (final e in edges) {
      final owner = compoundOwner[e.source];
      if (owner != null && compoundOwner[e.target] == owner) {
        (perChild[owner.id] ??= []).add(e);
      } else {
        ownedHere.add(e);
      }
    }
    // An edge declared by a compound and attached to one of that compound's
    // own ports belongs to the enclosing graph. Hoist it here so the boundary
    // port can be resolved together with the compound node.
    final hoistedBoundaryEdges = <String, Set<String>>{};
    for (final node in nodes.where((node) => node.isCompound)) {
      final boundaryPortIds = {node.id, for (final port in node.ports) port.id};
      for (final edge in node.edges) {
        if (boundaryPortIds.contains(edge.source) ||
            boundaryPortIds.contains(edge.target)) {
          ownedHere.add(edge);
          (hoistedBoundaryEdges[node.id] ??= {}).add(edge.id);
        }
      }
    }

    lg.setProperty(
      spacingPortsSurroundingTop,
      options.spacingPortsSurroundingTop,
    );
    lg.setProperty(
      spacingPortsSurroundingBottom,
      options.spacingPortsSurroundingBottom,
    );
    lg.setProperty(selfLoopNodeSpacing, options.resolvedNodeSelfLoop);
    lg.setProperty(selfLoopEdgeSpacing, options.resolvedEdgeEdge);
    lg.setProperty(bkFixedAlignment, switch (options.fixedAlignment) {
      ElkFixedAlignment.none => BkFixedAlignment.none,
      ElkFixedAlignment.leftUp => BkFixedAlignment.leftUp,
      ElkFixedAlignment.leftDown => BkFixedAlignment.leftDown,
      ElkFixedAlignment.rightUp => BkFixedAlignment.rightUp,
      ElkFixedAlignment.rightDown => BkFixedAlignment.rightDown,
      ElkFixedAlignment.balanced => BkFixedAlignment.balanced,
    });
    lg.setProperty(bkImproveStraightness, options.improveStraightness);
    lg.setProperty(nodePlacementStrategy, options.nodePlacement);
    lg.setProperty(placementDampening, options.deflectionDampening);
    lg.setProperty(
      placementFlexibility,
      NodeFlexibility.values.byName(options.defaultNodeFlexibility.name),
    );

    lg.setProperty(labelLayoutDirection, localDirection);
    lg.setProperty(centerLabelStrategy, options.centerEdgeLabelPlacement);
    lg.setProperty(
      labelSideSelection,
      localTranspose
          ? options.edgeLabelSideSelection.transposed
          : options.edgeLabelSideSelection,
    );
    lg.setProperty(
      rotateDirection,
      options.option('layered.directionCongruency') == 'ROTATION',
    );
    lg.setProperty(
      mirrorCrossAxis,
      options.option('layered.directionCongruency') == 'ROTATION' &&
          (localDirection == ElkDirection.left ||
              localDirection == ElkDirection.down),
    );
    lg.setProperty(labelTranspose, localTranspose);
    lg.setProperty(
      labelMirror,
      localDirection == ElkDirection.left || localDirection == ElkDirection.up,
    );
    lg.setProperty(nodeLabelSpacing, options.resolvedNodeLabel);
    lg.setProperty(labelStackSpacing, options.spacingLabelLabel);
    lg.setProperty(edgeLabelSpacing, options.resolvedEdgeLabel);
    lg.setProperty(portLabelSpacing, options.resolvedPortLabel);
    final byId = <String, LNode>{};
    nodesByGraph[lg] = byId;
    _graphElkNodes[lg] = nodes;

    // portNodeById: declared port id → owning LNode (for edge endpoint resolution).
    final portNodeById = <String, LNode>{};
    _graphPortNode[lg] = portNodeById;

    final groupIds = <int>{};
    var orderedNodeCount = 0;
    final commentGap =
        double.tryParse('${options.option("spacing.commentComment")}') ??
        options.spacingBaseValue / 2;
    final commentNodeGap =
        double.tryParse('${options.option("spacing.commentNode")}') ??
        options.spacingBaseValue / 2;
    var localModelOrder = 0;
    for (final n in nodes) {
      final ln = LNode(lg)..identifier = n.id;
      int? integerOption(String key) {
        final value = n.layoutOptions?.option(key);
        return value is int
            ? value
            : value == null
            ? null
            : int.tryParse('$value');
      }

      final groupId = integerOption('${groupPrefix}cycleBreakingId');
      if (groupId != null) ln.setProperty(cycleGroupId, groupId);
      if (integerOption('${groupPrefix}crossingMinimizationId')
          case final id?) {
        ln.setProperty(crossingGroupId, id);
      }

      if (n.layoutOptions?.option('commentBox').toString() == 'true') {
        lg.setProperty(_hasCommentBoxes, true);
        ln.setProperty(commentBox, true);
      }
      if (commentGap != commentCommentSpacing.defaultValue) {
        ln.setProperty(commentCommentSpacing, commentGap);
      }
      if (commentNodeGap != commentNodeSpacing.defaultValue) {
        ln.setProperty(commentNodeSpacing, commentNodeGap);
      }
      final layerId = integerOption('layered.layering.layerId') ?? -1;
      _layerPositions[ln] = {
        'layered.layering.layerId': layerId,
        'layered.crossingMinimization.positionId':
            integerOption('layered.crossingMinimization.positionId') ?? -1,
      };
      if (layerId != -1) ln.setProperty(cycleLayerId, layerId);

      importUnzippingOptions(ln, n.layoutOptions);
      final isHypernode =
          n.layoutOptions?.option('hypernode').toString() == 'true';
      if (isHypernode) ln.setProperty(hypernode, true);
      ln.setProperty(
        loopPortConstraints,
        isHypernode
            ? intermediate_ports.PortConstraints.free
            : n.portConstraints != null
            ? intermediate_ports.PortConstraints.values.byName(
                n.portConstraints!.name,
              )
            : n.ports.any((p) => p.side != null)
            ? intermediate_ports.PortConstraints.fixedSide
            : intermediate_ports.PortConstraints.free,
      );
      ln.setProperty(
        loopDistribution,
        SelfLoopDistributionStrategy.values.byName(n.selfLoopDistribution.name),
      );
      ln.setProperty(
        loopOrdering,
        SelfLoopOrderingStrategy.values.byName(n.selfLoopOrdering.name),
      );
      final constraint = n.layoutOptions?.option(
        'layered.layering.layerConstraint',
      );
      if (constraint != null) {
        ln.setProperty(layerConstraint, switch (constraint) {
          'FIRST' => LayerConstraint.first,
          'FIRST_SEPARATE' => LayerConstraint.firstSeparate,
          'LAST' => LayerConstraint.last,
          'LAST_SEPARATE' => LayerConstraint.lastSeparate,
          _ => LayerConstraint.none,
        });
      }
      if (needsShapeLayout(n) &&
          !(!this.options.preserveUnplacedNodeLabels &&
              n.sizeForLabels &&
              n.labelPlacement == null &&
              n.ports.isEmpty)) {
        ln.setProperty(shapeInput, n);
        ln.setProperty(shapeOptions, options);
      }
      if (integerOption('partitioning.partition') case final partition?) {
        ln.setProperty(layerPartition, partition);
      }
      if (n.layoutOptions?.option('spacing.individual') case final Map values) {
        for (final (key, property) in [
          ('spacing.commentComment', commentCommentSpacing),
          ('spacing.commentNode', commentNodeSpacing),
          ('spacing.nodeNode', bkNodeNodeSpacing),
          ('spacing.edgeNode', bkNodeEdgeSpacing),
          ('spacing.edgeEdge', bkEdgeEdgeSpacing),
        ]) {
          final value =
              values['org.eclipse.elk.$key'] ??
              values['elk.$key'] ??
              values[key];
          if (double.tryParse('$value') case final spacing?) {
            ln.setProperty(property, spacing);
          }
        }
      }
      _componentPriority[ln] = n.priority;
      if (n.nodeFlexibility != null) {
        ln.setProperty(
          placementFlexibility,
          NodeFlexibility.values.byName(n.nodeFlexibility!.name),
        );
      }
      final inputX = n.x ?? 0;
      final inputY = n.y ?? 0;
      final internalWidth = localTranspose ? n.height : n.width;
      ln.position.x = switch (localDirection) {
        ElkDirection.right => inputX,
        ElkDirection.left => -inputX - internalWidth,
        ElkDirection.down => inputY,
        ElkDirection.up => -inputY - internalWidth,
      };
      ln.position.y = localTranspose ? inputX : inputY;
      final hint = inputPoints(n.layoutOptions?.option('position')).firstOrNull;
      if (hint != null) {
        ln.setProperty(
          semiInteractivePosition,
          localTranspose ? hint.x : hint.y,
        );
      }
      if (n.layoutOptions
              ?.option('layered.considerModelOrder.noModelOrder')
              .toString() !=
          'true') {
        orderedNodeCount++;
        if (groupId != null) groupIds.add(groupId);
        ln.setProperty(
          modelOrder,
          hierarchyMode == _HierarchyMode.separateChildren
              ? localModelOrder++
              : _modelOrderCounter++,
        );
      }
      byId[n.id] = ln;
      ln.setProperty(nodeSizeFixed, n.fixedSize);
      ln.setProperty(nodeSizeForLabels, n.sizeForLabels);
      ln.setProperty(nodeSizeForPorts, n.sizeForPorts);
      ln.setProperty(preserveNodeMinimumSize, n.preserveMinimumSize);
      ln.setProperty(
        nodeLabelPlacement,
        n.labelPlacement ??
            (n.isCompound
                ? ElkNodeLabelPlacement.topCenter
                : ElkNodeLabelPlacement.topLeft),
      );
      for (final label in n.labels) {
        final internal = _makeLabel(label, localTranspose);
        final placement =
            label.nodeLabelPlacement ??
            n.layoutOptions?.option('nodeLabels.placement')?.toString();
        final free = placement == null
            ? n.labelPlacement == null
            : !((placement.contains('INSIDE') ||
                      placement.contains('OUTSIDE')) &&
                  placement.contains('H_') &&
                  placement.contains('V_'));
        if (this.options.preserveUnplacedNodeLabels && free) {
          internal.setProperty(freeNodeLabelPosition, (label.x, label.y));
        }
        ln.labels.add(internal);
      }
      if (n.isCompound) {
        _compoundPadding[ln] =
            n.layoutOptions?.padding ?? _defaultCompoundPadding;
        final hierarchyOverride = n.layoutOptions?.hierarchyHandling;
        final childHierarchy = switch (hierarchyOverride) {
          ElkHierarchyHandling.separateChildren =>
            _HierarchyMode.separateChildren,
          ElkHierarchyHandling.includeChildren =>
            _HierarchyMode.includeChildren,
          _ => hierarchyMode,
        };
        if (hierarchyMode == _HierarchyMode.includeChildren &&
            childHierarchy == _HierarchyMode.includeChildren) {
          checkNestedModelOrder(n.id, n.layoutOptions);
        }
        // Recurse: nested graph holds this node's own declared edges plus the
        // edges routed down to it by LCA assignment above.
        ln.nestedGraph = buildGraph(
          n.children,
          [
            for (final edge in n.edges)
              if (!(hoistedBoundaryEdges[n.id]?.contains(edge.id) ?? false))
                edge,
            ...?perChild[n.id],
          ],
          !allowMixedHierarchyDirections &&
                  hierarchyMode == _HierarchyMode.includeChildren &&
                  childHierarchy == _HierarchyMode.includeChildren
              ? localDirection
              // ELK does not inherit elk.direction: a separate graph without
              // one uses RIGHT (LGraphUtil.getDirection, default aspect ratio).
              : n.layoutOptions?.direction ??
                    (childHierarchy == _HierarchyMode.separateChildren
                        ? ElkDirection.right
                        : localDirection),
          childHierarchy,
          n.layoutOptions ?? options,
        );
        _declaredEdgeOrder[ln.nestedGraph!] = {
          for (final (index, edge) in [...n.edges, ...?perChild[n.id]].indexed)
            edge.id: index,
        };
        ln.nestedGraph!.parentNode = ln;
        if (n.sizeForPortLabels) {
          // A PORT_LABELS-only constraint keeps the node's input size as
          // its minimum when the child graph is exported to the parent.
          _compoundMinimum[ln] = KVector(n.width, n.height);
        }
        ln.nestedGraph!.setProperty(
          hierarchyIncludePortLabels,
          n.sizeForPortLabels,
        );
        ln.nestedGraph!.setProperty(hierarchyOutsidePortLabels, true);
        ln.nestedGraph!.setProperty(
          intermediate_ports.portConstraints,
          ln.getProperty(loopPortConstraints),
        );
        // Size is computed bottom-up after the nested layout; placeholder now.
        ln.size.x = 0;
        ln.size.y = 0;
        // Reserve a top band for the compound's label (subgraph title), so no
        // edge or child is laid out over it (faithful to upstream's INSIDE
        // V_TOP node-label placement).
        if (n.labels.isNotEmpty &&
            (!this.options.preserveUnplacedNodeLabels ||
                n.labelPlacement != null) &&
            n.labelPlacement != ElkNodeLabelPlacement.outsideTopLeft) {
          var h = 0.0;
          for (final l in n.labels) {
            h += l.height + options.spacingLabelLabel;
          }
          if (h > 0) {
            _compoundBand[ln] =
                h -
                options.spacingLabelLabel +
                (options.nodeLabelPadding?.top ?? options.resolvedNodeLabel);
          }
        }
      } else {
        // Internal RIGHT space: transpose swaps width/height.
        ln.size.x = localTranspose ? n.height : n.width;
        ln.size.y = localTranspose ? n.width : n.height;
      }

      // Build declared LPorts for this node.
      if (n.ports.isNotEmpty) {
        final portMap = <String, LPort>{};
        declaredPortsById[ln] = portMap;
        var hasFixedSide = false;
        final constraints = isHypernode
            ? ElkPortConstraints.free
            : n.portConstraints;
        if (constraints != null) {
          _declaredConstraints[ln] = intermediate_ports.PortConstraints.values
              .byName(constraints.name);
        }

        for (final ep in n.ports) {
          final lp = LPort(ln)..identifier = ep.id;
          if (ln.hasProperty(modelOrder)) {
            lp.setProperty(modelOrder, portMap.length);
          }
          if (ep.crossingGroupId != 0) {
            lp.setProperty(crossingGroupId, ep.crossingGroupId);
          }
          lp.position.x = localTranspose ? ep.y : ep.x;
          lp.position.y = localTranspose ? ep.x : ep.y;
          if (ep.index != null) {
            lp.setProperty(intermediate_ports.portIndex, ep.index);
          }
          portMap[ep.id] = lp;
          portNodeById[ep.id] = ln;

          final side =
              ep.side ??
              (constraints != null && constraints != ElkPortConstraints.free
                  ? inferredPortSide(ep, n, localDirection)
                  : null);
          if (side != null) {
            _declaredOutputSides[lp] = side;
            lp.side = _outputSideToInternal(
              side,
              localTranspose,
              localDirection,
            );
            hasFixedSide = true;
          }
          // Port size in internal space (transposed like the node).
          lp.size.x = localTranspose ? ep.height : ep.width;
          lp.size.y = localTranspose ? ep.width : ep.height;
          if (ep.anchor case final anchor?) {
            lp.explicitlySuppliedPortAnchor = true;
            lp.anchor.x = localTranspose ? anchor.y : anchor.x;
            lp.anchor.y = localTranspose ? anchor.x : anchor.y;
            if (localDirection == ElkDirection.left ||
                localDirection == ElkDirection.up) {
              lp.anchor.x = lp.size.x - lp.anchor.x;
            }
          }
          if (localDirection == ElkDirection.left ||
              localDirection == ElkDirection.up) {
            lp.position.x = internalWidth - lp.position.x - lp.size.x;
          }
          if (constraints == ElkPortConstraints.fixedRatio) {
            final horizontal =
                lp.side == PortSide.north || lp.side == PortSide.south;
            final length = horizontal
                ? internalWidth
                : (localTranspose ? n.width : n.height);
            final position = horizontal ? lp.position.x : lp.position.y;
            lp.setProperty(
              portRatioOrPosition,
              length == 0 ? 0.0 : position / length,
            );
          }
          for (final label in ep.labels) {
            lp.labels.add(_makeLabel(label, localTranspose));
          }
          ln.ports.add(lp);
        }

        if (hasFixedSide || constraints != null) {
          // Track this node so _MarkFixedSideConstraints can set its
          // portConstraints (using the intermediate_ports type) just before
          // PortSideProcessor runs — preventing side overrides.
          _recordFixedSides(ln);
        }
      }

      lg.layerlessNodes.add(ln);
    }

    // Resolve the Dart API's node-ID references only after every node in this
    // graph has been built. References outside the current layer scope are
    // ignored by the crossing minimizer.
    lg.setProperty(cycleMaxModelOrder, orderedNodeCount);
    lg.setProperty(cycleModelOrderGroups, groupIds.length);
    for (final node in nodes) {
      final internal = byId[node.id]!;
      if (node.inLayerSuccessors.isNotEmpty) {
        internal.setProperty(inLayerSuccessors, [
          // A node cannot follow itself; ignore that public reference.
          for (final id in node.inLayerSuccessors)
            if (id != node.id && byId[id] != null) byId[id]!,
        ]);
      }
      if (node.barycenterAssociates.isNotEmpty) {
        internal.setProperty(barycenterAssociates, [
          // A self-reference contributes no additional incident edges. Keep the
          // Dart input convention when constructing ELK's association list.
          for (final id in node.barycenterAssociates)
            if (id != node.id && byId[id] != null) byId[id]!,
        ]);
      }
    }

    // Resolve edges. An edge belongs to the graph that directly contains both
    // endpoints (by descendant containment). Endpoints may name a node or a
    // declared port; if a port id is found, reuse that LPort.
    final edgeMap = <String, LEdge>{};
    edgesByGraph[lg] = edgeMap;
    // Coarse topological rank of the direct children at this level, so a
    // cross-hierarchy edge can tell whether it runs forward (down the flow) or
    // backward (the far endpoint's cluster lays out on the opposite side). The
    // external-port side is chosen from this so back-edges attach to the border
    // facing their far endpoint instead of cutting through the cluster.
    late final childRank = _coarseChildRanks(
      nodes,
      byId,
      portNodeById,
      ownedHere,
    );
    final publicNodeById = {for (final node in nodes) node.id: node};
    for (final (declarationOrder, e) in ownedHere.indexed) {
      if (e.labels.any((label) => label.preservedPosition != null)) {
        _edgesWithUnplacedLabels[e.id] = (e, lg);
      }
      // Resolve source: may be a port id (use its node) or a node id directly.
      final sn = _resolveDirectChild(byId, portNodeById, nodes, e.source);
      final tn = _resolveDirectChild(byId, portNodeById, nodes, e.target);
      if (sn == null || tn == null) {
        // An endpoint ID is outside this graph's node/port hierarchy. Skip the
        // invalid edge rather than emitting a route to an invented endpoint.
        continue;
      }
      if (sn == tn) {
        final node = byId[sn];
        final childElk = publicNodeById[sn]!;
        var sourceBoundary = node == null
            ? null
            : declaredPortsById[node]?[e.source];
        var targetBoundary = node == null
            ? null
            : declaredPortsById[node]?[e.target];
        // Implicit boundary ports follow the implementation in 0f32d03
        // by Dominik Roszkowski and Claude Opus 5.5.
        // An edge between a compound node and one of its descendants (ELK
        // importer: the compound is the edge's container). Give it an external
        // port: on the first-layer side when the compound is the source, on
        // the last-layer side when it is the target. Its route is stitched
        // like any cross-hierarchy chain, not as a declared-port route.
        var implicitBoundary = false;
        if (node?.nestedGraph != null &&
            sourceBoundary == null &&
            targetBoundary == null &&
            e.source != e.target) {
          implicitBoundary = e.source == sn || e.target == sn;
          if (implicitBoundary &&
              _hierarchyByGraph[node!.nestedGraph!] ==
                  _HierarchyMode.separateChildren) {
            throw UnsupportedError(
              'Edge ${e.id} connects the layered graph container to one of its members across a separately laid-out boundary',
            );
          }
          if (e.source == sn) {
            sourceBoundary = LPort(node!)..side = PortSide.west;
          } else if (e.target == sn) {
            targetBoundary = LPort(node!)..side = PortSide.east;
          }
        }
        if (node?.nestedGraph != null &&
            (sourceBoundary == null) != (targetBoundary == null)) {
          final boundaryIsSource = sourceBoundary != null;
          final innerEndpoint = boundaryIsSource ? e.target : e.source;
          if (_crossesSeparateBelowBoundary(node!, childElk, innerEndpoint)) {
            _unroutedEdges[e.id] = e;
            continue;
          }
          final chain = <LEdge>[];
          _endpointPort(
            node,
            childElk,
            innerEndpoint,
            !boundaryIsSource,
            chain,
            declarationOrder: declarationOrder,
            outerPort: sourceBoundary ?? targetBoundary,
          );
          if (chain.isNotEmpty) {
            if (implicitBoundary) {
              // JSON import adds enclosing edges before locally declared edges.
              // Restore that order on implicit member ports created after recursion.
              final order = [
                for (final edge in [...edges, ...childElk.edges]) edge.id,
              ];
              final segment = boundaryIsSource ? chain.last : chain.first;
              final member = boundaryIsSource
                  ? segment.target!
                  : segment.source!;
              final memberNode = member.node;
              if (member.identifier == null) {
                final localMap = edgesByGraph[memberNode.graph]!;
                final priority = {
                  for (final entry in localMap.entries)
                    entry.value: order.indexOf(entry.key),
                  segment: order.indexOf(e.id),
                };
                final pos = priority[segment]!;
                final at = memberNode.ports.indexWhere(
                  (port) =>
                      port != member &&
                      port.identifier == null &&
                      port.connectedEdges.any(
                        (edge) => (priority[edge] ?? -1) > pos,
                      ),
                );
                if (at >= 0) {
                  memberNode.ports.remove(member);
                  memberNode.ports.insert(at, member);
                }
              }
            }
            if (chain.length == 1 && !implicitBoundary) {
              final segment = chain.single;
              if (e.crossingGroupId != 0) {
                segment.setProperty(crossingGroupId, e.crossingGroupId);
              }
              final segmentGraph = segment.source!.node.graph;
              final nestedMap = edgesByGraph[segmentGraph]!;
              nestedMap.removeWhere((_, value) => identical(value, segment));
              nestedMap[e.id] = segment;
              segment.setProperty(
                labelEdgeThickness,
                math.max(segment.getProperty(labelEdgeThickness), e.thickness),
              );
              _declaredBoundaryRoutes[segment] = _DeclaredBoundaryRoute(
                node,
                sourceBoundary ?? targetBoundary!,
                boundaryIsSource,
              );
              final segmentDirection = _directionByGraph[segmentGraph]!;
              _attachLabels(
                segment,
                e,
                segmentDirection == ElkDirection.down ||
                    segmentDirection == ElkDirection.up,
              );
              continue;
            }
            for (final segment in chain) {
              segment.setProperty(
                labelEdgeThickness,
                math.max(segment.getProperty(labelEdgeThickness), e.thickness),
              );
              _crossSegmentEdges.add(segment);
            }
            for (final label in e.labels) {
              if (label.preservedPosition != null) continue;
              final segment = switch (label.placement) {
                ElkEdgeLabelPlacement.center =>
                  boundaryIsSource ? chain.first : chain.last,
                ElkEdgeLabelPlacement.tail => chain.first,
                ElkEdgeLabelPlacement.head => chain.last,
              };
              final segmentDirection =
                  _directionByGraph[segment.source!.node.graph]!;
              segment.labels.add(
                _makeLabel(
                  label,
                  segmentDirection == ElkDirection.down ||
                      segmentDirection == ElkDirection.up,
                ),
              );
            }
            _crossSegments[e.id] = chain;
          }
          continue;
        }
        if (node != null &&
            (e.source == e.target ||
                (portNodeById[e.source] == node &&
                    portNodeById[e.target] == node))) {
          // A true self-loop: both ports on the same node (the self-loop
          // processors detach, route, and reattach it).
          final sp = _resolveOrCreatePort(
            node,
            e.source,
            PortSide.east,
            isSource: true,
          );
          final tp = _resolveOrCreatePort(
            node,
            e.target,
            PortSide.west,
            isSource: false,
          );
          final le = LEdge()
            ..identifier = e.id
            ..setProperty(edgeModelOrder, declarationOrder);
          if (e.crossingGroupId != 0) {
            le.setProperty(crossingGroupId, e.crossingGroupId);
          }
          le.source = sp;
          le.target = tp;
          _attachLabels(le, e, localTranspose);
          edgeMap[e.id] = le;
        }
        // else: edge internal to a compound cluster — routed in the nested
        // graph, not at this level.
        continue;
      }
      final ln = byId[sn]!;
      final rn = byId[tn]!;
      final sChildElk = publicNodeById[sn]!;
      final tChildElk = publicNodeById[tn]!;

      if (_crossesSeparateBoundary(ln, sChildElk, e.source) ||
          _crossesSeparateBoundary(rn, tChildElk, e.target)) {
        _unroutedEdges[e.id] = e;
        continue;
      }

      // Cross-hierarchy splitting: if an endpoint lies one level inside a
      // compound child, split the edge through an external port on the cluster
      // and an external-port dummy inside its nested graph (faithful to ELK's
      // external-port mechanism). srcSegs precede the LCA segment, tgtSegs
      // follow it; together they form the edge's full polyline after stitching.
      final srcSegs = <LEdge>[];
      final tgtSegs = <LEdge>[];
      // Backward when the target's cluster ranks before the source's — the LCA
      // segment will travel "up" the flow, so both ends attach to the border
      // facing the other endpoint.
      late final backward = (childRank[tn] ?? 0) < (childRank[sn] ?? 0);
      final sp =
          declaredPortsById[ln]?[e.source] ??
          _endpointPort(
            ln,
            sChildElk,
            e.source,
            true,
            srcSegs,
            backward: backward,
            declarationOrder: declarationOrder,
          );
      final tp =
          declaredPortsById[rn]?[e.target] ??
          _endpointPort(
            rn,
            tChildElk,
            e.target,
            false,
            tgtSegs,
            backward: backward,
            declarationOrder: declarationOrder,
          );

      if (sp == null || tp == null) continue;

      final le = LEdge()
        ..identifier = e.id
        ..setProperty(edgeModelOrder, declarationOrder);
      if (e.crossingGroupId != 0) {
        le.setProperty(crossingGroupId, e.crossingGroupId);
      }
      le.source = sp;
      le.target = tp;
      final prior = e.sections.firstOrNull;
      if (prior != null && prior.bendPoints.isNotEmpty) {
        le.setProperty(originalSection, [
          for (final p in [
            prior.startPoint,
            ...prior.bendPoints,
            prior.endPoint,
          ])
            KVector(p.x, p.y),
        ]);
      }

      if (srcSegs.isEmpty && tgtSegs.isEmpty) {
        // Same-level edge between two direct children — the classic case.
        _attachLabels(le, e, localTranspose);
        edgeMap[e.id] = le;
      } else {
        // Cross-hierarchy: `le` is the segment at this (LCA) level. Register the
        // full source→target chain for stitching, and mark every segment so the
        // extractor accumulates rather than emits it.
        edgeMap['__seg${_segCounter++}'] = le;
        final chain = [...srcSegs, le, ...tgtSegs];
        for (final segment in chain) {
          segment.setProperty(
            labelEdgeThickness,
            math.max(segment.getProperty(labelEdgeThickness), e.thickness),
          );
        }
        for (final label in e.labels) {
          if (label.preservedPosition != null) continue;
          final segment = switch (label.placement) {
            ElkEdgeLabelPlacement.center => le,
            ElkEdgeLabelPlacement.tail => chain.first,
            ElkEdgeLabelPlacement.head => chain.last,
          };
          final segmentDirection =
              _directionByGraph[segment.source!.node.graph]!;
          final segmentTranspose =
              segmentDirection == ElkDirection.down ||
              segmentDirection == ElkDirection.up;
          final internalLabel = _makeLabel(label, segmentTranspose);
          _crossLabelOwners[_inputLabelOrder[internalLabel]!] = e.id;
          segment.labels.add(internalLabel);
        }
        _crossSegmentEdges.add(le);
        for (final s in [...srcSegs, ...tgtSegs]) {
          _crossSegmentEdges.add(s);
        }
        _crossSegments[e.id] = [...srcSegs, le, ...tgtSegs];
      }
    }

    return lg;
  }

  bool _crossesSeparateBoundary(
    LNode childLn,
    ElkNode childElk,
    String endpoint,
  ) {
    final isChildItself =
        childElk.id == endpoint ||
        childElk.ports.any((port) => port.id == endpoint);
    if (isChildItself) return false;
    final nested = childLn.nestedGraph;
    if (nested == null) return false;
    if (_hierarchyByGraph[childLn.graph] == _HierarchyMode.separateChildren ||
        _hierarchyByGraph[nested] == _HierarchyMode.separateChildren) {
      return true;
    }
    final innerId = _resolveDirectChild(
      nodesByGraph[nested]!,
      _graphPortNode[nested]!,
      childElk.children,
      endpoint,
    );
    if (innerId == null) return false;
    return _crossesSeparateBoundary(
      nodesByGraph[nested]![innerId]!,
      childElk.children.firstWhere((node) => node.id == innerId),
      endpoint,
    );
  }

  bool _crossesSeparateBelowBoundary(
    LNode childLn,
    ElkNode childElk,
    String endpoint,
  ) {
    final nested = childLn.nestedGraph;
    if (nested == null) return false;
    final innerId = _resolveDirectChild(
      nodesByGraph[nested]!,
      _graphPortNode[nested]!,
      childElk.children,
      endpoint,
    );
    if (innerId == null) return false;
    return _crossesSeparateBoundary(
      nodesByGraph[nested]![innerId]!,
      childElk.children.firstWhere((node) => node.id == innerId),
      endpoint,
    );
  }

  /// Coarse longest-path layer rank of the direct children at one level, over
  /// the edges owned here (projected to the direct child that contains each
  /// endpoint). Cycles are tolerated: a DFS skips edges back to a node still on
  /// the recursion stack, so a back-edge does not inflate ranks. The absolute
  /// values are unimportant — only the relative order is used, to decide which
  /// border a cross-hierarchy edge should attach to. This mirrors the gross
  /// source→sink ordering the network-simplex layerer will produce, computed
  /// cheaply before any LEdges exist.
  Map<String, int> _coarseChildRanks(
    List<ElkNode> nodes,
    Map<String, LNode> byId,
    Map<String, LNode> portNodeById,
    List<ElkEdge> ownedHere,
  ) {
    final adj = {for (final n in nodes) n.id: <String>{}};
    for (final e in ownedHere) {
      final s = _resolveDirectChild(byId, portNodeById, nodes, e.source);
      final t = _resolveDirectChild(byId, portNodeById, nodes, e.target);
      if (s == null || t == null || s == t) continue;
      adj[s]?.add(t);
    }
    // height[u] = length of the longest forward path FROM u (distance to a
    // sink). A source has the greatest height; a sink has height 0.
    final height = <String, int>{};
    final onStack = <String>{};
    int visit(String u) {
      final cached = height[u];
      if (cached != null) return cached;
      onStack.add(u);
      var best = 0;
      for (final v in adj[u]!) {
        if (onStack.contains(v)) continue; // back-edge: skip to break cycles
        final d = 1 + visit(v);
        if (d > best) best = d;
      }
      onStack.remove(u);
      return height[u] = best;
    }

    for (final n in nodes) {
      visit(n.id);
    }
    // Flow rank: sources low, sinks high. A forward edge s→t then has
    // rank[s] < rank[t] (since height[s] ≥ 1 + height[t]).
    return {for (final n in nodes) n.id: nodes.length - height[n.id]!};
  }

  /// Returns the [LPort] for [endpoint] on [node] if it is a declared port id,
  /// otherwise creates a new per-edge port with [defaultSide].
  ///
  /// Declared ports are reused across multiple edges (a single port may carry
  /// several edges). Auto-created ports are added to the node's port list.
  LPort _resolveOrCreatePort(
    LNode node,
    String endpoint,
    PortSide defaultSide, {
    required bool isSource,
    bool? mergeImplicit,
  }) {
    final merger = mergeImplicit == null
        ? _implicitPorts
        : ImplicitPortMerger(enabled: mergeImplicit);
    return merger.resolve(
      node,
      endpoint,
      defaultSide,
      declaredPortsById,
      isSource: isSource,
    );
  }

  /// Counter for synthetic segment edge ids (cross-hierarchy splits).
  int _segCounter = 0;

  /// Resolves [endpoint] to an [LPort] usable at the current graph level, when
  /// building an edge owned at this level. [childLn]/[childElk] is the direct
  /// child the endpoint resolves to.
  ///
  /// - If the endpoint *is* that child (its node id or one of its own declared
  ///   ports), returns the port directly — no split.
  /// - If the endpoint lies inside a compound child, recursively resolves the
  ///   next descendant and creates one segment and one external-port pair per
  ///   crossed hierarchy level.
  LPort? _endpointPort(
    LNode childLn,
    ElkNode childElk,
    String endpoint,
    bool isSource,
    List<LEdge> segs, {
    bool backward = false,
    int declarationOrder = 0,
    LPort? outerPort,
    bool? mergeImplicit,
  }) {
    // Which border the cross-hierarchy edge attaches to. For a forward edge a
    // source exits the DOWNSTREAM side (last layer / EAST) and a target enters
    // the UPSTREAM side (first layer / WEST). For a back-edge (the far endpoint's
    // cluster is laid out on the *other* side of this one) both flip, so the
    // edge attaches to the border that actually faces its far endpoint instead
    // of wrapping around and cutting through the cluster to reach the opposite
    // border. `useFirst` is the first-layer (UPSTREAM / WEST) attachment.
    final useFirst = isSource ? backward : !backward;
    final clusterSide =
        outerPort?.side ?? (useFirst ? PortSide.west : PortSide.east);

    final isChildItself =
        childElk.id == endpoint || childElk.ports.any((p) => p.id == endpoint);
    // An edge on a compound node itself, where the compound has edges
    // through its border: ELK gives every port of such a compound an
    // external-port dummy in the nested graph, so this port is placed beside
    // the other border crossings on its side.
    final nestedOfChild = childLn.nestedGraph;
    if (childElk.id == endpoint &&
        nestedOfChild != null &&
        _hierarchyByGraph[nestedOfChild] == _HierarchyMode.includeChildren &&
        _crossedCompounds.contains(endpoint)) {
      return _externalPortPair(
        childLn,
        nestedOfChild,
        clusterSide,
        useFirst,
        outerPort,
        insideConnection: false,
      ).$1;
    }
    if (isChildItself) {
      return _resolveOrCreatePort(
        childLn,
        endpoint,
        clusterSide,
        isSource: isSource,
        mergeImplicit: mergeImplicit,
      );
    }

    final nested = childLn.nestedGraph;
    if (nested == null) return null;

    final innerId = _resolveDirectChild(
      nodesByGraph[nested]!,
      _graphPortNode[nested]!,
      childElk.children,
      endpoint,
    );
    if (innerId == null) return null;
    final innerLn = nodesByGraph[nested]![innerId]!;
    final innerElk = childElk.children.firstWhere((n) => n.id == innerId);
    final childSegs = <LEdge>[];
    final innerPort = _endpointPort(
      innerLn,
      innerElk,
      endpoint,
      isSource,
      childSegs,
      backward: backward,
      declarationOrder: declarationOrder,
      // ElkGraphImporter creates the source using the edge's containing
      // graph, but uses the target's own graph when resolving a target port.
      mergeImplicit: isSource
          ? (mergeImplicit ?? _scopeOptions[childLn.graph]!.mergeEdges)
          : childElk.layoutOptions?.mergeEdges ?? false,
    );
    if (innerPort == null) return null;
    final share =
        outerPort == null &&
        childElk.layoutOptions
                ?.option('layered.mergeHierarchyEdges')
                .toString() !=
            'false';
    final key = (childLn, innerPort, isSource);
    final shared = share ? _sharedBoundary[key] : null;
    if (shared != null) {
      final (port, edge) = shared;
      if (isSource) {
        segs
          ..addAll(childSegs)
          ..add(edge);
      } else {
        segs
          ..add(edge)
          ..addAll(childSegs);
      }
      return port;
    }

    final (p, dPort) = _externalPortPair(
      childLn,
      nested,
      clusterSide,
      useFirst,
      outerPort,
    );

    // Inner segment connecting the real node to the boundary dummy.
    final seg = LEdge()..setProperty(edgeModelOrder, declarationOrder);
    if (isSource) {
      seg.source = innerPort;
      seg.target = dPort;
    } else {
      seg.source = dPort;
      seg.target = innerPort;
    }
    if (share) _sharedBoundary[key] = (p, seg);
    if (outerPort != null) _parentEndpointSegments.add(seg);
    edgesByGraph[nested]!['__seg${_segCounter++}'] = seg;
    if (isSource) {
      segs
        ..addAll(childSegs)
        ..add(seg);
    } else {
      segs
        ..add(seg)
        ..addAll(childSegs);
    }
    return p;
  }

  /// Creates the external port on compound [childLn] and its external-port
  /// dummy inside [nested] (ELK `createExternalPortDummy`). Returns the outer
  /// port and the dummy's inward-facing port. [insideConnection] is false
  /// for a port whose edge ends on the compound itself.
  (LPort, LPort) _externalPortPair(
    LNode childLn,
    LGraph nested,
    PortSide clusterSide,
    bool useFirst,
    LPort? outerPort, {
    bool insideConnection = true,
  }) {
    // External port on the cluster + external-port dummy inside the nested graph.
    // Determine the parent-facing side before port preprocessing. The inner
    // dummy is laid out in the child's frame, which can run on a different axis.
    final parentSide = GraphDirection(
      _directionByGraph[nested]!,
      _directionByGraph[childLn.graph]!,
    ).side(clusterSide);
    final p = outerPort ?? (LPort(childLn)..side = parentSide);
    p.setProperty(crossHierarchyFixedPort, true);
    if (!childLn.ports.contains(p)) childLn.ports.add(p);
    _recordFixedSides(childLn);

    final d = LNode(nested)
      ..type = NodeType.externalPort
      ..setProperty(extPortSide, clusterSide)
      ..setProperty(sweepOrigin, p);
    p.setProperty(portDummy, d);
    p.setProperty(insideConnections, true);
    d.setProperty(
      layerConstraint,
      useFirst ? LayerConstraint.firstSeparate : LayerConstraint.lastSeparate,
    );
    // The dummy's own port faces inward (toward the cluster's content), i.e. the
    // side opposite the border it sits on.
    final dPort = LPort(d)
      ..side = switch (clusterSide) {
        PortSide.west => PortSide.east,
        PortSide.east => PortSide.west,
        PortSide.north => PortSide.south,
        PortSide.south => PortSide.north,
        PortSide.undefined => useFirst ? PortSide.east : PortSide.west,
      };
    if (outerPort != null) {
      final anchor = KVector(outerPort.size.x / 2, outerPort.size.y / 2);
      final horizontalSide =
          clusterSide == PortSide.east || clusterSide == PortSide.west;
      if (horizontalSide) {
        d.size.y = outerPort.size.y;
        anchor.x = 0;
      } else {
        d.size.x = outerPort.size.x;
        anchor.y = 0;
      }
      if (outerPort.explicitlySuppliedPortAnchor) {
        final transform = GraphDirection(
          _directionByGraph[childLn.graph]!,
          _directionByGraph[nested]!,
        );
        final rect = transform.rect(0, 0, outerPort.size.x, outerPort.size.y);
        final point = transform.point(outerPort.anchor.x, outerPort.anchor.y);
        anchor.x =
            point.$1 - rect.$1 - (clusterSide == PortSide.west ? rect.$3 : 0);
        anchor.y =
            point.$2 - rect.$2 - (clusterSide == PortSide.north ? rect.$4 : 0);
      }
      dPort.position.x = anchor.x;
      dPort.position.y = anchor.y;
      d.setProperty(hierarchyPortAnchor, anchor);
      final constraints = nested.getProperty(
        intermediate_ports.portConstraints,
      );
      final index = outerPort.getProperty(intermediate_ports.portIndex);
      if (constraints == intermediate_ports.PortConstraints.fixedOrder &&
          index != null) {
        final reverse =
            clusterSide == PortSide.south || clusterSide == PortSide.west;
        d.setProperty(
          portRatioOrPosition,
          (reverse ? -index : index).toDouble(),
        );
      } else if (constraints.isOrderFixed) {
        d.setProperty(
          portRatioOrPosition,
          constraints.isRatioFixed
              ? outerPort.getProperty(portRatioOrPosition)
              : horizontalSide
              ? outerPort.position.y
              : outerPort.position.x,
        );
      }
    }
    d.ports.add(dPort);
    nested.layerlessNodes.add(d);
    // `east` must reflect the actual border the port sits on (first layer → WEST
    // → x=0; last layer → EAST → x=ln.size.x), so the post-crossmin position
    // copy places the external port on the same border its inner dummy ended up
    // on. Using `isSource` here breaks for flipped back-edges.
    _portLinks.add(
      _PortLink(
        p,
        d,
        clusterSide == PortSide.east,
        // Without an inner edge, processors leave the dummy port's side
        // unset, so name the border here. The edge ends on the border.
        declaredSide: insideConnection ? outerPort?.side : clusterSide,
        borderOffset: outerPort == null && insideConnection
            ? _scopeOptions[nested]!.resolvedEdgeEdge / 2
            : 0,
      ),
    );

    return (p, dPort);
  }

  /// Copies the public edge's labels onto the [LEdge] so LabelDummyInserter can
  /// reserve space for them; sizes are in internal (RIGHT) space (transposed).
  LLabel _makeLabel(ElkLabel label, bool localTranspose) {
    final result = LLabel(label.text);
    _inputLabelOrder[result] = _inputLabelOrder.length;
    result.size.x = localTranspose ? label.height : label.width;
    result.size.y = localTranspose ? label.width : label.height;
    if (label.centerPlacement != null) {
      result.setProperty(centerLabelStrategy, label.centerPlacement!);
    }
    result.setProperty(loopInlineLabel, label.inline);
    result.setProperty(labelPlacement, label.placement);
    return result;
  }

  void _attachLabels(LEdge le, ElkEdge e, bool localTranspose) {
    le.setProperty(labelEdgeThickness, e.thickness);
    for (final label in e.labels) {
      if (label.preservedPosition == null) {
        le.labels.add(_makeLabel(label, localTranspose));
      }
    }
  }

  /// Maps an endpoint id to the direct child of this level that contains it
  /// (the nearest enclosing cluster boundary), or null if it lies outside this
  /// level entirely. [nodes] is this level's input node list (for descent).
  /// [portNodeById] maps declared port ids to their owning nodes at this level.
  String? _resolveDirectChild(
    Map<String, LNode> byId,
    Map<String, LNode> portNodeById,
    List<ElkNode> nodes,
    String endpoint,
  ) {
    // Direct hit on a node id.
    if (byId.containsKey(endpoint)) return endpoint;
    // Direct hit on a declared port at this level.
    final portNode = portNodeById[endpoint];
    if (portNode != null) return portNode.identifier!;
    // Search each direct child for the endpoint among its descendants (nodes
    // or ports). If found, route to that direct child's boundary.
    for (final n in nodes) {
      if (_containsDescendant(n, endpoint)) return n.id;
    }
    return null;
  }

  /// Whether [endpoint] names a descendant node or port of [node] (excluding
  /// [node] itself, which is handled by the direct-hit check).
  bool _containsDescendant(ElkNode node, String endpoint) {
    for (final c in node.children) {
      if (c.id == endpoint) return true;
      for (final p in c.ports) {
        if (p.id == endpoint) return true;
      }
      if (_containsDescendant(c, endpoint)) return true;
    }
    return false;
  }

  // The Java configurator enables the pair only when graph import sees a
  // non-free port and a port on the north or south side of this graph.
  void _recordFixedSides(LNode node) {
    _nodesWithFixedSides.add(node);
    node.setProperty(
      intermediate_ports.portConstraints,
      _declaredConstraints[node] ??
          intermediate_ports.PortConstraints.fixedSide,
    );
    if (!_graphsWithNorthSouthPorts.contains(node.graph) &&
        node.ports.any(
          (p) => p.side == PortSide.north || p.side == PortSide.south,
        )) {
      _graphsWithNorthSouthPorts.add(node.graph);
    }
  }

  /// Processors that run *before* crossing minimization (cycle breaking,
  /// layering, long-edge split, port side assignment + sort). They are
  /// order-based — they need no node sizes — so they can run on every graph in
  /// the hierarchy before any placement happens.
  List<ILayoutProcessor> _preCrossminProcessors(LGraph graph) => [
    // self-loops detached before everything else
    if (graph.getProperty(_hasCommentBoxes)) CommentPreprocessor(),
    SelfLoopPreProcessor(),
    // before P1
    if (_partitioned(graph)) PartitionPreprocessor(),
    EdgeAndLayerConstraintEdgeReverser(),
    if (_feedbackEdges(graph)) ...[
      _MarkFixedSideConstraints(_nodesWithFixedSides, _declaredConstraints),
      PortSideProcessor(),
    ],
    // P1
    generatedCycleStage(_scopeOptions[graph]!.cycleBreaking),
    // before P2
    LayerConstraintPreprocessor(),
    if (_partitioned(graph)) PartitionMidprocessor(),
    LabelDummyInserter(),
    // P2
    switch (_scopeOptions[graph]!.option('layered.layering.strategy')) {
      'COFFMAN_GRAHAM' ||
      'MIN_WIDTH' ||
      'STRETCH_WIDTH' => WidthLayerer(_scopeOptions[graph]!),
      'INTERACTIVE' => InteractiveLayerer(),
      'BF_MODEL_ORDER' => ModelOrderLayerer(depthFirst: false),
      'DF_MODEL_ORDER' => ModelOrderLayerer(depthFirst: true),
      'LONGEST_PATH' => const LongestPathLayerer(fromSource: false),
      'LONGEST_PATH_SOURCE' => const LongestPathLayerer(fromSource: true),
      _ => NetworkSimplexLayerer(),
    },
    // before P3 (enum order: long-edge split, port side, inverted, port sort)
    if (_scopeOptions[graph]!
            .option('layered.highDegreeNodes.treatment')
            .toString() ==
        'true')
      HighDegreeNodeLayering(_scopeOptions[graph]!),
    if (_scopeOptions[graph]!.option('layered.layering.nodePromotion.strategy')
        case final strategy? when strategy != 'NONE')
      NodePromotion(_scopeOptions[graph]!),
    LayerConstraintPostprocessor(),
    if (_partitioned(graph)) PartitionPostprocessor(),
    if (_hasExternalPorts(graph)) HierarchicalPortConstraintProcessor(),
    if (_scopeOptions[graph]!
            .option('layered.crossingMinimization.semiInteractive')
            .toString() ==
        'true')
      SemiInteractiveCrossMinProcessor(),
    if (_scopeOptions[graph]!.option('layered.wrapping.strategy') ==
        'MULTI_EDGE')
      BreakingPointInserter(_scopeOptions[graph]!),
    LongEdgeSplitter(),
    // Set portConstraints = FIXED_SIDE (using intermediate_ports type) for
    // nodes with declared sides, just before PortSideProcessor reads it.
    // This must run AFTER EdgeAndLayerConstraintEdgeReverser (which reads the
    // property using intermediate_constraints' type — safely unset until here).
    if (!_feedbackEdges(graph)) ...[
      _MarkFixedSideConstraints(_nodesWithFixedSides, _declaredConstraints),
      PortSideProcessor(),
    ],
    InvertedPortProcessor(),
    PortListSorter(),
    SortByInputModelProcessor(),
    if (_graphsWithNorthSouthPorts.contains(graph))
      NorthSouthPortPreprocessor(),
  ];

  /// Processors that run *after* crossing minimization (margins, sizing,
  /// placement, routing). Placement needs each compound child's size, so this
  /// segment runs bottom-up.
  List<ILayoutProcessor> _postCrossminProcessors(LGraph graph) => [
    // before P4
    if (_scopeOptions[graph]!.option('layered.wrapping.strategy') ==
        'MULTI_EDGE')
      BreakingPointProcessor(_scopeOptions[graph]!),
    SelfLoopPortRestorer(),
    if (_scopeOptions[graph]!.option('layered.layerUnzipping.strategy') ==
        'ALTERNATING')
      AlternatingLayerUnzipper(_scopeOptions[graph]!),
    if (_scopeOptions[graph]!.option('layered.wrapping.strategy') ==
        'SINGLE_EDGE')
      SingleEdgeGraphWrapper(_scopeOptions[graph]!),
    LabelAndNodeSizeProcessor(),
    InnermostNodeMarginCalculator(),
    SelfLoopRouter(switch (_scopeOptions[graph]!.option('edgeRouting')) {
      'POLYLINE' => PolylineSelfLoopRouter(),
      'SPLINES' => SplineSelfLoopRouter(),
      _ => null,
    }),
    if (graph.getProperty(_hasCommentBoxes)) CommentNodeMarginCalculator(),
    if (_hasEndLabels(graph)) EndLabelPreprocessor(),

    InLayerConstraintProcessor(),
    if (graph.layers.any((l) => l.nodes.any((n) => n.type == NodeType.label)))
      LabelDummySwitcher(),
    if (graph.layers.any(
      (l) => l.nodes.any(
        (n) =>
            n.type == NodeType.label ||
            n.outgoingEdges.any((e) => e.labels.isNotEmpty),
      ),
    ))
      LabelSideSelector(),
    if (_orthogonalStages(graph)) HyperedgeDummyMerger(),
    if (graph.parentNode != null) HierarchicalPortDummySizeProcessor(),
    // P4
    layoutNodePlacement(graph),
    if (_scopeOptions[graph]!.recomputeNodePlacement case final strategy?)
      NodePlacementRepeater(strategy),
    // before P5
    LayerSizeAndGraphHeightCalculator(),
    if (graph.parentNode != null) HierarchicalPortPositionProcessor(),
    // P5
    switch (_scopeOptions[graph]!.option('edgeRouting')) {
      'POLYLINE' => PolylineEdgeRouter(_scopeOptions[graph]!),
      'SPLINES' => SplineEdgeRouter(
        compactor:
            (_scopeOptions[graph]!.option(
                      'layered.compaction.postCompaction.strategy',
                    ) ??
                    'NONE') !=
                'NONE'
            ? HorizontalGraphCompactor(_scopeOptions[graph]!)
            : null,
        mode:
            _scopeOptions[graph]!
                .option('layered.edgeRouting.splines.mode')
                ?.toString() ??
            'SLOPPY',
        sloppyLayerSpacingFactor:
            double.tryParse(
              '${_scopeOptions[graph]!.option('layered.edgeRouting.splines.sloppy.layerSpacingFactor')}',
            ) ??
            0.2,
      ),
      _ => OrthogonalRoutingGenerator(),
    },
    // after P5: extract label positions, then rejoin
    // long-edge/label dummies and restore reversed edges.
    if (graph.getProperty(_hasCommentBoxes)) CommentPostprocessor(),
    if (_orthogonalStages(graph) && _hasExternalPorts(graph))
      HierarchicalPortOrthogonalEdgeRouter(),
    if (_orthogonalStages(graph)) HypernodesProcessor(),
    LongEdgeJoiner(),
    if (_scopeOptions[graph]!.option('layered.wrapping.strategy') ==
        'MULTI_EDGE')
      BreakingPointRemover(_scopeOptions[graph]!),
    SelfLoopPostProcessor(),
    if (_graphsWithNorthSouthPorts.contains(graph))
      if (_scopeOptions[graph]!.option('edgeRouting') == 'SPLINES')
        SplineNorthSouthPortPostprocessor()
      else
        NorthSouthPortPostprocessor(),
    if (_orthogonalStages(graph) &&
        const {
          'LEFT',
          'RIGHT',
          'LEFT_RIGHT_CONSTRAINT_LOCKING',
          'LEFT_RIGHT_CONNECTION_LOCKING',
          'EDGE_LENGTH',
        }.contains(
          _scopeOptions[graph]!.option(
            'layered.compaction.postCompaction.strategy',
          ),
        ))
      HorizontalGraphCompactor(_scopeOptions[graph]!),
    LabelDummyRemover(),
    EndLabelSorter(),
    ReversedEdgeRestorer(),
    if (_hasEndLabels(graph)) EndLabelPostprocessor(),
    if (_scopeOptions[graph]!
                .option('layered.generatePositionAndLayerIds')
                .toString() ==
            'true' ||
        _scopeOptions[graph]!.option('interactiveLayout').toString() == 'true')
      _AssignLayerPositions(_layerPositions),
  ];

  bool _feedbackEdges(LGraph graph) =>
      _scopeOptions[graph]!.option('layered.feedbackEdges').toString() ==
      'true';

  bool _partitioned(LGraph graph) =>
      _scopeOptions[graph]!.option('partitioning.activate').toString() ==
      'true';

  bool _orthogonalStages(LGraph graph) => !const {
    'SPLINES',
    'POLYLINE',
  }.contains(_scopeOptions[graph]!.option('edgeRouting'));

  bool _hasEndLabels(LGraph graph) => graph.layers.any(
    (layer) => layer.nodes.any(
      (node) => node.outgoingEdges.any(
        (edge) => edge.labels.any(
          (label) =>
              label.getProperty(labelPlacement) != ElkEdgeLabelPlacement.center,
        ),
      ),
    ),
  );

  bool _hasExternalPorts(LGraph graph) =>
      graph.layerlessNodes.any((node) => node.type == NodeType.externalPort) ||
      graph.layers.any(
        (layer) =>
            layer.nodes.any((node) => node.type == NodeType.externalPort),
      ) ||
      graph.hasProperty(hierarchyReplacedDummies);

  void _runProcessors(List<ILayoutProcessor> ps, LGraph lg) {
    for (final p in ps) {
      p.process(lg);
      if (p is StrongComponentCycleBreaker) {
        for (final n in lg.layerlessNodes) {
          if (n.hasProperty(cycleLayerId)) {
            _layerPositions[n]?['layered.layering.layerId'] = n.getProperty(
              cycleLayerId,
            );
          }
        }
      }
    }
  }

  /// Lays out a (possibly hierarchical) graph in three phases. Splitting the
  /// per-graph pipeline at crossing minimization lets P3 run as ONE
  /// hierarchy-coordinated pass over all graphs (ELK's INCLUDE_CHILDREN), while
  /// the order-based pre-P3 work and the size-dependent post-P3 work stay
  /// per-graph. For a flat graph this is identical to running the single
  /// pipeline once.
  // importGraph transforms every port of a compound when any port has an
  // inside connection. Multiple wires on one boundary port share one dummy.
  void _prepareDeclaredExternalPorts(LGraph graph) {
    for (final inputNode in _graphElkNodes[graph]!) {
      final owner = nodesByGraph[graph]![inputNode.id]!;
      final nested = owner.nestedGraph;
      if (nested == null) continue;
      _prepareDeclaredExternalPorts(nested);
      final separate =
          _hierarchyByGraph[nested] == _HierarchyMode.separateChildren;
      final ports = declaredPortsById[owner];
      if (ports == null) continue;
      final byPort = <LPort, List<_PortLink>>{};
      for (final link in _portLinks) {
        if (link.dummy.graph == nested && ports.containsValue(link.port)) {
          (byPort[link.port] ??= []).add(link);
        }
      }
      final parentToChild = GraphDirection(
        _directionByGraph[graph]!,
        _directionByGraph[nested]!,
      );
      final childToParent = GraphDirection(
        parentToChild.to,
        parentToChild.from,
      );
      final childToOutput = GraphDirection(
        parentToChild.to,
        ElkDirection.right,
      );
      final parentToOutput = GraphDirection(
        parentToChild.from,
        ElkDirection.right,
      );
      final constraints =
          _declaredConstraints[owner] ??
          intermediate_ports.PortConstraints.fixedSide;
      if (!separate && byPort.isEmpty) continue;
      if (byPort.isEmpty) {
        if (!constraints.isSideFixed) {
          for (final port in ports.values) {
            final side = port.outgoingEdges.length > port.incomingEdges.length
                ? PortSide.east
                : PortSide.west;
            port.side = childToParent.side(side);
            _declaredOutputSides[port] = ElkPortSide.values.byName(
              parentToOutput.side(port.side).name,
            );
          }
        }
        continue;
      }
      final dummies = <LNode>[];
      for (final inputPort in inputNode.ports) {
        final port = ports[inputPort.id]!;
        final links = byPort[port] ?? const [];
        if (!separate && links.isEmpty) continue;
        final existing = links.isEmpty ? null : links.first.dummy;
        final dummy = existing ?? (LNode(nested)..type = NodeType.externalPort);
        final inner = existing?.ports.single ?? LPort(dummy);
        if (existing == null) dummy.ports.add(inner);
        for (final duplicate in links.skip(1)) {
          final other = duplicate.dummy.ports.single;
          for (final edge in other.incomingEdges.toList()) {
            edge.target = inner;
          }
          for (final edge in other.outgoingEdges.toList()) {
            edge.source = inner;
          }
        }
        final net =
            port.outgoingEdges.length -
            port.incomingEdges.length +
            inner.incomingEdges.length -
            inner.outgoingEdges.length;
        final side = constraints.isSideFixed && port.side != PortSide.undefined
            ? parentToChild.side(port.side)
            : net >= 0
            ? PortSide.east
            : PortSide.west;
        final parentSide = childToParent.side(side);
        port.side = parentSide;
        _declaredOutputSides[port] = ElkPortSide.values.byName(
          parentToOutput.side(parentSide).name,
        );
        final size = parentToChild.rect(0, 0, port.size.x, port.size.y);
        final outputSize = childToOutput.rect(0, 0, size.$3, size.$4);
        dummy.setProperty(
          hierarchyExternalPortSize,
          KVector(outputSize.$3, outputSize.$4),
        );
        final horizontal = side == PortSide.west || side == PortSide.east;
        final outputSide = childToOutput.side(side);
        final inferredOffset = (inputPort.x == 0 && inputPort.y == 0)
            ? 0.0
            : switch (outputSide) {
                PortSide.west => -inputPort.x - inputPort.width,
                PortSide.east => inputPort.x - inputNode.width,
                PortSide.north => -inputPort.y - inputPort.height,
                PortSide.south => inputPort.y - inputNode.height,
                PortSide.undefined => 0.0,
              };
        final borderOffset =
            inputPort.explicitBorderOffset ?? (separate ? inferredOffset : 0.0);
        final intrusion = math.max(0.0, -borderOffset);
        dummy.size
          ..x = horizontal ? intrusion : size.$3
          ..y = horizontal ? size.$4 : intrusion;
        final anchor = KVector(
          horizontal ? 0 : dummy.size.x / 2,
          horizontal ? dummy.size.y / 2 : 0,
        );
        if (inputPort.anchor case final supplied?) {
          final outputSide = childToOutput.side(side);
          final x =
              supplied.x - (outputSide == PortSide.west ? inputPort.width : 0);
          final y =
              supplied.y -
              (outputSide == PortSide.north ? inputPort.height : 0);
          final outputDummy = childToOutput.rect(
            0,
            0,
            dummy.size.x,
            dummy.size.y,
          );
          final fromOutput = GraphDirection(
            ElkDirection.right,
            _directionByGraph[nested]!,
          );
          final offset = fromOutput.rect(0, 0, outputDummy.$3, outputDummy.$4);
          final point = fromOutput.point(x, y);
          anchor.x = point.$1 - offset.$1;
          anchor.y = point.$2 - offset.$2;
        }
        inner.position
          ..x = anchor.x
          ..y = anchor.y;
        inner.anchor
          ..x = 0
          ..y = 0;
        inner.side = switch (side) {
          PortSide.north => PortSide.south,
          PortSide.south => PortSide.north,
          PortSide.west => PortSide.east,
          _ => PortSide.west,
        };
        dummy.setProperty(extPortSide, side);
        dummy.setProperty(sweepOrigin, port);
        // GraphTransformer rotates the dummy port geometry. ELK retains the
        // independently stored PORT_ANCHOR property in its input orientation.
        final horizontalOutput =
            outputSide == PortSide.west || outputSide == PortSide.east;
        dummy.setProperty(
          hierarchyPortAnchor,
          KVector(
            inputPort.anchor == null
                ? (horizontalOutput ? 0 : outputSize.$3 / 2)
                : inputPort.anchor!.x -
                      (outputSide == PortSide.west ? inputPort.width : 0),
            inputPort.anchor == null
                ? (horizontalOutput ? outputSize.$4 / 2 : 0)
                : inputPort.anchor!.y -
                      (outputSide == PortSide.north ? inputPort.height : 0),
          ),
        );
        dummy.setProperty(
          hierarchyPortLabelHorizontal,
          _scopeOptions[graph]!.resolvedPortLabel,
        );
        dummy.setProperty(
          hierarchyPortLabelVertical,
          _scopeOptions[graph]!.resolvedPortLabel,
        );
        dummy.setProperty(
          hierarchyLabelLabelSpacing,
          _scopeOptions[graph]!.spacingLabelLabel,
        );
        dummy.setProperty(
          intermediate_ports.portConstraints,
          intermediate_ports.PortConstraints.fixedPos,
        );
        dummy.setProperty(layerConstraint, switch (side) {
          PortSide.west => LayerConstraint.firstSeparate,
          PortSide.east => LayerConstraint.lastSeparate,
          _ => LayerConstraint.none,
        });
        dummy.setProperty(inLayerConstraint, switch (side) {
          PortSide.north => InLayerConstraint.top,
          PortSide.south => InLayerConstraint.bottom,
          _ => InLayerConstraint.none,
        });
        if (constraints == intermediate_ports.PortConstraints.fixedOrder &&
            port.hasProperty(intermediate_ports.portIndex)) {
          final sign =
              outputSide == PortSide.south || outputSide == PortSide.west
              ? -1
              : 1;
          dummy.setProperty(
            portRatioOrPosition,
            (sign * port.getProperty(intermediate_ports.portIndex)!).toDouble(),
          );
        } else if (constraints.isOrderFixed) {
          final center = horizontalOutput
              ? inputPort.y + inputPort.height / 2
              : inputPort.x + inputPort.width / 2;
          final extent = horizontalOutput ? inputNode.height : inputNode.width;
          dummy.setProperty(
            portRatioOrPosition,
            constraints.isRatioFixed
                ? (extent == 0 ? 0.0 : center / extent)
                : center,
          );
        }
        for (final label in port.labels) {
          final labelSize = parentToChild.rect(
            0,
            0,
            label.size.x,
            label.size.y,
          );
          inner.labels.add(
            LLabel(label.text)
              ..size.x = horizontal ? 0 : labelSize.$3
              ..size.y = horizontal ? labelSize.$4 : 0,
          );
        }
        port.setProperty(portDummy, dummy);
        port.setProperty(crossHierarchyFixedPort, true);
        _portLinks.removeWhere((link) => links.contains(link));
        for (final link in links) {
          nested.layerlessNodes.remove(link.dummy);
        }
        _portLinks.add(
          _PortLink(
            port,
            dummy,
            side == PortSide.east,
            declaredSide: parentSide,
            borderOffset: borderOffset,
          ),
        );
        dummies.add(dummy);
      }
      nested.layerlessNodes.insertAll(0, dummies);
      if (ports.values.any(
        (p) => p.side == PortSide.north || p.side == PortSide.south,
      )) {
        _graphsWithNorthSouthPorts.add(graph);
      }
      if (!separate) {
        nested.setProperty(
          intermediate_ports.portConstraints,
          constraints.isSideFixed
              ? intermediate_ports.PortConstraints.fixedSide
              : intermediate_ports.PortConstraints.free,
        );
        continue;
      }
      // The child's layout fixes its external ports for the later parent run.
      _declaredConstraints[owner] = intermediate_ports.PortConstraints.fixedPos;
      owner.setProperty(
        intermediate_ports.portConstraints,
        intermediate_ports.PortConstraints.fixedPos,
      );
      owner.setProperty(
        loopPortConstraints,
        intermediate_ports.PortConstraints.fixedPos,
      );
    }
  }

  // The importer supplies native hierarchy processors with padding in their
  // internal rightward frame. Include the space reserved for the title.
  void _initializePadding(LGraph graph) {
    final parent = graph.parentNode;
    final padding = parent == null
        ? options.resolvedPadding
        : _compoundPadding[parent]!;
    final top = padding.top + (_compoundBand[parent] ?? 0);
    final (t, r, b, l) = switch (_directionByGraph[graph]!) {
      ElkDirection.right => (top, padding.right, padding.bottom, padding.left),
      ElkDirection.left => (top, padding.left, padding.bottom, padding.right),
      ElkDirection.down => (padding.left, padding.bottom, padding.right, top),
      ElkDirection.up => (padding.left, top, padding.right, padding.bottom),
    };
    graph.padding
      ..top = t
      ..right = r
      ..bottom = b
      ..left = l;
    for (final nested in _nestedGraphsOf(graph)) {
      _initializePadding(nested);
    }
  }

  void layoutHierarchy(LGraph root) {
    _initializePadding(root);
    _prepareDeclaredExternalPorts(root);
    // Flat graph import in ELK visits all contained edges in declaration order.
    // Boundary edges are built later, after both hierarchy levels exist.
    for (final entry in _declaredEdgeOrder.entries) {
      final graph = entry.key;
      if (_hierarchyByGraph[graph] != _HierarchyMode.separateChildren) continue;
      for (final edge in edgesByGraph[graph]!.entries) {
        final index = entry.value[edge.key];
        if (index != null) edge.value.setProperty(edgeModelOrder, index);
      }
      int compareEdges(LEdge a, LEdge b) => a
          .getProperty(edgeModelOrder)
          .compareTo(b.getProperty(edgeModelOrder));
      for (final node in graph.layerlessNodes) {
        for (final port in node.ports) {
          port.incomingEdges.sort(compareEdges);
          port.outgoingEdges.sort(compareEdges);
        }
      }
    }
    if (options.separateConnectedComponents &&
        _hierarchyByGraph[root] == _HierarchyMode.separateChildren) {
      _layoutIndependent(root, null);
      return;
    }
    // RecursiveGraphLayoutEngine lays out every SEPARATE_CHILDREN compound
    // inside an INCLUDE_CHILDREN hierarchy on its own first (splitting it into
    // connected components and packing them in rows), then treats it as a
    // leaf node of the hierarchy.
    final completedChildren = <LNode, LGraph>{};
    void layoutSeparateDescendants(LGraph graph) {
      for (final node in [...graph.layerlessNodes]) {
        final nested = node.nestedGraph;
        if (nested == null) continue;
        if (_hierarchyByGraph[nested] == _HierarchyMode.separateChildren) {
          _layoutIndependent(nested, _directionByGraph[graph]!);
          _applyChildGeometry(node, nested, _directionByGraph[graph]!);
          completedChildren[node] = nested;
        } else {
          layoutSeparateDescendants(nested);
        }
      }
    }

    layoutSeparateDescendants(root);
    for (final node in completedChildren.keys) {
      node.nestedGraph = null;
    }
    _layoutPhases(root);
    for (final entry in completedChildren.entries) {
      entry.key.nestedGraph = entry.value;
    }
  }

  final _completed = <LGraph>{};
  final _upstreamBounds = <LGraph, (double, double, double, double)>{};

  /// RecursiveGraphLayoutEngine completes separate child graphs before the
  /// parent splits into connected components. Each component keeps its nodes'
  /// original model-order values and shares the graph's random generator.
  void _layoutIndependent(LGraph graph, ElkDirection? parentDirection) {
    final direction = _directionByGraph[graph]!;
    for (final nested in _nestedGraphsOf(graph).toList()) {
      if (_hierarchyByGraph[nested] == _HierarchyMode.separateChildren) {
        _layoutIndependent(nested, direction);
        _applyChildGeometry(nested.parentNode!, nested, direction);
      }
    }
    // ELK reimports each separately laid-out compound as an ordinary node.
    // In particular, P3 may reorder its ports like any other leaf node.
    final completedChildren = <LNode, LGraph>{
      for (final node in graph.layerlessNodes)
        if (node.nestedGraph case final child? when _completed.contains(child))
          node: child,
    };
    for (final node in completedChildren.keys) {
      node.nestedGraph = null;
    }
    final unseen = graph.layerlessNodes.toSet();
    final groups = <List<LNode>>[];
    void collect(LNode node, List<LNode> nodes) {
      if (!unseen.remove(node)) return;
      nodes.add(node);
      for (final port in node.ports) {
        for (final edge in port.incomingEdges) {
          collect(edge.source!.node, nodes);
        }
        for (final edge in port.outgoingEdges) {
          collect(edge.target!.node, nodes);
        }
      }
    }

    for (final node in graph.layerlessNodes) {
      if (unseen.contains(node)) {
        final group = <LNode>[];
        collect(node, group);
        groups.add(group);
      }
    }
    final hasExternal = graph.layerlessNodes.any(
      (n) => n.type == NodeType.externalPort,
    );
    final split =
        _scopeOptions[graph]!.separateConnectedComponents &&
        (!hasExternal ||
            !graph
                .getProperty(intermediate_ports.portConstraints)
                .isOrderFixed);
    if (!split || groups.length < 2) {
      if (split && groups.length == 1) {
        graph.layerlessNodes
          ..clear()
          ..addAll(groups.single);
      }
      _layoutPhases(graph);
    } else {
      final components = <LGraph>[];
      graph.setProperty(cycleBreakingRandom, _randomFor(_scopeOptions[graph]!));
      for (final nodes in groups) {
        final part = LGraph()
          ..copyPropertiesFrom(graph)
          ..parentNode = graph.parentNode;
        part.padding
          ..top = graph.padding.top
          ..right = graph.padding.right
          ..bottom = graph.padding.bottom
          ..left = graph.padding.left;
        _scopeOptions[part] = _scopeOptions[graph]!;
        _hierarchyByGraph[part] = _hierarchyByGraph[graph]!;
        _directionByGraph[part] = direction;
        final members = nodes.toSet();
        if (_graphsWithNorthSouthPorts.contains(graph) &&
            nodes.any(
              (n) => n.ports.any(
                (p) => p.side == PortSide.north || p.side == PortSide.south,
              ),
            )) {
          _graphsWithNorthSouthPorts.add(part);
        }
        nodesByGraph[part] = Map.fromEntries(
          nodesByGraph[graph]!.entries.where((e) => members.contains(e.value)),
        );
        edgesByGraph[part] = Map.fromEntries(
          edgesByGraph[graph]!.entries.where(
            (e) => members.contains(e.value.source?.node),
          ),
        );
        for (final node in nodes) {
          node.graph = part;
          part.layerlessNodes.add(node);
        }
        // GraphConfigurator selects processors before ELK splits components.
        _layoutPhases(part, unsplitNodeCount: graph.layerlessNodes.length);
        components.add(part);
      }
      graph.layerlessNodes.clear();
      _packComponents(graph, components, direction, hasExternal);
    }
    for (final entry in completedChildren.entries) {
      entry.key.nestedGraph = entry.value;
    }
    if (parentDirection != null && direction != parentDirection) {
      _transformSubtree(graph, GraphDirection(direction, parentDirection));
    }
    _completed.add(graph);
  }

  // SimpleRowGraphPlacer sizes and packs components in the output direction.
  void _packComponents(
    LGraph graph,
    List<LGraph> parts,
    ElkDirection direction,
    bool hasExternal,
  ) {
    final transpose =
        direction == ElkDirection.down || direction == ElkDirection.up;
    final options = _scopeOptions[graph]!;
    final toOutput = GraphDirection(direction, ElkDirection.right);
    final boxes = <ComponentBox>[];
    for (final (index, part) in parts.indexed) {
      var sides = 0;
      for (final layer in part.layers) {
        for (final node in layer.nodes.where(
          (n) => n.type == NodeType.externalPort,
        )) {
          sides |= switch (toOutput.side(node.getProperty(extPortSide))) {
            PortSide.north => 1,
            PortSide.east => 2,
            PortSide.south => 4,
            PortSide.west => 8,
            _ => 0,
          };
        }
      }
      final size = transpose
          ? KVector(part.size.y, part.size.x)
          : part.size.clone();
      final priority = nodesByGraph[part]!.values.fold(
        0,
        (sum, n) => sum + (_componentPriority[n] ?? 0),
      );
      boxes.add(ComponentBox(part, size, sides, priority, index));
    }
    final packing = ComponentPacking(options.aspectRatio);
    final size = hasExternal
        ? packing.externalGroups(boxes, options.resolvedComponentComponent)
        : packing.simpleRows(boxes, options.resolvedComponentComponent);
    for (final box in boxes) {
      final part = box.graph,
          x = box.offset.x,
          y = box.offset.y,
          w = box.size.x,
          h = box.size.y;
      // Map the intended output rectangle back into rightward internal space.
      final dx =
          part.offset.x +
          switch (direction) {
            ElkDirection.right => x,
            ElkDirection.left => -x - w,
            ElkDirection.down => y,
            ElkDirection.up => -y - h,
          };
      final dy = part.offset.y + (transpose ? x : y);
      for (final layer in part.layers) {
        layer.owner = graph;
        graph.layers.add(layer);
        for (final node in layer.nodes) {
          node.graph = graph;
          node.position
            ..x += dx
            ..y += dy;
        }
      }
      for (final edge in edgesByGraph[part]!.values.toSet()) {
        for (final point in [
          ...edge.bendPoints.points,
          ...?edge.getProperty(junctionPoints)?.points,
        ]) {
          point
            ..x += dx
            ..y += dy;
        }
        for (final label in edge.labels) {
          label.position
            ..x += dx
            ..y += dy;
        }
      }
    }
    graph.size
      ..x = transpose ? size.y : size.x
      ..y = transpose ? size.x : size.y;
    graph.offset.x =
        direction == ElkDirection.left || direction == ElkDirection.up
        ? graph.size.x
        : 0;
    _upstreamBounds[graph] = (
      -graph.offset.x,
      -graph.offset.y,
      graph.size.x,
      graph.size.y,
    );
  }

  void _layoutPhases(LGraph root, {int? unsplitNodeCount}) {
    _phasePreCrossmin(
      root,
      unsplitNodeCount: unsplitNodeCount,
    ); // cycle-break → layer → port sides, every graph
    _phaseCrossmin(root); // crossing minimization, every graph
    _phasePostCrossmin(root); // size → place → route, bottom-up
  }

  /// All nested (compound child) graphs of [lg]. A node may be layerless
  /// (before layering, phase A) or already in a layer (after layering, phases
  /// B/C), so both are scanned.
  Iterable<LGraph> _nestedGraphsOf(LGraph lg) sync* {
    for (final ln in lg.layerlessNodes) {
      if (ln.nestedGraph != null) yield ln.nestedGraph!;
    }
    for (final layer in lg.layers) {
      for (final ln in layer.nodes) {
        if (ln.nestedGraph != null) yield ln.nestedGraph!;
      }
    }
  }

  /// Phase A: run the pre-crossmin processors on every graph in the hierarchy.
  void _phasePreCrossmin(LGraph lg, {int? unsplitNodeCount}) {
    if (_completed.contains(lg)) return;
    for (final nested in _nestedGraphsOf(lg)) {
      _phasePreCrossmin(nested);
    }
    final scope = _scopeOptions[lg]!;
    if (lg.getProperty(sweepHierarchy)) {
      _greedySwitchGraphs[lg] = scope.hierarchicalGreedySwitchType;
    } else if (scope.option('layered.crossingMinimization.strategy') !=
            'INTERACTIVE' &&
        scope
                .option('layered.crossingMinimization.semiInteractive')
                .toString() !=
            'true' &&
        scope.greedySwitchEnabled &&
        (scope.greedySwitchThreshold == 0 ||
            (unsplitNodeCount ?? lg.layerlessNodes.length) <
                scope.greedySwitchThreshold)) {
      _greedySwitchGraphs[lg] = scope.greedySwitchType;
    }
    // ELK's GraphConfigurator gives every graph its own Random(randomSeed).
    if (lg.getProperty(cycleBreakingRandom) == null) {
      lg.setProperty(cycleBreakingRandom, _randomFor(scope));
    }
    if (lg.getProperty(mirrorCrossAxis)) {
      mirrorCrossAxisGeometry(lg, beforeLayout: true);
    }
    _runProcessors(_preCrossminProcessors(lg), lg);
  }

  JavaRandom _randomFor(ElkLayoutOptions scope) {
    final seed = int.tryParse('${scope.option('randomSeed')}') ?? 1;
    return JavaRandom(seed == 0 ? math.Random().nextInt(0x7fffffff) : seed);
  }

  /// Complete independent children before sweeping the connected hierarchy.
  void _phaseCrossmin(LGraph graph) {
    if (_completed.contains(graph)) return;
    void prepareChildren(LGraph parent) {
      for (final child in _nestedGraphsOf(parent)) {
        final strategy = _scopeOptions[parent]!.option(
          'layered.crossingMinimization.strategy',
        );
        if (parent.getProperty(sweepHierarchy) &&
            child.getProperty(sweepHierarchy) &&
            strategy != 'INTERACTIVE' &&
            strategy != 'NONE') {
          prepareChildren(child);
        } else {
          _phaseCrossmin(child);
        }
      }
    }

    prepareChildren(graph);
    final scope = _scopeOptions[graph]!;
    final minimizer = LayerSweepCrossingMinimizer();
    switch (scope.option('layered.crossingMinimization.strategy')) {
      case 'INTERACTIVE':
        sortByInteractivePosition(
          graph,
          center:
              scope.option('layered.interactiveReferencePoint') != 'TOP_LEFT',
        );
      case 'NONE':
        break;
      default:
        minimizer.process(graph);
    }
    final greedy = _greedySwitchGraphs[graph] ?? ElkGreedySwitch.off;
    if (greedy != ElkGreedySwitch.off) {
      minimizer.processGreedy(
        graph,
        oneSided: greedy == ElkGreedySwitch.oneSided,
      );
    }
  }

  /// Phase C: post-crossmin (size + place + route), bottom-up so each compound
  /// child is laid out and sized before its parent is placed.
  void _phasePostCrossmin(LGraph lg, [ElkDirection? parentDirection]) {
    if (_completed.contains(lg)) return;
    final localDirection = _directionByGraph[lg]!;
    for (final ln in [
      for (final layer in lg.layers) ...layer.nodes,
      ...lg.layerlessNodes,
    ]) {
      final nested = ln.nestedGraph;
      if (nested == null) continue;
      _phasePostCrossmin(nested, localDirection);
      _applyChildGeometry(ln, nested, localDirection);
    }
    _runProcessors(_postCrossminProcessors(lg), lg);
    if (lg.getProperty(mirrorCrossAxis)) {
      mirrorCrossAxisGeometry(lg, beforeLayout: false);
    }
    // ELK exports the dimensions from the layout phases and offsets every
    // child by the graph offset. Removed long-edge dummies can define its top.
    _upstreamBounds[lg] = (-lg.offset.x, -lg.offset.y, lg.size.x, lg.size.y);
    if (parentDirection != null && parentDirection != localDirection) {
      _transformSubtree(lg, GraphDirection(localDirection, parentDirection));
    }
  }

  void _applyChildGeometry(
    LNode ln,
    LGraph nested,
    ElkDirection localDirection,
  ) {
    final localTranspose =
        localDirection == ElkDirection.down ||
        localDirection == ElkDirection.up;
    final (w, h) = _internalBounds(nested);
    // The compound node's internal-space size = nested bbox + padding on all
    // sides. (Internal space is RIGHT; the nested bbox is already in it.)
    final padding = _compoundPadding[ln]!;
    final horizontal = padding.left + padding.right;
    final vertical = padding.top + padding.bottom;
    ln.size.x = w + (localTranspose ? vertical : horizontal);
    ln.size.y = h + (localTranspose ? horizontal : vertical);
    final insetX = switch (localDirection) {
      ElkDirection.right => padding.left,
      ElkDirection.left => padding.right,
      ElkDirection.down => padding.top,
      ElkDirection.up => padding.bottom,
    };
    final insetY = localTranspose ? padding.left : padding.top;
    // Reserve the label band on the OUTPUT-top side. Output-top maps to the
    // internal flow axis (X) when transposed (DOWN/UP), else the cross axis
    // (Y). The children are pushed off the band at extraction; here we only
    // grow the compound so the parent reserves room for it.
    final band = _compoundBand[ln] ?? 0;
    if (band > 0) {
      if (localTranspose) {
        ln.size.x += band;
      } else {
        ln.size.y += band;
      }
    }

    final widthBeforeMinimum = ln.size.x;
    final minimum = _compoundMinimum[ln];
    if (minimum != null) {
      final sizeX = localTranspose ? minimum.y : minimum.x;
      final sizeY = localTranspose ? minimum.x : minimum.y;
      if (ln.size.x < sizeX) ln.size.x = sizeX;
      if (ln.size.y < sizeY) ln.size.y = sizeY;
    }

    // Cross-hierarchy: copy each boundary dummy's resolved cross position onto
    // the cluster's external port so the parent routes the outer segment to
    // the matching border point.
    final (nOx, nOy) = _internalOrigin(nested);
    for (final link in _portLinks) {
      if (link.dummy.graph != nested) continue;
      // The dummy's connection point (its inward port anchor) in nested space,
      // mapped into the cluster's own frame (content origin → +padding).
      // The dummy's port can be absent if a processor removed it; fall back to
      // the dummy's own position rather than throwing.
      final dPort = link.dummy.ports.isEmpty ? null : link.dummy.ports.first;
      final dummyAnchor = dPort?.absoluteAnchor ?? link.dummy.position;
      // The label band shifts nested content along output Y. In the parent's
      // internal frame that is Y for LR/RL and X for DOWN/UP. Shift the
      // external port along the same axis so its outer segment meets the
      // already-shifted inner segment at one orthogonal point.
      // DOWN needs an explicit internal-X shift. UP's mirror already moves
      // the content by the size increase, so adding the band again would
      // displace the boundary port by exactly one label band.
      final bandX = localDirection == ElkDirection.down ? band : 0.0;
      final bandY = localTranspose ? 0.0 : band;
      final boundarySide =
          link.declaredSide ??
          switch (dPort?.side) {
            PortSide.east => PortSide.west,
            PortSide.west => PortSide.east,
            PortSide.north => PortSide.south,
            PortSide.south => PortSide.north,
            _ => link.east ? PortSide.east : PortSide.west,
          };
      final mirrored =
          localDirection == ElkDirection.left ||
          localDirection == ElkDirection.up;
      final minimumShift = mirrored ? ln.size.x - widthBeforeMinimum : 0.0;
      final contentX =
          dummyAnchor.x -
          nOx +
          insetX +
          bandX +
          minimumShift -
          (link.port.explicitlySuppliedPortAnchor
              ? link.port.anchor.x
              : link.port.size.x / 2);
      final contentY =
          dummyAnchor.y -
          nOy +
          insetY +
          bandY -
          (link.port.explicitlySuppliedPortAnchor
              ? link.port.anchor.y
              : link.port.size.y / 2);
      link.port.side = boundarySide;
      switch (boundarySide) {
        case PortSide.west:
          link.port.position
            ..x = -link.port.size.x - link.borderOffset
            ..y = contentY;
        case PortSide.east:
          link.port.position
            ..x = ln.size.x + link.borderOffset
            ..y = contentY;
        case PortSide.north:
          link.port.position
            ..x = contentX
            ..y = -link.port.size.y - link.borderOffset;
        case PortSide.south:
          link.port.position
            ..x = contentX
            ..y = ln.size.y + link.borderOffset;
        case PortSide.undefined:
          break;
      }
      link.port.setSide(boundarySide);
    }
  }

  void _transformSubtree(LGraph graph, GraphDirection transform) {
    transform.apply(graph, edgesByGraph[graph]?.values ?? const <LEdge>[]);
    final bounds = _upstreamBounds[graph];
    if (bounds != null) {
      _upstreamBounds[graph] = transform.rect(
        bounds.$1,
        bounds.$2,
        bounds.$3,
        bounds.$4,
      );
    }
    _directionByGraph[graph] = transform.to;
    for (final nested in _nestedGraphsOf(graph)) {
      _transformSubtree(nested, transform);
    }
  }

  (double, double) _internalBounds(LGraph graph) {
    final bounds = _upstreamBounds[graph]!;
    return (bounds.$3, bounds.$4);
  }

  /// The placed (layered) nodes of [lg], i.e. the original input nodes that the
  /// pipeline assigned to a layer (excludes algorithm dummies).
  List<LNode> _placedNodes(LGraph lg) {
    final byId = nodesByGraph[lg]!;
    return [
      for (final ln in byId.values)
        if (ln.layer != null) ln,
    ];
  }

  (double, double) _internalOrigin(LGraph graph) {
    final bounds = _upstreamBounds[graph]!;
    return (bounds.$1, bounds.$2);
  }

  // --- Extraction --------------------------------------------------------

  /// Collected edges, in root output space, gathered while walking the tree.
  final List<ElkPositionedEdge> _edges = [];

  /// Extracts the root [LGraph] to an [ElkResult]. The root is laid out in
  /// internal RIGHT space and mapped to the requested output [dir]; nested
  /// children are emitted parent-relative (elkjs convention) while edges are
  /// collected in root-absolute output space.
  ElkResult extractRoot(LGraph root) {
    final (minX, minY) = _internalOrigin(root);
    final (iw, ih) = _internalBounds(root);
    final gw = transpose ? ih : iw;
    final gh = transpose ? iw : ih;

    // Map an internal point of the root to root output space.
    ElkPoint rootOut(double x, double y) {
      final nx = x - minX, ny = y - minY;
      var ox = transpose ? ny : nx;
      var oy = transpose ? nx : ny;
      if (dir == ElkDirection.left) ox = gw - ox;
      if (dir == ElkDirection.up) oy = gh - oy;
      return ElkPoint(ox, oy);
    }

    final nodes = <ElkPositionedNode>[
      for (final ln in _placedNodes(root)) _extractNode(ln, rootOut, 0, 0),
    ];
    _collectEdges(root, rootOut, 0, 0);

    // Stitch cross-hierarchy edges: concatenate each chain's per-segment
    // polylines (collected above in root-absolute coords) into one edge,
    // dropping duplicate points where segments meet at a cluster border.
    _stitchCrossEdges();

    for (final edge in _unroutedEdges.values) {
      _edges.add(
        ElkPositionedEdge(id: edge.id, sections: const [], labels: const []),
      );
    }

    return ElkResult(width: gw, height: gh, children: nodes, edges: _edges);
  }

  /// The Java importer skips empty or NO_LAYOUT edge labels. The exporter
  /// leaves their input rectangles in place, relative to the edge container.
  ElkResult restoreUnplacedEdgeLabels(ElkResult result) {
    if (_edgesWithUnplacedLabels.isEmpty) return result;
    final nodes = result.nodesById;
    for (var i = 0; i < result.edges.length; i++) {
      final positioned = result.edges[i];
      final record = _edgesWithUnplacedLabels[positioned.id];
      if (record == null) continue;
      final (edge, owner) = record;
      final origin = nodes[owner.parentNode?.identifier];
      final laidOut = positioned.labels.iterator;
      result.edges[i] = ElkPositionedEdge(
        id: positioned.id,
        sections: positioned.sections,
        junctionPoints: positioned.junctionPoints,
        labels: [
          for (final label in edge.labels)
            if (label.preservedPosition case (final x, final y))
              ElkPositionedLabel(
                text: label.text,
                x: (origin?.x ?? 0) + x,
                y: (origin?.y ?? 0) + y,
                width: label.width,
                height: label.height,
              )
            else if (laidOut.moveNext())
              laidOut.current,
        ],
      );
    }
    return result;
  }

  /// Extracts a single node (recursing into its nested graph if compound).
  ///
  /// [parentOut] maps a point in this node's *own graph's* internal space to
  /// output space relative to the node's parent. [absX]/[absY] are the node's
  /// parent's absolute (root-relative) output origin, used so collected edges
  /// land in root coordinates.
  ElkPositionedNode _extractNode(
    LNode ln,
    ElkPoint Function(double, double) parentOut,
    double absX,
    double absY,
  ) {
    final nested = ln.nestedGraph;
    if (nested == null) {
      final w = transpose ? ln.size.y : ln.size.x;
      final h = transpose ? ln.size.x : ln.size.y;
      final tl = parentOut(ln.position.x, ln.position.y);
      var x = tl.x, y = tl.y;
      // Mirror maps the top-left corner to the right/bottom; re-anchor.
      if (dir == ElkDirection.left) x -= w;
      if (dir == ElkDirection.up) y -= h;

      // Emit declared ports in output space (relative to this node's top-left).
      final ports = _extractDeclaredPorts(ln, x, y, w, h, parentOut);

      return ElkPositionedNode(
        id: ln.identifier!,
        computedLayoutOptions: _layerPositions[ln] ?? const {},
        x: x,
        y: y,
        width: w,
        height: h,
        ports: ports,
        labels: _nodeLabels(ln, w, h),
      );
    }

    // Compound node: its own size in output space.
    final ow = transpose ? ln.size.y : ln.size.x;
    final oh = transpose ? ln.size.x : ln.size.y;
    final tl = parentOut(ln.position.x, ln.position.y);
    var x = tl.x, y = tl.y;
    if (dir == ElkDirection.left) x -= ow;
    if (dir == ElkDirection.up) y -= oh;

    // This node's absolute (root-relative) output origin.
    final myAbsX = absX + x;
    final myAbsY = absY + y;

    // Children are positioned parent-relative (elkjs convention): map them in
    // the nested graph's own internal space, mirror within the nested bbox,
    // then inset by the compound padding.
    final (nMinX, nMinY) = _internalOrigin(nested);
    final (niw, nih) = _internalBounds(nested);
    final ngw = transpose ? nih : niw;
    final ngh = transpose ? niw : nih;

    final band = _compoundBand[ln] ?? 0;
    ElkPoint childOut(double cx, double cy) {
      final nx = cx - nMinX, ny = cy - nMinY;
      var ox = transpose ? ny : nx;
      var oy = transpose ? nx : ny;
      if (dir == ElkDirection.left) ox = ngw - ox;
      if (dir == ElkDirection.up) oy = ngh - oy;
      // Push children below the reserved label band at output-top.
      final padding = _compoundPadding[ln]!;
      return ElkPoint(ox + padding.left, oy + padding.top + band);
    }

    final ports = _extractDeclaredPorts(ln, x, y, ow, oh, parentOut);
    for (final entry in _declaredBoundaryRoutes.entries) {
      if (entry.value.owner != ln) continue;
      final portId = declaredPortsById[ln]!.entries
          .singleWhere((candidate) => candidate.value == entry.value.port)
          .key;
      final port = ports.singleWhere((candidate) => candidate.id == portId);
      if (entry.value.port.explicitlySuppliedPortAnchor ||
          _hierarchyByGraph[nested] != _HierarchyMode.separateChildren) {
        final anchor = entry.value.port.absoluteAnchor;
        final output = parentOut(anchor.x, anchor.y);
        _declaredBoundaryPoints[entry.key] = ElkPoint(
          absX + output.x,
          absY + output.y,
        );
        continue;
      }
      final side = _declaredOutputSides[entry.value.port]!;
      _declaredBoundaryPoints[entry.key] = switch (side) {
        ElkPortSide.north => ElkPoint(
          myAbsX + port.x + port.width / 2,
          myAbsY + port.y + port.height,
        ),
        ElkPortSide.south => ElkPoint(
          myAbsX + port.x + port.width / 2,
          myAbsY + port.y,
        ),
        ElkPortSide.east => ElkPoint(
          myAbsX + port.x,
          myAbsY + port.y + port.height / 2,
        ),
        ElkPortSide.west => ElkPoint(
          myAbsX + port.x + port.width,
          myAbsY + port.y + port.height / 2,
        ),
      };
    }

    final children = <ElkPositionedNode>[
      for (final c in _placedNodes(nested))
        _extractNode(c, childOut, myAbsX, myAbsY),
    ];
    // Edges internal to this cluster, collected in root-absolute output space.
    _collectEdges(nested, childOut, myAbsX, myAbsY);

    return ElkPositionedNode(
      id: ln.identifier!,
      computedLayoutOptions: _layerPositions[ln] ?? const {},
      x: x,
      y: y,
      width: ow,
      height: oh,
      children: children,
      ports: ports,
      labels: _nodeLabels(ln, ow, oh, compound: true),
    );
  }

  List<ElkPositionedLabel> _nodeLabels(
    LNode node,
    double width,
    double height, {
    bool compound = false,
  }) {
    final options = _scopeOptions[node.graph]!;
    final padding = options.nodeLabelPadding;
    final total =
        node.labels.fold(0.0, (v, l) => v + (transpose ? l.size.x : l.size.y)) +
        (node.labels.length > 1
            ? (node.labels.length - 1) * options.spacingLabelLabel
            : 0);
    final placement = node.getProperty(nodeLabelPlacement);
    var y = switch (placement) {
      ElkNodeLabelPlacement.outsideTopLeft =>
        -options.resolvedNodeLabel - total,
      ElkNodeLabelPlacement.topLeft => 0.0,
      ElkNodeLabelPlacement.topCenter =>
        padding?.top ?? options.resolvedNodeLabel,
      ElkNodeLabelPlacement.center => (height - total) / 2,
      ElkNodeLabelPlacement.bottomCenter =>
        height - total - (padding?.bottom ?? options.resolvedNodeLabel),
    };
    return [
      for (final label in node.labels)
        (() {
          final w = transpose ? label.size.y : label.size.x;
          final h = transpose ? label.size.x : label.size.y;
          final original = label.getProperty(freeNodeLabelPosition);
          final result = ElkPositionedLabel(
            text: label.text,
            x:
                original?.$1 ??
                ((placement == ElkNodeLabelPlacement.topLeft ||
                        placement == ElkNodeLabelPlacement.outsideTopLeft)
                    ? 0
                    : (width -
                              w +
                              (padding?.left ?? 0) -
                              (padding?.right ?? 0)) /
                          2),
            y: original?.$2 ?? y,
            width: w,
            height: h,
          );
          y += h + options.spacingLabelLabel;
          return result;
        })(),
    ];
  }

  /// Extracts the declared [LPort]s of [ln] as [ElkPositionedPort]s, with
  /// positions relative to the node's output top-left corner ([nodeX], [nodeY]).
  ///
  /// [parentOut] maps internal points to parent-relative output space so we can
  /// find the port's absolute anchor position, then subtract the node's output
  /// origin.
  List<ElkPositionedPort> _extractDeclaredPorts(
    LNode ln,
    double nodeX,
    double nodeY,
    double nodeW,
    double nodeH,
    ElkPoint Function(double, double) parentOut,
  ) {
    final portMap = declaredPortsById[ln];
    if (portMap == null || portMap.isEmpty) return const [];

    final result = <ElkPositionedPort>[];
    for (final entry in portMap.entries) {
      final lp = entry.value;
      // The port's absolute internal anchor (node-position + port-position + anchor).
      // Map through the same transform as the node's positions.
      final outputPt = parentOut(
        ln.position.x + lp.position.x,
        ln.position.y + lp.position.y,
      );
      var px = outputPt.x, py = outputPt.y;
      // Output-space port size (un-transpose).
      final pw = transpose ? lp.size.y : lp.size.x;
      final ph = transpose ? lp.size.x : lp.size.y;
      // Apply the same re-anchoring as leaf nodes for mirrored directions.
      if (dir == ElkDirection.left) px -= pw;
      if (dir == ElkDirection.up) py -= ph;
      // Convert to node-relative.
      final relX = px - nodeX;
      final relY = py - nodeY;
      result.add(
        ElkPositionedPort(
          id: entry.key,
          x: relX,
          y: relY,
          width: pw,
          height: ph,
          labels: [
            for (final label in lp.labels)
              (() {
                final pos = parentOut(
                  ln.position.x + lp.position.x + label.position.x,
                  ln.position.y + lp.position.y + label.position.y,
                );
                final w = transpose ? label.size.y : label.size.x;
                final h = transpose ? label.size.x : label.size.y;
                return ElkPositionedLabel(
                  text: label.text,
                  x: pos.x - px - (dir == ElkDirection.left ? w : 0),
                  y: pos.y - py - (dir == ElkDirection.up ? h : 0),
                  width: w,
                  height: h,
                );
              })(),
          ],
        ),
      );
    }
    return result;
  }

  /// Collects the edges of [lg] into [_edges], in root-absolute output space.
  /// [localOut] maps an internal point of [lg] to output space relative to
  /// [lg]'s owning node; [absX]/[absY] is that node's absolute output origin.
  void _collectEdges(
    LGraph lg,
    ElkPoint Function(double, double) localOut,
    double absX,
    double absY,
  ) {
    final edgeMap = edgesByGraph[lg]!;
    for (final entry in edgeMap.entries) {
      final le = entry.value;
      final src = le.source, tgt = le.target;
      if (src == null || tgt == null) continue;
      ElkPoint at(double x, double y) {
        final p = localOut(x, y);
        return ElkPoint(p.x + absX, p.y + absY);
      }

      final pts = <ElkPoint>[
        at(src.absoluteAnchor.x, src.absoluteAnchor.y),
        for (final b in le.bendPoints.points) at(b.x, b.y),
        at(tgt.absoluteAnchor.x, tgt.absoluteAnchor.y),
      ];
      final boundary = _declaredBoundaryRoutes[le];
      final boundaryPoint = _declaredBoundaryPoints[le];
      if (boundary != null && boundaryPoint != null) {
        final side = _declaredOutputSides[boundary.port]!;
        if (boundary.source) {
          final oldStart = pts.first;
          pts[0] = boundaryPoint;
          final corner = side == ElkPortSide.north || side == ElkPortSide.south
              ? ElkPoint(boundaryPoint.x, oldStart.y)
              : ElkPoint(oldStart.x, boundaryPoint.y);
          pts.insertAll(1, [corner, oldStart]);
        } else {
          final oldEnd = pts.last;
          pts[pts.length - 1] = boundaryPoint;
          final corner = side == ElkPortSide.north || side == ElkPortSide.south
              ? ElkPoint(boundaryPoint.x, oldEnd.y)
              : ElkPoint(oldEnd.x, boundaryPoint.y);
          pts.insertAll(pts.length - 1, [oldEnd, corner]);
        }
        // A declared port can already lie on the final channel. Only retain
        // a transition point when it changes the direction of the route.
        for (var i = 1; i < pts.length - 1;) {
          final a = pts[i - 1], b = pts[i], c = pts[i + 1];
          if (((a.x - b.x).abs() <= 1e-3 && (b.x - c.x).abs() <= 1e-3) ||
              ((a.y - b.y).abs() <= 1e-3 && (b.y - c.y).abs() <= 1e-3)) {
            pts.removeAt(i);
            if (i > 1) i--;
          } else {
            i++;
          }
        }
      }
      final labels = <(int, ElkPositionedLabel)>[
        for (final ll in le.labels)
          () {
            final p = at(ll.position.x, ll.position.y);
            return (
              _inputLabelOrder[ll]!,
              ElkPositionedLabel(
                text: ll.text,
                x:
                    p.x -
                    (dir == ElkDirection.left
                        ? (transpose ? ll.size.y : ll.size.x)
                        : 0),
                y:
                    p.y -
                    (dir == ElkDirection.up
                        ? (transpose ? ll.size.x : ll.size.y)
                        : 0),
                width: transpose ? ll.size.y : ll.size.x,
                height: transpose ? ll.size.x : ll.size.y,
              ),
            );
          }(),
      ];
      // Cross-hierarchy segment: accumulate its polyline for later stitching
      // rather than emitting it as a standalone edge.
      final junctions = [
        for (final point
            in le.getProperty(junctionPoints)?.points ?? <KVector>[])
          at(point.x, point.y),
      ];
      if (_crossSegmentEdges.contains(le) ||
          _parentEndpointSegments.contains(le)) {
        _crossSegmentJunctions[le] = junctions;
      }
      if (_crossSegmentEdges.contains(le)) {
        _crossSegmentPoints[le] = pts;
        if (labels.isNotEmpty) _crossSegmentLabels[le] = labels;
        continue;
      }
      _edges.add(
        ElkPositionedEdge(
          id: entry.key,
          sections: [
            ElkEdgeSection(
              startPoint: pts.first,
              endPoint: pts.last,
              bendPoints: pts.sublist(1, pts.length - 1),
            ),
          ],
          labels: _orderedEdgeLabels(labels),
          junctionPoints: junctions,
        ),
      );
    }
  }

  // ELK writes positions back to the original label objects. Long-edge splitting
  // and compound routing can both change the internal label list order.
  List<ElkPositionedLabel> _orderedEdgeLabels(
    List<(int, ElkPositionedLabel)> labels,
  ) {
    labels.sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final item in labels) item.$2];
  }

  /// Concatenates the per-segment polylines of each split cross-hierarchy edge
  /// into a single [ElkPositionedEdge], in source→target order, de-duplicating
  /// the coincident points where two segments meet at a cluster border.
  // At a junction shared by a member-to-parent edge and an exported branch,
  // Java assigns the point to the exported branch before rejoining the paths.
  void _assignBoundaryJunctions() {
    for (final edge in _parentEndpointSegments) {
      final points = _crossSegmentJunctions[edge];
      if (points == null || points.isEmpty) continue;
      for (final candidate in [
        ...edge.source!.outgoingEdges,
        ...edge.target!.incomingEdges,
      ]) {
        if (_parentEndpointSegments.contains(candidate)) continue;
        final path = _crossSegmentPoints[candidate];
        if (path == null || path.length < 3) continue;
        for (final junction in List.of(points)) {
          if (path
              .skip(1)
              .take(path.length - 2)
              .any(
                (bend) =>
                    (bend.x - junction.x).abs() <= 1e-6 &&
                    (bend.y - junction.y).abs() <= 1e-6,
              )) {
            (_crossSegmentJunctions[candidate] ??= []).add(junction);
            points.remove(junction);
          }
        }
      }
    }
  }

  void _stitchCrossEdges() {
    _assignBoundaryJunctions();
    for (final entry in _crossSegments.entries) {
      final pts = <ElkPoint>[];
      final labels = <(int, ElkPositionedLabel)>[];
      final junctions = <ElkPoint>[];
      ElkPoint? previousBend, target;
      for (final seg in entry.value) {
        final segPts = _crossSegmentPoints[seg];
        if (segPts == null) continue;
        final source = segPts.first;
        target = segPts.last;
        final bends = segPts.sublist(1, segPts.length - 1);
        final next = bends.isEmpty ? target : bends.first;
        // CompoundGraphPostprocessor adds a boundary anchor only when
        // adjacent segments change direction there.
        if (previousBend == null ||
            ((previousBend.x - next.x).abs() > 1e-3 &&
                (previousBend.y - next.y).abs() > 1e-3)) {
          pts.add(source);
        }
        pts.addAll(bends);
        previousBend = bends.isEmpty ? source : bends.last;
        labels.addAll(
          (_crossSegmentLabels[seg] ?? const <(int, ElkPositionedLabel)>[])
              .where(
                (label) =>
                    (_crossLabelOwners[label.$1] ?? entry.key) == entry.key,
              ),
        );
        junctions.addAll(_crossSegmentJunctions[seg] ?? const []);
      }
      if (target != null) pts.add(target);
      if (pts.length < 2) continue;
      _edges.add(
        ElkPositionedEdge(
          id: entry.key,
          sections: [
            ElkEdgeSection(
              startPoint: pts.first,
              endPoint: pts.last,
              bendPoints: pts.sublist(1, pts.length - 1),
            ),
          ],
          labels: _orderedEdgeLabels(labels),
          junctionPoints: uniquePoints(junctions),
        ),
      );
    }
  }
}
