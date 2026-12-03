/// Layout configuration, mirroring the option set the Eclipse Layout Kernel
/// (and elkjs) expose for the `layered` algorithm. Names map onto the elkjs
/// option keys (e.g. `direction` → `elk.direction`, `fixedAlignment` →
/// `elk.layered.nodePlacement.bk.fixedAlignment`).
library;

import 'dart:collection';

/// ELK JSON is immutable after import. Resolve its three option spellings
/// once while retaining the original keys for serialization and inspection.
class _JsonOptions extends UnmodifiableMapView<String, dynamic> {
  _JsonOptions(Map<String, dynamic> input)
    : resolved = Map.of(input),
      super(Map.of(input)) {
    for (final prefix in ['elk.', 'org.eclipse.elk.']) {
      for (final entry in input.entries) {
        if (entry.value != null && entry.key.startsWith(prefix)) {
          resolved[entry.key.substring(prefix.length)] = entry.value;
        }
      }
    }
  }

  final Map<String, dynamic> resolved;
}

/// Primary flow direction of the layout.
enum ElkDirection {
  down,
  up,
  right,
  left;

  /// Whether the layout flows along the vertical axis (DOWN/UP).
  bool get isVertical => this == ElkDirection.down || this == ElkDirection.up;
}

/// How much the network-simplex node placer may change a node
/// (`elk.layered.nodePlacement.networkSimplex.nodeFlexibility.default`):
/// keep it fixed, move its ports, or resize it (where space permits or
/// always). ELK's default is `none`.
enum ElkNodeFlexibility {
  none,
  portPosition,
  sizeWherePermitted,
  size;

  static ElkNodeFlexibility? parse(Object? value) =>
      switch (value?.toString().toUpperCase()) {
        "NONE" => none,
        "PORT_POSITION" => portPosition,
        "SIZE_WHERE_PERMITTED" => sizeWherePermitted,
        "SIZE" => size,
        _ => null,
      };
}

/// Strategy that assigns in-layer coordinates
/// (`elk.layered.nodePlacement.strategy`). ELK's default is Brandes–Köpf.
enum ElkNodePlacement {
  interactive,
  brandesKoepf,
  networkSimplex,
  linearSegments,
  simple;

  static ElkNodePlacement? parse(Object? value) =>
      switch (value?.toString().toUpperCase()) {
        'INTERACTIVE' => interactive,
        'SIMPLE' => simple,
        'LINEAR_SEGMENTS' => linearSegments,
        'NETWORK_SIMPLEX' => networkSimplex,
        'BRANDES_KOEPF' => brandesKoepf,
        _ => null,
      };
}

/// Fixed alignment for the Brandes–Köpf placement. `none` balances across all
/// four alignments (ELK's default and the most stable choice).
enum ElkFixedAlignment { none, leftUp, leftDown, rightUp, rightDown, balanced }

/// Which neighbor layers contribute to a greedy node switch.
enum ElkGreedySwitch {
  off,
  oneSided,
  twoSided;

  static ElkGreedySwitch? parse(Object? value) =>
      switch (value?.toString().toUpperCase()) {
        'OFF' => off,
        'ONE_SIDED' => oneSided,
        'TWO_SIDED' => twoSided,
        _ => null,
      };
}

/// How children of a compound node participate in the parent's layout.
enum ElkHierarchyHandling { inherit, includeChildren, separateChildren }

/// Whether/how the input (model) order of nodes constrains crossing
/// minimization. `none` lets the barycenter heuristic order freely.
enum ElkConsiderModelOrder { none, nodesAndEdges, preferEdges, preferNodes }

/// Strategy used to break cycles before layering.
enum ElkCycleBreaking {
  greedy,
  depthFirst,
  interactive,
  modelOrder,
  greedyModelOrder,
  bfsNodeOrder,
  dfsNodeOrder,
  sccConnectivity,
  sccNodeType,
}

/// Insets around the root layout, in final output coordinates.
class ElkPadding {
  const ElkPadding({
    this.top = 0,
    this.left = 0,
    this.bottom = 0,
    this.right = 0,
  }) : assert(top >= 0 && top < double.infinity),
       assert(left >= 0 && left < double.infinity),
       assert(bottom >= 0 && bottom < double.infinity),
       assert(right >= 0 && right < double.infinity);

  final double top, left, bottom, right;

  static ElkPadding _fromJson(Object? value) {
    final fields = <String, double>{};
    if (value is String) {
      for (final match in RegExp(
        r'(top|left|bottom|right)\s*=\s*([+-]?[0-9]+(?:\.[0-9]+)?)',
      ).allMatches(value)) {
        final number = double.tryParse(match[2]!);
        if (number != null && number.isFinite && number >= 0) {
          fields[match[1]!] = number;
        }
      }
    }
    return ElkPadding(
      top: fields['top'] ?? 0,
      left: fields['left'] ?? 0,
      bottom: fields['bottom'] ?? 0,
      right: fields['right'] ?? 0,
    );
  }
}

/// Immutable layout options.
///
/// Two default profiles exist:
///
/// * The constructor uses this package's defaults: [spacingBaseValue] 40,
///   no root padding, direction DOWN, `includeChildren` hierarchy handling,
///   Brandes–Köpf placement with `fixedAlignment` NONE.
/// * [ElkLayoutOptions.fromElkJson] uses ELK's defaults for every key that
///   the map does not set: [spacingBaseValue] 20, root padding 12, direction
///   from the aspect ratio, `separateChildren` hierarchy handling.
///
/// In both profiles a spacing field that is null takes ELK's default for it,
/// scaled by `spacingBaseValue / 20` (ELK's `LayeredSpacings`). The
/// `resolved*` getters return the value that the layout uses. The same
/// pattern applies to [padding], [direction] and [hierarchyHandling].
class ElkLayoutOptions {
  const ElkLayoutOptions({
    this.algorithm = "layered",
    this.rawOptions = const {},
    this.preserveUnplacedNodeLabels = false,
    this.padding,
    this.direction,
    this.spacingBaseValue = 40,
    this._aspectRatio,
    this._separateConnectedComponents,
    this.spacingComponentComponent,
    this.spacingEdgeNodeBetweenLayers,
    this.spacingEdgeEdgeBetweenLayers,
    this.greedySwitchType = ElkGreedySwitch.twoSided,
    this.hierarchicalGreedySwitchType = ElkGreedySwitch.off,
    this.greedySwitchThreshold = 40,
    this.recomputeNodePlacement,
    this.defaultNodeFlexibility = ElkNodeFlexibility.none,
    this.deflectionDampening = 0.3,
    this.nodePlacement = ElkNodePlacement.brandesKoepf,
    this.fixedAlignment = ElkFixedAlignment.none,
    this.hierarchyHandling,
    this.mergeEdges = false,
    this.considerModelOrder = ElkConsiderModelOrder.none,
    this.forceNodeModelOrder = false,
    this.cycleBreaking = ElkCycleBreaking.greedy,
    this.spacingLabelLabel = 0,
    this.spacingEdgeLabel,
    this.spacingNodeLabel,
    this.nodeLabelPadding,
    this.spacingPortLabel,
    this.spacingPortsSurroundingTop = 0,
    this.spacingPortsSurroundingBottom = 0,
    this.spacingNodeSelfLoop,
    this.spacingNodeNode,
    this.spacingEdgeNode,
    this.spacingNodeNodeBetweenLayers,
    this.spacingEdgeEdge,
    this.improveStraightness = false,
    this.centerEdgeLabelPlacement = ElkCenterEdgeLabelPlacement.medianLayer,
    this.edgeLabelSideSelection = ElkEdgeLabelSideSelection.smartDown,
  });

  /// Accepts a provider name or a qualified ELK algorithm identifier.
  final String algorithm;

  /// Algorithm identifier without the optional ELK namespace.
  String get providerName => _providerName(algorithm);

  /// Algorithm-specific properties that do not have a typed field.
  final Map<String, dynamic> rawOptions;

  /// Keep the input rectangles of node labels whose placement is unspecified.
  /// ELK JSON uses this behavior. The native Mermaid profile stacks the labels.
  final bool preserveUnplacedNodeLabels;

  /// Reads a provider property, giving the fully qualified name precedence.
  Object? option(String key) {
    final raw = rawOptions;
    if (raw is _JsonOptions) return raw.resolved[key];
    return raw['org.eclipse.elk.$key'] ?? raw['elk.$key'] ?? raw[key];
  }

  /// Explicit padding of this graph or compound node, or null.
  ///
  /// At a layered root, null keeps tight output bounds.
  /// On a compound node, null uses ELK's default inset of 12 on each side.
  final ElkPadding? padding;

  /// Explicit padding, or the default for this provider.
  ElkPadding get resolvedPadding {
    if (padding case final value?) return value;
    if (providerName == 'layered') return const ElkPadding();
    final inset = _layoutPadding(providerName, option);
    return ElkPadding(top: inset, left: inset, right: inset, bottom: inset);
  }

  /// Explicit direction supplied for this graph or compound node.
  ///
  /// A null value lets a nested graph inherit its enclosing direction. At the
  /// root, null resolves to [ElkDirection.down] (see [resolvedDirection]).
  final ElkDirection? direction;

  /// The direction the layout uses at the root: [direction], or
  /// [ElkDirection.down] when it is null.
  ElkDirection get resolvedDirection => direction ?? ElkDirection.down;

  /// Base spacing unit. ELK derives every spacing that is not set explicitly
  /// from it: the ELK default of that spacing times `spacingBaseValue / 20`.
  final double spacingBaseValue;
  final double? _aspectRatio;
  double get aspectRatio => _aspectRatio ?? _providerRatio(providerName);
  final bool? _separateConnectedComponents;
  bool get separateConnectedComponents =>
      _separateConnectedComponents ?? providerName != 'layered';

  /// Spacing between packed connected components (ELK default 20).
  final double? spacingComponentComponent;

  /// Spacing between an edge and a node across a layer gap (ELK default 10).
  final double? spacingEdgeNodeBetweenLayers;

  /// Spacing between two edges in a routing channel between layers (ELK
  /// default 10).
  final double? spacingEdgeEdgeBetweenLayers;

  /// Whether the one- or two-sided greedy switch runs after crossing
  /// minimization. Set [greedySwitchType] to [ElkGreedySwitch.off] to disable
  /// it.
  bool get greedySwitchEnabled => greedySwitchType != ElkGreedySwitch.off;
  final ElkGreedySwitch greedySwitchType, hierarchicalGreedySwitchType;
  final int greedySwitchThreshold;
  final ElkNodePlacement? recomputeNodePlacement;
  final ElkNodeFlexibility defaultNodeFlexibility;
  final double deflectionDampening;
  final ElkNodePlacement nodePlacement;
  final ElkFixedAlignment fixedAlignment;

  /// Explicit hierarchy mode supplied for this graph or compound node.
  ///
  /// A null value lets a nested graph inherit its enclosing mode. At the root,
  /// null resolves to [ElkHierarchyHandling.includeChildren] (see
  /// [resolvedHierarchyHandling]).
  final ElkHierarchyHandling? hierarchyHandling;

  /// The hierarchy mode the layout uses at the root: [hierarchyHandling], or
  /// [ElkHierarchyHandling.includeChildren] when it is null.
  ElkHierarchyHandling get resolvedHierarchyHandling =>
      hierarchyHandling ?? ElkHierarchyHandling.includeChildren;
  final bool mergeEdges;
  final ElkConsiderModelOrder considerModelOrder;
  final bool forceNodeModelOrder;
  final ElkCycleBreaking cycleBreaking;

  /// Spacing between stacked labels. ELK's default is 0, so it does not
  /// scale with [spacingBaseValue].
  final double spacingLabelLabel;

  /// Spacing between an edge and its labels (ELK default 2).
  final double? spacingEdgeLabel;

  /// Spacing between a node and its labels (ELK default 5).
  final double? spacingNodeLabel;

  /// Inside label insets. Typed graphs may use their existing label spacing.
  final ElkPadding? nodeLabelPadding;

  /// Spacing between a port and its labels (ELK default 1).
  final double? spacingPortLabel;
  final double spacingPortsSurroundingTop;
  final double spacingPortsSurroundingBottom;
  final double? spacingNodeSelfLoop;

  /// Spacing between adjacent nodes in the same layer (ELK default 20).
  final double? spacingNodeNode;

  /// Spacing between a node and an edge routed past it (ELK default 10).
  final double? spacingEdgeNode;

  /// Spacing between adjacent layers (ELK default 20).
  final double? spacingNodeNodeBetweenLayers;

  /// Spacing between two edges in the same layer (ELK default 10).
  final double? spacingEdgeEdge;

  /// Enables ELK's BK threshold strategy, which trades compactness for more
  /// straight edge segments.
  final bool improveStraightness;

  /// Layer that a center edge label of a long edge goes to
  /// (`elk.layered.edgeLabels.centerLabelPlacementStrategy`).
  final ElkCenterEdgeLabelPlacement centerEdgeLabelPlacement;

  /// Side of the edge that edge labels go to
  /// (`elk.layered.edgeLabels.sideSelection`).
  final ElkEdgeLabelSideSelection edgeLabelSideSelection;

  /// ELK 0.12.2 `LayeredSpacings`: a dependent default is the ELK default
  /// times `spacingBaseValue / 20`.
  double _scaled(double elkDefault) => elkDefault * spacingBaseValue / 20;

  /// Spacing between adjacent nodes in the same layer.
  double get resolvedNodeNode => spacingNodeNode ?? _scaled(20);

  /// Spacing between a node and an edge routed past it.
  double get resolvedEdgeNode => spacingEdgeNode ?? _scaled(10);

  /// Spacing between a node and its self loops. Unlike ELK 0.12.2, which
  /// scales this default with [spacingBaseValue], this port uses
  /// [spacingEdgeNode] or 10.
  double get resolvedNodeSelfLoop =>
      spacingNodeSelfLoop ?? spacingEdgeNode ?? 10;

  /// Spacing between adjacent layers.
  double get resolvedNodeNodeBetweenLayers =>
      spacingNodeNodeBetweenLayers ?? _scaled(20);

  /// Spacing between two edges in the same layer.
  double get resolvedEdgeEdge => spacingEdgeEdge ?? _scaled(10);

  /// Spacing between two edges in a routing channel between layers.
  double get resolvedEdgeEdgeBetweenLayers =>
      spacingEdgeEdgeBetweenLayers ?? _scaled(10);

  /// Spacing between an edge and a node across a layer gap.
  double get resolvedEdgeNodeBetweenLayers =>
      spacingEdgeNodeBetweenLayers ?? _scaled(10);

  /// Spacing between packed connected components.
  double get resolvedComponentComponent =>
      spacingComponentComponent ?? _scaled(20);

  /// Spacing between an edge and its labels.
  double get resolvedEdgeLabel => spacingEdgeLabel ?? _scaled(2);

  /// Spacing between a node and its labels.
  double get resolvedNodeLabel => spacingNodeLabel ?? _scaled(5);

  /// Spacing between a port and its labels.
  double get resolvedPortLabel => spacingPortLabel ?? _scaled(1);

  /// Parses an elkjs-style `layoutOptions` map (keys like `elk.direction`,
  /// `spacing.baseValue`, `elk.layered.nodePlacement.bk.fixedAlignment`).
  /// Supported keys accept full `org.eclipse.elk.`, `elk.`, and short aliases,
  /// in that precedence order. Layered spacing uses `layered.spacing.*`; the
  /// legacy `spacing.nodeNodeBetweenLayers` key is also accepted.
  /// Unknown keys are ignored. Absent keys take ELK's defaults; spacing
  /// fields stay null so that the `resolved*` getters derive them from
  /// [spacingBaseValue].
  factory ElkLayoutOptions.fromElkJson(
    Map<String, dynamic> m, {
    bool root = true,
  }) {
    double? asNum(Object? v) =>
        v is num ? v.toDouble() : (v is String ? double.tryParse(v) : null);
    bool asBool(Object? v) => v == true || v == 'true';
    ElkDirection dir(Object? v) => switch ('$v'.toUpperCase()) {
      'UP' => ElkDirection.up,
      'LEFT' => ElkDirection.left,
      'RIGHT' => ElkDirection.right,
      _ => ElkDirection.down,
    };
    ElkFixedAlignment align(Object? v) => switch ('$v'.toUpperCase()) {
      'LEFTUP' => ElkFixedAlignment.leftUp,
      'LEFTDOWN' => ElkFixedAlignment.leftDown,
      'RIGHTUP' => ElkFixedAlignment.rightUp,
      'RIGHTDOWN' => ElkFixedAlignment.rightDown,
      'BALANCED' => ElkFixedAlignment.balanced,
      _ => ElkFixedAlignment.none,
    };
    // Full identifiers win when an input supplies more than one alias.
    final raw = _JsonOptions(m);
    Object? option(String key) => raw.resolved[key];
    Object? layeredOption(String key) => option('layered.$key');
    final directionValue = option('direction');
    final hierarchyValue = option('hierarchyHandling');
    final surrounding = option('spacing.portsSurrounding');
    double? surroundingSide(String side) {
      if (surrounding is Map) return asNum(surrounding[side]);
      if (surrounding is String) {
        final match = RegExp(
          '$side\\s*=\\s*([+-]?[0-9]+(?:\\.[0-9]+)?)',
        ).firstMatch(surrounding);
        return asNum(match?[1]);
      }
      return null;
    }

    final algorithm = option('algorithm')?.toString() ?? 'layered';
    final provider = _providerName(algorithm);
    final defaultPadding = _layoutPadding(provider, option);
    final ratio = asNum(option('aspectRatio')) ?? _providerRatio(provider);
    final underlying = option('underlyingLayoutAlgorithm');
    final mrTree =
        provider == 'mrtree' ||
        ((provider == 'sporeOverlap' || provider == 'sporeCompaction') &&
            underlying != null &&
            _providerName(underlying.toString()) == 'mrtree');
    return ElkLayoutOptions(
      algorithm: algorithm,
      rawOptions: raw,
      preserveUnplacedNodeLabels: true,
      padding: option('padding') == null
          ? ElkPadding(
              left: defaultPadding,
              top: defaultPadding,
              right: defaultPadding,
              bottom: defaultPadding,
            )
          : ElkPadding._fromJson(option('padding')),
      direction: directionValue == null || directionValue == 'UNDEFINED'
          ? (root
                ? (!mrTree && ratio >= 1
                      ? ElkDirection.right
                      : ElkDirection.down)
                : null)
          : dir(directionValue),
      spacingBaseValue:
          asNum(
            layeredOption('spacing.baseValue') ?? option('spacing.baseValue'),
          ) ??
          20,
      aspectRatio: asNum(option('aspectRatio')),
      separateConnectedComponents:
          option('separateConnectedComponents') == null ||
          asBool(option('separateConnectedComponents')),
      spacingComponentComponent: asNum(option('spacing.componentComponent')),
      spacingEdgeNodeBetweenLayers: asNum(
        layeredOption('spacing.edgeNodeBetweenLayers'),
      ),
      spacingEdgeEdgeBetweenLayers: asNum(
        layeredOption('spacing.edgeEdgeBetweenLayers'),
      ),
      defaultNodeFlexibility:
          ElkNodeFlexibility.parse(
            layeredOption(
              'nodePlacement.networkSimplex.nodeFlexibility.default',
            ),
          ) ??
          ElkNodeFlexibility.none,
      deflectionDampening:
          asNum(
            layeredOption('nodePlacement.linearSegments.deflectionDampening'),
          ) ??
          0.3,
      nodePlacement:
          ElkNodePlacement.parse(layeredOption('nodePlacement.strategy')) ??
          ElkNodePlacement.brandesKoepf,
      greedySwitchType:
          ElkGreedySwitch.parse(
            layeredOption('crossingMinimization.greedySwitch.type'),
          ) ??
          ElkGreedySwitch.twoSided,
      hierarchicalGreedySwitchType:
          ElkGreedySwitch.parse(
            layeredOption('crossingMinimization.greedySwitchHierarchical.type'),
          ) ??
          ElkGreedySwitch.off,
      greedySwitchThreshold:
          asNum(
            layeredOption(
              'crossingMinimization.greedySwitch.activationThreshold',
            ),
          )?.toInt() ??
          40,
      recomputeNodePlacement: ElkNodePlacement.parse(
        layeredOption(
          'nodePlacement.networkSimplex.nodeFlexibility.recomputeNodePlacement',
        ),
      ),
      fixedAlignment: align(layeredOption('nodePlacement.bk.fixedAlignment')),
      hierarchyHandling: hierarchyValue == null
          ? (root ? ElkHierarchyHandling.separateChildren : null)
          : switch ('$hierarchyValue'.toUpperCase()) {
              'INHERIT' =>
                root
                    ? ElkHierarchyHandling.separateChildren
                    : ElkHierarchyHandling.inherit,
              'SEPARATE_CHILDREN' => ElkHierarchyHandling.separateChildren,
              _ => ElkHierarchyHandling.includeChildren,
            },
      mergeEdges: asBool(layeredOption('mergeEdges')),
      cycleBreaking: switch ('${layeredOption('cycleBreaking.strategy')}'
          .toUpperCase()) {
        'DEPTH_FIRST' => ElkCycleBreaking.depthFirst,
        'INTERACTIVE' => ElkCycleBreaking.interactive,
        'MODEL_ORDER' => ElkCycleBreaking.modelOrder,
        'GREEDY_MODEL_ORDER' => ElkCycleBreaking.greedyModelOrder,
        'BFS_NODE_ORDER' => ElkCycleBreaking.bfsNodeOrder,
        'DFS_NODE_ORDER' => ElkCycleBreaking.dfsNodeOrder,
        'SCC_CONNECTIVITY' => ElkCycleBreaking.sccConnectivity,
        'SCC_NODE_TYPE' => ElkCycleBreaking.sccNodeType,
        _ => ElkCycleBreaking.greedy,
      },
      considerModelOrder:
          switch ('${layeredOption('considerModelOrder.strategy')}'
              .toUpperCase()) {
            'NODES_AND_EDGES' => ElkConsiderModelOrder.nodesAndEdges,
            'PREFER_EDGES' => ElkConsiderModelOrder.preferEdges,
            'PREFER_NODES' => ElkConsiderModelOrder.preferNodes,
            _ => ElkConsiderModelOrder.none,
          },
      forceNodeModelOrder: asBool(
        layeredOption('crossingMinimization.forceNodeModelOrder'),
      ),
      nodeLabelPadding: option('nodeLabels.padding') == null
          ? const ElkPadding(top: 5, bottom: 5, left: 5, right: 5)
          : ElkPadding._fromJson(option('nodeLabels.padding')),
      spacingLabelLabel: asNum(option('spacing.labelLabel')) ?? 0,
      spacingEdgeLabel: asNum(option('spacing.edgeLabel')),
      spacingNodeLabel: asNum(
        option('spacing.labelNode') ?? option('spacing.nodeLabel'),
      ),
      spacingPortLabel: asNum(
        option('spacing.labelPortHorizontal') ??
            option('spacing.labelPortVertical') ??
            option('spacing.portLabel'),
      ),
      spacingPortsSurroundingTop:
          surroundingSide('top') ??
          asNum(option('spacing.portsSurrounding.top')) ??
          0,
      spacingPortsSurroundingBottom:
          surroundingSide('bottom') ??
          asNum(option('spacing.portsSurrounding.bottom')) ??
          0,
      spacingNodeSelfLoop: asNum(option('spacing.nodeSelfLoop')),
      spacingNodeNode: asNum(option('spacing.nodeNode')),
      spacingEdgeNode: asNum(option('spacing.edgeNode')),
      spacingNodeNodeBetweenLayers: asNum(
        layeredOption('spacing.nodeNodeBetweenLayers') ??
            option('spacing.nodeNodeBetweenLayers'),
      ),
      spacingEdgeEdge: asNum(option('spacing.edgeEdge')),
      centerEdgeLabelPlacement:
          ElkCenterEdgeLabelPlacement.parse(
            layeredOption('edgeLabels.centerLabelPlacementStrategy'),
          ) ??
          ElkCenterEdgeLabelPlacement.medianLayer,
      edgeLabelSideSelection:
          ElkEdgeLabelSideSelection.parse(
            layeredOption('edgeLabels.sideSelection'),
          ) ??
          ElkEdgeLabelSideSelection.smartDown,
      improveStraightness:
          '${layeredOption('nodePlacement.bk.edgeStraightening')}'
              .toUpperCase() !=
          'NONE',
    );
  }

  /// A copy with the given fields replaced. A null argument keeps the
  /// current value, so `copyWith` cannot clear a nullable field.
  ElkLayoutOptions copyWith({
    String? algorithm,
    Map<String, dynamic>? rawOptions,
    ElkPadding? padding,
    ElkDirection? direction,
    double? spacingBaseValue,
    double? aspectRatio,
    bool? separateConnectedComponents,
    double? spacingComponentComponent,
    double? spacingEdgeNodeBetweenLayers,
    double? spacingEdgeEdgeBetweenLayers,
    ElkGreedySwitch? greedySwitchType,
    ElkGreedySwitch? hierarchicalGreedySwitchType,
    int? greedySwitchThreshold,
    ElkNodePlacement? recomputeNodePlacement,
    ElkNodeFlexibility? defaultNodeFlexibility,
    double? deflectionDampening,
    ElkNodePlacement? nodePlacement,
    ElkFixedAlignment? fixedAlignment,
    ElkHierarchyHandling? hierarchyHandling,
    bool? mergeEdges,
    ElkConsiderModelOrder? considerModelOrder,
    bool? forceNodeModelOrder,
    ElkCycleBreaking? cycleBreaking,
    double? spacingLabelLabel,
    double? spacingEdgeLabel,
    double? spacingNodeLabel,
    ElkPadding? nodeLabelPadding,
    double? spacingPortLabel,
    double? spacingPortsSurroundingTop,
    double? spacingPortsSurroundingBottom,
    double? spacingNodeSelfLoop,
    double? spacingNodeNode,
    double? spacingEdgeNode,
    double? spacingNodeNodeBetweenLayers,
    double? spacingEdgeEdge,
    bool? improveStraightness,
    ElkCenterEdgeLabelPlacement? centerEdgeLabelPlacement,
    ElkEdgeLabelSideSelection? edgeLabelSideSelection,
  }) {
    return ElkLayoutOptions(
      algorithm: algorithm ?? this.algorithm,
      rawOptions: rawOptions ?? this.rawOptions,
      preserveUnplacedNodeLabels: preserveUnplacedNodeLabels,
      padding: padding ?? this.padding,
      direction: direction ?? this.direction,
      spacingBaseValue: spacingBaseValue ?? this.spacingBaseValue,
      aspectRatio: aspectRatio ?? _aspectRatio,
      separateConnectedComponents:
          separateConnectedComponents ?? _separateConnectedComponents,
      spacingComponentComponent:
          spacingComponentComponent ?? this.spacingComponentComponent,
      spacingEdgeNodeBetweenLayers:
          spacingEdgeNodeBetweenLayers ?? this.spacingEdgeNodeBetweenLayers,
      spacingEdgeEdgeBetweenLayers:
          spacingEdgeEdgeBetweenLayers ?? this.spacingEdgeEdgeBetweenLayers,
      greedySwitchType: greedySwitchType ?? this.greedySwitchType,
      hierarchicalGreedySwitchType:
          hierarchicalGreedySwitchType ?? this.hierarchicalGreedySwitchType,
      greedySwitchThreshold:
          greedySwitchThreshold ?? this.greedySwitchThreshold,
      recomputeNodePlacement:
          recomputeNodePlacement ?? this.recomputeNodePlacement,
      defaultNodeFlexibility:
          defaultNodeFlexibility ?? this.defaultNodeFlexibility,
      deflectionDampening: deflectionDampening ?? this.deflectionDampening,
      nodePlacement: nodePlacement ?? this.nodePlacement,
      fixedAlignment: fixedAlignment ?? this.fixedAlignment,
      hierarchyHandling: hierarchyHandling ?? this.hierarchyHandling,
      mergeEdges: mergeEdges ?? this.mergeEdges,
      considerModelOrder: considerModelOrder ?? this.considerModelOrder,
      forceNodeModelOrder: forceNodeModelOrder ?? this.forceNodeModelOrder,
      cycleBreaking: cycleBreaking ?? this.cycleBreaking,
      spacingLabelLabel: spacingLabelLabel ?? this.spacingLabelLabel,
      spacingEdgeLabel: spacingEdgeLabel ?? this.spacingEdgeLabel,
      spacingNodeLabel: spacingNodeLabel ?? this.spacingNodeLabel,
      nodeLabelPadding: nodeLabelPadding ?? this.nodeLabelPadding,
      spacingPortLabel: spacingPortLabel ?? this.spacingPortLabel,
      spacingPortsSurroundingTop:
          spacingPortsSurroundingTop ?? this.spacingPortsSurroundingTop,
      spacingPortsSurroundingBottom:
          spacingPortsSurroundingBottom ?? this.spacingPortsSurroundingBottom,
      spacingNodeSelfLoop: spacingNodeSelfLoop ?? this.spacingNodeSelfLoop,
      spacingNodeNode: spacingNodeNode ?? this.spacingNodeNode,
      spacingEdgeNode: spacingEdgeNode ?? this.spacingEdgeNode,
      spacingNodeNodeBetweenLayers:
          spacingNodeNodeBetweenLayers ?? this.spacingNodeNodeBetweenLayers,
      spacingEdgeEdge: spacingEdgeEdge ?? this.spacingEdgeEdge,
      improveStraightness: improveStraightness ?? this.improveStraightness,
      centerEdgeLabelPlacement:
          centerEdgeLabelPlacement ?? this.centerEdgeLabelPlacement,
      edgeLabelSideSelection:
          edgeLabelSideSelection ?? this.edgeLabelSideSelection,
    );
  }
}

/// Layer that the center label of a long edge goes to
/// (`elk.layered.edgeLabels.centerLabelPlacementStrategy`).
enum ElkCenterEdgeLabelPlacement {
  medianLayer,
  tailLayer,
  headLayer,
  spaceEfficientLayer,
  widestLayer,
  centerLayer;

  static ElkCenterEdgeLabelPlacement? parse(Object? value) =>
      switch (value?.toString().toUpperCase()) {
        'MEDIAN_LAYER' => medianLayer,
        'TAIL_LAYER' => tailLayer,
        'HEAD_LAYER' => headLayer,
        'SPACE_EFFICIENT_LAYER' => spaceEfficientLayer,
        'WIDEST_LAYER' => widestLayer,
        'CENTER_LAYER' => centerLayer,
        _ => null,
      };
}

/// Side of the edge that edge labels go to
/// (`elk.layered.edgeLabels.sideSelection`).
enum ElkEdgeLabelSideSelection {
  alwaysUp,
  alwaysDown,
  directionUp,
  directionDown,
  smartUp,
  smartDown;

  static ElkEdgeLabelSideSelection? parse(Object? value) =>
      switch (value?.toString().toUpperCase()) {
        'ALWAYS_UP' => alwaysUp,
        'ALWAYS_DOWN' => alwaysDown,
        'DIRECTION_UP' => directionUp,
        'DIRECTION_DOWN' => directionDown,
        'SMART_UP' => smartUp,
        'SMART_DOWN' => smartDown,
        _ => null,
      };
}

String _providerName(String algorithm) {
  const full = 'org.eclipse.elk.', short = 'elk.';
  if (algorithm.startsWith(full)) return algorithm.substring(full.length);
  if (algorithm.startsWith(short)) return algorithm.substring(short.length);
  return algorithm;
}

double _providerRatio(String id) => switch (id) {
  'box' || 'rectpacking' => 1.3,
  'disco' => 1.0,
  'force' || 'stress' => 1.600000023841858,
  _ => 1.6,
};

double _layoutPadding(String provider, Object? Function(String) option) {
  final underlying = switch (provider) {
    'sporeOverlap' || 'sporeCompaction' => option('underlyingLayoutAlgorithm'),
    'disco' => option('disco.componentCompaction.componentLayoutAlgorithm'),
    _ => null,
  };
  final paddingProvider = underlying == null
      ? provider
      : _providerName(underlying.toString());
  // Layered and DisCo leave the SPOrE container's original inset in place.
  return switch ((provider, paddingProvider)) {
    ('sporeOverlap' || 'sporeCompaction', 'layered' || 'disco') => 8.0,
    _ => _providerPadding(
      paddingProvider,
      fallback: _providerPadding(provider),
    ),
  };
}

double _providerPadding(String id, {double fallback = 12}) => switch (id) {
  'force' || 'stress' => 50.0,
  'mrtree' => 20.0,
  'sporeOverlap' || 'sporeCompaction' => 8.0,
  'box' || 'random' || 'fixed' || 'rectpacking' => 15.0,
  'layered' || 'disco' || 'vertiflex' || 'radial' || 'topdownpacking' => 12.0,
  _ => fallback,
};
