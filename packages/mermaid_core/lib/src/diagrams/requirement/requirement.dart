/// Requirement diagram: model, parser and layout — one file.
///
/// Reference: upstream requirementDiagram jison grammar + requirementDb.
library;

import 'dart:math' as math;

import 'package:elk/elk.dart' as elk;

import '../../color.dart';
import '../../config_values.dart';
import '../../detect.dart';
import '../../directives.dart';
import '../../edge_geometry.dart';
import '../../geometry.dart';
import '../../ir/scene.dart';
import '../../ir/scene_utils.dart';
import '../../line_jumps.dart';
import '../../parse_error.dart';
import '../../text/html_tags.dart';
import '../../text/markdown_label.dart';
import '../../text/text_measurer.dart';
import '../../text/text_style.dart';
import '../../theme/neo.dart';
import '../../theme/theme.dart';
import '../../vendor/dagre/dart_dagre.dart' as dagre;
import '../flowchart/elk_adapter.dart';
import '../flowchart/flow_model.dart' show FlowDirection;

final _requirementNumber = RegExp(r'[-+]?\d*\.?\d+');
final _requirementHeader = RegExp(r'^requirementDiagram\b');
final _requirementEntry = RegExp(r'^([\w]+)\s*:\s*(.+)$');
final _requirementBlock = RegExp(r'^(\w+)\s+(.+?)\s*\{$');
final _requirementTitle = RegExp(r'^title\s+(.+)$');
final _requirementAccOrDirection = RegExp(
  r'^(acc(Title|Descr)\s*[:{]|direction\s)',
);
// The mermaid.js 12 lexer knows these four directions, in any case.
final _requirementDirection = RegExp(
  r'^direction\s+(TB|BT|LR|RL)\b',
  caseSensitive: false,
);
final _requirementClassDef = RegExp(r'^classDef\s+([^\s]+)\s+(.+?);?$');
final _requirementClassAssign = RegExp(r'^class\s+([^\s]+)\s+([^\s]+)\s*;?$');
final _requirementStyle = RegExp(r'^style\s+([^\s]+)\s+(.+?);?$');
final _requirementInlineClass = RegExp(r'^(\S+):::(\S+)\s*;?$');
final _requirementLink = RegExp(
  r'^(link|callback)\s+(\S+)\s+"([^"]*)"(?:\s+"([^"]*)")?',
);
final _requirementClick = RegExp(r'^click\s+(\S+)\s+(.+)$');
final _requirementClickQuotedAction = RegExp(r'^"([^"]*)"(?:\s+"([^"]*)")?');
final _requirementClickCallPrefix = RegExp(r'^call\s+');
final _requirementClickCallAction = RegExp(
  r'^(\w+)(?:\([^)]*\))?(?:\s+"([^"]*)")?',
);
final _requirementTrailingSemicolon = RegExp(r';$');

class RequirementDiagram {
  const RequirementDiagram({
    required this.nodes,
    required this.relations,
    this.title,
    this.classDefs = const {},
    this.direction = FlowDirection.tb,
  });

  /// Requirements and elements, keyed by id, first-mention order.
  final Map<String, ReqNode> nodes;
  final List<ReqRelation> relations;
  final String? title;
  final Map<String, Map<String, String>> classDefs;

  /// The rank direction from a `direction TB|BT|LR|RL` line (default TB).
  final FlowDirection direction;
}

class ReqNode {
  const ReqNode({
    required this.id,
    required this.kind,
    this.fields = const [],
    this.classes = const [],
    this.styles = const {},
    this.link,
    this.tooltip,
    this.callback,
  });

  final String id;

  /// `requirement`, `functionalRequirement`, ..., or `element`.
  final String kind;

  /// (label, value) rows like (`id`, `1.1`), (`text`, ...), (`risk`, High).
  final List<(String, LabelText)> fields;
  final List<String> classes;
  final Map<String, String> styles;
  final String? link;
  final String? tooltip;

  /// JavaScript callback name retained for Dart consumers; never executed.
  /// Widget consumers dispatch by [id] from `MermaidDiagram.onNodeTap`.
  final String? callback;

  ReqNode copyWith({
    List<String>? classes,
    Map<String, String>? styles,
    String? link,
    String? tooltip,
    String? callback,
  }) => ReqNode(
    id: id,
    kind: kind,
    fields: fields,
    classes: classes ?? this.classes,
    styles: styles ?? this.styles,
    link: link ?? this.link,
    tooltip: tooltip ?? this.tooltip,
    callback: callback ?? this.callback,
  );
}

class ReqRelation {
  const ReqRelation({
    required this.from,
    required this.to,
    required this.label,
  });

  final String from;
  final String to;

  /// contains / copies / derives / satisfies / verifies / refines / traces.
  final String label;
}

/// Gap dagre is asked to leave between boxes, and the same gap this layout
/// re-applies whenever it places a column by hand.
const double _nodeSpacing = 50;

/// How far apart two boxes' centres may sit vertically and still count as the
/// same dagre rank.
const double _rankTolerance = 25;

class RequirementConfig {
  const RequirementConfig({
    this.rectFill,
    this.textColor,
    this.rectBorderSize = 1,
    this.rectBorderColor,
    this.rectMinWidth = 0,
    this.rectMinHeight = 0,
    this.fontSize,
    this.rectPadding = 20,
    this.lineHeight = 20,
    this.customRectBorderSize = false,
  });

  /// Whether the source sets `rect_border_size`; the `neo` look otherwise
  /// uses the theme stroke width.
  final bool customRectBorderSize;

  final Color? rectFill, textColor, rectBorderColor;
  final double rectBorderSize, rectMinWidth, rectMinHeight;
  final double? fontSize;
  final double rectPadding, lineHeight;

  factory RequirementConfig.fromSource(String source) {
    final v = resolveDiagramConfig(source, 'requirement');
    Color? color(String key) => Color.tryParse(stringValue(v, key, ''));
    final border = stringValue(v, 'rect_border_size', '1px');
    final borderSize =
        double.tryParse(
          _requirementNumber.firstMatch(border)?.group(0) ?? '',
        ) ??
        1;
    return RequirementConfig(
      rectFill: color('rect_fill'),
      textColor: color('text_color'),
      rectBorderSize: borderSize > 0 ? borderSize : 1,
      rectBorderColor: color('rect_border_color'),
      rectMinWidth: nonNegativeDouble(v, 'rect_min_width', 0),
      rectMinHeight: nonNegativeDouble(v, 'rect_min_height', 0),
      fontSize: positiveDouble(v, 'fontSize', 0) == 0
          ? null
          : positiveDouble(v, 'fontSize', 14),
      rectPadding: nonNegativeDouble(v, 'rect_padding', 20),
      lineHeight: positiveDouble(v, 'line_height', 20),
      customRectBorderSize: v.containsKey('rect_border_size'),
    );
  }
}

const _kinds = {
  'requirement',
  'functionalRequirement',
  'interfaceRequirement',
  'performanceRequirement',
  'physicalRequirement',
  'designConstraint',
  'element',
};

/// Maps a requirement keyword to its mermaid display name (see
/// `requirementDb.ts` `RequirementType`). Elements use the literal `Element`.
const _kindDisplay = {
  'requirement': 'Requirement',
  'functionalRequirement': 'Functional Requirement',
  'interfaceRequirement': 'Interface Requirement',
  'performanceRequirement': 'Performance Requirement',
  'physicalRequirement': 'Physical Requirement',
  'designConstraint': 'Design Constraint',
  'element': 'Element',
};

/// Maps a raw field key to its mermaid body-row prefix (see `requirementBox.ts`).
const _fieldPrefix = {
  'id': 'ID',
  'text': 'Text',
  'risk': 'Risk',
  'verifyMethod': 'Verification',
  'type': 'Type',
  'docRef': 'Doc Ref',
};

/// Risk keyword -> display value (`requirementDb.ts` `RiskLevel`).
const _riskDisplay = {'low': 'Low', 'medium': 'Medium', 'high': 'High'};

/// Verify-method keyword -> display value (`requirementDb.ts` `VerifyType`).
const _verifyDisplay = {
  'analysis': 'Analysis',
  'demonstration': 'Demonstration',
  'inspection': 'Inspection',
  'test': 'Test',
};

/// Applies upstream value normalization for risk/verify keywords. Other field
/// values pass through unchanged.
LabelText _displayFieldValue(String key, LabelText value) {
  final display = switch (key) {
    'risk' => _riskDisplay[value.text.toLowerCase()],
    'verifyMethod' => _verifyDisplay[value.text.toLowerCase()],
    _ => null,
  };
  return display == null ? value : LabelText(display);
}

RequirementDiagram parseRequirementDiagram(String source) {
  final frontTitle = frontmatterTitle(source);
  final text = stripMetadata(source);
  final nodes = <String, ReqNode>{};
  final relations = <ReqRelation>[];
  final classDefs = <String, Map<String, String>>{};
  String? title = frontTitle;
  var direction = FlowDirection.tb;
  var seenHeader = false;
  (String, String, List<(String, LabelText)>, List<String>)? open;

  final lines = text.split('\n');
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i].trim();
    final comment = line.indexOf('%%');
    if (comment >= 0) line = line.substring(0, comment).trim();
    if (line.isEmpty) continue;
    if (!seenHeader) {
      if (!_requirementHeader.hasMatch(line)) {
        throw MermaidParseException(
          'expected "requirementDiagram" header',
          line: i + 1,
        );
      }
      seenHeader = true;
      continue;
    }

    if (open != null) {
      if (line == '}') {
        nodes[open.$2] = ReqNode(
          id: open.$2,
          kind: open.$1,
          fields: open.$3,
          classes: open.$4,
        );
        open = null;
        continue;
      }
      final m = _requirementEntry.firstMatch(line);
      if (m != null) {
        var key = m.group(1)!.toLowerCase();
        key = switch (key) {
          'verifymethod' => 'verifyMethod',
          'docref' => 'docRef',
          _ => key,
        };
        var value = m.group(2)!.trim();
        // Upstream string tokens strip surrounding double quotes.
        if (value.length >= 2 && value.startsWith('"') && value.endsWith('"')) {
          value = value.substring(1, value.length - 1);
        }
        // mermaid.js shows field values as HTML labels.
        open.$3.add((key, parseHtmlLabel(value)));
        continue;
      }
      throw MermaidParseException('unrecognized field "$line"', line: i + 1);
    }

    Match? m;
    m = _requirementBlock.firstMatch(line);
    if (m != null && _kinds.contains(m.group(1))) {
      final decorated = m.group(2)!.split(':::');
      open = (
        m.group(1)!,
        decorated.first.trim(),
        [],
        decorated.skip(1).where((value) => value.isNotEmpty).toList(),
      );
      continue;
    }
    // a - label -> b   |   a <- label - b  (names may contain spaces)
    const relWords =
        'contains|copies|derives|satisfies|verifies|refines|traces';
    m = RegExp('^(.+?)\\s*-\\s*($relWords)\\s*->\\s*(.+?)\$').firstMatch(line);
    if (m != null) {
      relations.add(
        ReqRelation(from: m.group(1)!, to: m.group(3)!, label: m.group(2)!),
      );
      _ensure(nodes, m.group(1)!);
      _ensure(nodes, m.group(3)!);
      continue;
    }
    m = RegExp('^(.+?)\\s*<-\\s*($relWords)\\s*-\\s*(.+?)\$').firstMatch(line);
    if (m != null) {
      relations.add(
        ReqRelation(from: m.group(3)!, to: m.group(1)!, label: m.group(2)!),
      );
      _ensure(nodes, m.group(1)!);
      _ensure(nodes, m.group(3)!);
      continue;
    }
    m = _requirementTitle.firstMatch(line);
    if (m != null) {
      title = m.group(1)!.trim();
      continue;
    }
    m = _requirementDirection.firstMatch(line);
    if (m != null) {
      direction = switch (m.group(1)!.toUpperCase()) {
        'BT' => FlowDirection.bt,
        'LR' => FlowDirection.lr,
        'RL' => FlowDirection.rl,
        _ => FlowDirection.tb,
      };
      continue;
    }
    if (_requirementAccOrDirection.hasMatch(line)) {
      continue;
    }
    m = _requirementClassDef.firstMatch(line);
    if (m != null) {
      final styles = _parseStyles(m.group(2)!);
      for (final name in m.group(1)!.split(',')) {
        classDefs[name.trim()] = styles;
      }
      continue;
    }
    m = _requirementClassAssign.firstMatch(line);
    if (m != null) {
      for (final id in m.group(1)!.split(',')) {
        final node = nodes[id.trim()];
        if (node != null) {
          nodes[id.trim()] = node.copyWith(
            classes: [...node.classes, ...m.group(2)!.split(',')],
          );
        }
      }
      continue;
    }
    m = _requirementStyle.firstMatch(line);
    if (m != null) {
      final node = nodes[m.group(1)!];
      if (node != null) {
        nodes[node.id] = node.copyWith(
          styles: {...node.styles, ..._parseStyles(m.group(2)!)},
        );
      }
      continue;
    }
    m = _requirementInlineClass.firstMatch(line);
    if (m != null) {
      final node = nodes[m.group(1)!];
      if (node != null) {
        nodes[node.id] = node.copyWith(
          classes: [...node.classes, ...m.group(2)!.split(',')],
        );
      }
      continue;
    }
    m = _requirementLink.firstMatch(line);
    if (m != null) {
      final node = nodes[m.group(2)!];
      if (node != null) {
        nodes[node.id] = m.group(1) == 'link'
            ? node.copyWith(link: m.group(3), tooltip: m.group(4))
            : node.copyWith(callback: m.group(3), tooltip: m.group(4));
      }
      continue;
    }
    m = _requirementClick.firstMatch(line);
    if (m != null) {
      final node = nodes[m.group(1)!];
      var action = m.group(2)!.trim();
      if (node != null) {
        if (action.startsWith('href ')) {
          action = action.substring(5).trim();
          final value = _requirementClickQuotedAction.firstMatch(action);
          if (value != null) {
            nodes[node.id] = node.copyWith(
              link: value.group(1),
              tooltip: value.group(2),
            );
          }
        } else {
          action = action.replaceFirst(_requirementClickCallPrefix, '');
          final value = _requirementClickCallAction.firstMatch(action);
          if (value != null) {
            nodes[node.id] = node.copyWith(
              callback: value.group(1),
              tooltip: value.group(2),
            );
          }
        }
      }
      continue;
    }
    throw MermaidParseException('unrecognized statement "$line"', line: i + 1);
  }
  if (!seenHeader) {
    throw const MermaidParseException('empty requirement diagram source');
  }
  return RequirementDiagram(
    nodes: nodes,
    relations: relations,
    title: title,
    classDefs: classDefs,
    direction: direction,
  );
}

void _ensure(Map<String, ReqNode> nodes, String id) {
  nodes.putIfAbsent(id, () => ReqNode(id: id, kind: 'element'));
}

Map<String, String> _parseStyles(String source) {
  final styles = <String, String>{};
  var depth = 0;
  final part = StringBuffer();
  void add() {
    final value = part.toString().trim().replaceFirst(
      _requirementTrailingSemicolon,
      '',
    );
    part.clear();
    final colon = value.indexOf(':');
    if (colon > 0) {
      styles[value.substring(0, colon).trim()] = value
          .substring(colon + 1)
          .trim();
    }
  }

  for (final codeUnit in source.codeUnits) {
    final character = String.fromCharCode(codeUnit);
    if (character == '(') depth++;
    if (character == ')') depth--;
    if (character == ',' && depth == 0) {
      add();
    } else {
      part.write(character);
    }
  }
  add();
  return styles;
}

Map<String, String> _nodeStyles(RequirementDiagram diagram, ReqNode node) {
  final styles = <String, String>{};
  styles.addAll(diagram.classDefs['default'] ?? const {});
  for (final name in node.classes) {
    styles.addAll(diagram.classDefs[name] ?? const {});
  }
  styles.addAll(node.styles);
  return styles;
}

Color? _styleColor(String? value) =>
    value == null ? null : Color.tryParse(value);

double? _styleWidth(String? value) => value == null
    ? null
    : double.tryParse(_requirementNumber.firstMatch(value)?.group(0) ?? '');

RenderScene layoutRequirementDiagram(
  RequirementDiagram diagram, {
  required TextMeasurer measurer,
  required MermaidTheme theme,
  RequirementConfig config = const RequirementConfig(),
  String engine = 'dagre',
  elk.ElkLayoutOptions? elkOptions,
  bool straightenElkEdges = true,
  bool orientFeedbackEdges = true,
  LineHops lineHops = LineHops.arc,
}) {
  // `elk` lays the diagram out with ELK (mermaid.js 12 `layout: elk`):
  // orthogonal routes, ports spread along the box sides.
  final useElk = engine == 'elk';
  // Upstream `requirementRenderer` uses SVG padding of 8.
  const pad = 8.0;
  // Upstream node padding/gap (`requirementBox.ts`): padding 20, gap 20.
  final boxPadding = config.rectPadding;
  final gap = config.lineHeight;
  // The mermaid.js 12 `neo` look (palette boxes, drop shadows, 2 px lines).
  final neo = theme.look == MermaidLook.neo;
  // Upstream node text uses the full configured font size (no shrink).
  final baseStyle = neo
      ? themeTextStyle(theme).copyWith(fontSize: config.fontSize)
      : SceneTextStyle(
          fontFamily: theme.fontFamily,
          fontSize: config.fontSize ?? theme.fontSize,
        );
  // Neo text tops (from the box top) of each box line and the divider y,
  // placed as mermaid.js 12.4.1 `requirementBox.ts` places its labels.
  final neoRows = <String, (List<double>, double?)>{};

  // Measure boxes: «Type» line, bold name, gap, divider, prefixed field rows.
  // The bool flag marks the row after which a gap is inserted (the name row).
  final boxes =
      <String, (Size, List<(LabelText, SceneTextStyle, Size, bool)>)>{};
  // Box rows, with `<b>`/`<i>` runs in the name and field values.
  final labels = RichLabels(measurer);
  for (final n in diagram.nodes.values) {
    final styles = _nodeStyles(diagram, n);
    final nodeStyle = styles['font-weight']?.toLowerCase() == 'bold'
        ? baseStyle.copyWith(fontWeight: 700)
        : baseStyle;
    final nodeTitleStyle = nodeStyle.copyWith(fontWeight: 700);
    final lines = <(LabelText, SceneTextStyle, Size, bool)>[];
    void add(LabelText text, SceneTextStyle style, {bool gapAfter = false}) {
      lines.add((
        text,
        style,
        labels.measure(
          text,
          style,
          maxWidth: neo ? _neoWrapWidth(labels, text, style) : 240,
        ),
        gapAfter,
      ));
    }

    final display = _kindDisplay[n.kind] ?? n.kind;
    if (neo) {
      // mermaid.js 12 writes the type as plain `<<Type>>` text.
      add(LabelText('<<$display>>'), nodeStyle);
    } else {
      add(LabelText('«$display»'), nodeStyle.copyWith(italic: true));
    }
    add(_displayName(n.id), nodeTitleStyle, gapAfter: true);
    for (final (k, v) in n.fields) {
      if (v.isEmpty) continue;
      final value = _displayFieldValue(k, v);
      final prefix = _fieldPrefix[k];
      add(value.withPrefix('${prefix ?? k}: '), nodeStyle);
    }
    if (neo) {
      // Each label is centred on its offset: type at 0, name below it, the
      // body a gap further down, one row after another. The box is the
      // label bounds plus the padding.
      final offsets = <double>[];
      var offset = 0.0;
      for (final (_, _, s, gapAfter) in lines) {
        offsets.add(offset);
        offset += s.height + (gapAfter ? gap : 0);
      }
      var top = 0.0, bottom = 0.0, w = 0.0;
      for (var i = 0; i < lines.length; i++) {
        final s = lines[i].$3;
        top = math.min(top, offsets[i] - s.height / 2);
        bottom = math.max(bottom, offsets[i] + s.height / 2);
        w = math.max(w, s.width);
      }
      final tops = [
        for (var i = 0; i < lines.length; i++)
          boxPadding + offsets[i] - lines[i].$3.height / 2,
      ];
      final divider = lines.length > 2
          ? lines[0].$3.height + lines[1].$3.height + gap
          : null;
      neoRows[n.id] = (tops, divider);
      boxes[n.id] = (
        Size(
          math.max(w + boxPadding, config.rectMinWidth),
          math.max(bottom - top + boxPadding, config.rectMinHeight),
        ),
        lines,
      );
      continue;
    }
    var w = 0.0, h = boxPadding;
    for (final (_, _, s, gapAfter) in lines) {
      w = w > s.width ? w : s.width;
      h += s.height + 4;
      if (gapAfter) h += gap;
    }
    boxes[n.id] = (
      Size(
        math.max(w + boxPadding, config.rectMinWidth),
        math.max(h, config.rectMinHeight),
      ),
      lines,
    );
  }

  final g = dagre.DagreGraph();
  // Use first relation appearance as Dagre's stable tie-break order. This is
  // the order upstream's relationship graph exposes to Dagre and keeps source
  // siblings on the same side as their targets, avoiding avoidable crossings.
  final nodeOrder = <String>{};
  if (useElk) {
    // mermaid.js 12 hands ELK every requirement, then every element, in
    // declaration order (`requirementDb.ts` `getData`); ELK keeps that
    // order where it can (`considerModelOrder`).
    nodeOrder
      ..addAll(
        diagram.nodes.keys.where((id) => diagram.nodes[id]!.kind != 'element'),
      )
      ..addAll(diagram.nodes.keys);
  }
  for (final relation in diagram.relations) {
    nodeOrder.add(relation.from);
    nodeOrder.add(relation.to);
  }
  nodeOrder.addAll(boxes.keys);
  for (final id in nodeOrder) {
    final b = boxes[id]!;
    g.addNode(dagre.DagreNode(id, width: b.$1.width, height: b.$1.height));
  }
  final labelSizes = <int, Size>{};
  for (var i = 0; i < diagram.relations.length; i++) {
    final r = diagram.relations[i];
    final size = measurer.measure(_relationText(r, neo: neo), baseStyle);
    labelSizes[i] = size;
    g.addEdge(
      dagre.DagreEdge(
        r.from,
        r.to,
        id: 'e$i',
        minLen: 1,
        width: size.width,
        height: size.height,
        labelPos: dagre.LabelPosition.center,
      ),
    );
  }
  dagre.DagreResult? result;
  ElkLayoutResult? elkResult;
  final nodes = <SceneNode>[];
  final centers = <String, Point>{};
  if (useElk) {
    elkResult = layoutWithElk(
      g,
      direction: diagram.direction,
      options: elkOptions ?? resolveElkConfig(''),
      edgeLabelText: {
        for (var i = 0; i < diagram.relations.length; i++)
          'e$i': _relationText(diagram.relations[i], neo: neo),
      },
      straightenEdges: straightenElkEdges,
      orientFeedbackEdges: orientFeedbackEdges,
    );
    for (final id in boxes.keys) {
      centers[id] = elkResult.center(id)!;
    }
  } else {
    final dagreResult = dagre.layout(
      g,
      dagre.DagreConfig(
        rankDir: switch (diagram.direction) {
          FlowDirection.tb => dagre.RankDir.ttb,
          FlowDirection.bt => dagre.RankDir.btt,
          FlowDirection.lr => dagre.RankDir.ltr,
          FlowDirection.rl => dagre.RankDir.rtl,
        },
        nodeSep: _nodeSpacing,
        rankSep: _nodeSpacing,
      ),
    );
    result = dagreResult;
    boxes.forEach((id, b) {
      centers[id] = dagreResult.graph.nodeMap[id]!.position!.center;
    });
  }
  final originalCenters = Map<String, Point>.from(centers);

  // Dagre's stable tie-break can retain a same-rank source order that creates
  // a crossing even when each source has a clear target column. Reorder only
  // those same-rank siblings by the average x position of their downstream
  // targets, then reroute their incident edges from the corrected centers.
  final movedNodes = <String>{};
  // ELK orders each rank itself; only dagre's order is corrected. The
  // correction assumes ranks stacked top to bottom.
  final correctOrder = !useElk && diagram.direction == FlowDirection.tb;
  final byY = (correctOrder ? centers.keys.toList() : <String>[])
    ..sort((a, b) => centers[a]!.y.compareTo(centers[b]!.y));
  final rankGroups = <List<String>>[];
  for (final id in byY) {
    if (rankGroups.isEmpty ||
        (centers[id]!.y - centers[rankGroups.last.first]!.y).abs() >
            _rankTolerance) {
      rankGroups.add([id]);
    } else {
      rankGroups.last.add(id);
    }
  }
  for (final rank in rankGroups.where((group) => group.length > 1)) {
    double targetX(String id) {
      final targets = diagram.relations
          .where((relation) => relation.from == id)
          .map((relation) => centers[relation.to])
          .whereType<Point>()
          .where((target) => target.y > centers[id]!.y)
          .toList();
      if (targets.isEmpty) return centers[id]!.x;
      return targets.fold(0.0, (sum, target) => sum + target.x) /
          targets.length;
    }

    final ordered = [...rank]
      ..sort((a, b) {
        final byTarget = targetX(a).compareTo(targetX(b));
        return byTarget != 0
            ? byTarget
            : centers[a]!.x.compareTo(centers[b]!.x);
      });
    final current = [...rank]
      ..sort((a, b) => centers[a]!.x.compareTo(centers[b]!.x));
    var alreadyOrdered = true;
    for (var i = 0; i < ordered.length && alreadyOrdered; i++) {
      alreadyOrdered = ordered[i] == current[i];
    }
    if (alreadyOrdered) continue;

    int incomingFromAbove(String id) => diagram.relations
        .where((relation) => relation.to == id)
        .where((relation) => centers[relation.from]!.y < centers[id]!.y)
        .length;
    var anchor = 0;
    for (var i = 1; i < ordered.length; i++) {
      if (incomingFromAbove(ordered[i]) > incomingFromAbove(ordered[anchor])) {
        anchor = i;
      }
    }
    final assigned = <String, double>{
      ordered[anchor]: centers[ordered[anchor]]!.x,
    };
    for (var i = anchor - 1; i >= 0; i--) {
      final next = ordered[i + 1];
      assigned[ordered[i]] =
          assigned[next]! -
          boxes[next]!.$1.width / 2 -
          _nodeSpacing -
          boxes[ordered[i]]!.$1.width / 2;
    }
    for (var i = anchor + 1; i < ordered.length; i++) {
      final previous = ordered[i - 1];
      assigned[ordered[i]] =
          assigned[previous]! +
          boxes[previous]!.$1.width / 2 +
          _nodeSpacing +
          boxes[ordered[i]]!.$1.width / 2;
    }
    for (final id in ordered) {
      final center = centers[id]!;
      final x = assigned[id]!;
      if ((center.x - x).abs() > 0.001) movedNodes.add(id);
      centers[id] = Point(x, center.y);
    }
  }
  // A source the pass above moved has left its relations leaning sideways, so
  // pull each of its targets toward the source's column -- but no further than
  // the target's own rank leaves room. A target is claimed by the first source
  // that reaches it, and a node this pass already placed is never moved twice.
  final draggedTargets = <String>{};
  for (final sourceId in movedNodes.toList()) {
    for (final relation in diagram.relations) {
      if (relation.from != sourceId || relation.to == sourceId) continue;
      final targetId = relation.to;
      if (movedNodes.contains(targetId) || !draggedTargets.add(targetId)) {
        continue;
      }
      final target = centers[targetId]!;
      final halfWidth = boxes[targetId]!.$1.width / 2;
      // Every rank peer contributes one bound. Collect them all before moving:
      // applying them one at a time lets a later peer undo an earlier one.
      var lowerBound = double.negativeInfinity;
      var upperBound = double.infinity;
      for (final peerId in centers.keys) {
        if (peerId == targetId) continue;
        final peer = centers[peerId]!;
        if ((peer.y - target.y).abs() > _rankTolerance) continue;
        final clearance =
            boxes[peerId]!.$1.width / 2 + _nodeSpacing + halfWidth;
        if (peer.x < target.x) {
          lowerBound = math.max(lowerBound, peer.x + clearance);
        } else {
          upperBound = math.min(upperBound, peer.x - clearance);
        }
      }
      // A crowded rank can leave no feasible column at all; then the target
      // keeps the position dagre gave it rather than overlapping a peer.
      if (lowerBound > upperBound) continue;
      final x = centers[sourceId]!.x.clamp(lowerBound, upperBound).toDouble();
      if ((target.x - x).abs() <= 0.001) continue;
      centers[targetId] = Point(x, target.y);
      movedNodes.add(targetId);
    }
  }

  // Index in [nodes] → ELK route, for the neo rounded paths.
  final roundedRoutes = <int, LineJumpEdge>{};
  for (var i = 0; i < diagram.relations.length; i++) {
    final r = diagram.relations[i];
    final elkRoute = elkResult?.edgePoints('e$i');
    List<Point> pts;
    if (useElk) {
      pts = elkRoute == null || elkRoute.length < 2
          ? [centers[r.from]!, centers[r.to]!]
          : List<Point>.of(elkRoute);
    } else {
      final dagreEdge = result!.graph.findEdgeById('e$i')!;
      pts = List<Point>.from(dagreEdge.points);
      if (movedNodes.contains(r.from) || movedNodes.contains(r.to)) {
        pts = _translateRoute(
          pts,
          centers[r.from]! - originalCenters[r.from]!,
          centers[r.to]! - originalCenters[r.to]!,
        );
      }
      if (pts.length < 2) pts = [centers[r.from]!, centers[r.to]!];
    }
    final fromRect = Rect.fromCenter(
      centers[r.from]!,
      boxes[r.from]!.$1.width,
      boxes[r.from]!.$1.height,
    );
    final toRect = Rect.fromCenter(
      centers[r.to]!,
      boxes[r.to]!.$1.width,
      boxes[r.to]!.$1.height,
    );
    if (elkRoute != null && elkRoute.length >= 2) {
      pts = clipElkRouteToRects(pts, fromRect, toRect);
    } else {
      pts[0] = intersectRect(fromRect, pts[1]);
      pts[pts.length - 1] = intersectRect(toRect, pts[pts.length - 2]);
    }
    final isContains = r.label == 'contains';

    // Upstream: `contains` is solid (`pattern: normal`), other relations are
    // dashed with `stroke-dasharray: 10,7` (`requirementDb.ts:327`).
    final dash = isContains ? null : const <double>[10, 7];

    final children = <SceneNode>[];
    if (neo) {
      children.addAll(_neoRelation(pts, isContains, theme));
      if (elkRoute != null && elkRoute.length >= 2) {
        roundedRoutes[nodes.length] = LineJumpEdge(
          points: pts,
          drawPoints: pts,
        );
      }
    } else if (isContains) {
      // `contains` uses a start marker (circle r=9 + crosshair) at the `from`
      // end, no end arrow (`markers.js:requirement_contains`, refX 0).
      final border = pts.first;
      const markerRadius = 9.0;
      final start = _outsideMarkerCenter(fromRect, border, markerRadius);
      pts[0] = start;
      final sdir = direction(
        pts[1],
        start,
      ); // points from line toward the source
      // Marker center sits at the start point; the crosshair lines span the
      // circle. Reproduce circle (r=9) + two crossing lines.
      final perp = Point(-sdir.y, sdir.x);
      children.add(
        SceneShape(
          geometry: PathGeometry([
            MoveTo(pts.first),
            for (final p in pts.skip(1)) LineTo(p),
          ]),
          stroke: SceneStroke(
            color: theme.relationColor,
            width: 1.3,
            dash: dash,
          ),
        ),
      );
      children.add(
        SceneShape(
          geometry: CircleGeometry(start, markerRadius),
          stroke: SceneStroke(color: theme.relationColor, width: 1),
        ),
      );
      // Crosshair: one line along the edge direction, one perpendicular.
      children.add(
        SceneShape(
          geometry: PathGeometry([
            MoveTo(start - sdir * markerRadius),
            LineTo(start + sdir * markerRadius),
          ]),
          stroke: SceneStroke(color: theme.relationColor, width: 1),
        ),
      );
      children.add(
        SceneShape(
          geometry: PathGeometry([
            MoveTo(start - perp * markerRadius),
            LineTo(start + perp * markerRadius),
          ]),
          stroke: SceneStroke(color: theme.relationColor, width: 1),
        ),
      );
    } else {
      // Non-contains: dashed line ending in an open `>` arrow (two strokes,
      // unfilled) — `markers.js:requirement_arrow`, `edgeMarker.ts` fill:false.
      final tip = pts.last;
      final dir = direction(pts[pts.length - 2], tip);
      pts[pts.length - 1] = tip - dir * 10;
      final perp = Point(-dir.y, dir.x);
      children.add(
        SceneShape(
          geometry: PathGeometry([
            MoveTo(pts.first),
            for (final p in pts.skip(1)) LineTo(p),
          ]),
          stroke: SceneStroke(
            color: theme.relationColor,
            width: 1.3,
            dash: dash,
          ),
        ),
      );
      children.add(
        SceneShape(
          geometry: PathGeometry([
            MoveTo(tip - dir * 11 + perp * 5),
            LineTo(tip),
            LineTo(tip - dir * 11 - perp * 5),
          ]),
          stroke: SceneStroke(color: theme.relationColor, width: 1.3),
        ),
      );
    }
    nodes.add(
      SceneGroup(
        id: 'rel_$i',
        role: SceneGroupRole.edge,
        semanticLabel: r.label,
        children: children,
      ),
    );
    final size = labelSizes[i]!;
    final mid = elkResult?.labelCenter('e$i') ?? polylineMidpoint(pts);
    // Upstream label: `relationLabelColor` (=actorTextColor) on
    // `relationLabelBackground` (=labelBackground='rgba(232,232,232,0.8)').
    // mermaid.js 12: `.labelBkg` = requirementEdgeLabelBackground behind the
    // text block only.
    nodes.add(
      SceneGroup(
        id: 'rellabel_$i',
        role: SceneGroupRole.edgeLabel,
        children: [
          SceneShape(
            geometry: RectGeometry(
              neo
                  ? Rect.fromCenter(mid, size.width, size.height)
                  : Rect.fromCenter(mid, size.width + 4, size.height + 2),
            ),
            fill: SceneFill(
              neo
                  ? theme.requirementEdgeLabelBackground ?? theme.mainBkg
                  : theme.relationLabelBackground,
            ),
          ),
          SceneText(
            text: _relationText(r, neo: neo),
            bounds: Rect.fromCenter(mid, size.width, size.height),
            style: baseStyle,
            color: theme.relationLabelColor,
          ),
        ],
      ),
    );
  }

  // neo: ELK routes get rounded bends and hops where they cross.
  if (roundedRoutes.isNotEmpty) {
    final at = roundedRoutes.keys.toList();
    final paths = roundedEdgePathsWithJumps([
      for (final k in at) roundedRoutes[k]!,
    ], hops: lineHops);
    for (var j = 0; j < at.length; j++) {
      final group = nodes[at[j]] as SceneGroup;
      final line = group.children.first as SceneShape;
      nodes[at[j]] = SceneGroup(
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

  // mermaid.js 12 palette order: every requirement, then every element.
  final colorIndex = <String, int>{
    for (final id in [
      ...diagram.nodes.keys.where((id) => diagram.nodes[id]!.kind != 'element'),
      ...diagram.nodes.keys.where((id) => diagram.nodes[id]!.kind == 'element'),
    ])
      id: 0,
  };
  var slot = 0;
  for (final id in colorIndex.keys) {
    colorIndex[id] = slot++;
  }

  diagram.nodes.forEach((id, n) {
    final (size, lines) = boxes[id]!;
    if (neo) {
      nodes.add(
        _neoBox(
          n,
          Rect.fromCenter(centers[id]!, size.width, size.height),
          lines,
          neoRows[id]!,
          _nodeStyles(diagram, n),
          colorIndex[id]!,
          theme,
          config,
          labels,
        ),
      );
      return;
    }
    final rect = Rect.fromCenter(centers[id]!, size.width, size.height);
    final styles = _nodeStyles(diagram, n);
    final fillColor =
        _styleColor(styles['fill']) ??
        config.rectFill ??
        theme.requirementBackground;
    final strokeColor =
        _styleColor(styles['stroke']) ??
        config.rectBorderColor ??
        theme.requirementBorderColor;
    final textColor =
        _styleColor(styles['color']) ??
        config.textColor ??
        theme.requirementTextColor;
    final strokeWidth =
        _styleWidth(styles['stroke-width']) ?? config.rectBorderSize;
    // Upstream draws square corners (no rx/ry), `requirementBackground`
    // (=primaryColor) for both requirements and elements, and a border in
    // `requirementBorderColor` width `requirementBorderSize` (1).
    final children = <SceneNode>[
      SceneShape(
        geometry: RectGeometry(rect),
        fill: SceneFill(fillColor),
        stroke: SceneStroke(color: strokeColor, width: strokeWidth),
      ),
    ];
    var y = rect.top + boxPadding / 2;
    // The name row (index 1) is centered like the type row; body rows below
    // the gap are left-aligned (matching the non-elk `center` default would
    // also be valid, but mermaid left-aligns the prefixed body rows visually).
    for (var li = 0; li < lines.length; li++) {
      final (text, style, s, gapAfter) = lines[li];
      children.addAll(
        labels.paint(
          text,
          bounds: li < 2
              ? Rect.fromLTWH(rect.center.x - s.width / 2, y, s.width, s.height)
              : Rect.fromLTWH(rect.left + boxPadding / 2, y, s.width, s.height),
          style: style,
          color: textColor,
          maxWidth: 240,
          align: li < 2 ? SceneTextAlign.center : SceneTextAlign.left,
        ),
      );
      y += s.height + 4;
      if (gapAfter) {
        // Divider line sits at the top of the gap when body rows follow.
        if (lines.length > 2) {
          children.add(
            SceneShape(
              geometry: PathGeometry([
                MoveTo(Point(rect.left, y - 2)),
                LineTo(Point(rect.right, y - 2)),
              ]),
              stroke: SceneStroke(color: strokeColor, width: strokeWidth),
            ),
          );
        }
        y += gap;
      }
    }
    nodes.add(
      SceneGroup(
        id: id,
        semanticLabel: _displayName(n.id).text,
        link: n.link,
        tooltip: n.tooltip,
        children: children,
      ),
    );
  });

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
        bounds.top - size.height - 25,
        size.width,
        size.height,
      ),
      style: style,
      color: config.textColor ?? theme.titleColor,
    );
    nodes.add(node);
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

/// The name a requirement box shows. The name stays the node key with its
/// quotes, so relations find it; mermaid.js strips the quotes of a quoted
/// name and shows it as an HTML label.
LabelText _displayName(String name) {
  var s = name;
  if (s.length >= 2 && s.startsWith('"') && s.endsWith('"')) {
    s = s.substring(1, s.length - 1);
  }
  return parseHtmlLabel(s);
}

Point _outsideMarkerCenter(Rect rect, Point border, double radius) {
  // A border point on a corner is equidistant from two sides. Picking the
  // strict minimum -- and keeping the earlier side on a tie -- fixes the
  // winner, where sorting left it to an unspecified ordering.
  final candidates = <(double, Point)>[
    ((border.x - rect.left).abs(), Point(rect.left - radius, border.y)),
    ((border.x - rect.right).abs(), Point(rect.right + radius, border.y)),
    ((border.y - rect.top).abs(), Point(border.x, rect.top - radius)),
    ((border.y - rect.bottom).abs(), Point(border.x, rect.bottom + radius)),
  ];
  return candidates.reduce((best, next) => next.$1 < best.$1 ? next : best).$2;
}

/// Moves both ends of a routed polyline while retaining Dagre's bends.
/// Displacement is interpolated by arc-length position, so moved nodes do not
/// replace obstacle-aware routes with direct segments.
List<Point> _translateRoute(
  List<Point> points,
  Point sourceDelta,
  Point targetDelta,
) {
  if (points.length < 2) return points;
  var total = 0.0;
  final distances = <double>[0];
  for (var i = 1; i < points.length; i++) {
    total += points[i].distanceTo(points[i - 1]);
    distances.add(total);
  }
  return [
    for (var i = 0; i < points.length; i++)
      Point(
        points[i].x +
            sourceDelta.x * (1 - (total == 0 ? 0 : distances[i] / total)) +
            targetDelta.x * (total == 0 ? 0 : distances[i] / total),
        points[i].y +
            sourceDelta.y * (1 - (total == 0 ? 0 : distances[i] / total)) +
            targetDelta.y * (total == 0 ? 0 : distances[i] / total),
      ),
  ];
}

/// The width a box row wraps at in mermaid.js 12: `requirementBox.ts`
/// `addText` passes `calculateTextWidth(text) + 50`, and
/// `calculateTextWidth` measures in the config font, about 0.85 of the
/// width the row then takes in the theme font. So a row wraps only when it
/// is longer than about 330 px (a 770 px row wraps at about 705 px).
double _neoWrapWidth(RichLabels labels, LabelText text, SceneTextStyle style) =>
    labels.measure(text, style).width * _calculatedWidthRatio + 50;

/// `calculateTextWidth` over the rendered width of a box row, measured on
/// the rows of mermaid.js 12.4.1 `upstream-requirement-02` (0.83 to 0.90).
const double _calculatedWidthRatio = 0.85;

/// The relation label: `<<type>>` in mermaid.js 12, `«type»` before.
String _relationText(ReqRelation r, {required bool neo}) =>
    neo ? '<<${r.label}>>' : '«${r.label}»';

/// A requirement or element box in the mermaid.js 12 `neo` look: the
/// palette slot (requirements first, then elements) fills the box and
/// colours its 2 px border and divider; `style` and `classDef` win over it
/// without shifting the cycle; the box casts the drop shadow.
SceneGroup _neoBox(
  ReqNode n,
  Rect rect,
  List<(LabelText, SceneTextStyle, Size, bool)> lines,
  (List<double>, double?) rows,
  Map<String, String> styles,
  int colorIndex,
  MermaidTheme theme,
  RequirementConfig config,
  RichLabels labels,
) {
  final fill =
      _styleColor(styles['fill']) ??
      config.rectFill ??
      paletteBackground(theme, colorIndex) ??
      theme.requirementBackground;
  final stroke = SceneStroke(
    color:
        _styleColor(styles['stroke']) ??
        config.rectBorderColor ??
        paletteBorder(theme, colorIndex) ??
        theme.requirementBorderColor,
    width:
        _styleWidth(styles['stroke-width']) ??
        (config.customRectBorderSize
            ? config.rectBorderSize
            : theme.strokeWidth),
  );
  final textColor =
      _styleColor(styles['color']) ??
      config.textColor ??
      theme.requirementTextColor;
  final (tops, divider) = rows;
  final children = <SceneNode>[
    SceneShape(
      geometry: RectGeometry(rect),
      fill: SceneFill(fill),
      stroke: stroke,
      shadow: neoNodeShadow(theme),
    ),
    if (divider != null)
      SceneShape(
        geometry: PathGeometry([
          MoveTo(Point(rect.left, rect.top + divider)),
          LineTo(Point(rect.right, rect.top + divider)),
        ]),
        stroke: stroke,
      ),
  ];
  for (var i = 0; i < lines.length; i++) {
    final (text, style, s, _) = lines[i];
    // Type and name are centred; the body starts at half the padding
    // (`text-align: start` under the ELK layout of mermaid 12).
    final centred = i < 2;
    children.addAll(
      labels.paint(
        text,
        bounds: Rect.fromLTWH(
          centred
              ? rect.center.x - s.width / 2
              : rect.left + config.rectPadding / 2,
          rect.top + tops[i],
          s.width,
          s.height,
        ),
        style: style,
        color: textColor,
        maxWidth: _neoWrapWidth(labels, text, style),
        align: centred ? SceneTextAlign.center : SceneTextAlign.left,
      ),
    );
  }
  return SceneGroup(
    id: n.id,
    semanticLabel: _displayName(n.id).text,
    link: n.link,
    tooltip: n.tooltip,
    children: children,
  );
}

/// A relation in the mermaid.js 12 `neo` look: a 2 px line from border to
/// border (dashed 10/7 except `contains`; the later inline `10,7` beats the
/// neo 2/2 pattern upstream) with the `requirement_*_neo` markers.
List<SceneNode> _neoRelation(
  List<Point> pts,
  bool isContains,
  MermaidTheme theme,
) {
  final color = theme.relationColor;
  final width = theme.strokeWidth;
  final nodes = <SceneNode>[
    SceneShape(
      geometry: PathGeometry([
        MoveTo(pts.first),
        for (final p in pts.skip(1)) LineTo(p),
      ]),
      stroke: SceneStroke(
        color: color,
        width: width,
        dash: isContains ? null : const [10, 7],
      ),
    ),
  ];
  if (isContains) {
    // `requirement_containsStart`: circle r 9 centred 10 px out from the
    // source border, with a cross, all at 2 px.
    final border = pts.first;
    final out = direction(border, pts[1]);
    final perp = Point(-out.y, out.x);
    final center = border + out * 10;
    final stroke = SceneStroke(color: color, width: width);
    nodes
      ..add(SceneShape(geometry: CircleGeometry(center, 9), stroke: stroke))
      ..add(
        SceneShape(
          geometry: PathGeometry([
            MoveTo(center - out * 9),
            LineTo(center + out * 9),
            MoveTo(center - perp * 9),
            LineTo(center + perp * 9),
          ]),
          stroke: stroke,
        ),
      );
  } else {
    // `requirement_arrowEnd`: an open V with its tip on the target border.
    // Its 25 x 20 viewBox in a 20 x 20 marker scales it (and the 2 px
    // stroke) by 0.8: 16 px long, 16 px wide.
    final tip = pts.last;
    final dir = direction(pts[pts.length - 2], tip);
    final perp = Point(-dir.y, dir.x);
    nodes.add(
      SceneShape(
        geometry: PathGeometry([
          MoveTo(tip - dir * 16 + perp * 8),
          LineTo(tip),
          LineTo(tip - dir * 16 - perp * 8),
        ]),
        stroke: SceneStroke(color: color, width: width * 0.8),
      ),
    );
  }
  return nodes;
}
