/// C4 diagrams (C4Context / C4Container / C4Component / C4Dynamic):
/// model, parser and layout — one file.
///
/// Reference: upstream c4 jison grammar + c4Renderer. Upstream uses a bespoke
/// row-packing grid (shapes packed left-to-right, wrapping after
/// `c4ShapeInRow`=4; boundaries `c4BoundaryInRow`=2 per row). This port mirrors
/// that packing rather than a rank layout.
library;

import 'dart:math' as math;

import '../../color.dart';
import '../../config_values.dart';
import '../../directives.dart';
import '../../edge_geometry.dart';
import '../../detect.dart';
import '../../geometry.dart';
import '../../ir/scene.dart';
import '../../ir/scene_utils.dart';
import '../../parse_error.dart';
import '../../text/html_tags.dart';
import '../../text/text_measurer.dart';
import '../../text/text_style.dart';
import '../../theme/theme.dart';

final _c4NamedArgPrefix = RegExp(r'^\$\w+\s*=');
final _c4Header = RegExp(
  r'^C4(Context|Container|Component|Dynamic|Deployment)\b',
);
final _c4Title = RegExp(r'^title\s+(.+)$');
final _c4Boundary = RegExp(
  r'^(Enterprise_Boundary|System_Boundary|Container_Boundary|Boundary|Deployment_Node|Node|Node_L|Node_R)\s*\((.*)\)\s*\{$',
);
final _c4Element = RegExp(r'^(\w+)\s*\((.*)\)\s*$');
final _c4Relation = RegExp(
  r'^(Bi)?Rel(_[UDLR]|_Up|_Down|_Left|_Right|_Back)?$',
);
final _c4AccDescr = RegExp(r'^acc(Title|Descr)\s*[:{]');
final _c4CamelBoundary = RegExp(r'(?<=[a-z])(?=[A-Z])');
final _c4NamedArg = RegExp(r'^\$?(\w+)\s*=\s*(.*)$');

/// The C4 diagram subtype (header keyword). Drives C4Dynamic auto-numbering.
enum C4Subtype { context, container, component, dynamic, deployment }

class C4Diagram {
  const C4Diagram({
    required this.nodes,
    required this.boundaries,
    required this.rels,
    this.title,
    this.subtype = C4Subtype.context,
  });

  final Map<String, C4Node> nodes;
  final List<C4Boundary> boundaries;
  final List<C4Rel> rels;
  final String? title;
  final C4Subtype subtype;
}

enum C4Kind {
  person,
  personExt,
  system,
  systemExt,
  container,
  component,
  db,
  queue,
}

class C4Node {
  const C4Node({
    required this.id,
    required this.kind,
    required this.label,
    this.description = '',
    this.technology = '',
    this.external = false,
    this.styleKey,
    this.boundary,
    this.bgColor,
    this.fontColor,
    this.borderColor,
  });

  final String id;
  final C4Kind kind;
  final String label;
  final String description;
  final String technology;

  /// True for any `*_Ext` element (incl. ext db/queue, which collapse into the
  /// [C4Kind.db]/[C4Kind.queue] kinds but keep their external gray coloring).
  final bool external;
  final String? styleKey;
  final String? boundary;

  /// `UpdateElementStyle` overrides ($bgColor / $fontColor / $borderColor).
  final Color? bgColor;
  final Color? fontColor;
  final Color? borderColor;

  C4Node copyWith({Color? bgColor, Color? fontColor, Color? borderColor}) =>
      C4Node(
        id: id,
        kind: kind,
        label: label,
        description: description,
        technology: technology,
        external: external,
        styleKey: styleKey,
        boundary: boundary,
        bgColor: bgColor ?? this.bgColor,
        fontColor: fontColor ?? this.fontColor,
        borderColor: borderColor ?? this.borderColor,
      );
}

class C4Boundary {
  const C4Boundary({
    required this.id,
    required this.label,
    this.type = '',
    this.description = '',
    this.parent,
    this.isNode = false,
    this.bgColor,
    this.borderColor,
    this.fontColor,
  });

  final String id;
  final String label;
  final String type;
  final String description;
  final String? parent;

  /// Deployment/Node boundaries use a solid border upstream.
  final bool isNode;

  /// `UpdateBoundaryStyle` overrides ($bgColor / $borderColor / $fontColor).
  final Color? bgColor;
  final Color? borderColor;
  final Color? fontColor;

  C4Boundary copyWith({Color? bgColor, Color? borderColor, Color? fontColor}) =>
      C4Boundary(
        id: id,
        label: label,
        type: type,
        description: description,
        parent: parent,
        isNode: isNode,
        bgColor: bgColor ?? this.bgColor,
        borderColor: borderColor ?? this.borderColor,
        fontColor: fontColor ?? this.fontColor,
      );
}

class C4Rel {
  const C4Rel({
    required this.from,
    required this.to,
    required this.label,
    this.technology = '',
    this.bidirectional = false,
    this.backwards = false,
    this.textColor,
    this.lineColor,
    this.offsetX = 0,
    this.offsetY = 0,
  });

  final String from;
  final String to;
  final String label;
  final String technology;
  final bool bidirectional;

  /// `Rel_Back`: start marker only, no end marker.
  final bool backwards;

  /// `UpdateRelStyle` overrides ($textColor / $lineColor).
  final Color? textColor;
  final Color? lineColor;
  final double offsetX;
  final double offsetY;

  C4Rel copyWith({
    Color? textColor,
    Color? lineColor,
    double? offsetX,
    double? offsetY,
  }) => C4Rel(
    from: from,
    to: to,
    label: label,
    technology: technology,
    bidirectional: bidirectional,
    backwards: backwards,
    textColor: textColor ?? this.textColor,
    lineColor: lineColor ?? this.lineColor,
    offsetX: offsetX ?? this.offsetX,
    offsetY: offsetY ?? this.offsetY,
  );
}

C4Diagram parseC4Diagram(String source) {
  final frontTitle = frontmatterTitle(source);
  final text = stripMetadata(source);
  final nodes = <String, C4Node>{};
  final boundaries = <C4Boundary>[];
  final rels = <C4Rel>[];
  String? title = frontTitle;
  var seenHeader = false;
  var subtype = C4Subtype.context;
  final boundaryStack = <String>[];

  // Split on commas outside quotes; returns the raw (still-quoted) tokens.
  List<String> rawArgs(String s) {
    final out = <String>[];
    final buf = StringBuffer();
    var inQuote = false;
    for (var i = 0; i < s.length; i++) {
      final c = s[i];
      if (c == '"') inQuote = !inQuote;
      if (c == ',' && !inQuote) {
        out.add(buf.toString());
        buf.clear();
      } else {
        buf.write(c);
      }
    }
    out.add(buf.toString());
    return out;
  }

  // C4 labels may embed `<br/>`; `'` is ordinary text here, never a quote.
  String unquoteLabel(String a) =>
      unquote(a, singleQuotes: false).replaceAll(htmlLineBreak, '\n');

  List<String> args(String s) => [for (final a in rawArgs(s)) unquoteLabel(a)];

  // Positional args only: drops `$key=value` named args (e.g. $sprite, $tags,
  // $link, $type) so trailing/extra named args don't get mistaken for
  // label/desc/tech. Tested against the raw token so a quoted value such as
  // "$5 / item" is never dropped.
  final namedArg = _c4NamedArgPrefix;
  List<String> positional(String s) => [
    for (final a in rawArgs(s))
      if (!namedArg.hasMatch(a.trim())) unquoteLabel(a),
  ];

  final lines = text.split('\n');
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i].trim();
    final comment = line.indexOf('%%');
    if (comment >= 0) line = line.substring(0, comment).trim();
    if (line.isEmpty) continue;
    if (!seenHeader) {
      final h = _c4Header.firstMatch(line);
      if (h == null) {
        throw MermaidParseException('expected a C4 header', line: i + 1);
      }
      subtype = switch (h.group(1)!) {
        'Container' => C4Subtype.container,
        'Component' => C4Subtype.component,
        'Dynamic' => C4Subtype.dynamic,
        'Deployment' => C4Subtype.deployment,
        _ => C4Subtype.context,
      };
      seenHeader = true;
      continue;
    }
    Match? m;
    m = _c4Title.firstMatch(line);
    if (m != null) {
      title = m.group(1)!.trim();
      continue;
    }
    if (line == '}') {
      if (boundaryStack.isEmpty) {
        throw MermaidParseException('"}" without open boundary', line: i + 1);
      }
      boundaryStack.removeLast();
      continue;
    }
    // Boundary(id, "label" [, "type"]) {
    m = _c4Boundary.firstMatch(line);
    if (m != null) {
      final fn = m.group(1)!;
      final a = positional(m.group(2)!);
      final id = a[0];
      // Upstream default boundary type per keyword (drawn as a `[type]` line).
      final defaultType = switch (fn) {
        'Enterprise_Boundary' => 'Enterprise',
        'System_Boundary' => 'System',
        'Container_Boundary' => 'Container',
        'Deployment_Node' || 'Node' || 'Node_L' || 'Node_R' => 'Node',
        _ => '',
      };
      boundaries.add(
        C4Boundary(
          id: id,
          label: a.length > 1 ? a[1] : id,
          type: a.length > 2 ? a[2] : defaultType,
          description: a.length > 3 ? a[3] : '',
          parent: boundaryStack.isEmpty ? null : boundaryStack.last,
          // The keyword decides both: only node keywords default to 'Node'.
          isNode: defaultType == 'Node',
        ),
      );
      boundaryStack.add(id);
      continue;
    }
    // Element: Kind(id, "label" [, "description"/"technology" ...])
    m = _c4Element.firstMatch(line);
    if (m != null) {
      final fn = m.group(1)!;
      // `a` for the Update* handlers keeps the $key=value tokens; element/rel
      // parsing uses `p` which drops them (sprite/tags/link tolerance).
      final a = args(m.group(2)!);
      final p = positional(m.group(2)!);
      final isExt = fn.contains('_Ext');
      C4Kind? kind = switch (fn) {
        'Person' => C4Kind.person,
        'Person_Ext' => C4Kind.personExt,
        'System' ||
        'SystemDb' ||
        'SystemQueue' ||
        'System_Ext' ||
        'SystemDb_Ext' ||
        'SystemQueue_Ext' =>
          fn.startsWith('SystemDb')
              ? C4Kind.db
              : (fn.startsWith('SystemQueue')
                    ? C4Kind.queue
                    : (isExt ? C4Kind.systemExt : C4Kind.system)),
        'Container' ||
        'ContainerDb' ||
        'ContainerQueue' ||
        'Container_Ext' ||
        'ContainerDb_Ext' ||
        'ContainerQueue_Ext' =>
          fn.startsWith('ContainerDb')
              ? C4Kind.db
              : (fn.startsWith('ContainerQueue')
                    ? C4Kind.queue
                    : C4Kind.container),
        'Component' ||
        'ComponentDb' ||
        'ComponentQueue' ||
        'Component_Ext' ||
        'ComponentDb_Ext' ||
        'ComponentQueue_Ext' =>
          fn.startsWith('ComponentDb')
              ? C4Kind.db
              : (fn.startsWith('ComponentQueue')
                    ? C4Kind.queue
                    : C4Kind.component),
        _ => null,
      };
      if (kind != null) {
        if (p.isEmpty) {
          throw MermaidParseException('$fn needs arguments', line: i + 1);
        }
        final hasTechn =
            fn.startsWith('Container') || fn.startsWith('Component');
        nodes[p[0]] = C4Node(
          id: p[0],
          kind: kind,
          label: p.length > 1 ? p[1] : p[0],
          external: isExt,
          styleKey: _c4StyleKey(fn),
          technology: hasTechn && p.length > 2 ? p[2] : '',
          description: p.length > (hasTechn ? 3 : 2)
              ? p.last
              : (p.length > 2 && !hasTechn ? p[2] : ''),
          boundary: boundaryStack.isEmpty ? null : boundaryStack.last,
        );
        continue;
      }
      // Rel(from, to, "label" [, "technology"]) and directional variants.
      if (_c4Relation.hasMatch(fn)) {
        if (p.length < 2) {
          throw MermaidParseException('$fn needs two endpoints', line: i + 1);
        }
        rels.add(
          C4Rel(
            from: p[0],
            to: p[1],
            label: p.length > 2 ? p[2] : '',
            technology: p.length > 3 ? p[3] : '',
            bidirectional: fn.startsWith('BiRel'),
            backwards: fn == 'Rel_Back',
          ),
        );
        continue;
      }
      // UpdateElementStyle(id, $bgColor=, $fontColor=, $borderColor=).
      if (fn == 'UpdateElementStyle' && a.isNotEmpty) {
        final kv = _styleArgs(a.skip(1));
        final id = a[0];
        final node = nodes[id];
        if (node != null) {
          nodes[id] = node.copyWith(
            bgColor: Color.tryParse(kv['bgColor'] ?? ''),
            fontColor: Color.tryParse(kv['fontColor'] ?? ''),
            borderColor: Color.tryParse(kv['borderColor'] ?? ''),
          );
        }
        continue;
      }
      // UpdateBoundaryStyle(id, $bgColor=, $borderColor=, $fontColor=).
      if (fn == 'UpdateBoundaryStyle' && a.isNotEmpty) {
        final kv = _styleArgs(a.skip(1));
        final id = a[0];
        for (var b = 0; b < boundaries.length; b++) {
          if (boundaries[b].id == id) {
            boundaries[b] = boundaries[b].copyWith(
              bgColor: Color.tryParse(kv['bgColor'] ?? ''),
              borderColor: Color.tryParse(kv['borderColor'] ?? ''),
              fontColor: Color.tryParse(kv['fontColor'] ?? ''),
            );
          }
        }
        continue;
      }
      // UpdateRelStyle relationship colors and annotation offsets.
      if (fn == 'UpdateRelStyle' && a.length >= 2) {
        final kv = _styleArgs(a.skip(2));
        for (var r = 0; r < rels.length; r++) {
          if (rels[r].from == a[0] && rels[r].to == a[1]) {
            rels[r] = rels[r].copyWith(
              textColor: Color.tryParse(kv['textColor'] ?? ''),
              lineColor: Color.tryParse(kv['lineColor'] ?? ''),
              offsetX: double.tryParse(kv['offsetX'] ?? ''),
              offsetY: double.tryParse(kv['offsetY'] ?? ''),
            );
          }
        }
        continue;
      }
      // Other Update* / LAYOUT hints: ignored.
      if (fn.startsWith('Update') || fn.toUpperCase().startsWith('LAYOUT')) {
        continue;
      }
    }
    if (_c4AccDescr.hasMatch(line)) continue;
    throw MermaidParseException('unrecognized statement "$line"', line: i + 1);
  }
  if (!seenHeader) {
    throw const MermaidParseException('empty C4 source');
  }
  return C4Diagram(
    nodes: nodes,
    boundaries: boundaries,
    rels: rels,
    title: title,
    subtype: subtype,
  );
}

String _c4StyleKey(String functionName) {
  final external = functionName.endsWith('_Ext');
  final base = external
      ? functionName.substring(0, functionName.length - 4)
      : functionName;
  final snake = base
      .replaceAllMapped(_c4CamelBoundary, (_) => '_')
      .toLowerCase();
  return external ? 'external_$snake' : snake;
}

/// Parses `$key="value"` / `$key=value` style args into a map (key without
/// the leading `$`).
Map<String, String> _styleArgs(Iterable<String> args) {
  final out = <String, String>{};
  for (final a in args) {
    final m = _c4NamedArg.firstMatch(a.trim());
    if (m != null) {
      var v = m.group(2)!.trim();
      if (v.length >= 2 && v.startsWith('"') && v.endsWith('"')) {
        v = v.substring(1, v.length - 1);
      }
      out[m.group(1)!] = v;
    }
  }
  return out;
}

// Upstream C4 default colors (config.schema.yaml `c4` block). Each kind has a
// distinct fill and border; external kinds use distinct grays.
const _white = Color(0xffffffff);

({Color fill, Color border}) _kindColors(C4Node n) {
  if (n.external) {
    return switch (n.kind) {
      C4Kind.personExt ||
      C4Kind.person => (fill: Color(0xff686868), border: Color(0xff8a8a8a)),
      C4Kind.systemExt ||
      C4Kind.system ||
      C4Kind.db ||
      C4Kind.queue => (fill: Color(0xff999999), border: Color(0xff8a8a8a)),
      C4Kind.container => (fill: Color(0xffb3b3b3), border: Color(0xffa6a6a6)),
      C4Kind.component => (fill: Color(0xffcccccc), border: Color(0xffbfbfbf)),
    };
  }
  return switch (n.kind) {
    C4Kind.person => (fill: Color(0xff08427b), border: Color(0xff073b6f)),
    C4Kind.personExt => (fill: Color(0xff686868), border: Color(0xff8a8a8a)),
    C4Kind.systemExt => (fill: Color(0xff999999), border: Color(0xff8a8a8a)),
    C4Kind.system ||
    C4Kind.db ||
    C4Kind.queue => (fill: Color(0xff1168bd), border: Color(0xff3c7fc0)),
    C4Kind.container => (fill: Color(0xff438dd5), border: Color(0xff3c7fc0)),
    C4Kind.component => (fill: Color(0xff85bbf0), border: Color(0xff78a8d8)),
  };
}

/// Upstream stereotype keyword drawn as `<<...>>` above the label.
String _stereotype(C4Node n) {
  final base = switch (n.kind) {
    C4Kind.person => 'person',
    C4Kind.personExt => 'external_person',
    C4Kind.system => 'system',
    C4Kind.systemExt => 'external_system',
    C4Kind.container => 'container',
    C4Kind.component => 'component',
    C4Kind.db => 'database',
    C4Kind.queue => 'queue',
  };
  return '<<$base>>';
}

/// Layout values consumed by Mermaid's C4 renderer.
class C4Config {
  const C4Config({
    this.diagramMarginX = 50,
    this.diagramMarginY = 10,
    this.c4ShapeMargin = 50,
    this.c4ShapePadding = 20,
    this.width = 216,
    this.height = 60,
    this.c4ShapeInRow = 4,
    this.nextLinePaddingX = 0,
    this.c4BoundaryInRow = 2,
    this.wrap = true,
    @Deprecated(
      'Mermaid.js 12.4.1 and this scene renderer do not read c4.wrapPadding.',
    )
    this.wrapPadding = 10,
    this.values = const {},
  });

  final double diagramMarginX, diagramMarginY;
  final double c4ShapeMargin, c4ShapePadding;
  final double width, height, nextLinePaddingX;
  final int c4ShapeInRow, c4BoundaryInRow;
  final bool wrap;

  /// Retained for source compatibility; the C4 renderers do not read it.
  @Deprecated(
    'Mermaid.js 12.4.1 and this scene renderer do not read c4.wrapPadding.',
  )
  final double wrapPadding;
  final Map<String, Object?> values;

  factory C4Config.fromSource(String source) {
    final values = resolveDiagramConfig(source, 'c4');
    int rowCount(String key, int fallback) {
      final value = values[key];
      if (value is num &&
          value.isFinite &&
          value >= 0 &&
          value == value.truncate()) {
        return math.max(1, value.floor());
      }
      return fallback;
    }

    double signedValue(String key, double fallback) {
      final value = values[key];
      return value is num && value.isFinite ? value.toDouble() : fallback;
    }

    return C4Config(
      diagramMarginX: nonNegativeDouble(values, 'diagramMarginX', 50),
      diagramMarginY: nonNegativeDouble(values, 'diagramMarginY', 10),
      c4ShapeMargin: nonNegativeDouble(values, 'c4ShapeMargin', 50),
      c4ShapePadding: nonNegativeDouble(values, 'c4ShapePadding', 20),
      width: nonNegativeDouble(values, 'width', 216),
      height: nonNegativeDouble(values, 'height', 60),
      c4ShapeInRow: rowCount('c4ShapeInRow', 4),
      nextLinePaddingX: signedValue('nextLinePaddingX', 0),
      c4BoundaryInRow: rowCount('c4BoundaryInRow', 2),
      wrap: boolValue(values, 'wrap', true),
      values: values,
    );
  }

  SceneTextStyle font(String prefix, {required double defaultSize}) {
    final rawSize = values['${prefix}FontSize'];
    final parsedSize = switch (rawSize) {
      num value when value.isFinite => value.toDouble(),
      String value => double.tryParse(value),
      _ => null,
    };
    final rawWeight = values['${prefix}FontWeight'];
    final parsedWeight = switch (rawWeight) {
      num value when value.isFinite => value.round(),
      String value when value == 'bold' => 700,
      String value when value == 'normal' => 400,
      String value => int.tryParse(value),
      _ => null,
    };
    return SceneTextStyle(
      fontFamily: stringValue(
        values,
        '${prefix}FontFamily',
        '"Open Sans", sans-serif',
      ),
      fontSize: parsedSize != null && parsedSize >= 0
          ? parsedSize
          : defaultSize,
      fontWeight: parsedWeight ?? 400,
    );
  }

  Color color(String key, Color fallback) {
    final raw = values[key];
    return raw is String ? Color.tryParse(raw) ?? fallback : fallback;
  }
}

/// Gap between a boundary's border and everything it holds: its contents on
/// all four sides and the header text drawn inside the top edge.
const _boundaryPadding = 14.0;

// A laid-out shape rectangle plus its precomputed text blocks.
class _ShapeBox {
  _ShapeBox(this.size, this.stereo, this.label, this.techn, this.desc);
  final Size size;
  final Size stereo;
  final Size label;
  final Size techn;
  final Size desc;
  late double x;
  late double y;
}

RenderScene layoutC4Diagram(
  C4Diagram diagram, {
  required TextMeasurer measurer,
  required MermaidTheme theme,
  C4Config config = const C4Config(),
}) {
  const pad = 12.0;
  // Stereotype line: fontSize-2, italic. Label: bold, fontSize+2. Techn line:
  // italic fontSize. Descr (personFont): normal fontSize.
  SceneTextStyle derived(
    SceneTextStyle base, {
    double sizeDelta = 0,
    int? weight,
    bool italic = false,
  }) => SceneTextStyle(
    fontFamily: base.fontFamily,
    fontSize: math.max(0, base.fontSize + sizeDelta),
    fontWeight: weight ?? base.fontWeight,
    italic: italic,
  );
  final relStyle = config.font('message', defaultSize: 12);
  final technStyle = derived(relStyle, italic: true);
  final boundaryBase = config.font('boundary', defaultSize: 14);
  final boundaryLabelStyle = SceneTextStyle(
    fontFamily: boundaryBase.fontFamily,
    fontSize: boundaryBase.fontSize + 2,
    fontWeight: 700,
  );
  final boundaryTypeStyle = boundaryBase;

  /// Space the header text needs inside the top of a boundary [width] wide.
  /// The description wraps to the same width the drawing pass uses, so a long
  /// one reserves every line it will occupy instead of just the first.
  double boundaryHeaderHeight(C4Boundary boundary, double width) {
    final textWidth = math.max(1.0, width - 2 * _boundaryPadding);
    var height = 6.0;
    if (boundary.label.isNotEmpty) {
      height += measurer.measure(boundary.label, boundaryLabelStyle).height + 2;
    }
    if (boundary.type.isNotEmpty) {
      height +=
          measurer.measure('[${boundary.type}]', boundaryTypeStyle).height + 2;
    }
    if (boundary.description.isNotEmpty) {
      height +=
          measurer
              .measure(
                boundary.description,
                boundaryTypeStyle,
                maxWidth: textWidth,
              )
              .height +
          2;
    }
    return height + 8;
  }

  // Measure each shape and compute its box (min 216x60, grows to content).
  final boxes = <String, _ShapeBox>{};
  for (final n in diagram.nodes.values) {
    final nodeStyle = config.font(n.styleKey ?? 'person', defaultSize: 14);
    final stereoStyle = derived(nodeStyle, sizeDelta: -2, italic: true);
    final labelStyle = derived(nodeStyle, sizeDelta: 2, weight: 700);
    final nodeTechnStyle = derived(nodeStyle, italic: true);
    final textLimit = math.max(1.0, config.width - config.c4ShapePadding * 2);
    final maxWidth = config.wrap ? textLimit : null;
    final stereo = measurer.measure(_stereotype(n), stereoStyle);
    final label = measurer.measure(n.label, labelStyle, maxWidth: maxWidth);
    final techn = n.technology.isEmpty
        ? Size.zero
        : measurer.measure(
            '[${n.technology}]',
            nodeTechnStyle,
            maxWidth: maxWidth,
          );
    final desc = n.description.isEmpty
        ? Size.zero
        : measurer.measure(n.description, nodeStyle, maxWidth: maxWidth);
    final isPerson = n.kind == C4Kind.person || n.kind == C4Kind.personExt;
    final imageH = isPerson ? 48.0 : 0.0;
    final contentW = [
      stereo.width,
      label.width,
      techn.width,
      desc.width,
    ].reduce(math.max);
    final w = math.max(config.width, contentW + config.c4ShapePadding * 2);
    final contentH =
        config.c4ShapePadding + // top padding above stereotype
        stereo.height +
        imageH +
        8 +
        label.height +
        (techn.height > 0 ? techn.height + 5 : 0) +
        (desc.height > 0 ? desc.height + 20 : 0) +
        config.c4ShapePadding;
    final h = math.max(config.height, contentH);
    boxes[n.id] = _ShapeBox(Size(w, h), stereo, label, techn, desc);
  }

  // ---- Row-packing layout (mirrors Bounds.insert / drawInsideBoundary). ----
  // Children of a given boundary (null = top level), preserving insertion order.
  final boundaryById = {for (final b in diagram.boundaries) b.id: b};
  final childBoundaries = <String?, List<C4Boundary>>{};
  for (final b in diagram.boundaries) {
    childBoundaries.putIfAbsent(b.parent, () => []).add(b);
  }
  final childNodes = <String?, List<C4Node>>{};
  for (final n in diagram.nodes.values) {
    childNodes.putIfAbsent(n.boundary, () => []).add(n);
  }

  final placedRects = <String, Rect>{}; // node id -> rect (absolute)
  final boundaryRects = <String, Rect>{};

  // Lays out a container's direct member shapes in rows of c4ShapeInRow,
  // starting at (originX, originY); returns the bounding rect of the packed
  // shapes (or null if none). Shapes are placed absolutely into placedRects.
  Rect? packShapes(List<C4Node> shapes, double originX, double originY) {
    if (shapes.isEmpty) return null;
    double startx = originX, stopx = originX, starty = originY, stopy = originY;
    double minX = double.infinity,
        minY = double.infinity,
        maxX = -double.infinity,
        maxY = -double.infinity;
    var cnt = 0;
    for (final n in shapes) {
      final box = boxes[n.id]!;
      cnt += 1;
      var sx = (startx == stopx)
          ? stopx + config.c4ShapeMargin
          : stopx + config.c4ShapeMargin * 2;
      var sy = starty + config.c4ShapeMargin * 2;
      if (cnt > config.c4ShapeInRow) {
        sx = startx + config.c4ShapeMargin + config.nextLinePaddingX;
        sy = stopy + config.c4ShapeMargin * 2;
        starty = stopy;
        cnt = 1;
      }
      final ex = sx + box.size.width;
      final ey = sy + box.size.height;
      box.x = sx;
      box.y = sy;
      placedRects[n.id] = Rect.fromLTWH(
        sx,
        sy,
        box.size.width,
        box.size.height,
      );
      startx = math.min(startx, sx);
      starty = math.min(starty, sy);
      stopx = math.max(stopx, ex);
      stopy = math.max(stopy, ey);
      minX = math.min(minX, sx);
      minY = math.min(minY, sy);
      maxX = math.max(maxX, ex);
      maxY = math.max(maxY, ey);
    }
    return Rect.fromLTRB(minX, minY, maxX, maxY);
  }

  // Moves everything a boundary holds (its shapes and its nested boundaries,
  // recursively) down by [dy], to open the gap its header needs.
  void shiftBoundaryContents(String boundaryId, double dy) {
    if (dy == 0) return;
    for (final n in childNodes[boundaryId] ?? const <C4Node>[]) {
      final rect = placedRects[n.id];
      if (rect != null) placedRects[n.id] = rect.translate(0, dy);
    }
    for (final sub in childBoundaries[boundaryId] ?? const <C4Boundary>[]) {
      final rect = boundaryRects[sub.id];
      if (rect != null) boundaryRects[sub.id] = rect.translate(0, dy);
      shiftBoundaryContents(sub.id, dy);
    }
  }

  // Recursively lays out a boundary's contents (shapes + nested boundaries),
  // starting at (originX, originY). Returns the inner content rect.
  Rect? layoutContainer(String? boundaryId, double originX, double originY) {
    Rect? acc;
    void include(Rect r) => acc = acc == null ? r : acc!.union(r);

    final shapes = childNodes[boundaryId] ?? const [];
    final shapeRect = packShapes(shapes, originX, originY);
    if (shapeRect != null) include(shapeRect);

    final subs = childBoundaries[boundaryId] ?? const [];
    if (subs.isNotEmpty) {
      // Boundaries are laid out c4BoundaryInRow per row, below the shapes.
      var rowStartY =
          (acc?.bottom ?? originY) +
          (shapeRect != null ? config.c4ShapeMargin : 0);
      var x = originX + config.diagramMarginX;
      var rowMaxBottom = rowStartY;
      for (var bi = 0; bi < subs.length; bi++) {
        if (bi != 0 && bi % config.c4BoundaryInRow == 0) {
          // New row of boundaries.
          rowStartY =
              rowMaxBottom + config.diagramMarginY + config.c4ShapeMargin;
          x = originX + config.diagramMarginX;
          rowMaxBottom = rowStartY;
        }
        // A boundary is exactly as wide as its contents, and the header wraps
        // to that width -- so lay the contents out at the unshifted origin
        // first, measure the header against the resulting width, then slide
        // the whole subtree down to make room for it.
        final packed = layoutContainer(
          subs[bi].id,
          x + _boundaryPadding,
          rowStartY + _boundaryPadding,
        );
        final width = packed == null
            ? config.width
            : packed.width + 2 * _boundaryPadding;
        final headerHeight = boundaryHeaderHeight(subs[bi], width);
        Rect rect;
        if (packed == null) {
          rect = Rect.fromLTWH(
            x,
            rowStartY,
            config.width,
            math.max(config.height, headerHeight + 2 * _boundaryPadding),
          );
        } else {
          shiftBoundaryContents(subs[bi].id, headerHeight);
          final inner = packed.translate(0, headerHeight);
          rect = Rect.fromLTRB(
            inner.left - _boundaryPadding,
            inner.top - _boundaryPadding - headerHeight,
            inner.right + _boundaryPadding,
            inner.bottom + _boundaryPadding,
          );
        }
        boundaryRects[subs[bi].id] = rect;
        include(rect);
        x = rect.right + config.diagramMarginX;
        rowMaxBottom = math.max(rowMaxBottom, rect.bottom);
      }
    }
    return acc;
  }

  layoutContainer(null, config.diagramMarginX, config.diagramMarginY);

  // Resolve final centers from placed rects.
  final centers = <String, Point>{};
  diagram.nodes.forEach((id, _) {
    final r = placedRects[id];
    if (r != null) centers[id] = r.center;
  });

  final clusterNodes = <SceneNode>[];
  final edgeNodes = <SceneNode>[];
  final labelNodes = <SceneNode>[];
  final elementNodes = <SceneNode>[];

  // ---- Boundaries (outermost first so nested ones paint on top). ----
  final orderedBoundaries =
      diagram.boundaries.where((b) => boundaryRects.containsKey(b.id)).toList()
        ..sort((a, b) {
          int depth(C4Boundary x) {
            var d = 0;
            var p = x.parent;
            while (p != null) {
              d++;
              p = boundaryById[p]?.parent;
            }
            return d;
          }

          return depth(a).compareTo(depth(b));
        });
  for (final b in orderedBoundaries) {
    final rect = boundaryRects[b.id]!;
    final borderColor = b.borderColor ?? const Color(0xff444444);
    final fontColor = b.fontColor ?? const Color(0xff444444);
    final children = <SceneNode>[
      SceneShape(
        geometry: RectGeometry(rect, rx: 2.5, ry: 2.5),
        fill: b.bgColor != null ? SceneFill(b.bgColor!) : null,
        stroke: SceneStroke(
          color: borderColor,
          dash: b.isNode ? null : const [7, 7],
        ),
      ),
    ];
    // Label near the top of the cluster rect (upstream label.Y). An unnamed
    // boundary reserves no label line, so it draws none either.
    var ty = rect.top + 6;
    if (b.label.isNotEmpty) {
      final labelSize = measurer.measure(b.label, boundaryLabelStyle);
      children.add(
        SceneText(
          text: b.label,
          bounds: Rect.fromLTWH(
            rect.center.x - labelSize.width / 2,
            ty,
            labelSize.width,
            labelSize.height,
          ),
          style: boundaryLabelStyle,
          color: fontColor,
        ),
      );
      ty += labelSize.height + 2;
    }
    if (b.type.isNotEmpty) {
      final s = measurer.measure('[${b.type}]', boundaryTypeStyle);
      children.add(
        SceneText(
          text: '[${b.type}]',
          bounds: Rect.fromLTWH(
            rect.center.x - s.width / 2,
            ty,
            s.width,
            s.height,
          ),
          style: boundaryTypeStyle,
          color: fontColor,
        ),
      );
      ty += s.height + 2;
    }
    if (b.description.isNotEmpty) {
      final s = measurer.measure(
        b.description,
        boundaryTypeStyle,
        maxWidth: rect.width - 2 * _boundaryPadding,
      );
      children.add(
        SceneText(
          text: b.description,
          bounds: Rect.fromLTWH(
            rect.center.x - s.width / 2,
            ty,
            s.width,
            s.height,
          ),
          style: boundaryTypeStyle,
          color: fontColor,
        ),
      );
    }
    clusterNodes.add(
      SceneGroup(
        id: 'boundary_${b.id}',
        role: SceneGroupRole.cluster,
        children: children,
      ),
    );
  }

  final boundaryHeaderRects = <Rect>[];
  for (final group in clusterNodes.whereType<SceneGroup>()) {
    final bounds = sceneBounds(group.children.whereType<SceneText>().toList());
    if (bounds != null) boundaryHeaderRects.add(bounds.inflate(4));
  }
  final relationAnnotationRects = <Rect>[];
  final relationSegments = <({Point start, Point end})>[];
  for (final relation in diagram.rels) {
    final fromRect = placedRects[relation.from];
    final toRect = placedRects[relation.to];
    if (fromRect == null || toRect == null) continue;
    final start = intersectRect(fromRect, toRect.center);
    final tip = intersectRect(toRect, fromRect.center);
    final dir = direction(start, tip);
    relationSegments.add((start: start, end: tip - dir * 9));
  }
  // `relationSegments` doubles as the obstacle list: a label must not sit on
  // another relation's stroke, nor on a boundary border.
  final obstacleSegments = relationSegments;
  for (final rect in boundaryRects.values) {
    final topLeft = Point(rect.left, rect.top);
    final topRight = Point(rect.right, rect.top);
    final bottomRight = Point(rect.right, rect.bottom);
    final bottomLeft = Point(rect.left, rect.bottom);
    obstacleSegments.addAll([
      (start: topLeft, end: topRight),
      (start: topRight, end: bottomRight),
      (start: bottomRight, end: bottomLeft),
      (start: bottomLeft, end: topLeft),
    ]);
  }
  Rect? commonBoundaryRect(C4Rel relation) {
    List<String> ancestors(String nodeId) {
      final result = <String>[];
      var boundary = diagram.nodes[nodeId]?.boundary;
      while (boundary != null) {
        result.add(boundary);
        boundary = boundaryById[boundary]?.parent;
      }
      return result;
    }

    final toAncestors = ancestors(relation.to).toSet();
    for (final boundary in ancestors(relation.from)) {
      if (toAncestors.contains(boundary)) return boundaryRects[boundary];
    }
    return null;
  }

  // Element boxes and boundary headers never move while relations are drawn,
  // so their obstruction rects are built once; only the labels placed so far
  // are re-read per relation.
  final staticObstructions = [
    ...placedRects.values.map((rect) => rect.inflate(4)),
    ...boundaryHeaderRects,
  ];
  bool overlapsObstruction(Rect candidate) =>
      staticObstructions.any((other) => rectsOverlap(candidate, other)) ||
      relationAnnotationRects.any((other) => rectsOverlap(candidate, other));

  // ---- Relations ----
  for (var i = 0; i < diagram.rels.length; i++) {
    final r = diagram.rels[i];
    if (!centers.containsKey(r.from) || !centers.containsKey(r.to)) continue;
    final fromRect = placedRects[r.from]!;
    final toRect = placedRects[r.to]!;
    final start = intersectRect(fromRect, toRect.center);
    var end = intersectRect(toRect, fromRect.center);
    final dir = direction(start, end);
    final tip = end;
    end = tip - dir * 9;
    final perp = Point(-dir.y, dir.x);
    final lineCol = r.lineColor ?? const Color(0xff444444);

    final children = <SceneNode>[
      SceneShape(
        geometry: PathGeometry([MoveTo(start), LineTo(end)]),
        stroke: SceneStroke(color: lineCol, width: 1),
      ),
    ];
    // End arrowhead unless Rel_Back.
    if (!r.backwards) {
      children.add(
        SceneShape(
          geometry: PolygonGeometry([
            tip,
            tip - dir * 10 + perp * 4.5,
            tip - dir * 10 - perp * 4.5,
          ]),
          fill: SceneFill(lineCol),
        ),
      );
    }
    // Start arrowhead for BiRel / Rel_Back.
    if (r.bidirectional || r.backwards) {
      final sdir = direction(end, start);
      final sperp = Point(-sdir.y, sdir.x);
      children.add(
        SceneShape(
          geometry: PolygonGeometry([
            start,
            start - sdir * 10 + sperp * 4.5,
            start - sdir * 10 - sperp * 4.5,
          ]),
          fill: SceneFill(lineCol),
        ),
      );
    }
    edgeNodes.add(
      SceneGroup(
        id: 'rel_${r.from}_${r.to}_$i',
        role: SceneGroupRole.edge,
        semanticLabel: r.label,
        children: children,
      ),
    );

    // Label at the midpoint (no background rect; C4Dynamic auto-numbers).
    final textColor = r.textColor ?? const Color(0xff444444);
    final labelText = diagram.subtype == C4Subtype.dynamic
        ? '${i + 1}: ${r.label}'
        : r.label;
    var mid = Point((start.x + tip.x) / 2, (start.y + tip.y) / 2);
    if (labelText.isNotEmpty || r.technology.isNotEmpty) {
      final labelSize = labelText.isEmpty
          ? Size.zero
          : measurer.measure(labelText, relStyle, maxWidth: 150);
      final technologySize = r.technology.isEmpty
          ? Size.zero
          : measurer.measure('[${r.technology}]', technStyle, maxWidth: 150);
      final gap = labelText.isNotEmpty && r.technology.isNotEmpty ? 2.0 : 0.0;
      // `$offsetX`/`$offsetY` move the label's anchor. Fold them in once here
      // rather than adding them to every candidate below: the offset is
      // loop-invariant, and folding it in keeps the search honest, since the
      // spot it reports clear is the spot the label actually lands on.
      mid = mid + Point(r.offsetX, r.offsetY);
      final annotationWidth = math.max(labelSize.width, technologySize.width);
      final annotationHeight = labelSize.height + gap + technologySize.height;
      final annotationTopOffset = labelText.isNotEmpty
          ? -labelSize.height / 2
          : -technologySize.height / 2;
      List<Rect> textBoundsAt(Point center) => [
        if (labelText.isNotEmpty)
          Rect.fromCenter(center, labelSize.width, labelSize.height),
        if (r.technology.isNotEmpty)
          Rect.fromCenter(
            Point(
              center.x,
              labelText.isEmpty
                  ? center.y
                  : center.y +
                        labelSize.height / 2 +
                        gap +
                        technologySize.height / 2,
            ),
            technologySize.width,
            technologySize.height,
          ),
      ];
      final commonBoundary = commonBoundaryRect(r);
      final containingBoundary = commonBoundary == null
          ? null
          : Rect.fromLTRB(
              commonBoundary.left + 4,
              commonBoundary.top + 4,
              commonBoundary.right - 4,
              commonBoundary.bottom - 4,
            );
      final primaryDirection = dir.x.abs() < 0.15
          ? const Point(1, 0)
          : dir.y.abs() < 0.15
          ? const Point(0, -1)
          : Point(-dir.y, dir.x);
      final directions = [primaryDirection, primaryDirection * -1];
      final candidates =
          <({Point mid, Rect bounds, double distance, int priority})>[];
      ({Point mid, Rect bounds, double distance, int priority})? fallback;
      for (
        var directionIndex = 0;
        directionIndex < directions.length;
        directionIndex++
      ) {
        final direction = directions[directionIndex];
        final xProjection = math.min(
          direction.x * -annotationWidth / 2,
          direction.x * annotationWidth / 2,
        );
        final yProjection = math.min(
          direction.y * annotationTopOffset,
          direction.y * (annotationTopOffset + annotationHeight),
        );
        final baseDistance = 4 - xProjection - yProjection;
        var found = false;
        for (var radius = 0; radius < 40 && !found; radius++) {
          for (
            var normalPass = 0;
            normalPass <= radius && !found;
            normalPass++
          ) {
            final slidePass = radius - normalPass;
            final slideOffsets = slidePass == 0
                ? const [0.0]
                : [slidePass * 8.0, slidePass * -8.0];
            for (final slideOffset in slideOffsets) {
              final normalDistance = baseDistance + normalPass * 8;
              final candidateMid =
                  mid + direction * normalDistance + dir * slideOffset;
              final candidateBounds = Rect.fromLTWH(
                candidateMid.x - annotationWidth / 2,
                candidateMid.y + annotationTopOffset,
                annotationWidth,
                annotationHeight,
              );
              final distance = math.sqrt(
                normalDistance * normalDistance + slideOffset * slideOffset,
              );
              fallback ??= (
                mid: candidateMid,
                bounds: candidateBounds,
                distance: distance,
                priority: directionIndex,
              );
              final textBounds = textBoundsAt(candidateMid);
              final crossesStroke = obstacleSegments.any(
                (segment) => textBounds.any(
                  (bounds) => _segmentIntersectsRect(
                    segment.start,
                    segment.end,
                    bounds.inflate(3),
                  ),
                ),
              );
              final insideBoundary =
                  containingBoundary == null ||
                  rectContainsRect(containingBoundary, candidateBounds);
              if (!crossesStroke &&
                  !overlapsObstruction(candidateBounds) &&
                  insideBoundary) {
                candidates.add((
                  mid: candidateMid,
                  bounds: candidateBounds,
                  distance: distance,
                  priority: directionIndex,
                ));
                found = true;
                break;
              }
            }
          }
        }
      }
      candidates.sort((a, b) {
        final distance = a.distance.compareTo(b.distance);
        return distance != 0 ? distance : a.priority.compareTo(b.priority);
      });
      final placement = candidates.isEmpty ? fallback! : candidates.first;
      mid = placement.mid;
      final annotationBounds = placement.bounds;
      relationAnnotationRects.add(annotationBounds.inflate(4));

      if (labelText.isNotEmpty) {
        labelNodes.add(
          SceneText(
            text: labelText,
            bounds: Rect.fromCenter(mid, labelSize.width, labelSize.height),
            style: relStyle,
            color: textColor,
          ),
        );
      }
      if (r.technology.isNotEmpty) {
        labelNodes.add(
          SceneText(
            text: '[${r.technology}]',
            bounds: Rect.fromCenter(
              Point(
                mid.x,
                labelText.isEmpty
                    ? mid.y
                    : mid.y +
                          labelSize.height / 2 +
                          gap +
                          technologySize.height / 2,
              ),
              technologySize.width,
              technologySize.height,
            ),
            style: technStyle,
            color: textColor,
          ),
        );
      }
    }
  }

  // ---- Element shapes ----
  diagram.nodes.forEach((id, n) {
    final box = boxes[id]!;
    final rect = placedRects[id]!;
    final colors = _kindColors(n);
    final prefix = n.styleKey ?? 'person';
    final fill = n.bgColor ?? config.color('${prefix}_bg_color', colors.fill);
    final border =
        n.borderColor ?? config.color('${prefix}_border_color', colors.border);
    final labelColor = n.fontColor ?? _white;
    final isPerson = n.kind == C4Kind.person || n.kind == C4Kind.personExt;
    final nodeStyle = config.font(prefix, defaultSize: 14);
    final stereoStyle = derived(nodeStyle, sizeDelta: -2, italic: true);
    final labelStyle = derived(nodeStyle, sizeDelta: 2, weight: 700);
    final nodeTechnStyle = derived(nodeStyle, italic: true);

    final children = <SceneNode>[];
    // Shape geometry: rect / cylinder (db) / queue (pill).
    switch (n.kind) {
      case C4Kind.db:
        children.add(
          SceneShape(
            geometry: _cylinderBodyPath(rect),
            fill: SceneFill(fill),
            stroke: SceneStroke(color: border, width: 0.5),
          ),
        );
        children.add(
          SceneShape(
            geometry: _cylinderTopSeamPath(rect),
            stroke: SceneStroke(color: border, width: 0.5),
          ),
        );
      case C4Kind.queue:
        children.add(
          SceneShape(
            geometry: _queuePath(rect),
            fill: SceneFill(fill),
            stroke: SceneStroke(color: border, width: 0.5),
          ),
        );
      default:
        children.add(
          SceneShape(
            geometry: RectGeometry(rect, rx: 2.5, ry: 2.5),
            fill: SceneFill(fill),
            stroke: SceneStroke(color: border, width: 0.5),
          ),
        );
    }

    // Stacked text: stereotype, [avatar], label, techn, descr.
    var y = rect.top + config.c4ShapePadding;
    children.add(
      SceneText(
        text: _stereotype(n),
        bounds: Rect.fromLTWH(
          rect.center.x - box.stereo.width / 2,
          y,
          box.stereo.width,
          box.stereo.height,
        ),
        style: stereoStyle,
        color: labelColor,
      ),
    );
    y += box.stereo.height;
    if (isPerson) {
      // Upstream draws a 48x48 base64 avatar here. Without a raster-image IR
      // primitive we approximate it with a head+shoulders silhouette.
      final cx = rect.center.x;
      final headR = 9.0;
      final headCy = y + headR + 2;
      children.add(
        SceneShape(
          geometry: CircleGeometry(Point(cx, headCy), headR),
          fill: SceneFill(labelColor),
        ),
      );
      children.add(
        SceneShape(
          geometry: _shouldersPath(cx, headCy + headR + 2, 22, 16),
          fill: SceneFill(labelColor),
        ),
      );
      y += 48;
    }
    y += 8;
    children.add(
      SceneText(
        text: n.label,
        bounds: Rect.fromLTWH(
          rect.center.x - box.label.width / 2,
          y,
          box.label.width,
          box.label.height,
        ),
        style: labelStyle,
        color: labelColor,
      ),
    );
    y += box.label.height;
    if (box.techn.height > 0) {
      y += 5;
      children.add(
        SceneText(
          text: '[${n.technology}]',
          bounds: Rect.fromLTWH(
            rect.center.x - box.techn.width / 2,
            y,
            box.techn.width,
            box.techn.height,
          ),
          style: nodeTechnStyle,
          color: labelColor,
        ),
      );
      y += box.techn.height;
    }
    if (box.desc.height > 0) {
      y += 20;
      children.add(
        SceneText(
          text: n.description,
          bounds: Rect.fromLTWH(
            rect.center.x - box.desc.width / 2,
            y,
            box.desc.width,
            box.desc.height,
          ),
          style: nodeStyle,
          color: labelColor,
        ),
      );
    }
    elementNodes.add(
      SceneGroup(id: id, semanticLabel: n.label, children: children),
    );
  });

  var nodes = <SceneNode>[
    ...clusterNodes,
    ...edgeNodes,
    ...labelNodes,
    ...elementNodes,
  ];
  var bounds = sceneBounds(nodes) ?? const Rect.fromLTWH(0, 0, 100, 60);
  final title = diagram.title;
  if (title != null && title.isNotEmpty) {
    final style = SceneTextStyle(
      fontFamily: theme.fontFamily,
      fontSize: theme.fontSize * 1.15,
      fontWeight: 700,
    );
    final size = measurer.measure(title, style);
    final node = SceneText(
      text: title,
      bounds: Rect.fromLTWH(
        bounds.center.x - size.width / 2,
        bounds.top - size.height - 12,
        size.width,
        size.height,
      ),
      style: style,
      color: theme.titleColor,
    );
    nodes = [...nodes, node];
    bounds = bounds.union(node.bounds);
  }
  final dx = pad - bounds.left;
  final dy = pad - bounds.top;
  return RenderScene(
    size: Size(bounds.width + 2 * pad, bounds.height + 2 * pad),
    background: theme.background,
    nodes: [for (final n in nodes) translateSceneNode(n, dx, dy)],
  );
}

// Cylinder (database) outline — top ellipse + body, mirroring the upstream
// `system_db` path (cap height ~10px).
PathGeometry _cylinderBodyPath(Rect r) {
  const cap = 10.0;
  final l = r.left, t = r.top, b = r.bottom;
  final cx = r.center.x;
  return PathGeometry([
    MoveTo(Point(l, t + cap)),
    CubicTo(Point(l, t), Point(cx, t), Point(cx, t)),
    CubicTo(Point(cx, t), Point(r.right, t), Point(r.right, t + cap)),
    LineTo(Point(r.right, b - cap)),
    CubicTo(Point(r.right, b), Point(cx, b), Point(cx, b)),
    CubicTo(Point(cx, b), Point(l, b), Point(l, b - cap)),
    LineTo(Point(l, t + cap)),
    const ClosePath(),
  ]);
}

/// Front edge of the database cylinder's top cap. Keeping this open path in a
/// separate stroke-only shape avoids Flutter treating it as part of the fill
/// contour and cutting a white half-ellipse out of the cap.
PathGeometry _cylinderTopSeamPath(Rect r) {
  const cap = 10.0;
  final l = r.left, t = r.top;
  final cx = r.center.x;
  return PathGeometry([
    MoveTo(Point(l, t + cap)),
    CubicTo(
      Point(l, t + 2 * cap),
      Point(cx, t + 2 * cap),
      Point(cx, t + 2 * cap),
    ),
    CubicTo(
      Point(cx, t + 2 * cap),
      Point(r.right, t + 2 * cap),
      Point(r.right, t + cap),
    ),
  ]);
}

// Queue (horizontal pill) outline mirroring the upstream `*_queue` path.
PathGeometry _queuePath(Rect r) {
  final l = r.left, t = r.top, b = r.bottom, right = r.right;
  final cy = r.center.y;
  return PathGeometry([
    MoveTo(Point(l, t)),
    LineTo(Point(right, t)),
    CubicTo(Point(right + 5, t), Point(right + 5, cy), Point(right + 5, cy)),
    CubicTo(Point(right + 5, b), Point(right, b), Point(right, b)),
    LineTo(Point(l, b)),
    CubicTo(Point(l - 5, b), Point(l - 5, cy), Point(l - 5, cy)),
    CubicTo(Point(l - 5, t), Point(l, t), Point(l, t)),
    // Right-side seam line.
    MoveTo(Point(right, t)),
    CubicTo(Point(right - 5, t), Point(right - 5, cy), Point(right - 5, cy)),
    CubicTo(Point(right - 5, b), Point(right, b), Point(right, b)),
  ]);
}

// Simple trapezoid "shoulders" under the avatar head.
PolygonGeometry _shouldersPath(double cx, double topY, double w, double h) {
  return PolygonGeometry([
    Point(cx - w / 2, topY + h),
    Point(cx - w / 2 + 3, topY),
    Point(cx + w / 2 - 3, topY),
    Point(cx + w / 2, topY + h),
  ]);
}

bool _segmentIntersectsRect(Point a, Point b, Rect rect) {
  if (rect.contains(a) || rect.contains(b)) return true;

  double cross(Point p, Point q, Point r) =>
      (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x);
  int orientation(Point p, Point q, Point r) {
    final value = cross(p, q, r);
    if (value.abs() < 1e-9) return 0;
    return value > 0 ? 1 : -1;
  }

  bool onSegment(Point p, Point q, Point r) =>
      q.x >= math.min(p.x, r.x) - 1e-9 &&
      q.x <= math.max(p.x, r.x) + 1e-9 &&
      q.y >= math.min(p.y, r.y) - 1e-9 &&
      q.y <= math.max(p.y, r.y) + 1e-9;
  bool intersects(Point c, Point d) {
    final o1 = orientation(a, b, c);
    final o2 = orientation(a, b, d);
    final o3 = orientation(c, d, a);
    final o4 = orientation(c, d, b);
    if (o1 != o2 && o3 != o4) return true;
    return (o1 == 0 && onSegment(a, c, b)) ||
        (o2 == 0 && onSegment(a, d, b)) ||
        (o3 == 0 && onSegment(c, a, d)) ||
        (o4 == 0 && onSegment(c, b, d));
  }

  final topLeft = Point(rect.left, rect.top);
  final topRight = Point(rect.right, rect.top);
  final bottomRight = Point(rect.right, rect.bottom);
  final bottomLeft = Point(rect.left, rect.bottom);
  return intersects(topLeft, topRight) ||
      intersects(topRight, bottomRight) ||
      intersects(bottomRight, bottomLeft) ||
      intersects(bottomLeft, topLeft);
}
