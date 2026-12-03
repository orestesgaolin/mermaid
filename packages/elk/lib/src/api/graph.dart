/// The input graph model, mirroring the elkjs graph JSON. A graph is a root
/// node with `children` (which may themselves contain children — that nesting
/// is what makes a node *compound*/a cluster) and `edges` between them.
library;

import 'options.dart';
import 'input_geometry.dart';
import 'result.dart' show ElkEdgeSection, ElkPoint;

/// Position of an edge label along its directed route.
enum ElkEdgeLabelPlacement { center, head, tail }

/// Measured label content. Edge placement follows elkjs label options.
class ElkLabel {
  const ElkLabel({
    this.noLayout = false,
    this.nodeLabelPlacement,
    this.text = '',
    this.width = 0,
    this.height = 0,
    this.placement = ElkEdgeLabelPlacement.center,
    this.inline = false,
    this.centerPlacement,
    this.preservedPosition,
    this.fixedPosition,
    this.x = 0,
    this.y = 0,
  });

  final bool noLayout;

  factory ElkLabel.fromJson(Map<String, dynamic> m, {bool edgeLabel = false}) {
    final options = (m['layoutOptions'] as Map?) ?? const {};
    Object? option(String key) =>
        options['org.eclipse.elk.$key'] ?? options['elk.$key'] ?? options[key];

    return ElkLabel(
      noLayout: _option(m, 'noLayout').toString() == 'true',
      nodeLabelPlacement: option('nodeLabels.placement')?.toString(),
      x: (m['x'] as num?)?.toDouble() ?? 0,
      y: (m['y'] as num?)?.toDouble() ?? 0,
      fixedPosition: inputPoints(option('position')).firstOrNull,
      preservedPosition:
          edgeLabel &&
              ((m['text'] ?? '').toString().isEmpty ||
                  option('noLayout').toString().toLowerCase() == 'true')
          ? (
              (m['x'] as num?)?.toDouble() ?? 0,
              (m['y'] as num?)?.toDouble() ?? 0,
            )
          : null,
      text: (m['text'] ?? '').toString(),
      width: (m['width'] as num?)?.toDouble() ?? 0,
      height: (m['height'] as num?)?.toDouble() ?? 0,
      centerPlacement: ElkCenterEdgeLabelPlacement.parse(
        option("layered.edgeLabels.centerLabelPlacementStrategy"),
      ),
      inline: '${option('edgeLabels.inline')}'.toLowerCase() == 'true',
      placement: switch ('${option('edgeLabels.placement')}'.toUpperCase()) {
        'HEAD' => ElkEdgeLabelPlacement.head,
        'TAIL' => ElkEdgeLabelPlacement.tail,
        _ => ElkEdgeLabelPlacement.center,
      },
    );
  }

  /// Rectangle origin retained by ELK for JSON edge labels excluded from layout.
  final (double, double)? preservedPosition;

  /// Optional position supplied by `elk.position` for the fixed provider.
  final ElkPoint? fixedPosition;

  /// Input coordinates relative to the owning shape.
  final double x, y;
  final String? nodeLabelPlacement;
  final String text;
  final double width;
  final double height;
  final ElkEdgeLabelPlacement placement;
  final bool inline;
  final ElkCenterEdgeLabelPlacement? centerPlacement;
}

/// Which border of its node a port sits on. When null, the engine infers it
/// from the flow direction and whether the port is used as an edge source
/// (outgoing side) or target (incoming side).
enum ElkPortSide { north, south, east, west }

/// An explicit edge attachment point on a node's border. Edges whose
/// `sources`/`targets` name a port id attach exactly at that port (distributed
/// along the [side], ordered to reduce crossings). When a node declares no
/// ports, edges attach to computed node sides instead.
class ElkPort {
  const ElkPort({
    this.noLayout = false,
    required this.id,
    this.side,
    this.anchor,
    this.crossingGroupId = 0,
    double? borderOffset,
    this.fixedPosition,
    this.x = 0,
    this.y = 0,
    this.index,
    this.width = 0,
    this.height = 0,
    this.labels = const [],
  }) : explicitBorderOffset = borderOffset;

  final bool noLayout;

  factory ElkPort.fromJson(Map<String, dynamic> m) {
    ElkPortSide? side;
    final s = _option(m, 'port.side') ?? m['side'];
    if (s != null) {
      side = switch ('$s'.toUpperCase()) {
        'NORTH' => ElkPortSide.north,
        'SOUTH' => ElkPortSide.south,
        'EAST' => ElkPortSide.east,
        'WEST' => ElkPortSide.west,
        _ => null,
      };
    }
    return ElkPort(
      noLayout: _option(m, 'noLayout').toString() == 'true',
      id: m['id'].toString(),
      side: side,
      crossingGroupId: _crossingGroupId(m),
      anchor: inputPoints(_option(m, 'port.anchor')).firstOrNull,
      borderOffset: double.tryParse('${_option(m, "port.borderOffset")}'),
      fixedPosition: inputPoints(_option(m, "position")).firstOrNull,
      x: (m['x'] as num?)?.toDouble() ?? 0,
      y: (m['y'] as num?)?.toDouble() ?? 0,
      index: int.tryParse('${_option(m, 'port.index')}'),
      width: (m['width'] as num?)?.toDouble() ?? 0,
      height: (m['height'] as num?)?.toDouble() ?? 0,
      labels: [
        for (final l in (m['labels'] as List? ?? const []))
          if (l is Map) ElkLabel.fromJson(l.cast<String, dynamic>()),
      ],
    );
  }

  final String id;
  final ElkPortSide? side;

  /// Edge connection point relative to the port rectangle.
  final ElkPoint? anchor;
  final int crossingGroupId;
  final double? explicitBorderOffset;
  double get borderOffset => explicitBorderOffset ?? 0;

  /// Optional position supplied by `elk.position` for the fixed provider.
  final ElkPoint? fixedPosition;
  final double x, y;
  final int? index;
  final double width;
  final double height;
  final List<ElkLabel> labels;
}

enum ElkNodeLabelPlacement {
  topLeft,
  topCenter,
  center,
  bottomCenter,
  outsideTopLeft,
}

enum ElkSelfLoopOrdering { stacked, reverseStacked, sequenced }

enum ElkSelfLoopDistribution { north, northSouth, equally }

enum ElkPortConstraints { free, fixedSide, fixedOrder, fixedRatio, fixedPos }

int _crossingGroupId(Map<String, dynamic> m) =>
    int.tryParse(
      '${_option(m, 'layered.considerModelOrder.groupModelOrder.crossingMinimizationId')}',
    ) ??
    0;

Object? _option(Map<String, dynamic> m, String key) {
  final opts = m['layoutOptions'] as Map?;
  return opts?['org.eclipse.elk.$key'] ?? opts?['elk.$key'] ?? opts?[key];
}

ElkLayoutOptions? _jsonOptions(
  Map<String, dynamic> element, {
  required bool root,
}) {
  final values = (element['layoutOptions'] as Map?)?.cast<String, dynamic>();
  final individual = (element['individualSpacings'] as Map?)
      ?.cast<String, dynamic>();
  if (!root && values == null && individual == null) return null;
  final raw = {...?values, 'org.eclipse.elk.spacing.individual': ?individual};
  // Java exposes these as List<Integer> properties. Its public graph JSON
  // importer cannot deserialize them. Typed callers can set the properties
  // directly on ElkLayoutOptions, as they can in Java.
  for (final key in raw.keys) {
    final id = key.replaceFirst(RegExp(r'^(org\.eclipse\.)?elk\.'), '');
    if (const {
      'layered.wrapping.cutting.cuts',
      'layered.wrapping.validify.forbiddenIndices',
      'layered.considerModelOrder.groupModelOrder.cmEnforcedGroupOrders',
    }.contains(id)) {
      throw FormatException('ELK JSON cannot deserialize $key');
    }
  }
  return ElkLayoutOptions.fromElkJson(raw, root: root);
}

/// A node. A leaf node carries [width]/[height]; a node with [children] is a
/// compound node (cluster) whose size is computed by the layout.
class ElkNode {
  const ElkNode({
    required this.id,
    this.x,
    this.y,
    this.width = 0,
    this.height = 0,
    this.children = const [],
    this.edges = const [],
    this.labels = const [],
    this.ports = const [],
    this.layoutOptions,
    this.fixedSize = true,
    this.sizeForLabels = false,
    this.sizeForPorts = false,
    this.sizeForPortLabels = false,
    this.preserveMinimumSize = true,
    this.priority = 0,
    this.stressFixed = false,
    this.nodeFlexibility,
    this.portConstraints,
    this.selfLoopOrdering = ElkSelfLoopOrdering.stacked,
    this.selfLoopDistribution = ElkSelfLoopDistribution.north,
    this.labelPlacement,
    this.inLayerSuccessors = const [],
    this.barycenterAssociates = const [],
  });

  factory ElkNode.fromJson(Map<String, dynamic> m) {
    final (
      sizeForLabels,
      sizeForPorts,
      preserveMinimumSize,
      sizeForPortLabels,
    ) = _sizeConstraints(
      m,
    );
    double num0(Object? v) => v is num ? v.toDouble() : 0;
    return ElkNode(
      id: m['id'].toString(),
      x: (m['x'] as num?)?.toDouble(),
      y: (m['y'] as num?)?.toDouble(),
      layoutOptions: _jsonOptions(m, root: false),
      labelPlacement: switch ('${_option(m, 'nodeLabels.placement') ?? ''}') {
        final value
            when value.contains('OUTSIDE') &&
                value.contains('V_TOP') &&
                value.contains('H_LEFT') =>
          ElkNodeLabelPlacement.outsideTopLeft,
        final value when value.contains('V_CENTER') =>
          ElkNodeLabelPlacement.center,
        final value when value.contains('V_BOTTOM') =>
          ElkNodeLabelPlacement.bottomCenter,
        final value when value.contains('H_CENTER') =>
          ElkNodeLabelPlacement.topCenter,
        _ => null,
      },
      stressFixed: '${_option(m, 'stress.fixed')}' == 'true',
      priority: int.tryParse('${_option(m, 'priority')}') ?? 0,
      nodeFlexibility: ElkNodeFlexibility.parse(
        _option(m, 'layered.nodePlacement.networkSimplex.nodeFlexibility'),
      ),
      selfLoopOrdering:
          switch ('${_option(m, 'layered.edgeRouting.selfLoopOrdering')}'
              .toUpperCase()) {
            'REVERSE_STACKED' => ElkSelfLoopOrdering.reverseStacked,
            'SEQUENCED' => ElkSelfLoopOrdering.sequenced,
            _ => ElkSelfLoopOrdering.stacked,
          },
      selfLoopDistribution:
          switch ('${_option(m, 'layered.edgeRouting.selfLoopDistribution')}'
              .toUpperCase()) {
            'NORTH_SOUTH' => ElkSelfLoopDistribution.northSouth,
            'EQUALLY' => ElkSelfLoopDistribution.equally,
            _ => ElkSelfLoopDistribution.north,
          },
      portConstraints: switch ('${_option(m, 'portConstraints')}'
          .toUpperCase()) {
        'FIXED_SIDE' => ElkPortConstraints.fixedSide,
        'FIXED_ORDER' => ElkPortConstraints.fixedOrder,
        'FIXED_RATIO' => ElkPortConstraints.fixedRatio,
        'FIXED_POS' => ElkPortConstraints.fixedPos,
        _ => ElkPortConstraints.free,
      },
      width: num0(m['width']),
      height: num0(m['height']),
      children: _nodeList(m['children']),
      edges: _edgeList(m['edges']),
      labels: [
        if (m['labels'] is List)
          for (final l in m['labels'] as List)
            if (l is Map) ElkLabel.fromJson(l.cast<String, dynamic>()),
      ],
      ports: [
        if (m['ports'] is List)
          for (final p in m['ports'] as List)
            if (p is Map) ElkPort.fromJson(p.cast<String, dynamic>()),
      ],
      fixedSize: !sizeForLabels && !sizeForPorts,
      sizeForLabels: sizeForLabels,
      sizeForPorts: sizeForPorts,
      sizeForPortLabels: sizeForPortLabels,
      preserveMinimumSize: preserveMinimumSize,
    );
  }

  final String id;

  /// Optional position from a previous layout. The interactive cycle-breaking
  /// strategy uses this drawing order before computing the new layout.
  final double? x;
  final double? y;
  final double width;
  final double height;
  final List<ElkNode> children;

  /// Edges whose scope is this node (elkjs allows edges nested in a node).
  /// Most callers put all edges on the root [ElkGraph.edges] instead.
  final List<ElkEdge> edges;

  final List<ElkLabel> labels;
  final List<ElkPort> ports;

  /// Per-node option overrides (e.g. a subgraph with its own [ElkDirection]).
  final ElkLayoutOptions? layoutOptions;

  /// Keeps the declared width and height unchanged. Set false to enable
  /// content-derived sizing; [sizeForLabels] and [sizeForPorts] select inputs.
  final bool fixedSize;

  /// Includes node-label bounds when computing a non-fixed node's size.
  final bool sizeForLabels;

  /// Includes each side's port group when computing a non-fixed node's size.
  final bool sizeForPorts;

  /// Include boundary port labels when sizing a compound graph's routing area.
  final bool sizeForPortLabels;

  /// Treats the declared width and height as minima during content sizing.
  final bool preserveMinimumSize;
  final int priority;

  /// Keeps the node fixed during interactive stress minimization.
  final bool stressFixed;
  final ElkNodeFlexibility? nodeFlexibility;
  final ElkPortConstraints? portConstraints;
  final ElkSelfLoopOrdering selfLoopOrdering;
  final ElkSelfLoopDistribution selfLoopDistribution;
  final ElkNodeLabelPlacement? labelPlacement;

  /// Node IDs that must follow this node in the same layer. This is a Dart API
  /// reference and is not parsed from ELK JSON layout options.
  final List<String> inLayerSuccessors;

  /// Same-layer node IDs whose edge weights contribute to this node's
  /// barycenter. This is a Dart API reference, not an ELK JSON option.
  final List<String> barycenterAssociates;

  bool get isCompound => children.isNotEmpty;
}

(bool, bool, bool, bool) _sizeConstraints(Map<String, dynamic> node) {
  final value = '${_option(node, 'nodeSize.constraints') ?? ''}'.toUpperCase();
  return (
    value.contains('NODE_LABELS'),
    value.contains('PORTS'),
    value.contains('MINIMUM_SIZE'),
    value.contains('PORT_LABELS'),
  );
}

/// A directed edge from each id in [sources] to each id in [targets]. For
/// simple graphs both lists hold a single id (mirroring elkjs, which models
/// hyperedges as multi-source/target).
class ElkEdge {
  const ElkEdge({
    this.noLayout = false,
    required this.id,
    required this.sources,
    required this.targets,
    this.labels = const [],
    this.thickness = 1,
    this.sections = const [],
    this.desiredEdgeLength,
    this.repulsivePower = 0,
    this.labelSpacing = 5,
    this.forcePriority = 1,
    this.crossingGroupId = 0,
    this.fixedBendPoints = const [],
  });

  final bool noLayout;

  factory ElkEdge.fromJson(Map<String, dynamic> m) {
    final sections = m['sections'] as List? ?? const [];
    final sources = m['sources'] as List? ?? const [];
    final targets = m['targets'] as List? ?? const [];
    // The JSON importer connects an existing unbound section automatically
    // when it is the only section of a binary edge.
    final sole = sections.length == 1 ? sections.single : null;
    final inferShapes =
        sole is Map &&
        sole['incomingShape'] == null &&
        sole['outgoingShape'] == null &&
        sources.length == 1 &&
        targets.length == 1;
    return ElkEdge(
      noLayout: _option(m, 'noLayout').toString() == 'true',
      id: (m['id'] ?? '').toString(),
      sources: [for (final s in sources) '$s'],
      targets: [for (final t in targets) '$t'],
      sections: [
        for (final section in sections)
          if (section is Map)
            ElkEdgeSection(
              id: section['id']?.toString(),
              incomingShape: inferShapes
                  ? sources.single.toString()
                  : section['incomingShape']?.toString(),
              outgoingShape: inferShapes
                  ? targets.single.toString()
                  : section['outgoingShape']?.toString(),
              startPoint: _point(section['startPoint']),
              endPoint: _point(section['endPoint']),
              bendPoints: [
                for (final point
                    in (section['bendPoints'] as List? ?? const []))
                  _point(point),
              ],
            ),
      ],
      labelSpacing: double.tryParse('${_option(m, 'spacing.edgeLabel')}') ?? 5,
      crossingGroupId: _crossingGroupId(m),
      forcePriority: int.tryParse('${_option(m, 'priority')}') ?? 1,
      fixedBendPoints: inputPoints(_option(m, 'bendPoints')),
      repulsivePower:
          int.tryParse('${_option(m, 'force.repulsivePower')}') ?? 0,
      desiredEdgeLength: double.tryParse(
        '${_option(m, 'stress.desiredEdgeLength')}',
      ),
      thickness: double.tryParse('${_option(m, 'edge.thickness')}') ?? 1,
      labels: [
        if (m['labels'] is List)
          for (final l in m['labels'] as List)
            if (l is Map)
              ElkLabel.fromJson(l.cast<String, dynamic>(), edgeLabel: true),
      ],
    );
  }

  final String id;
  final List<String> sources;
  final List<String> targets;
  final List<ElkLabel> labels;
  final double thickness;

  /// Existing routed sections for fixed layout or component compaction.
  final List<ElkEdgeSection> sections;

  /// Edge-specific ideal distance for stress minimization.
  final double? desiredEdgeLength;

  /// Number of repulsive bend particles for force layout.
  final int repulsivePower;
  final double labelSpacing;
  final int forcePriority;
  final int crossingGroupId;

  /// Fixed vector chain, including the first and last attachment points.
  final List<ElkPoint> fixedBendPoints;

  static ElkPoint _point(Object? value) {
    if (value is! Map) throw FormatException('Expected an ELK section point');
    return ElkPoint(
      (value['x'] as num).toDouble(),
      (value['y'] as num).toDouble(),
    );
  }

  String get source => sources.first;
  String get target => targets.first;
}

/// The root of an input graph.
class ElkGraph {
  const ElkGraph({
    this.id = 'root',
    this.allowMixedHierarchyDirections = true,
    this.expandLayeredHyperedges = true,
    this.width = 0,
    this.height = 0,
    this.layoutOptions = const ElkLayoutOptions(),
    this.labels = const [],
    this.ports = const [],
    this.children = const [],
    this.edges = const [],
  });

  /// Parses an elkjs-style graph JSON object (the shape elkjs accepts and
  /// returns): `{id, layoutOptions, children: [...], edges: [...]}`.
  factory ElkGraph.fromJson(Map<String, dynamic> m) {
    return ElkGraph(
      id: (m['id'] ?? 'root').toString(),
      allowMixedHierarchyDirections: false,
      expandLayeredHyperedges: false,
      width: (m["width"] as num?)?.toDouble() ?? 0,
      height: (m["height"] as num?)?.toDouble() ?? 0,
      layoutOptions: _jsonOptions(m, root: true)!,
      labels: [
        for (final l in m['labels'] as List? ?? const []) ElkLabel.fromJson(l),
      ],
      ports: [
        for (final p in m['ports'] as List? ?? const []) ElkPort.fromJson(p),
      ],
      children: _nodeList(m['children']),
      edges: _edgeList(m['edges']),
    );
  }

  /// Allow included child graphs to override the enclosing layout direction.
  /// ELK JSON uses a single direction for each included hierarchy.
  final bool allowMixedHierarchyDirections;

  /// Expand multi-endpoint edges into branches in native layered layouts.
  /// The stock ELK JSON profile rejects these edges.
  final bool expandLayeredHyperedges;

  /// Initial graph size, used by fixed and position-dependent providers.
  final double width, height;
  final String id;
  final ElkLayoutOptions layoutOptions;
  final List<ElkLabel> labels;
  final List<ElkPort> ports;
  final List<ElkNode> children;
  final List<ElkEdge> edges;
}

List<ElkNode> _nodeList(Object? v) => [
  if (v is List)
    for (final n in v)
      if (n is Map) ElkNode.fromJson(n.cast<String, dynamic>()),
];

List<ElkEdge> _edgeList(Object? v) => [
  if (v is List)
    for (final e in v)
      if (e is Map) ElkEdge.fromJson(e.cast<String, dynamic>()),
];
