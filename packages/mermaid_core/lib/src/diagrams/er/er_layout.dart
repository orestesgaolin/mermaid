/// ER diagram layout: dagre-positioned entity tables with crow's foot
/// relationship markers, ported (simplified) from upstream erRenderer.
library;

import 'dart:math' as math;

import 'package:elk/elk.dart' as elk;

import '../../color.dart';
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
import 'er_model.dart';

// Upstream `erBox` uses two different paddings and the port keeps both:
// `PADDING` (= `config.er.diagramPadding`, the horizontal gutter added once
// per column, with text inset by half of it on each side) and `TEXT_PADDING`
// (= `config.er.entityPadding`, the vertical space added once per row, which
// [ErConfig.entityPadding] resolves).
const double _diagramPadding = 8;
const double _markerLen = 18;

// Upstream config.er defaults (config.schema.yaml).

// tertiaryColor for the default theme = adjust(primary,{h:-160}) ≈ #f9ffec.
// Not exposed as a MermaidTheme palette field, so kept inlined.
const _tertiaryColor = Color(0xfff9ffec);

/// Layout values resolved from `config.er`.
class ErConfig {
  const ErConfig({
    this.entityPadding = 15,
    this.diagramPadding = 20,
    this.minEntityWidth = 100,
    this.minEntityHeight = 75,
    this.nodeSpacing = 140,
    this.rankSpacing = 80,
    this.titleTopMargin = 25,
    this.customEntityPadding = false,
    this.customDiagramPadding = false,
  });

  final double entityPadding;
  final double diagramPadding;
  final double minEntityWidth;
  final double minEntityHeight;
  final double nodeSpacing;
  final double rankSpacing;
  final double titleTopMargin;

  /// Whether the source sets `entityPadding` / `diagramPadding`. The `neo`
  /// look uses mermaid.js 12's 1.25 × default paddings only when it does
  /// not, so an explicit value keeps its meaning (the row and cell padding).
  final bool customEntityPadding;
  final bool customDiagramPadding;

  factory ErConfig.fromSource(String source) {
    final values = resolveDiagramConfig(source, 'er');
    double value(String key, double fallback) {
      final candidate = values[key];
      if (candidate is num && candidate.isFinite && candidate >= 0) {
        return candidate.toDouble();
      }
      return fallback;
    }

    bool custom(String key) {
      final candidate = values[key];
      return candidate is num && candidate.isFinite && candidate >= 0;
    }

    return ErConfig(
      entityPadding: value('entityPadding', 15),
      diagramPadding: value('diagramPadding', 20),
      customEntityPadding: custom('entityPadding'),
      customDiagramPadding: custom('diagramPadding'),
      minEntityWidth: value('minEntityWidth', 100),
      minEntityHeight: value('minEntityHeight', 75),
      nodeSpacing: value('nodeSpacing', 140),
      rankSpacing: value('rankSpacing', 80),
      titleTopMargin: value('titleTopMargin', 25),
    );
  }
}

RenderScene layoutErDiagram(
  ErDiagram diagram, {
  required TextMeasurer measurer,
  required MermaidTheme theme,
  ErConfig config = const ErConfig(),
  String engine = 'dagre',
  elk.ElkLayoutOptions? elkOptions,
  bool straightenElkEdges = true,
  bool orientFeedbackEdges = true,
  LineHops lineHops = LineHops.arc,
}) {
  return _ErLayout(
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

class _EntityBox {
  _EntityBox(
    this.entity,
    this.width,
    this.height,
    this.colWidths,
    this.rowHeights,
    this.headerHeight, {
    this.colorIndex = 0,
  });

  final ErEntity entity;

  /// Palette slot (upstream `erDb.ts` `colorIndex`: first-mention order).
  final int colorIndex;
  final double width;
  final double height;

  /// type / name / keys / comment column widths (zero-width columns absent).
  final List<double> colWidths;
  final List<double> rowHeights;
  final double headerHeight;
  Point center = Point.zero;

  Rect get rect => Rect.fromCenter(center, width, height);
}

class _EntityStyle {
  const _EntityStyle({this.fill, this.stroke, this.color, this.strokeWidth});
  final Color? fill;
  final Color? stroke;
  final Color? color;
  final double? strokeWidth;
}

class _ErLayout {
  _ErLayout(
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
           ? themeTextStyle(theme)
           : SceneTextStyle(
               fontFamily: theme.fontFamily,
               fontSize: theme.fontSize,
             ),
       headerStyle = theme.look == MermaidLook.neo
           ? themeTextStyle(theme)
           : SceneTextStyle(
               fontFamily: theme.fontFamily,
               fontSize: theme.fontSize,
             ),
       // mermaid.js 12 relationship labels use the theme font.
       labelStyle = theme.look == MermaidLook.neo
           ? themeTextStyle(theme)
           : const SceneTextStyle(
               fontFamily: '"trebuchet ms", verdana, arial, sans-serif',
               fontSize: 14,
             );

  final ErDiagram diagram;
  final TextMeasurer measurer;
  final MermaidTheme theme;
  final ErConfig config;

  /// `elk` lays the diagram out with ELK (mermaid.js 12 `layout: elk`):
  /// orthogonal routes, ports spread along the entity sides. Any other
  /// value uses dagre.
  final String engine;
  final elk.ElkLayoutOptions? elkOptions;
  final bool straightenElkEdges;
  final bool orientFeedbackEdges;
  final LineHops lineHops;

  /// Attribute-cell text style (full `fontSize`, normal weight — matches
  /// unified `erBox`, which draws all cells at `config.fontSize`).
  final SceneTextStyle baseStyle;

  /// Entity-name header style (full `fontSize`, normal weight).
  final SceneTextStyle headerStyle;

  /// Relationship-edge label style (`styles.ts` `.edgeLabel .label` = 14px).
  final SceneTextStyle labelStyle;

  final boxes = <String, _EntityBox>{};

  /// The mermaid.js 12 `neo` look (palette entities, drop shadows, 2 px
  /// lines).
  bool get _neo => theme.look == MermaidLook.neo;

  /// Entity names, comments and relationship labels, with `<b>`/`<i>` runs.
  late final labels = RichLabels(measurer);

  /// Whether column [c] of [e]'s attribute table holds the comment, the one
  /// attribute cell the parser reduces to emphasis tags. Types keep their
  /// generic `<T>` as text.
  bool _isCommentColumn(ErEntity e, int c) =>
      e.attributes.any((x) => x.comment != null) &&
      c == _attributeCells(e).first.length - 1;

  RenderScene run() {
    var colorIndex = 0;
    for (final e in diagram.entities.values) {
      boxes[e.id] = _neo
          ? _measureNeoEntity(e, colorIndex++)
          : _measureEntity(e);
    }

    final g = dagre.DagreGraph();
    for (final b in boxes.values) {
      g.addNode(dagre.DagreNode(b.entity.id, width: b.width, height: b.height));
    }
    final labelSizes = <int, Size>{};
    for (var i = 0; i < diagram.relationships.length; i++) {
      final r = diagram.relationships[i];
      Size? size;
      if (r.label.isNotEmpty) {
        size = labels.measure(r.label, labelStyle, maxWidth: 150);
        labelSizes[i] = size;
      }
      if (r.from == r.to) continue;
      g.addEdge(
        dagre.DagreEdge(
          r.from,
          r.to,
          id: 'e$i',
          minLen: 1,
          width: size?.width ?? 0,
          height: size?.height ?? 0,
          labelPos: dagre.LabelPosition.center,
        ),
      );
    }

    dagre.DagreResult? result;
    ElkLayoutResult? elkResult;
    if (engine == 'elk') {
      elkResult = layoutWithElk(
        g,
        direction: diagram.direction,
        options: elkOptions ?? resolveElkConfig(''),
        edgeLabelText: {
          for (final i in labelSizes.keys)
            'e$i': diagram.relationships[i].label.text,
        },
        straightenEdges: straightenElkEdges,
        orientFeedbackEdges: orientFeedbackEdges,
      );
      for (final b in boxes.values) {
        final c = elkResult.center(b.entity.id);
        if (c != null) b.center = c;
      }
    } else {
      result = dagre.layout(
        g,
        dagre.DagreConfig(
          rankDir: switch (diagram.direction) {
            FlowDirection.tb => dagre.RankDir.ttb,
            FlowDirection.bt => dagre.RankDir.btt,
            FlowDirection.lr => dagre.RankDir.ltr,
            FlowDirection.rl => dagre.RankDir.rtl,
          },
          nodeSep: config.nodeSpacing,
          rankSep: config.rankSpacing,
        ),
      );
      for (final b in boxes.values) {
        b.center = result.graph.nodeMap[b.entity.id]!.position!.center;
      }
    }

    final edgeNodes = <SceneNode>[];
    final labelNodes = <SceneNode>[];
    final entityNodes = <SceneNode>[];

    final selfLoops = <String, int>{};
    // Index in [edgeNodes] → ELK route, for the neo rounded paths.
    final roundedRoutes = <int, LineJumpEdge>{};
    for (var i = 0; i < diagram.relationships.length; i++) {
      final r = diagram.relationships[i];
      final from = boxes[r.from]!;
      final to = boxes[r.to]!;

      List<Point> points;
      if (r.from == r.to) {
        final idx = selfLoops[r.from] ?? 0;
        selfLoops[r.from] = idx + 1;
        final rect = from.rect;
        final ext = 50.0 + idx * 18;
        points = [
          Point(rect.right, rect.center.y - rect.height / 4),
          Point(rect.right + ext, rect.center.y - rect.height / 4),
          Point(rect.right + ext, rect.center.y + rect.height / 4),
          Point(rect.right, rect.center.y + rect.height / 4),
        ];
      } else if (elkResult != null) {
        final route = elkResult.edgePoints('e$i');
        points = route == null || route.length < 2
            ? [
                intersectRect(from.rect, to.center),
                intersectRect(to.rect, from.center),
              ]
            : clipElkRouteToRects(route, from.rect, to.rect);
      } else {
        final dagreEdge = result!.graph.findEdgeById('e$i')!;
        points = List<Point>.from(dagreEdge.points);
        if (points.length < 2) points = [from.center, to.center];
        points[0] = intersectRect(from.rect, points[1]);
        points[points.length - 1] = intersectRect(
          to.rect,
          points[points.length - 2],
        );
      }
      final elkRoute = elkResult != null && r.from != r.to;
      // The route before marker shortening; line hops are found on it.
      final route = List<Point>.of(points);

      final startTip = points.first;
      final startDir = direction(points[1], startTip);
      final endTip = points.last;
      final endDir = direction(points[points.length - 2], endTip);
      // Crow's foot markers sit between line end and entity; shorten line.
      // mermaid.js 12 (`neo`) runs the line up to the entity under the
      // marker (`markerOffsets2` has no ER entries).
      if (!_neo) {
        points[0] = startTip - startDir * _markerLen;
        points[points.length - 1] = endTip - endDir * _markerLen;
      }
      if (elkRoute && _neo) {
        roundedRoutes[edgeNodes.length] = LineJumpEdge(
          points: route,
          drawPoints: points,
        );
      }

      edgeNodes.add(
        SceneGroup(
          id: 'rel_${r.from}_${r.to}_$i',
          role: SceneGroupRole.edge,
          semanticLabel: r.label.isEmpty ? null : r.label.text,
          children: [
            SceneShape(
              geometry: PathGeometry(
                points.length == 2 || elkRoute
                    ? [
                        MoveTo(points[0]),
                        for (final p in points.skip(1)) LineTo(p),
                      ]
                    : curveBasis(points),
              ),
              stroke: _neo
                  // The inline neo dash (2 on, 2 off) beats `8,8`.
                  ? SceneStroke(
                      color: theme.lineColor,
                      width: theme.strokeWidth,
                      dash: r.identifying ? null : const [2, 2],
                    )
                  : SceneStroke(
                      color: theme.lineColor,
                      width: 1,
                      // Upstream non-identifying lines use stroke-dasharray 8,8.
                      dash: r.identifying ? null : const [8, 8],
                    ),
            ),
            ..._crowsFoot(r.cardFrom, startTip, startDir, start: true),
            ..._crowsFoot(r.cardTo, endTip, endDir, start: false),
          ],
        ),
      );

      final labelSize = labelSizes[i];
      if (labelSize != null) {
        final c = r.from == r.to
            ? Point(
                points[1].x + 8 + labelSize.width / 2,
                (points[1].y + points[2].y) / 2,
              )
            : elkRoute
            ? elkResult.labelCenter('e$i') ?? polylineMidpoint(points)
            : _midpoint(points);
        labelNodes.add(
          SceneGroup(
            id: 'rellabel_$i',
            role: SceneGroupRole.edgeLabel,
            children: [
              if (_neo)
                // mermaid.js 12: `.labelBkg` = erEdgeLabelBackground behind
                // the text block only.
                SceneShape(
                  geometry: RectGeometry(
                    Rect.fromCenter(c, labelSize.width, labelSize.height),
                  ),
                  fill: SceneFill(theme.erEdgeLabelBackground ?? theme.mainBkg),
                )
              else
                SceneShape(
                  geometry: RectGeometry(
                    Rect.fromCenter(
                      c,
                      labelSize.width + 4,
                      labelSize.height + 2,
                    ),
                  ),
                  // `.relationshipLabelBox` = tertiaryColor @ opacity 0.7.
                  fill: SceneFill(_tertiaryColor.withOpacity(0.7)),
                ),
              ...labels.paint(
                r.label,
                bounds: Rect.fromCenter(c, labelSize.width, labelSize.height),
                style: labelStyle,
                // `.edgeLabel .label` fill = nodeBorder; mermaid.js 12 uses
                // the text colour.
                color: _neo ? theme.textColor : theme.nodeBorder,
                maxWidth: 150,
              ),
            ],
          ),
        );
      }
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

    for (final b in boxes.values) {
      entityNodes.add(_buildEntity(b));
    }

    var nodes = <SceneNode>[...edgeNodes, ...labelNodes, ...entityNodes];
    var bounds = sceneBounds(nodes) ?? const Rect.fromLTWH(0, 0, 100, 100);

    final title = diagram.title;
    if (title != null && title.isNotEmpty) {
      final size = measurer.measure(title, headerStyle);
      final node = SceneText(
        text: title,
        // Upstream titleTopMargin default = 25.
        bounds: Rect.fromLTWH(
          bounds.center.x - size.width / 2,
          bounds.top - size.height - config.titleTopMargin,
          size.width,
          size.height,
        ),
        style: headerStyle,
        color: theme.titleColor,
      );
      nodes = [...nodes, node];
      bounds = bounds.union(node.bounds);
    }

    final dx = _diagramPadding - bounds.left;
    final dy = _diagramPadding - bounds.top;
    return RenderScene(
      size: Size(
        bounds.width + 2 * _diagramPadding,
        bounds.height + 2 * _diagramPadding,
      ),
      background: theme.background,
      nodes: [for (final n in nodes) translateSceneNode(n, dx, dy)],
    );
  }

  // --- entity table -----------------------------------------------------------

  List<List<LabelText>> _attributeCells(ErEntity e) => [
    for (final a in e.attributes)
      [
        LabelText(a.type),
        LabelText(a.name),
        if (e.attributes.any((x) => x.keys.isNotEmpty))
          LabelText(a.keys.join(',')),
        if (e.attributes.any((x) => x.comment != null))
          a.comment ?? LabelText.empty,
      ],
  ];

  _EntityBox _measureEntity(ErEntity e) {
    final headerSize = labels.measure(e.label, headerStyle);
    // erBox: nameBBox.height += TEXT_PADDING.
    final headerHeight = headerSize.height + config.entityPadding;
    final cells = _attributeCells(e);

    if (cells.isEmpty) {
      // Attribute-less entity: drawRect with labelPaddingX = PADDING,
      // labelPaddingY = PADDING * 1.5, then clamp width to minEntityWidth.
      var width = headerSize.width + config.diagramPadding * 2;
      if (width < config.minEntityWidth) width = config.minEntityWidth;
      final height = math.max(
        headerSize.height + config.diagramPadding * 1.5 * 2,
        config.minEntityHeight,
      );
      return _EntityBox(e, width, height, const [], const [], headerHeight);
    }

    final colCount = cells.first.length;
    final colWidths = List<double>.filled(colCount, 0);
    final rowHeights = <double>[];
    for (final row in cells) {
      var rowH = 0.0;
      for (var c = 0; c < row.length; c++) {
        final size = _isCommentColumn(e, c)
            ? labels.measure(row[c], baseStyle)
            : measurer.measure(row[c].text, baseStyle);
        // erBox adds PADDING once per column, TEXT_PADDING once per row.
        colWidths[c] = math.max(
          colWidths[c],
          size.width + config.diagramPadding,
        );
        rowH = math.max(rowH, size.height);
      }
      rowHeights.add(rowH + config.entityPadding);
    }
    // w = max(headerBBox.width + PADDING*2, node.width, sum(colWidths)).
    var width = math.max(
      headerSize.width + config.diagramPadding * 2,
      colWidths.fold(0.0, (a, b) => a + b),
    );
    width = math.max(width, config.minEntityWidth);
    // Stretch the last column to fill the box.
    final total = colWidths.fold(0.0, (a, b) => a + b);
    if (total < width) colWidths[colCount - 1] += width - total;
    // h = sum(rowHeights) + nameBBox.height, floored at minEntityHeight.
    var height = headerHeight + rowHeights.fold(0.0, (a, b) => a + b);
    if (height < config.minEntityHeight) {
      // The floor grows the box, so grow the rows with it: the attribute bands
      // are drawn from these heights, and leaving them short would paint a
      // blank strip across the bottom of the entity.
      final extra = (config.minEntityHeight - height) / rowHeights.length;
      for (var i = 0; i < rowHeights.length; i++) {
        rowHeights[i] += extra;
      }
      height = config.minEntityHeight;
    }
    return _EntityBox(e, width, height, colWidths, rowHeights, headerHeight);
  }

  /// Horizontal cell padding and vertical row padding of a mermaid.js 12
  /// entity with attributes. `erBox.ts` multiplies both by 1.25 because the
  /// global `htmlLabels` is unset in mermaid 12 (rows are 21 + 18.75 px).
  double get _neoCellPadding => config.customDiagramPadding
      ? config.diagramPadding
      : config.diagramPadding * 1.25;
  double get _neoRowPadding => config.customEntityPadding
      ? config.entityPadding
      : config.entityPadding * 1.25;

  /// An entity measured as mermaid.js 12.4.1 `erBox.ts` does.
  _EntityBox _measureNeoEntity(ErEntity e, int colorIndex) {
    final headerSize = labels.measure(e.label, headerStyle);
    final cells = _attributeCells(e);

    if (cells.isEmpty) {
      // `drawRect` with labelPaddingX = PADDING, labelPaddingY = 1.5 PADDING
      // and the minimum entity width; no minimum height.
      final width = math.max(
        headerSize.width + config.diagramPadding * 2,
        config.minEntityWidth,
      );
      // `minEntityHeight` has no effect upstream; the port keeps it as a
      // floor (the 75 px default is below the 81 px mermaid 12 renders).
      final height = math.max(
        headerSize.height + config.diagramPadding * 3,
        config.minEntityHeight,
      );
      return _EntityBox(
        e,
        width,
        height,
        const [],
        const [],
        height,
        colorIndex: colorIndex,
      );
    }

    final padding = _neoCellPadding;
    final headerHeight = headerSize.height + _neoRowPadding;
    final colCount = cells.first.length;
    final colWidths = List<double>.filled(colCount, 0);
    final rowHeights = <double>[];
    var widestText = headerSize.width;
    for (final row in cells) {
      var rowH = 0.0;
      for (var c = 0; c < row.length; c++) {
        final size = _isCommentColumn(e, c)
            ? labels.measure(row[c], baseStyle)
            : measurer.measure(row[c].text, baseStyle);
        colWidths[c] = math.max(colWidths[c], size.width + padding);
        rowH = math.max(rowH, size.height);
        widestText = math.max(widestText, size.width);
      }
      rowHeights.add(rowH + _neoRowPadding);
    }
    // A name wider than the columns widens every column by the same share.
    final columns = colWidths.fold(0.0, (a, b) => a + b);
    final difference = headerSize.width + padding * 2 - columns;
    if (difference > 0) {
      for (var c = 0; c < colCount; c++) {
        colWidths[c] += difference / colCount;
      }
    }
    final total = colWidths.fold(0.0, (a, b) => a + b);
    final width = math.max(widestText + padding * 2, total);
    if (total < width) colWidths[colCount - 1] += width - total;
    var height = headerHeight + rowHeights.fold(0.0, (a, b) => a + b);
    if (height < config.minEntityHeight) {
      final extra = (config.minEntityHeight - height) / rowHeights.length;
      for (var i = 0; i < rowHeights.length; i++) {
        rowHeights[i] += extra;
      }
      height = config.minEntityHeight;
    }
    return _EntityBox(
      e,
      width,
      height,
      colWidths,
      rowHeights,
      headerHeight,
      colorIndex: colorIndex,
    );
  }

  /// An entity in the mermaid.js 12 `neo` look: the palette slot fills the
  /// whole table (no row stripes; redux-color defines no `rowOdd`/`rowEven`)
  /// and colours the outline, the row borders and the column dividers at
  /// 2 px. `style` and `classDef` win over the palette, the slot stays.
  SceneGroup _buildNeoEntity(_EntityBox b) {
    final rect = b.rect;
    final cells = _attributeCells(b.entity);
    final style = _resolveStyle(b.entity);
    final palette = theme.hasItemPalette;
    final fill =
        style.fill ?? paletteBackground(theme, b.colorIndex) ?? theme.mainBkg;
    final stroke = SceneStroke(
      color:
          style.stroke ??
          paletteBorder(theme, b.colorIndex) ??
          theme.nodeBorder,
      width: style.strokeWidth ?? theme.strokeWidth,
    );
    final textColor = style.color ?? theme.textColor;
    final headerSize = labels.measure(b.entity.label, headerStyle);
    final shadow = neoNodeShadow(theme);
    final children = <SceneNode>[
      SceneShape(
        geometry: RectGeometry(rect),
        fill: SceneFill(fill),
        stroke: stroke,
        shadow: shadow,
      ),
      ...labels.paint(
        b.entity.label,
        bounds: Rect.fromLTWH(
          rect.left,
          rect.top + (b.headerHeight - headerSize.height) / 2,
          rect.width,
          headerSize.height,
        ),
        style: headerStyle,
        color: textColor,
      ),
    ];
    final padding = _neoCellPadding;
    var y = rect.top + b.headerHeight;
    for (var rIdx = 0; rIdx < cells.length; rIdx++) {
      final rowH = b.rowHeights[rIdx];
      final rowFill = style.fill != null || palette
          ? fill
          : (rIdx + 1).isEven
          ? theme.rowEven
          : theme.rowOdd;
      children.add(
        SceneShape(
          geometry: RectGeometry(Rect.fromLTWH(rect.left, y, rect.width, rowH)),
          fill: SceneFill(rowFill),
          stroke: stroke,
        ),
      );
      var x = rect.left;
      for (var c = 0; c < cells[rIdx].length; c++) {
        final cell = cells[rIdx][c];
        if (cell.text.isNotEmpty) {
          final comment = _isCommentColumn(b.entity, c);
          final size = comment
              ? labels.measure(cell, baseStyle)
              : measurer.measure(cell.text, baseStyle);
          final bounds = Rect.fromLTWH(
            x + padding / 2,
            y + (rowH - size.height) / 2,
            size.width,
            size.height,
          );
          if (comment) {
            children.addAll(
              labels.paint(
                cell,
                bounds: bounds,
                style: baseStyle,
                color: textColor,
                align: SceneTextAlign.left,
              ),
            );
          } else {
            children.add(
              SceneText(
                text: cell.text,
                bounds: bounds,
                style: baseStyle,
                color: textColor,
                align: SceneTextAlign.left,
              ),
            );
          }
        }
        x += b.colWidths[c];
      }
      y += rowH;
    }
    // Column dividers.
    var x = rect.left;
    for (var c = 0; c < b.colWidths.length - 1; c++) {
      x += b.colWidths[c];
      children.add(
        SceneShape(
          geometry: PathGeometry([
            MoveTo(Point(x, rect.top + b.headerHeight)),
            LineTo(Point(x, rect.bottom)),
          ]),
          stroke: stroke,
        ),
      );
    }
    return SceneGroup(
      id: b.entity.id,
      semanticLabel: b.entity.label.text,
      children: children,
    );
  }

  SceneGroup _buildEntity(_EntityBox b) {
    if (_neo) return _buildNeoEntity(b);
    final rect = b.rect;
    final cells = _attributeCells(b.entity);
    final style = _resolveStyle(b.entity);
    final headerSize = labels.measure(b.entity.label, headerStyle);
    final labelBounds = cells.isEmpty
        ? Rect.fromLTWH(
            rect.left,
            rect.center.y - headerSize.height / 2,
            rect.width,
            headerSize.height,
          )
        : Rect.fromLTWH(
            rect.left,
            rect.top + (b.headerHeight - headerSize.height) / 2,
            rect.width,
            headerSize.height,
          );
    final children = <SceneNode>[
      SceneShape(
        geometry: RectGeometry(rect),
        fill: SceneFill(style.fill ?? theme.mainBkg),
        stroke: SceneStroke(color: style.stroke ?? theme.nodeBorder, width: 1),
      ),
      ...labels.paint(
        b.entity.label,
        bounds: labelBounds,
        style: headerStyle,
        color: style.color ?? theme.textColor,
      ),
    ];
    var y = rect.top + b.headerHeight;
    for (var rIdx = 0; rIdx < cells.length; rIdx++) {
      final rowH = b.rowHeights[rIdx];
      // Upstream parity: contentRowIndex is 1-based, isEven = (index % 2 == 0).
      // First content row (index 1) is odd → rowOdd.
      final isEven = (rIdx + 1).isEven;
      children.add(
        SceneShape(
          geometry: RectGeometry(Rect.fromLTWH(rect.left, y, rect.width, rowH)),
          fill: SceneFill(isEven ? theme.rowEven : theme.rowOdd),
        ),
      );
      children.add(
        SceneShape(
          geometry: PathGeometry([
            MoveTo(Point(rect.left, y)),
            LineTo(Point(rect.right, y)),
          ]),
          stroke: SceneStroke(color: theme.nodeBorder, width: 0.7),
        ),
      );
      var x = rect.left;
      for (var c = 0; c < cells[rIdx].length; c++) {
        final cell = cells[rIdx][c];
        final text = cell.text;
        if (text.isNotEmpty && _isCommentColumn(b.entity, c)) {
          final size = labels.measure(cell, baseStyle);
          children.addAll(
            labels.paint(
              cell,
              bounds: Rect.fromLTWH(
                x + config.diagramPadding / 2,
                y + (rowH - size.height) / 2,
                size.width,
                size.height,
              ),
              style: baseStyle,
              color: style.color ?? theme.textColor,
              align: SceneTextAlign.left,
            ),
          );
        } else if (text.isNotEmpty) {
          final size = measurer.measure(text, baseStyle);
          children.add(
            SceneText(
              text: text,
              // Upstream starts text at PADDING / 2 so both sides keep space.
              bounds: Rect.fromLTWH(
                x + config.diagramPadding / 2,
                y + (rowH - size.height) / 2,
                size.width,
                size.height,
              ),
              style: baseStyle,
              color: style.color ?? theme.textColor,
              align: SceneTextAlign.left,
            ),
          );
        }
        x += b.colWidths[c];
      }
      y += rowH;
    }
    // Column separators.
    var x = rect.left;
    for (var c = 0; c < b.colWidths.length - 1; c++) {
      x += b.colWidths[c];
      children.add(
        SceneShape(
          geometry: PathGeometry([
            MoveTo(Point(x, rect.top + b.headerHeight)),
            LineTo(Point(x, rect.bottom)),
          ]),
          stroke: SceneStroke(color: theme.nodeBorder, width: 0.7),
        ),
      );
    }
    return SceneGroup(
      id: b.entity.id,
      semanticLabel: b.entity.label.text,
      children: children,
    );
  }

  // --- crow's foot markers ------------------------------------------------------

  /// Draws the crow's-foot marker for [card] with [tip] at the entity border.
  ///
  /// Geometry mirrors the upstream END markers in `erMarkers.js`: each marker
  /// is authored in a local frame where `lx` grows toward the entity (the
  /// marker's `refX` lands on the border) and `ly` is the perpendicular axis
  /// about `refY`. `_p(refX, refY, lx, ly)` maps that local frame to world:
  /// along the line via `dir` (which points inward toward the entity) and
  /// across it via `perp`. Stroke width 1, circle fill white (`.marker`).
  ///
  /// In the `neo` look the markers are drawn at 2 px with `mainBkg` circles,
  /// and the zero-or-more circle sits 27.5 (start) or 28 (end) px out
  /// instead of 30 (`markers.js` `*_neo`).
  List<SceneNode> _crowsFoot(
    ErCardinality card,
    Point tip,
    Point dir, {
    required bool start,
  }) {
    final perp = Point(-dir.y, dir.x);
    final stroke = SceneStroke(
      color: theme.lineColor,
      width: _neo ? theme.strokeWidth : 1,
    );

    Point p(double refX, double refY, double lx, double ly) =>
        tip - dir * (refX - lx) + perp * (ly - refY);

    SceneNode bars(double refX, double refY, List<double> xs) => SceneShape(
      geometry: PathGeometry([
        for (final lx in xs) ...[
          MoveTo(p(refX, refY, lx, refY - 9)),
          LineTo(p(refX, refY, lx, refY + 9)),
        ],
      ]),
      stroke: stroke,
    );
    SceneNode circle(double refX, double refY, double cx, double cy) =>
        SceneShape(
          geometry: CircleGeometry(p(refX, refY, cx, cy), 6),
          fill: SceneFill(_neo ? theme.mainBkg : const Color(0xffffffff)),
          stroke: stroke,
        );
    // Crow's foot: a leaf-shaped pair of quadratic arcs.
    // `M lx0,refY Q cx,(refY-18) wx,refY Q cx,(refY+18) lx0,refY`.
    SceneNode foot(
      double refX,
      double refY,
      double lx0,
      double cx,
      double wx,
    ) => SceneShape(
      geometry: PathGeometry([
        MoveTo(p(refX, refY, lx0, refY)),
        QuadTo(p(refX, refY, cx, refY - 18), p(refX, refY, wx, refY)),
        QuadTo(p(refX, refY, cx, refY + 18), p(refX, refY, lx0, refY)),
      ]),
      stroke: stroke,
    );

    switch (card) {
      case ErCardinality.onlyOne:
        // ONLY_ONE_END refX 18 refY 9: bars at 3 and 9.
        return [
          bars(18, 9, const [3, 9]),
        ];
      case ErCardinality.zeroOrOne:
        // ZERO_OR_ONE_END refX 30 refY 9: circle (9,9) + bar at 21.
        return [
          circle(30, 9, 9, 9),
          bars(30, 9, const [21]),
        ];
      case ErCardinality.oneOrMore:
        // ONE_OR_MORE_END refX 27 refY 18: bar at 3 + foot 9..45.
        return [
          bars(27, 18, const [3]),
          foot(27, 18, 9, 27, 45),
        ];
      case ErCardinality.zeroOrMore:
        // ZERO_OR_MORE_END refX 39 refY 18: circle (9,18) + foot 21..57.
        final circleX = !_neo
            ? 9.0
            : start
            ? 11.5
            : 11.0;
        return [circle(39, 18, circleX, 18), foot(39, 18, 21, 39, 57)];
    }
  }

  /// Resolves the effective fill/stroke/text color for [e] from its attached
  /// classes (`classDef`) and inline `style` declarations (inline wins).
  _EntityStyle _resolveStyle(ErEntity e) {
    Color? fill;
    Color? stroke;
    Color? color;
    double? strokeWidth;
    void apply(List<String> decls) {
      for (final decl in decls) {
        final i = decl.indexOf(':');
        if (i < 0) continue;
        final key = decl.substring(0, i).trim().toLowerCase();
        final value = decl.substring(i + 1).trim();
        if (key == 'stroke-width') {
          strokeWidth =
              double.tryParse(value.replaceAll('px', '').trim()) ?? strokeWidth;
          continue;
        }
        final parsed = Color.tryParse(value);
        if (parsed == null) continue;
        switch (key) {
          case 'fill':
            fill = parsed;
          case 'stroke':
            stroke = parsed;
          case 'color':
            color = parsed;
        }
      }
    }

    for (final cls in e.cssClasses) {
      final def = diagram.classDefs[cls];
      if (def != null) apply(def);
    }
    apply(e.cssStyles);
    return _EntityStyle(
      fill: fill,
      stroke: stroke,
      color: color,
      strokeWidth: strokeWidth,
    );
  }

  Point _midpoint(List<Point> pts) {
    if (pts.length.isOdd) return pts[pts.length ~/ 2];
    final a = pts[pts.length ~/ 2 - 1];
    final b = pts[pts.length ~/ 2];
    return Point((a.x + b.x) / 2, (a.y + b.y) / 2);
  }
}
