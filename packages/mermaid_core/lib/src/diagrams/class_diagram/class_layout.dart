/// Class diagram layout: dagre-positioned UML compartment boxes with
/// relation markers, ported (simplified) from upstream
/// classRenderer-v3-unified + rendering-elements/shapes/classBox.
library;

import 'dart:math' as math;

import 'package:elk/elk.dart' as elk;

import '../../color.dart';
import '../../config_values.dart';
import '../../directives.dart';
import '../../edge_geometry.dart';
import '../../geometry.dart';
import '../../ir/scene.dart';
import '../../ir/scene_utils.dart';
import '../../line_jumps.dart';
import '../../text/markdown_label.dart';
import '../../text/text_measurer.dart';
import '../../text/text_style.dart';
import '../../theme/neo.dart';
import '../../theme/theme.dart';
import '../../vendor/dagre/dart_dagre.dart' as dagre;
import '../flowchart/elk_adapter.dart';
import '../flowchart/flow_model.dart' show FlowDirection;
import 'class_model.dart';

const double _memberGap = 4;

/// Interface node padding and wrap width (upstream `rect` shape with the
/// default label padding, `max-width: 120px`).
const double _interfacePaddingX = 16;
const double _interfacePaddingY = 12;
const double _interfaceMaxWidth = 120;

/// One end of a relation.
enum _Side { from, to }

const double _markerSize = 14;

/// Layout values resolved from `config.class`.
class ClassConfig {
  const ClassConfig({
    this.padding = 12,
    double? nodeSpacing,
    double? rankSpacing,
    this.diagramPadding = 8,
    this.hideEmptyMembersBox = false,
    this.hierarchicalNamespaces = true,
    this.titleTopMargin = 25,
  }) : nodeSpacing = nodeSpacing ?? 50,
       rankSpacing = rankSpacing ?? 50,
       _nodeSpacingOverride = nodeSpacing,
       _rankSpacingOverride = rankSpacing;

  final double padding;
  final double nodeSpacing;
  final double rankSpacing;
  final double diagramPadding;
  final bool hideEmptyMembersBox;
  final bool hierarchicalNamespaces;
  final double titleTopMargin;

  /// The spacings the source sets. ELK keeps its own spacing unless the
  /// source asks for one.
  final double? _nodeSpacingOverride;
  final double? _rankSpacingOverride;

  factory ClassConfig.fromSource(String source) {
    final values = resolveDiagramConfig(source, 'class');
    return ClassConfig(
      // The unified class-box renderer uses 12 px by default in this port.
      padding: nonNegativeDouble(values, 'padding', 12),
      nodeSpacing: nonNegativeDoubleOrNull(values, 'nodeSpacing'),
      rankSpacing: nonNegativeDoubleOrNull(values, 'rankSpacing'),
      diagramPadding: nonNegativeDouble(values, 'diagramPadding', 8),
      hideEmptyMembersBox: boolValue(values, 'hideEmptyMembersBox', false),
      hierarchicalNamespaces: boolValue(values, 'hierarchicalNamespaces', true),
      titleTopMargin: nonNegativeDouble(values, 'titleTopMargin', 25),
    );
  }
}

/// Upstream `styles.js` forces `g.classGroup text { font-size: 10px }`,
/// overriding the theme font size for every class box, member and title.
const double _classFontSize = 10;

/// Upstream `svgDraw.js` draws cardinality labels at `font-size: 6`.
const double _cardinalityFontSize = 6;

RenderScene layoutClassDiagram(
  ClassDiagram diagram, {
  required TextMeasurer measurer,
  required MermaidTheme theme,
  ClassConfig config = const ClassConfig(),
  String engine = 'dagre',
  elk.ElkLayoutOptions? elkOptions,
  bool straightenElkEdges = true,
  bool orientFeedbackEdges = true,
  LineHops lineHops = LineHops.arc,
}) {
  return _ClassLayout(
    diagram,
    measurer,
    theme,
    config,
    engine: engine,
    elkOptions: elkOptions,
    straightenElkEdges: straightenElkEdges,
    orientFeedbackEdges: orientFeedbackEdges,
    lineHops: lineHops,
  ).run();
}

class _Box {
  _Box(
    this.node,
    this.width,
    this.height,
    this.lines, {
    this.colorIndex = 0,
    this.dividers = const [],
  });

  final ClassNode node;
  final double width;
  final double height;
  final List<_BoxLine> lines;

  /// Palette slot of the class (its declaration order, upstream
  /// `classDb.ts` `colorIndex`).
  final int colorIndex;

  /// Divider offsets from the box top in the `neo` look, where they do not
  /// follow the member lines (upstream `classBox.ts`).
  final List<double> dividers;
  Point center = Point.zero;

  Rect rectAt(Point c) => Rect.fromCenter(c, width, height);
}

class _BoxLine {
  _BoxLine(
    this.text,
    this.style,
    this.size,
    this.dy, {
    this.centered = false,
    this.separatorAbove = false,
    this.underline = false,
    this.label,
  });

  final String text;
  final SceneTextStyle style;
  final Size size;

  /// Offset from box top to the line's top.
  final double dy;
  final bool centered;
  final bool separatorAbove;
  final bool underline;

  /// Set when the line is an HTML label (the class title), which paints
  /// bold and italic runs. Members and methods show their tags as text.
  final LabelText? label;
}

class _ClassLayout {
  _ClassLayout(
    this.diagram,
    this.measurer,
    this.theme,
    this.config, {
    required this.engine,
    required this.elkOptions,
    required this.straightenElkEdges,
    required this.orientFeedbackEdges,
    required this.lineHops,
  }) : baseStyle = theme.look == MermaidLook.neo
           // mermaid.js 12 renders HTML labels at the theme font size.
           ? themeTextStyle(theme)
           : SceneTextStyle(
               fontFamily: theme.fontFamily,
               fontSize: _classFontSize,
             );

  final ClassDiagram diagram;
  final TextMeasurer measurer;
  final MermaidTheme theme;
  final ClassConfig config;
  final SceneTextStyle baseStyle;

  /// `elk` lays the diagram out with ELK (mermaid.js 12 `layout: elk`):
  /// orthogonal routes, ports spread along the box sides. Any other value
  /// uses dagre.
  final String engine;
  final elk.ElkLayoutOptions? elkOptions;
  final bool straightenElkEdges;
  final bool orientFeedbackEdges;
  final LineHops lineHops;

  bool get _useElk => engine == 'elk';

  /// Class titles, notes, relation labels, cardinalities and namespace
  /// titles, with `<b>`/`<i>` runs.
  late final labels = RichLabels(measurer);

  double get _padding => config.padding;

  /// The mermaid.js 12 `neo` look (palette boxes, drop shadows, 2 px lines).
  bool get _neo => theme.look == MermaidLook.neo;
  double get _nodeSpacing => config.nodeSpacing;
  double get _rankSpacing => config.rankSpacing;

  final boxes = <String, _Box>{};

  List<ClassNamespace> get _namespaces {
    if (!config.hierarchicalNamespaces) return diagram.namespaces;
    final result = <String, ClassNamespace>{};
    for (final ns in diagram.namespaces) {
      final parts = ns.id.split('.');
      for (var i = 0; i < parts.length; i++) {
        final id = parts.take(i + 1).join('.');
        final previous = result[id];
        result[id] = ClassNamespace(
          id: id,
          label: i == parts.length - 1 ? ns.label : LabelText(parts[i]),
          classIds: {...?previous?.classIds, ...ns.classIds}.toList(),
        );
      }
    }
    return result.values.toList();
  }

  RenderScene run() {
    var colorIndex = 0;
    for (final node in diagram.classes.values) {
      boxes[node.id] = _neo
          ? _measureNeoBox(node, colorIndex++)
          : _measureBox(node);
    }
    // Notes participate in layout as extra nodes.
    final noteBoxes = <int, _Box>{};
    for (var i = 0; i < diagram.notes.length; i++) {
      final n = diagram.notes[i];
      final size = labels.measure(n.text, baseStyle, maxWidth: _noteMaxWidth);
      noteBoxes[i] = _Box(
        ClassNode(id: '__note$i', label: LabelText(n.text.text)),
        size.width + 2 * _notePadding,
        size.height + 2 * _notePadding,
        [],
      );
    }
    // A relation with a lollipop at one end and nothing at the other ends
    // at an interface node named after that end (upstream `classDb.ts`
    // `addRelation` / `addInterface`), not at a class.
    for (var i = 0; i < diagram.relations.length; i++) {
      final r = diagram.relations[i];
      final end = _interfaceEnd(r);
      if (end == null) continue;
      final name = end == _Side.from ? r.from : r.to;
      _interfaceBoxes[i] = _measureInterface(
        '__interface${_interfaceBoxes.length}',
        name,
      );
    }

    final g = dagre.DagreGraph();
    final parentOf = <String, String>{};
    final namespaces = _namespaces;
    final namespaceIds = {for (final ns in namespaces) ns.id};
    for (final ns in namespaces) {
      for (final id in ns.classIds) {
        parentOf[id] = '__ns_${ns.id}';
      }
      final dot = ns.id.lastIndexOf('.');
      final parentId = dot < 0 ? null : ns.id.substring(0, dot);
      g.addNode(
        dagre.DagreNode(
          '__ns_${ns.id}',
          parent: parentId != null && namespaceIds.contains(parentId)
              ? '__ns_$parentId'
              : null,
        ),
      );
    }
    for (final b in boxes.values) {
      g.addNode(
        dagre.DagreNode(
          b.node.id,
          width: b.width,
          height: b.height,
          parent: parentOf[b.node.id],
        ),
      );
    }
    noteBoxes.forEach((i, b) {
      g.addNode(dagre.DagreNode(b.node.id, width: b.width, height: b.height));
    });
    for (final b in _interfaceBoxes.values) {
      g.addNode(dagre.DagreNode(b.node.id, width: b.width, height: b.height));
    }

    void addNoteEdges() {
      for (var i = 0; i < diagram.notes.length; i++) {
        final target = diagram.notes[i].forClass;
        if (target != null && boxes.containsKey(target)) {
          // A zero-length constraint keeps the note on the class's rank.
          // Dagre emits no route points for this constraint; the connector
          // is drawn directly between the two boxes below.
          g.addEdge(dagre.DagreEdge('__note$i', target, id: 'n$i', minLen: 0));
        }
      }
    }

    // mermaid.js 12 lists the note edges before the relations, and ELK
    // reads that order (`considerModelOrder`).
    if (_useElk) addNoteEdges();
    final labelSizes = <int, Size>{};
    for (var i = 0; i < diagram.relations.length; i++) {
      final r = diagram.relations[i];
      Size? size;
      if (r.label != null && r.label!.isNotEmpty) {
        size = labels.measure(r.label!, baseStyle, maxWidth: 200);
        labelSizes[i] = size;
      }
      g.addEdge(
        dagre.DagreEdge(
          _nodeId(i, _Side.from),
          _nodeId(i, _Side.to),
          id: 'e$i',
          minLen: 1,
          width: size?.width ?? 0,
          height: size?.height ?? 0,
          labelPos: dagre.LabelPosition.center,
        ),
      );
    }
    if (!_useElk) addNoteEdges();

    dagre.DagreResult? result;
    ElkLayoutResult? elkResult;
    // Dagre keeps members inside their compound parent, but cross-namespace
    // relations can still leave two top-level compound bounds overlapping.
    // Separate disjoint namespaces on the cross axis before emitting geometry.
    final nodeOffsets = <String, Point>{};
    if (_useElk) {
      elkResult = _runElk(g, namespaces, labelSizes);
      for (final b in [
        ...boxes.values,
        ...noteBoxes.values,
        ..._interfaceBoxes.values,
      ]) {
        final c = elkResult.center(b.node.id);
        if (c != null) b.center = c;
      }
    } else {
      result = _runDagre(g, namespaces, noteBoxes, nodeOffsets);
    }

    final clusterNodes = <SceneNode>[];
    final edgeNodes = <SceneNode>[];
    final labelNodes = <SceneNode>[];
    final boxNodes = <SceneNode>[];

    // Multiple inheritance relations may share the same parent. Keep each
    // relation on its own rank-facing port instead of collapsing every route
    // and marker onto the center of the parent edge.
    final extensionPorts = _extensionPorts();

    // Reversed: namespaces close innermost-first during parsing, so painting
    // in reverse puts enclosing clusters behind nested ones.
    for (final ns in namespaces.reversed) {
      final members = _namespaceRect(ns.label, ns.classIds);
      if (members == null) continue;
      final rect = elkResult?.rect('__ns_${ns.id}') ?? members;
      final titleSize = _namespaceTitleSize(ns.label);
      clusterNodes.add(
        SceneGroup(
          id: 'namespace_${ns.id}',
          role: SceneGroupRole.cluster,
          children: [
            SceneShape(
              geometry: RectGeometry(rect),
              fill: SceneFill(theme.clusterBkg),
              // mermaid.js 12: `[data-look="neo"].cluster rect` takes the
              // node border colour and the drop shadow.
              stroke: SceneStroke(
                color: _neo ? theme.nodeBorder : theme.clusterBorder,
              ),
              shadow: neoNodeShadow(theme),
            ),
            ...labels.paint(
              ns.label,
              bounds: Rect.fromLTWH(
                rect.center.x - titleSize.width / 2,
                rect.top + (_neo ? 0 : 4),
                titleSize.width,
                titleSize.height,
              ),
              style: baseStyle,
              color: theme.titleColor,
            ),
          ],
        ),
      );
    }

    // Index in [edgeNodes] → ELK route, for the neo rounded paths.
    final roundedRoutes = <int, LineJumpEdge>{};
    for (var i = 0; i < diagram.relations.length; i++) {
      final r = diagram.relations[i];
      final fromId = _nodeId(i, _Side.from);
      final toId = _nodeId(i, _Side.to);
      final from = _endBox(i, _Side.from);
      final to = _endBox(i, _Side.to);
      List<Point> points;
      if (elkResult != null) {
        final route = elkResult.edgePoints('e$i');
        points = route == null || route.length < 2
            ? [from.center, to.center]
            : clipElkRouteToRects(
                route,
                from.rectAt(from.center),
                to.rectAt(to.center),
              );
      } else {
        final dagreEdge = result!.graph.findEdgeById('e$i')!;
        points = List<Point>.from(dagreEdge.points);
        if (points.length < 2) points = [from.center, to.center];
        final fromOffset = nodeOffsets[fromId] ?? Point.zero;
        final toOffset = nodeOffsets[toId] ?? Point.zero;
        if (fromOffset != Point.zero || toOffset != Point.zero) {
          points = [
            for (var pi = 0; pi < points.length; pi++)
              points[pi] +
                  fromOffset * (1 - pi / (points.length - 1)) +
                  toOffset * (pi / (points.length - 1)),
          ];
        }
        // Cross-namespace links are routed before the namespace overlap pass
        // moves their endpoints apart, so interpolating the old route can turn
        // the final segment sideways. Restore a short approach along the rank
        // axis -- which is horizontal under `direction LR`/`RL` -- but only when
        // the pass actually displaced one of the endpoints.
        if ((fromOffset != Point.zero || toOffset != Point.zero) &&
            parentOf[fromId] != null &&
            parentOf[toId] != null &&
            parentOf[fromId] != parentOf[toId] &&
            points.length >= 3) {
          points[points.length - 2] = _rankApproachPoint(to, from.center);
        }
        // Keep inheritance markers on the rank-facing edge of their class.
        if (r.endFrom == RelationEnd.extension && points.length >= 3) {
          points[1] = _rankApproachPoint(
            from,
            to.center,
            crossAxis: extensionPorts[(i, r.from)],
          );
        }
        if (r.endTo == RelationEnd.extension && points.length >= 3) {
          points[points.length - 2] = _rankApproachPoint(
            to,
            from.center,
            crossAxis: extensionPorts[(i, r.to)],
          );
        }
        points[0] = intersectRect(from.rectAt(from.center), points[1]);
        points[points.length - 1] = intersectRect(
          to.rectAt(to.center),
          points[points.length - 2],
        );
      }

      // The route before marker shortening; line hops are found on it.
      final route = List<Point>.of(points);
      final children = <SceneNode>[];
      final startTip = points.first;
      final startDir = direction(points[1], startTip);
      final endTip = points.last;
      final endDir = direction(points[points.length - 2], endTip);
      // Pull the line back behind solid markers.
      final startInset = _neo
          ? _neoMarkerOffset(r.endFrom)
          : _markerInset(r.endFrom);
      final endInset = _neo ? _neoMarkerOffset(r.endTo) : _markerInset(r.endTo);
      if (startInset > 0) {
        points[0] = startTip - startDir * startInset;
      }
      if (endInset > 0) {
        points[points.length - 1] = endTip - endDir * endInset;
      }
      // ELK routes are orthogonal: drawn as straight runs (the `neo` look
      // rounds the bends and adds line hops below, once every route is
      // known).
      if (elkResult != null && _neo) {
        roundedRoutes[edgeNodes.length] = LineJumpEdge(
          points: route,
          drawPoints: points,
        );
      }
      final path = PathGeometry(
        elkResult != null ? polylinePath(points) : curveBasis(points),
      );
      children.add(
        SceneShape(
          geometry: path,
          stroke: _neo
              // mermaid.js 12 `neo` edges: 2 px, dashes become 2 on / 2 off.
              ? SceneStroke(
                  color: theme.lineColor,
                  width: theme.strokeWidth,
                  dash: r.dotted ? const [2, 2] : null,
                )
              : SceneStroke(
                  color: theme.lineColor,
                  width: 1.5,
                  dash: r.dotted ? const [3, 3] : null,
                ),
        ),
      );
      if (_neo) {
        children.addAll(_neoMarker(r.endFrom, startTip, startDir, start: true));
        children.addAll(_neoMarker(r.endTo, endTip, endDir, start: false));
      } else {
        children.addAll(_marker(r.endFrom, startTip, startDir));
        children.addAll(_marker(r.endTo, endTip, endDir));
      }
      edgeNodes.add(
        SceneGroup(
          id: 'rel_${r.from}_${r.to}_$i',
          role: SceneGroupRole.edge,
          semanticLabel: r.label?.text,
          children: children,
        ),
      );

      final labelSize = labelSizes[i];
      if (labelSize != null) {
        // Namespace separation changes the route after Dagre calculates its
        // label position. Anchor the label on the final painted curve. ELK
        // places the label itself.
        final c =
            elkResult?.labelCenter('e$i') ??
            (elkResult != null ? polylineMidpoint(points) : pathMidpoint(path));
        labelNodes.add(
          SceneGroup(
            id: 'rellabel_$i',
            role: SceneGroupRole.edgeLabel,
            children: [
              if (_neo)
                // mermaid.js 12: `.labelBkg { background: mainBkg }` behind
                // the text block only.
                SceneShape(
                  geometry: RectGeometry(
                    Rect.fromCenter(c, labelSize.width, labelSize.height),
                  ),
                  fill: SceneFill(theme.mainBkg),
                )
              else
                SceneShape(
                  geometry: RectGeometry(
                    Rect.fromCenter(
                      c,
                      labelSize.width + 4,
                      labelSize.height + 4,
                    ),
                    rx: 2,
                    ry: 2,
                  ),
                  // Mermaid 11's unified renderer uses the generic edge-label
                  // background rather than the legacy translucent
                  // `.classLabel` box. Opaque (the theme colour carries its
                  // own alpha) so the relation line does not show through
                  // the label.
                  fill: SceneFill(theme.edgeLabelBackground.withOpacity(1)),
                ),
              ...labels.paint(
                r.label!,
                bounds: Rect.fromCenter(c, labelSize.width, labelSize.height),
                style: baseStyle,
                color: theme.textColor,
                maxWidth: 200,
              ),
            ],
          ),
        );
      }
      // mermaid.js 12 `.edgeTerminals` labels: 11 px in the class text colour.
      final cardStyle = baseStyle.copyWith(
        fontSize: _neo ? 11 : _cardinalityFontSize,
      );
      void cardinality(LabelText? card, Point tip, Point dir) {
        if (card == null || card.isEmpty) return;
        final size = labels.measure(card, cardStyle);
        final pos = tip - dir * 18 + Point(-dir.y, dir.x) * 12;
        labelNodes.addAll(
          labels.paint(
            card,
            bounds: Rect.fromCenter(pos, size.width, size.height),
            style: cardStyle,
            color: _neo ? theme.textColor : Color.black,
          ),
        );
      }

      cardinality(r.cardFrom, startTip, startDir);
      cardinality(r.cardTo, endTip, endDir);
    }

    // neo: ELK routes get rounded bends and hops where they cross.
    if (roundedRoutes.isNotEmpty) {
      final at = roundedRoutes.keys.toList();
      final paths = roundedEdgePathsWithJumps([
        for (final k in at) roundedRoutes[k]!,
      ], hops: lineHops);
      for (var j = 0; j < at.length; j++) {
        final group = edgeNodes[at[j]] as SceneGroup;
        final line = group.children.first as SceneShape;
        edgeNodes[at[j]] = SceneGroup(
          id: group.id,
          role: group.role,
          semanticLabel: group.semanticLabel,
          children: [
            SceneShape(geometry: PathGeometry(paths[j]), stroke: line.stroke),
            ...group.children.skip(1),
          ],
        );
      }
    }

    // Note attachment edges (dashed, no markers).
    for (var i = 0; i < diagram.notes.length; i++) {
      final target = diagram.notes[i].forClass;
      final noteBox = noteBoxes[i]!;
      if (target != null && boxes.containsKey(target)) {
        final to = boxes[target]!;
        final route = elkResult?.edgePoints('n$i');
        final List<Point> line;
        if (route != null && route.length >= 2) {
          line = clipElkRouteToRects(
            route,
            noteBox.rectAt(noteBox.center),
            to.rectAt(to.center),
          );
        } else {
          line = [
            intersectRect(noteBox.rectAt(noteBox.center), to.center),
            intersectRect(to.rectAt(to.center), noteBox.center),
          ];
        }
        edgeNodes.add(
          SceneShape(
            geometry: PathGeometry(polylinePath(line)),
            stroke: SceneStroke(
              color: theme.lineColor,
              width: _neo ? theme.strokeWidth : 1,
              dash: const [2, 2],
            ),
          ),
        );
      }
      final rect = noteBox.rectAt(noteBox.center);
      boxNodes.add(
        SceneGroup(
          id: '__note$i',
          role: SceneGroupRole.annotation,
          children: [
            SceneShape(
              geometry: RectGeometry(rect),
              // Upstream classDb sets `fill: noteBkgColor; stroke: noteBorderColor`.
              fill: SceneFill(theme.noteBkgColor),
              stroke: SceneStroke(
                color: theme.noteBorderColor,
                width: _neo ? theme.strokeWidth : 1,
              ),
              shadow: neoNodeShadow(theme),
            ),
            ...labels.paint(
              diagram.notes[i].text,
              bounds: rect.inflate(-_notePadding),
              style: baseStyle,
              // Upstream `.noteLabel .nodeLabel { color: noteTextColor }`.
              color: theme.noteTextColor,
              maxWidth: _noteMaxWidth,
              align: _neo ? SceneTextAlign.left : SceneTextAlign.center,
            ),
          ],
        ),
      );
    }

    for (final b in boxes.values) {
      boxNodes.add(_buildBox(b));
    }
    for (final b in _interfaceBoxes.values) {
      boxNodes.add(_buildInterface(b));
    }

    var nodes = <SceneNode>[
      ...clusterNodes,
      ...edgeNodes,
      ...labelNodes,
      ...boxNodes,
    ];
    var bounds = sceneBounds(nodes) ?? const Rect.fromLTWH(0, 0, 100, 100);

    final title = diagram.title;
    if (title != null && title.isNotEmpty) {
      final style = baseStyle.copyWith(fontWeight: 700);
      final size = measurer.measure(title, style);
      final node = SceneText(
        text: title,
        bounds: Rect.fromLTWH(
          bounds.center.x - size.width / 2,
          bounds.top - size.height - config.titleTopMargin,
          size.width,
          size.height,
        ),
        style: style,
        color: theme.titleColor,
      );
      nodes = [...nodes, node];
      bounds = bounds.union(node.bounds);
    }

    final dx = config.diagramPadding - bounds.left;
    final dy = config.diagramPadding - bounds.top;
    return RenderScene(
      size: Size(
        bounds.width + 2 * config.diagramPadding,
        bounds.height + 2 * config.diagramPadding,
      ),
      background: theme.background,
      nodes: [for (final n in nodes) translateSceneNode(n, dx, dy)],
    );
  }

  /// Lays [g] out with dagre, then moves namespaces that overlap apart and
  /// records each moved class in [nodeOffsets].
  dagre.DagreResult _runDagre(
    dagre.DagreGraph g,
    List<ClassNamespace> namespaces,
    Map<int, _Box> noteBoxes,
    Map<String, Point> nodeOffsets,
  ) {
    final result = dagre.layout(
      g,
      dagre.DagreConfig(
        rankDir: switch (diagram.direction) {
          FlowDirection.tb => dagre.RankDir.ttb,
          FlowDirection.bt => dagre.RankDir.btt,
          FlowDirection.lr => dagre.RankDir.ltr,
          FlowDirection.rl => dagre.RankDir.rtl,
        },
        nodeSep: _nodeSpacing,
        rankSep: _rankSpacing,
      ),
    );
    for (final b in [
      ...boxes.values,
      ...noteBoxes.values,
      ..._interfaceBoxes.values,
    ]) {
      b.center = result.graph.nodeMap[b.node.id]!.position!.center;
    }

    // Namespaces are separated in declaration order; a namespace whose members
    // are already claimed by an earlier one is nested, so it moves with it.
    final separable = <({LabelText label, Set<String> members})>[];
    final claimed = <String>{};
    for (final ns in namespaces) {
      final members = ns.classIds.where(boxes.containsKey).toSet();
      if (members.isEmpty || members.any(claimed.contains)) continue;
      claimed.addAll(members);
      separable.add((label: ns.label, members: members));
    }

    void shiftMembers(Set<String> members, Point delta) {
      for (final id in members) {
        boxes[id]!.center = boxes[id]!.center + delta;
        nodeOffsets[id] = (nodeOffsets[id] ?? Point.zero) + delta;
      }
      // A note is anchored beside its class, so it travels with it.
      for (var i = 0; i < diagram.notes.length; i++) {
        final target = diagram.notes[i].forClass;
        if (target == null || !members.contains(target)) continue;
        final note = noteBoxes[i];
        if (note != null) note.center = note.center + delta;
      }
    }

    // Pushing one namespace clear can drive it into the next, so sweep until
    // the arrangement settles. The bound stops a pathological diagram from
    // looping; one pass is enough whenever the namespaces are already ordered.
    final separationPasses = math.max(2, separable.length);
    for (var pass = 0; pass < separationPasses; pass++) {
      var moved = false;
      final placedRects = <Rect>[];
      for (final entry in separable) {
        var clusterRect = _namespaceRect(entry.label, entry.members);
        if (clusterRect == null) continue;
        var dx = 0.0, dy = 0.0;
        for (final placed in placedRects) {
          if (!rectsOverlap(clusterRect, placed)) continue;
          if (diagram.direction == FlowDirection.tb ||
              diagram.direction == FlowDirection.bt) {
            dx = math.max(dx, placed.right + _nodeSpacing - clusterRect.left);
          } else {
            dy = math.max(dy, placed.bottom + _nodeSpacing - clusterRect.top);
          }
        }
        if (dx != 0 || dy != 0) {
          shiftMembers(entry.members, Point(dx, dy));
          clusterRect = clusterRect.translate(dx, dy);
          moved = true;
        }
        placedRects.add(clusterRect);
      }
      if (!moved) break;
    }
    return result;
  }

  /// Lays [g] out with ELK the way mermaid.js 12 `layout: elk` does:
  /// namespaces are ELK containers with their title in a top band, and
  /// every relation gets an orthogonal route.
  ElkLayoutResult _runElk(
    dagre.DagreGraph g,
    List<ClassNamespace> namespaces,
    Map<int, Size> labelSizes,
  ) {
    final base = elkOptions ?? resolveElkConfig('');
    final options = base.copyWith(
      spacingNodeNode: base.spacingNodeNode ?? config._nodeSpacingOverride,
      spacingNodeNodeBetweenLayers:
          base.spacingNodeNodeBetweenLayers ?? config._rankSpacingOverride,
    );
    return layoutWithElk(
      g,
      direction: diagram.direction,
      options: options,
      clusterLabels: {
        for (final ns in namespaces)
          '__ns_${ns.id}': (ns.label.text, _namespaceTitleSize(ns.label)),
      },
      clusterOptions: {
        for (final ns in namespaces)
          '__ns_${ns.id}': mermaidElkClusterOptions(
            options,
            hierarchy: elk.ElkHierarchyHandling.includeChildren,
          ),
      },
      edgeLabelText: {
        for (final i in labelSizes.keys)
          'e$i': diagram.relations[i].label!.text,
      },
      straightenEdges: straightenElkEdges,
      orientFeedbackEdges: orientFeedbackEdges,
    );
  }

  /// Interface nodes of lollipop relations, by relation index.
  final _interfaceBoxes = <int, _Box>{};

  /// The end of [r] that is an interface node: the lollipop end when the
  /// other end has no marker (upstream checks the start end first).
  static _Side? _interfaceEnd(ClassRelation r) {
    if (r.endFrom == RelationEnd.lollipop && r.endTo == RelationEnd.none) {
      return _Side.from;
    }
    if (r.endTo == RelationEnd.lollipop && r.endFrom == RelationEnd.none) {
      return _Side.to;
    }
    return null;
  }

  /// The layout node at [side] of relation [i]: its interface node or the
  /// class.
  String _nodeId(int i, _Side side) {
    final r = diagram.relations[i];
    if (_interfaceEnd(r) == side) return _interfaceBoxes[i]!.node.id;
    return side == _Side.from ? r.from : r.to;
  }

  _Box _endBox(int i, _Side side) {
    final r = diagram.relations[i];
    if (_interfaceEnd(r) == side) return _interfaceBoxes[i]!;
    return boxes[side == _Side.from ? r.from : r.to]!;
  }

  /// An interface node: an invisible rect around its name with 16 / 12 px
  /// padding, the name wrapping at 120 px (upstream `shape: 'rect'`,
  /// `opacity: 0`).
  _Box _measureInterface(String id, String name) {
    final label = LabelText(name);
    final size = labels.measure(label, baseStyle, maxWidth: _interfaceMaxWidth);
    return _Box(
      ClassNode(id: id, label: label),
      size.width + 2 * _interfacePaddingX,
      size.height + 2 * _interfacePaddingY,
      [_BoxLine(name, baseStyle, size, _interfacePaddingY, centered: true)],
    );
  }

  SceneGroup _buildInterface(_Box b) {
    final rect = b.rectAt(b.center);
    final line = b.lines.single;
    return SceneGroup(
      id: b.node.id,
      semanticLabel: b.node.label.text,
      children: [
        // The node box stays in the layout but is not painted.
        SceneShape(geometry: RectGeometry(rect)),
        ...labels.paint(
          b.node.label,
          bounds: Rect.fromCenter(
            rect.center,
            line.size.width,
            line.size.height,
          ),
          style: baseStyle,
          color: theme.textColor,
          maxWidth: _interfaceMaxWidth,
        ),
      ],
    );
  }

  /// Note padding and label wrap width: mermaid.js 12 draws class notes with
  /// a 6 px padding and wraps them at 120 px.
  double get _notePadding => _neo ? 6 : _padding;
  double get _noteMaxWidth => _neo ? 120 : 200;

  // --- boxes -------------------------------------------------------------------

  /// A class box measured as mermaid.js 12 `classBox.ts` / `shapeUtil.ts`
  /// `textHelper` place it with HTML labels: annotation, bold name, members
  /// and methods as stacked groups, the box `2 * padding` wider than the
  /// text, and the dividers at the group boundaries.
  _Box _measureNeoBox(ClassNode node, int colorIndex) {
    final gap = _padding;
    final titleStyle = baseStyle.copyWith(fontWeight: 700);
    // Labels are centred on their first line, so every group starts half a
    // line above its origin.
    final halfLine = measurer.measure('X', baseStyle).height / 2;

    Size measure(String text, SceneTextStyle style, {LabelText? label}) =>
        label != null
        ? labels.measure(label, style, maxWidth: 300)
        : measurer.measure(text, style, maxWidth: 300);

    final annotation = node.annotations.isEmpty
        ? null
        : '«${node.annotations.first}»';
    final annotationSize = annotation == null
        ? Size.zero
        : measure(annotation, baseStyle);
    final titleSize = measure(node.label.text, titleStyle, label: node.label);
    SceneTextStyle memberStyle(ClassMember m) =>
        m.isAbstract ? baseStyle.copyWith(italic: true) : baseStyle;
    final memberSizes = [
      for (final m in node.attributes) measure(m.text, memberStyle(m)),
    ];
    final methodSizes = [
      for (final m in node.methods) measure(m.text, memberStyle(m)),
    ];

    final a = annotationSize.height;
    final t = titleSize.height;
    final m = memberSizes.fold(0.0, (sum, s) => sum + s.height);
    final n = methodSizes.fold(0.0, (sum, s) => sum + s.height);
    final hasMembers = node.attributes.isNotEmpty;
    final hasMethods = node.methods.isNotEmpty;
    final neither = !hasMembers && !hasMethods;
    final renderExtraBox = neither && !config.hideEmptyMembersBox;
    // `textHelper` reserves half a gap for an empty members group.
    final membersForMethods = m > 0 ? m : gap / 2;

    // Group origins relative to the annotation origin.
    final membersOrigin = a + t + gap * 2;
    final methodsOrigin = a + t + membersForMethods + gap * 4;

    final textHeight = hasMethods
        ? methodsOrigin + n
        : hasMembers
        ? membersOrigin + m
        : a + t;
    final h =
        textHeight +
        (neither
            ? gap
            : hasMembers && !hasMethods
            ? gap * 2
            : 0);
    final height =
        h +
        2 * _padding +
        (renderExtraBox
            ? 2 * _padding
            : neither
            ? -_padding
            : 0);

    // Text group offset from the box centre.
    final double shift;
    if (neither && config.hideEmptyMembersBox) {
      shift = annotation != null ? -gap : 0;
    } else {
      shift =
          -h / 2 +
          _padding -
          (renderExtraBox
              ? _padding
              : neither
              ? -_padding / 2
              : 0);
    }
    double top(double origin) => height / 2 + shift + origin - halfLine;

    final lines = <_BoxLine>[];
    if (annotation != null) {
      lines.add(
        _BoxLine(annotation, baseStyle, annotationSize, top(0), centered: true),
      );
    }
    lines.add(
      _BoxLine(
        node.label.text,
        titleStyle,
        titleSize,
        top(a),
        centered: true,
        label: node.label,
      ),
    );
    var y = top(membersOrigin);
    for (var i = 0; i < node.attributes.length; i++) {
      final member = node.attributes[i];
      lines.add(
        _BoxLine(
          member.text,
          memberStyle(member),
          memberSizes[i],
          y,
          underline: member.isStatic,
        ),
      );
      y += memberSizes[i].height;
    }
    y = height / 2 - h / 2 + _padding + methodsOrigin - halfLine;
    for (var i = 0; i < node.methods.length; i++) {
      final method = node.methods[i];
      lines.add(
        _BoxLine(
          method.text,
          memberStyle(method),
          methodSizes[i],
          y,
          underline: method.isStatic,
        ),
      );
      y += methodSizes[i].height;
    }

    // Dividers use the group heights, less half a padding each for the
    // extra empty compartment (upstream `classBox.ts`).
    final dividers = <double>[];
    if (!neither || renderExtraBox) {
      final trim = renderExtraBox ? _padding / 2 : 0.0;
      final groupA = a - trim;
      final groupT = t - trim;
      final groupM = m - trim;
      final base = height / 2 - h / 2 + _padding;
      dividers
        ..add(base + groupA + groupT)
        ..add(base + groupA + groupT + groupM + gap * 2);
    }

    // Name and annotation are centred, members start at the left padding:
    // the text block spans from half the widest centred line to the right
    // of the widest member.
    final centred = math.max(annotationSize.width, titleSize.width) / 2;
    final widest = [
      centred,
      for (final s in memberSizes) s.width,
      for (final s in methodSizes) s.width,
    ].reduce(math.max);
    return _Box(
      node,
      centred + widest + 2 * _padding,
      height,
      lines,
      colorIndex: colorIndex,
      dividers: dividers,
    );
  }

  _Box _measureBox(ClassNode node) {
    final titleStyle = baseStyle.copyWith(fontWeight: 700);
    final lines = <_BoxLine>[];
    var y = _padding / 2 + 2;
    var width = 0.0;

    void add(
      String text,
      SceneTextStyle style, {
      bool centered = false,
      bool separator = false,
      bool underline = false,
      LabelText? label,
    }) {
      final size = label != null
          ? labels.measure(label, style, maxWidth: 300)
          : measurer.measure(text, style, maxWidth: 300);
      lines.add(
        _BoxLine(
          text,
          style,
          size,
          y,
          centered: centered,
          separatorAbove: separator,
          underline: underline,
          label: label,
        ),
      );
      y += size.height + _memberGap;
      width = math.max(width, size.width);
    }

    // Upstream `shapeUtil.ts:textHelper` renders only the first annotation,
    // plain (non-italic) at the base class font size, centered.
    if (node.annotations.isNotEmpty) {
      add('«${node.annotations.first}»', baseStyle, centered: true);
    }
    add(node.label.text, titleStyle, centered: true, label: node.label);
    y += _padding / 2;

    // Upstream `classBox.ts`: with default `hideEmptyMembersBox` (false) and
    // both compartments empty, draw a single extra empty compartment bounded
    // by two divider lines (`renderExtraBox`). Otherwise draw a divider above
    // each present compartment, reserving the methods region when methods are
    // empty but members are present.
    final renderExtraBox =
        !config.hideEmptyMembersBox &&
        node.attributes.isEmpty &&
        node.methods.isEmpty;

    if (renderExtraBox) {
      // Divider under the label and a second divider closing the extra box.
      lines.add(_BoxLine('', baseStyle, Size.zero, y, separatorAbove: true));
      y += _padding * 2;
      lines.add(_BoxLine('', baseStyle, Size.zero, y, separatorAbove: true));
    } else {
      var first = true;
      for (final m in node.attributes) {
        add(
          m.text,
          m.isAbstract ? baseStyle.copyWith(italic: true) : baseStyle,
          separator: first,
          underline: m.isStatic,
        );
        first = false;
      }
      if (node.attributes.isEmpty) {
        // Members compartment empty but methods present: divider under label.
        lines.add(_BoxLine('', baseStyle, Size.zero, y, separatorAbove: true));
        y += 8;
      } else {
        y += _padding / 2;
      }

      first = true;
      for (final m in node.methods) {
        add(
          m.text,
          m.isAbstract ? baseStyle.copyWith(italic: true) : baseStyle,
          separator: first,
          underline: m.isStatic,
        );
        first = false;
      }
      if (node.methods.isEmpty) {
        // Methods compartment empty but members present: divider + region.
        lines.add(_BoxLine('', baseStyle, Size.zero, y, separatorAbove: true));
        y += 8;
      }
    }

    // Upstream box width is purely content-driven: bbox.width + 2*PADDING.
    return _Box(node, width + 2 * _padding, y + _padding / 2, lines);
  }

  SceneGroup _buildBox(_Box b) {
    if (_neo) return _buildNeoBox(b);
    final rect = b.rectAt(b.center);
    var fill = theme.mainBkg;
    var stroke = theme.nodeBorder;
    void applyStyles(Map<String, String>? styles) {
      if (styles == null) return;
      fill = Color.tryParse(styles['fill'] ?? '') ?? fill;
      stroke = Color.tryParse(styles['stroke'] ?? '') ?? stroke;
    }

    applyStyles(diagram.classDefs['default']);
    for (final c in b.node.cssClasses) {
      applyStyles(diagram.classDefs[c]);
    }
    applyStyles(b.node.styles);

    final children = <SceneNode>[
      SceneShape(
        geometry: RectGeometry(rect),
        fill: SceneFill(fill),
        stroke: SceneStroke(color: stroke),
      ),
    ];
    for (final line in b.lines) {
      if (line.separatorAbove) {
        final sepY = rect.top + line.dy - _memberGap / 2 - 1;
        children.add(
          SceneShape(
            geometry: PathGeometry([
              MoveTo(Point(rect.left, sepY)),
              LineTo(Point(rect.right, sepY)),
            ]),
            stroke: SceneStroke(color: stroke),
          ),
        );
      }
      if (line.text.isEmpty) continue;
      if (line.label case final label? when label.isStyled) {
        children.addAll(
          labels.paint(
            label,
            bounds: Rect.fromLTWH(
              rect.center.x - line.size.width / 2,
              rect.top + line.dy,
              line.size.width,
              line.size.height,
            ),
            style: line.style,
            color: theme.textColor,
            maxWidth: 300,
          ),
        );
        continue;
      }
      children.add(
        SceneText(
          text: line.text,
          bounds: line.centered
              ? Rect.fromLTWH(
                  rect.center.x - line.size.width / 2,
                  rect.top + line.dy,
                  line.size.width,
                  line.size.height,
                )
              : Rect.fromLTWH(
                  rect.left + _padding,
                  rect.top + line.dy,
                  line.size.width,
                  line.size.height,
                ),
          style: line.style,
          color: theme.textColor,
          align: line.centered ? SceneTextAlign.center : SceneTextAlign.left,
          underline: line.underline,
        ),
      );
    }
    return SceneGroup(
      id: b.node.id,
      semanticLabel: b.node.label.text,
      children: children,
    );
  }

  /// A class box in the mermaid.js 12 `neo` look: the palette slot of the
  /// class fills the box and colours its border and dividers, `classDef` and
  /// `style` declarations win over it (they are inline styles upstream), and
  /// the box casts the drop shadow while the dividers do not.
  SceneGroup _buildNeoBox(_Box b) {
    final rect = b.rectAt(b.center);
    var fill = paletteBackground(theme, b.colorIndex) ?? theme.mainBkg;
    var stroke = paletteBorder(theme, b.colorIndex) ?? theme.nodeBorder;
    var strokeWidth = theme.strokeWidth;
    void applyStyles(Map<String, String>? styles) {
      if (styles == null) return;
      fill = Color.tryParse(styles['fill'] ?? '') ?? fill;
      stroke = Color.tryParse(styles['stroke'] ?? '') ?? stroke;
      strokeWidth = _cssWidth(styles['stroke-width']) ?? strokeWidth;
    }

    applyStyles(diagram.classDefs['default']);
    for (final c in b.node.cssClasses) {
      applyStyles(diagram.classDefs[c]);
    }
    applyStyles(b.node.styles);

    final children = <SceneNode>[
      SceneShape(
        geometry: RectGeometry(rect),
        fill: SceneFill(fill),
        stroke: SceneStroke(color: stroke, width: strokeWidth),
        shadow: neoNodeShadow(theme),
      ),
      for (final dy in b.dividers)
        SceneShape(
          geometry: PathGeometry([
            MoveTo(Point(rect.left, rect.top + dy)),
            LineTo(Point(rect.right, rect.top + dy)),
          ]),
          stroke: SceneStroke(color: stroke, width: strokeWidth),
        ),
    ];
    for (final line in b.lines) {
      final bounds = Rect.fromLTWH(
        line.centered
            ? rect.center.x - line.size.width / 2
            : rect.left + _padding,
        rect.top + line.dy,
        line.size.width,
        line.size.height,
      );
      if (line.label case final label? when label.isStyled) {
        children.addAll(
          labels.paint(
            label,
            bounds: bounds,
            style: line.style,
            color: theme.textColor,
            maxWidth: 300,
          ),
        );
        continue;
      }
      children.add(
        SceneText(
          text: line.text,
          bounds: bounds,
          style: line.style,
          color: theme.textColor,
          align: line.centered ? SceneTextAlign.center : SceneTextAlign.left,
          underline: line.underline,
        ),
      );
    }
    return SceneGroup(
      id: b.node.id,
      semanticLabel: b.node.label.text,
      children: children,
    );
  }

  static double? _cssWidth(String? value) =>
      value == null ? null : double.tryParse(value.replaceAll('px', '').trim());

  // --- markers -------------------------------------------------------------------

  /// How far mermaid.js 12 shortens a relation line at a marker
  /// (`utils/lineWithOffset.ts` `markerOffsets`).
  double _neoMarkerOffset(RelationEnd end) => switch (end) {
    RelationEnd.extension ||
    RelationEnd.composition ||
    RelationEnd.aggregation => 17.25,
    RelationEnd.arrow => 6,
    RelationEnd.lollipop => 13.5,
    RelationEnd.none => 0,
  };

  /// The `-margin` relation markers of mermaid.js 12 (`rendering-elements/
  /// markers.js`), placed where the browser draws them: each marker point
  /// is given as (distance out from the class border, offset across the
  /// line). [tip] is on the class border and [dir] points into the class.
  /// Start and end markers have different reference points upstream, so
  /// they sit at slightly different distances.
  List<SceneNode> _neoMarker(
    RelationEnd end,
    Point tip,
    Point dir, {
    required bool start,
  }) {
    final perp = Point(-dir.y, dir.x);
    Point at(double out, double across) => tip - dir * out + perp * across;
    final hollow = SceneStroke(
      color: theme.lineColor,
      width: theme.strokeWidth,
    );
    final solid = SceneFill(theme.lineColor);
    switch (end) {
      case RelationEnd.none:
        return const [];
      case RelationEnd.extension:
        final (point, base) = start ? (9.25, 17.25) : (8.25, 16.25);
        return [
          SceneShape(
            geometry: PolygonGeometry([
              at(point, 0),
              at(base, 6),
              at(base, -6),
            ]),
            stroke: hollow,
          ),
        ];
      case RelationEnd.composition || RelationEnd.aggregation:
        // Diamond `M 18,7 L9,13 L1,7 L9,1 Z`; reference x 15 at the start,
        // 3.5 (composition) or 1 (aggregation) at the end.
        final composition = end == RelationEnd.composition;
        final double near = start ? 3.25 : (composition ? 2.75 : 0.25);
        // The wide corners (x 9) are 8 from the x 1 point and 9 from x 18.
        final wide = near + (start ? 8 : 9);
        return [
          SceneShape(
            geometry: PolygonGeometry([
              at(near, 0),
              at(wide, 6),
              at(near + 17, 0),
              at(wide, -6),
            ]),
            fill: composition ? solid : null,
            stroke: composition ? null : hollow,
          ),
        ];
      case RelationEnd.arrow:
        // Dependency: a filled, notched arrow head.
        final (point, notch, back) = start
            ? (3.0, 7.0, 11.0)
            : (4.0, 8.0, 13.0);
        return [
          SceneShape(
            geometry: PolygonGeometry([
              at(point, 0),
              at(back, 6),
              at(notch, 0),
              at(back, -6),
            ]),
            fill: solid,
          ),
        ];
      case RelationEnd.lollipop:
        return [
          SceneShape(geometry: CircleGeometry(at(7.5, 0), 6), stroke: hollow),
        ];
    }
  }

  double _markerInset(RelationEnd end) => switch (end) {
    RelationEnd.extension => _markerSize - 1,
    RelationEnd.composition || RelationEnd.aggregation => _markerSize + 2,
    RelationEnd.lollipop => 11,
    _ => 0,
  };

  List<SceneNode> _marker(RelationEnd end, Point tip, Point dir) {
    final perp = Point(-dir.y, dir.x);
    switch (end) {
      case RelationEnd.none:
        return const [];
      case RelationEnd.extension:
        final base = tip - dir * _markerSize;
        return [
          SceneShape(
            geometry: PolygonGeometry([
              tip,
              base + perp * (_markerSize / 2),
              base - perp * (_markerSize / 2),
            ]),
            fill: SceneFill(theme.background),
            stroke: SceneStroke(color: theme.lineColor, width: 1.5),
          ),
        ];
      case RelationEnd.composition || RelationEnd.aggregation:
        final mid = tip - dir * (_markerSize / 2 + 1);
        final back = tip - dir * (_markerSize + 2);
        return [
          SceneShape(
            geometry: PolygonGeometry([
              tip,
              mid + perp * (_markerSize / 2.8),
              back,
              mid - perp * (_markerSize / 2.8),
            ]),
            fill: SceneFill(
              end == RelationEnd.composition
                  ? theme.lineColor
                  : theme.background,
            ),
            stroke: SceneStroke(color: theme.lineColor, width: 1.5),
          ),
        ];
      case RelationEnd.arrow:
        final base = tip - dir * 10;
        return [
          SceneShape(
            geometry: PathGeometry([
              MoveTo(base + perp * 5),
              LineTo(tip),
              LineTo(base - perp * 5),
            ]),
            stroke: SceneStroke(color: theme.lineColor, width: 1.5),
          ),
        ];
      case RelationEnd.lollipop:
        return [
          SceneShape(
            geometry: CircleGeometry(tip - dir * 6, 6),
            fill: SceneFill(theme.background),
            stroke: SceneStroke(color: theme.lineColor, width: 1.5),
          ),
        ];
    }
  }

  final _namespaceTitleSizes = <LabelText, Size>{};

  /// Measured once per namespace label: the separation sweep and the paint
  /// pass both need it, and the sweep can run several times.
  Size _namespaceTitleSize(LabelText label) =>
      _namespaceTitleSizes[label] ??= labels.measure(label, baseStyle);

  /// The cluster rect a namespace occupies given where its members sit right
  /// now. Null when none of [memberIds] has a box.
  Rect? _namespaceRect(LabelText label, Iterable<String> memberIds) {
    Rect? acc;
    for (final id in memberIds) {
      final b = boxes[id];
      if (b == null) continue;
      final r = b.rectAt(b.center);
      acc = acc == null ? r : acc.union(r);
    }
    if (acc == null) return null;
    final titleSize = _namespaceTitleSize(label);
    return Rect.fromLTRB(
      acc.left - 12,
      acc.top - 16 - titleSize.height,
      acc.right + 12,
      acc.bottom + 12,
    );
  }

  Map<(int, String), double> _extensionPorts() {
    final byEndpoint = <String, List<(int, Point)>>{};
    for (var i = 0; i < diagram.relations.length; i++) {
      final relation = diagram.relations[i];
      if (relation.endFrom == RelationEnd.extension) {
        byEndpoint.putIfAbsent(relation.from, () => []).add((
          i,
          boxes[relation.to]!.center,
        ));
      }
      if (relation.endTo == RelationEnd.extension) {
        byEndpoint.putIfAbsent(relation.to, () => []).add((
          i,
          boxes[relation.from]!.center,
        ));
      }
    }

    final ports = <(int, String), double>{};
    for (final MapEntry(key: endpointId, value: relations)
        in byEndpoint.entries) {
      final endpoint = boxes[endpointId]!;
      final vertical =
          diagram.direction == FlowDirection.tb ||
          diagram.direction == FlowDirection.bt;
      relations.sort((a, b) {
        final aCross = vertical ? a.$2.x : a.$2.y;
        final bCross = vertical ? b.$2.x : b.$2.y;
        final crossOrder = aCross.compareTo(bCross);
        return crossOrder != 0 ? crossOrder : a.$1.compareTo(b.$1);
      });

      // A single relation lands on the centre of the endpoint's edge, which is
      // what the even spread below yields for a one-element list.
      final extent = vertical ? endpoint.width : endpoint.height;
      final start =
          (vertical ? endpoint.center.x : endpoint.center.y) - extent / 2;
      for (var index = 0; index < relations.length; index++) {
        ports[(relations[index].$1, endpointId)] =
            start + extent * (index + 1) / (relations.length + 1);
      }
    }
    return ports;
  }

  Point _rankApproachPoint(_Box endpoint, Point other, {double? crossAxis}) {
    if (diagram.direction == FlowDirection.tb ||
        diagram.direction == FlowDirection.bt) {
      final sign = other.y < endpoint.center.y ? -1.0 : 1.0;
      return Point(
        crossAxis ?? endpoint.center.x,
        endpoint.center.y + sign * (endpoint.height / 2 + _rankSpacing / 2),
      );
    }
    final sign = other.x < endpoint.center.x ? -1.0 : 1.0;
    return Point(
      endpoint.center.x + sign * (endpoint.width / 2 + _rankSpacing / 2),
      crossAxis ?? endpoint.center.y,
    );
  }
}

/// Straight runs through [pts]: ELK routes are already axis-aligned.
