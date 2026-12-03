/// Kanban board (`kanban`): columns of stacked task cards. Indentation nests
/// tasks under the preceding column. Reference: upstream kanban db/renderer.
library;

import 'dart:math' as math;

import '../../color.dart';
import '../../config_values.dart';
import '../../detect.dart';
import '../../directives.dart';
import '../../geometry.dart';
import '../../icons/icon_registry.dart';
import '../../ir/scene.dart';
import '../../ir/scene_utils.dart';
import '../../parse_error.dart';
import '../../text/html_tags.dart';
import '../../text/markdown_label.dart';
import '../../text/text_measurer.dart';
import '../../text/text_style.dart';
import '../../theme/theme.dart';

final _kanbanItemSpec = RegExp(r'^([^\s\[\(\{@]+)\s*[\[\(\{]+(.*?)[\]\)\}]+\s*$');
final _kanbanBareId = RegExp(r'^(\S+)$');
final _kanbanHeader = RegExp(r'^\s*kanban\b');
final _kanbanClassDef = RegExp(r'^classDef\s+([^\s]+)\s+(.+)$');
final _kanbanClassAssign = RegExp(r'^class\s+([^\s]+)\s+([^\s]+)\s*$');
final _kanbanStyle = RegExp(r'^style\s+([^\s]+)\s+(.+)$');
final _kanbanClick = RegExp(r'^click\s+(\S+)\s+([\s\S]*)$');
final _kanbanHrefPrefix = RegExp(r'^href\s+');
final _kanbanClickAction = RegExp(r'^"([^"]*)"\s*(?:"([^"]*)")?');
final _kanbanLinkStyle = RegExp(r'^linkStyle\b');
final _kanbanMetadataBlockStart = RegExp(r'@\s*\{');
final _kanbanNumber = RegExp(r'[-+]?\d*\.?\d+');
final _kanbanNumberBare = RegExp(r'\d*\.?\d+');

/// A single task card. Optional metadata (`ticket`/`priority`/`assigned`/
/// `icon`) is parsed from a trailing `@{ ... }` YAML-ish block, matching
/// upstream `kanbanDb.ts:addNode`.
class KanbanTask {
  KanbanTask(this.title, {this.id});
  final String? id;
  LabelText title;
  String? ticket;
  String? priority;
  LabelText? assigned;
  String? icon;
  final classes = <String>[];
  final styles = <String, String>{};
  String? link;
  String? tooltip;
}

class KanbanColumn {
  KanbanColumn(this.title);
  final LabelText title;

  /// Rich task cards with optional metadata.
  final cards = <KanbanTask>[];

  /// Task titles, in order. Backward-compatible view over [cards].
  List<String> get tasks => [for (final c in cards) c.title.text];
}

class KanbanBoard {
  const KanbanBoard(this.columns, {this.classDefs = const {}});
  final List<KanbanColumn> columns;
  final Map<String, Map<String, String>> classDefs;
}

/// The node id and visible label parsed from a node line.
class _NodeHead {
  _NodeHead(this.id, this.label);
  final String? id;
  final LabelText label;
}

/// Strips an optional `id[...]` / `id(...)` prefix and surrounding quotes,
/// returning the node id (if any) and the visible label. Matches upstream
/// node-id syntax loosely.
_NodeHead _parseHead(String s) {
  final t = s.trim();
  // `id[label]`, `id(label)`, `id((label))`, `id{{label}}` — id + inner label.
  final m = _kanbanItemSpec.firstMatch(t);
  String? id;
  String label;
  if (m != null) {
    id = m.group(1);
    label = m.group(2)!;
  } else {
    // Bare `id` with no brackets: id and label coincide (only when it is a
    // single token with no spaces; otherwise it is a plain label).
    final bare = _kanbanBareId.firstMatch(t);
    id = bare?.group(1);
    label = t;
  }
  if (label.length >= 2 && label.startsWith('"') && label.endsWith('"')) {
    label = label.substring(1, label.length - 1);
  }
  // mermaid.js shows kanban labels as HTML labels.
  return _NodeHead(id, parseHtmlLabel(label));
}

/// Parses one `key: value` line from a `@{ ... }` block. Values may be quoted.
void _applyMeta(KanbanTask task, String key, String value) {
  var v = value.trim();
  if (v.length >= 2 &&
      ((v.startsWith('"') && v.endsWith('"')) ||
          (v.startsWith("'") && v.endsWith("'")))) {
    v = v.substring(1, v.length - 1);
  }
  switch (key.trim()) {
    case 'label':
    case 'descr':
      task.title = parseHtmlLabel(v);
      break;
    case 'ticket':
      task.ticket = v;
      break;
    case 'priority':
      task.priority = _normalizePriority(v);
      break;
    case 'assigned':
      task.assigned = parseHtmlLabel(v);
      break;
    case 'icon':
      task.icon = v;
      break;
  }
}

/// Upstream `colorFromPriority` matches the exact strings
/// `Very High | High | Medium | Low | Very Low`. Be lenient about casing so
/// inputs like `high` still resolve.
String? _normalizePriority(String raw) {
  switch (raw.trim().toLowerCase()) {
    case 'very high':
      return 'Very High';
    case 'high':
      return 'High';
    case 'medium':
      return 'Medium';
    case 'low':
      return 'Low';
    case 'very low':
      return 'Very Low';
    default:
      return raw.trim();
  }
}

/// Priority → left-edge bar color (upstream `kanbanItem.ts:colorFromPriority`).
Color? _colorFromPriority(String? priority) {
  switch (priority) {
    case 'Very High':
      return const Color(0xffff0000); // red
    case 'High':
      return const Color(0xffffa500); // orange
    case 'Low':
      return const Color(0xff0000ff); // blue
    case 'Very Low':
      return const Color(0xffadd8e6); // lightblue
    case 'Medium':
    default:
      return null; // no stroke
  }
}

KanbanBoard parseKanban(String source) {
  final text = stripMetadata(source);
  final lines = text.split('\n');
  final columns = <KanbanColumn>[];
  var seenHeader = false;
  int? columnIndent;
  // The most recently added task, so a following `@{ ... }` block attaches.
  KanbanTask? lastTask;
  // Task ids → task, so an `id@{ ... }` block attaches to the named task even
  // when other lines intervene (upstream attaches by id).
  final tasksById = <String, KanbanTask>{};
  final classDefs = <String, Map<String, String>>{};

  for (var i = 0; i < lines.length; i++) {
    final raw = lines[i];
    var line = raw;
    final c = line.indexOf('%%');
    if (c >= 0) line = line.substring(0, c);
    if (line.trim().isEmpty) continue;
    if (!seenHeader) {
      if (!_kanbanHeader.hasMatch(line)) {
        throw MermaidParseException('expected "kanban" header', line: i + 1);
      }
      seenHeader = true;
      continue;
    }

    final trimmed = line.trim();

    final classDef = _kanbanClassDef.firstMatch(trimmed);
    if (classDef != null) {
      final styles = _parseStyles(classDef.group(2)!);
      for (final name in classDef.group(1)!.split(',')) {
        classDefs[name.trim()] = styles;
      }
      lastTask = null;
      continue;
    }
    final classStatement = _kanbanClassAssign.firstMatch(trimmed);
    if (classStatement != null) {
      for (final id in classStatement.group(1)!.split(',')) {
        final task = tasksById[id.trim()];
        if (task != null) task.classes.add(classStatement.group(2)!);
      }
      lastTask = null;
      continue;
    }
    final style = _kanbanStyle.firstMatch(trimmed);
    if (style != null) {
      tasksById[style.group(1)!]?.styles.addAll(_parseStyles(style.group(2)!));
      lastTask = null;
      continue;
    }
    final click = _kanbanClick.firstMatch(trimmed);
    if (click != null) {
      var interaction = click.group(2)!.trim();
      interaction = interaction.replaceFirst(_kanbanHrefPrefix, '');
      final url = _kanbanClickAction.firstMatch(interaction);
      final task = tasksById[click.group(1)!];
      if (task != null && url != null) {
        task.link = url.group(1);
        task.tooltip = url.group(2);
      }
      // JavaScript callbacks are not executed. Dart consumers handle task
      // taps through MermaidDiagram.onNodeTap.
      lastTask = null;
      continue;
    }
    // Kanban has no edges, so linkStyle has no applicable target.
    if (_kanbanLinkStyle.hasMatch(trimmed)) {
      lastTask = null;
      continue;
    }

    // A `@{ ... }` shape-data block. May be on one line (`id@{ ... }`) or span
    // multiple lines. The id before `@{` names the target task; otherwise it
    // attaches to the most recently added task.
    final blockStart = _kanbanMetadataBlockStart.firstMatch(trimmed);
    if (blockStart != null) {
      final prefix = trimmed.substring(0, blockStart.start).trim();
      final target = (prefix.isNotEmpty ? tasksById[prefix] : null) ?? lastTask;
      if (target == null) continue;
      final buffer = StringBuffer(trimmed.substring(blockStart.end));
      var closed = buffer.toString().contains('}');
      while (!closed && i + 1 < lines.length) {
        i++;
        final next = lines[i];
        if (next.contains('}')) {
          buffer.write('\n');
          buffer.write(next.substring(0, next.indexOf('}')));
          closed = true;
        } else {
          buffer.write('\n');
          buffer.write(next);
        }
      }
      // Strip a trailing `}` left on the opening line.
      var body = buffer.toString();
      final brace = body.indexOf('}');
      if (brace >= 0) body = body.substring(0, brace);
      _applyBlock(target, body);
      continue;
    }

    // Lines that begin with `@{` but have no preceding task are ignored.
    if (trimmed.startsWith('@')) continue;

    final indent = line.length - line.trimLeft().length;
    columnIndent ??= indent;
    final head = _parseHead(line);
    if (indent <= columnIndent) {
      columns.add(KanbanColumn(head.label));
      lastTask = null;
    } else if (columns.isNotEmpty) {
      final task = KanbanTask(head.label, id: head.id);
      columns.last.cards.add(task);
      if (head.id != null) tasksById[head.id!] = task;
      lastTask = task;
    }
  }
  if (!seenHeader) throw const MermaidParseException('empty kanban source');
  return KanbanBoard(columns, classDefs: classDefs);
}

Map<String, String> _parseStyles(String text) {
  final styles = <String, String>{};
  var depth = 0;
  final part = StringBuffer();
  void addPart() {
    final value = part.toString().trim();
    part.clear();
    final colon = value.indexOf(':');
    if (colon > 0) {
      styles[value.substring(0, colon).trim()] = value
          .substring(colon + 1)
          .trim();
    }
  }

  for (final codeUnit in text.codeUnits) {
    final char = String.fromCharCode(codeUnit);
    if (char == '(') depth++;
    if (char == ')') depth--;
    if (char == ',' && depth == 0) {
      addPart();
    } else {
      part.write(char);
    }
  }
  addPart();
  return styles;
}

Map<String, String> _taskStyles(KanbanBoard board, KanbanTask task) {
  final styles = <String, String>{};
  styles.addAll(board.classDefs['default'] ?? const {});
  for (final className in task.classes) {
    styles.addAll(board.classDefs[className] ?? const {});
  }
  styles.addAll(task.styles);
  return styles;
}

double? _styleWidth(String? value) {
  if (value == null) return null;
  return double.tryParse(
    _kanbanNumber.firstMatch(value)?.group(0) ?? '',
  );
}

Color? _styleColor(String? value) =>
    value == null ? null : Color.tryParse(value);

List<double>? _styleDash(String? value) {
  if (value == null) return null;
  final values = _kanbanNumberBare
      .allMatches(value)
      .map((match) => double.tryParse(match.group(0)!))
      .whereType<double>()
      .where((number) => number >= 0)
      .toList();
  return values.isEmpty ? null : values;
}

/// Applies the `key: value` pairs found inside a `@{ ... }` block body.
void _applyBlock(KanbanTask task, String body) {
  for (final line in body.split('\n')) {
    final t = line.trim();
    if (t.isEmpty) continue;
    final idx = t.indexOf(':');
    if (idx <= 0) continue;
    final key = t.substring(0, idx);
    final value = t.substring(idx + 1);
    _applyMeta(task, key, value);
  }
}

// Upstream renderer constants. `sectionWidth` defaults to 200; the renderer
// hardcodes `padding = 10`.
// Inner label padding (upstream `labelPaddingX/Y = 10`).
const _labelPadX = 10.0;
// Default minimum label height upstream seeds `maxLabelHeight` with.
const _minLabelHeight = 25.0;
const _iconSize = 20.0;
const _iconGap = 5.0;

/// Section fill color for section index `s`. Upstream `styles.ts:genSections`
/// paints `.section-${i-1} rect` with `adjuster(cScale[i], 10)` where in light
/// mode `adjuster = lighten(_, 10)`. The `.section-${i-1}` offset means section
/// `s` uses loop `i = s + 1`, i.e. `cScale[(s + 1) % 12 ... ]` — section 0 maps
/// to `cScale2` (tertiaryColor). Sourced from the theme so non-default palettes
/// (dark/forest/neutral) adapt; the default theme is pixel-identical to the
/// previously-inlined constants (verified against khroma `lighten`).
Color _sectionFill(MermaidTheme theme, int s) {
  // section s -> loop i = s + 1; styles.ts paints class `.section-(i-1)` with
  // cScale[i]. Section 0 -> cScale[2]; wrap within the 12-entry palette.
  final cScale = theme.cScale;
  final color = cScale[(s + 2) % cScale.length];
  return _lighten(color, 10);
}

/// khroma `lighten(color, amount)`: HSL lightness += amount/100, clamped to
/// [0, 1]. Preserves alpha.
Color _lighten(Color c, double amount) {
  final hsl = _rgbToHsl(c.red, c.green, c.blue);
  final l = (hsl[2] + amount / 100).clamp(0.0, 1.0);
  final rgb = _hslToRgb(hsl[0], hsl[1], l);
  return Color.fromARGB(c.alpha, rgb[0], rgb[1], rgb[2]);
}

List<double> _rgbToHsl(int r, int g, int b) {
  final rr = r / 255, gg = g / 255, bb = b / 255;
  final mx = math.max(rr, math.max(gg, bb));
  final mn = math.min(rr, math.min(gg, bb));
  var h = 0.0, s = 0.0;
  final l = (mx + mn) / 2;
  if (mx != mn) {
    final d = mx - mn;
    s = l > 0.5 ? d / (2 - mx - mn) : d / (mx + mn);
    if (mx == rr) {
      h = (gg - bb) / d + (gg < bb ? 6 : 0);
    } else if (mx == gg) {
      h = (bb - rr) / d + 2;
    } else {
      h = (rr - gg) / d + 4;
    }
    h /= 6;
  }
  return [h, s, l];
}

List<int> _hslToRgb(double h, double s, double l) {
  double r, g, b;
  if (s == 0) {
    r = g = b = l;
  } else {
    final q = l < 0.5 ? l * (1 + s) : l + s - l * s;
    final p = 2 * l - q;
    r = _hue2rgb(p, q, h + 1 / 3);
    g = _hue2rgb(p, q, h);
    b = _hue2rgb(p, q, h - 1 / 3);
  }
  return [(r * 255).round(), (g * 255).round(), (b * 255).round()];
}

double _hue2rgb(double p, double q, double t) {
  if (t < 0) t += 1;
  if (t > 1) t -= 1;
  if (t < 1 / 6) return p + (q - p) * 6 * t;
  if (t < 1 / 2) return q;
  if (t < 2 / 3) return p + (q - p) * (2 / 3 - t) * 6;
  return p;
}

/// Section title text color. Upstream `.section-${i-1} text { fill:
/// cScaleLabel${i} }`; for default-theme sections this resolves to
/// `labelTextColor` = `#333333`. (The shared `theme.cScaleLabel` defaults to
/// pure black for these indices rather than `#333`, so sourcing it would change
/// the default render; kept inlined to preserve pixel-identity.)
const _sectionTextColor = Color(0xff333333);

class KanbanConfig {
  const KanbanConfig({
    this.padding = 10,
    this.sectionWidth = 200,
    this.ticketBaseUrl = '',
  });

  final double padding, sectionWidth;
  final String ticketBaseUrl;

  factory KanbanConfig.fromSource(String source) {
    final v = resolveDiagramConfig(source, 'kanban');
    return KanbanConfig(
      padding: nonNegativeDouble(v, 'padding', 10),
      sectionWidth: positiveDouble(v, 'sectionWidth', 200),
      ticketBaseUrl: stringValue(v, 'ticketBaseUrl', ''),
    );
  }
}

RenderScene layoutKanban(
  KanbanBoard board, {
  required TextMeasurer measurer,
  required MermaidTheme theme,
  KanbanConfig config = const KanbanConfig(),
}) {
  ensureBuiltinIconPacks();
  final width = config.sectionWidth;
  final padding = config.padding;
  final cardW = width - 1.5 * padding;
  final baseStyle = SceneTextStyle(
    fontFamily: theme.fontFamily,
    fontSize: theme.fontSize,
  );
  final titleStyle = baseStyle.copyWith(fontWeight: 700);
  final nodes = <SceneNode>[];
  // Section, card title and assigned labels, with `<b>`/`<i>` runs.
  final labels = RichLabels(measurer);
  double titleMaxWidth(bool hasIcon) => math.max(
    0,
    cardW - 2 * _labelPadX - (hasIcon ? _iconSize + _iconGap : 0),
  );

  // First pass: measure each section label so all sections share one
  // `maxLabelHeight` (upstream seeds it at 25 and grows it).
  var maxLabelHeight = _minLabelHeight;
  final titleSizes = <Size>[];
  for (final col in board.columns) {
    final ts = labels.measure(col.title, titleStyle, maxWidth: width);
    titleSizes.add(ts);
    maxLabelHeight = math.max(maxLabelHeight, ts.height);
  }

  // Upstream places the section label inside the box's top band and starts
  // cards immediately below the tallest label.
  final labelTop = maxLabelHeight;

  for (var ci = 0; ci < board.columns.length; ci++) {
    final col = board.columns[ci];
    final fill = _sectionFill(theme, ci);

    // Horizontal placement mirrors upstream `section.x = WIDTH*cnt +
    // (cnt-1)*padding/2` (cnt = ci+1): step = WIDTH + padding/2.
    final x = ci * (width + padding / 2);

    // Stack cards. Upstream item `totalHeight = max(bbox.height +
    // labelPaddingY*2, node.height)` (+ ticket/assigned adjust). The vertical
    // cursor advances by `bbox.height/2 + padding/2` between cards.
    final cardLayout = <_CardLayout>[];
    var y = labelTop; // top of the section box content (== upstream `top`)
    for (final task in col.cards) {
      final styles = _taskStyles(board, task);
      final hasIcon = task.icon != null && lookupIcon(task.icon!) != null;
      final titleInset = hasIcon ? _iconSize + _iconGap : 0.0;
      final measuredTitle = labels.measure(
        task.title,
        baseStyle,
        maxWidth: titleMaxWidth(hasIcon),
      );
      final titleSz = Size(
        measuredTitle.width + titleInset,
        math.max(measuredTitle.height, hasIcon ? _iconSize : 0),
      );
      final ticketSz = (task.ticket != null && task.ticket!.isNotEmpty)
          ? measurer.measure(task.ticket!, baseStyle, maxWidth: cardW)
          : null;
      final assignedSz = (task.assigned != null && task.assigned!.isNotEmpty)
          ? labels.measure(task.assigned!, baseStyle, maxWidth: cardW)
          : null;
      final metadataHeight = math.max(
        ticketSz?.height ?? 0,
        assignedSz?.height ?? 0,
      );
      final metadataGap = metadataHeight > 0 ? padding / 2 : 0.0;
      final totalHeight =
          padding + titleSz.height + metadataGap + metadataHeight + padding;
      cardLayout.add(
        _CardLayout(
          task,
          titleSz,
          ticketSz,
          assignedSz,
          y,
          totalHeight,
          metadataGap,
          hasIcon,
          styles,
        ),
      );
      // Advance cursor: upstream `y = item.y + bbox.height/2 + padding/2`,
      // with `item.y = y + bbox.height/2` ⇒ y += totalHeight + padding/2.
      y += totalHeight + padding / 2;
    }

    // Section height: max(y - top + 3*padding, 50) + (maxLabelHeight - 25).
    final boxHeight =
        math.max(y - labelTop + 3 * padding, 50.0) +
        (maxLabelHeight - _minLabelHeight);

    // Section box: pale theme fill, same color stroke (upstream paints both
    // fill and stroke with `adjuster(cScale, 10)`). rx/ry = 5.
    nodes.add(
      SceneShape(
        geometry: RectGeometry(
          Rect.fromLTWH(x, 0, width, boxHeight),
          rx: 5,
          ry: 5,
        ),
        fill: SceneFill(fill),
        stroke: SceneStroke(color: fill),
      ),
    );
    // Section label starts at the section box top and is centered across it.
    final titleSz = titleSizes[ci];
    nodes.addAll(
      labels.paint(
        col.title,
        bounds: Rect.fromLTWH(x, 0, width, titleSz.height),
        style: titleStyle,
        color: _sectionTextColor,
        maxWidth: width,
      ),
    );

    // Cards: white fill, neutral nodeBorder stroke (1px), rx/ry = 5.
    for (final card in cardLayout) {
      // Upstream shares the section and item center; the narrower card is
      // therefore inset equally on both sides.
      final cardX = x + (width - cardW) / 2;
      final cardRect = Rect.fromLTWH(cardX, card.y, cardW, card.totalHeight);
      final cardChildren = <SceneNode>[];
      final fillColor = _styleColor(card.styles['fill']) ?? theme.background;
      final strokeColor =
          _styleColor(card.styles['stroke']) ?? theme.nodeBorder;
      final textColor = _styleColor(card.styles['color']) ?? theme.textColor;
      cardChildren.add(
        SceneShape(
          geometry: RectGeometry(cardRect, rx: 5, ry: 5),
          fill: SceneFill(fillColor),
          stroke: SceneStroke(
            color: strokeColor,
            width: _styleWidth(card.styles['stroke-width']) ?? 1,
            dash: _styleDash(card.styles['stroke-dasharray']),
          ),
        ),
      );

      // Priority bar: a 4px vertical line on the left inner edge.
      final priColor = _colorFromPriority(card.task.priority);
      if (priColor != null) {
        final lineX = cardRect.left + 2;
        final y1 = cardRect.top + (5 ~/ 2); // floor(rx/2), rx = 5
        final y2 = cardRect.bottom - (5 ~/ 2);
        cardChildren.add(
          SceneShape(
            geometry: RectGeometry(Rect.fromLTWH(lineX - 2, y1, 4, y2 - y1)),
            fill: SceneFill(priColor),
          ),
        );
      }

      // Title (left-aligned, `padding - totalWidth/2` from center ⇒ left
      // inset of `labelPadX`). Sits in the upper band of the card.
      final titleY = cardRect.top + padding;
      if (card.hasIcon) {
        cardChildren.addAll(
          renderIcon(
            card.task.icon!,
            Rect.fromLTWH(
              cardRect.left + _labelPadX,
              titleY + (card.titleSize.height - _iconSize) / 2,
              _iconSize,
              _iconSize,
            ),
            textColor,
          ),
        );
      }
      cardChildren.addAll(
        labels.paint(
          card.task.title,
          maxWidth: titleMaxWidth(card.hasIcon),
          bounds: Rect.fromLTWH(
            cardRect.left +
                _labelPadX +
                (card.hasIcon ? _iconSize + _iconGap : 0),
            titleY,
            cardW - 2 * _labelPadX - (card.hasIcon ? _iconSize + _iconGap : 0),
            card.titleSize.height,
          ),
          style: baseStyle,
          color: textColor,
          align: SceneTextAlign.left,
        ),
      );

      // Keep the ticket link scoped to the ticket label, not the whole card.
      if (card.ticketSize != null) {
        final ticketY = titleY + card.titleSize.height + card.metadataGap;
        final ticket = SceneText(
          text: card.task.ticket!,
          bounds: Rect.fromLTWH(
            cardRect.left + _labelPadX,
            ticketY,
            cardW - 2 * _labelPadX,
            card.ticketSize!.height,
          ),
          style: baseStyle,
          color: textColor,
          align: SceneTextAlign.left,
          underline: config.ticketBaseUrl.isNotEmpty,
        );
        cardChildren.add(
          config.ticketBaseUrl.isEmpty
              ? ticket
              : SceneGroup(
                  id: card.task.link == null ? card.task.id : null,
                  role: SceneGroupRole.node,
                  link: config.ticketBaseUrl.replaceFirst(
                    '#TICKET#',
                    card.task.ticket!,
                  ),
                  children: [ticket],
                ),
        );
      }

      // Assigned label (right-aligned, on the same row as the ticket).
      if (card.assignedSize != null) {
        final assignedY = titleY + card.titleSize.height + card.metadataGap;
        cardChildren.addAll(
          labels.paint(
            card.task.assigned!,
            maxWidth: cardW,
            bounds: Rect.fromLTWH(
              cardRect.left + _labelPadX,
              assignedY,
              cardW - 2 * _labelPadX,
              card.assignedSize!.height,
            ),
            style: baseStyle,
            color: textColor,
            align: SceneTextAlign.right,
          ),
        );
      }
      if (card.task.link != null || card.task.tooltip != null) {
        nodes.add(
          SceneGroup(
            id: card.task.id,
            role: SceneGroupRole.node,
            semanticLabel: card.task.title.text,
            link: card.task.link,
            tooltip: card.task.tooltip,
            children: cardChildren,
          ),
        );
      } else {
        nodes.addAll(cardChildren);
      }
    }
  }

  final bounds = sceneBounds(nodes) ?? const Rect.fromLTWH(0, 0, 100, 60);
  const m = 16.0;
  return RenderScene(
    size: Size(bounds.width + 2 * m, bounds.height + 2 * m),
    background: theme.background,
    nodes: [
      for (final n in nodes)
        translateSceneNode(n, m - bounds.left, m - bounds.top),
    ],
  );
}

class _CardLayout {
  _CardLayout(
    this.task,
    this.titleSize,
    this.ticketSize,
    this.assignedSize,
    this.y,
    this.totalHeight,
    this.metadataGap,
    this.hasIcon,
    this.styles,
  );
  final KanbanTask task;
  final Size titleSize;
  final Size? ticketSize;
  final Size? assignedSize;
  final double y;
  final double totalHeight;
  final double metadataGap;
  final bool hasIcon;
  final Map<String, String> styles;
}
