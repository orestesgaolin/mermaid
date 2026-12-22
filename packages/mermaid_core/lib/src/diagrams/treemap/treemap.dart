/// Treemap (`treemap-beta`): nested rectangles sized by value. Indentation
/// builds the hierarchy; leaves carry `: value`, branches sum their children.
/// Uses a squarified layout (Bruls/Huizing/van Wijk) with a d3-style padding
/// model (header + inner/outer gaps). Reference: upstream treemap renderer.
library;

import 'dart:math' as math;

import '../../color.dart';
import '../../config_values.dart';
import '../../detect.dart';
import '../../directives.dart';
import '../../geometry.dart';
import '../../ir/scene.dart';
import '../../ir/scene_utils.dart';
import '../../parse_error.dart';
import '../../text/text_measurer.dart';
import '../../text/text_style.dart';
import '../../theme/theme.dart';

final _treemapHeader = RegExp(r'^\s*treemap(-beta)?\b');
final _classDefLine = RegExp(
  r'^classDef\s+([a-zA-Z_][a-zA-Z0-9_]*)\s*(.*?);?\s*$',
);
final _titleOptionalLine = RegExp(r'^title(?:\s+(.*))?$');
final _accLine = RegExp(r'^(accTitle|accDescr)\b');
final _quotedItem = RegExp(
  r'''^(?:"([^"]*)"|'([^']*)')\s*(?:(?:[:,])\s*([0-9_.,]+))?\s*(?::::([a-zA-Z_][a-zA-Z0-9_]*))?\s*$''',
);
final _bareItem = RegExp(
  r'''^([^:,]+?)\s*(?:(?:[:,])\s*([0-9_.,]+))?\s*(?::::([a-zA-Z_][a-zA-Z0-9_]*))?\s*$''',
);
final _styleSeparator = RegExp('[,;]');
final _formatSpec = RegExp(r'^(,)?(?:\.(\d+))?([f%eg])$');
final _numberWithSuffix = RegExp(r'^(-?\d+)(.*)$');

class TreemapNode {
  TreemapNode(this.label, this.value, {this.isLeafNode = false, this.cssClass});

  final String label;
  double value; // own value for leaves; summed for branches
  final children = <TreemapNode>[];

  /// True when the source line carried `: value` (i.e. parsed as a `Leaf`).
  /// Upstream decides leaf-vs-section by item type, not by child count.
  final bool isLeafNode;

  /// `:::class` selector applied to this node, if any.
  final String? cssClass;

  bool get isLeaf => isLeafNode || children.isEmpty;
  double get total =>
      isLeaf ? value : children.fold(0.0, (a, c) => a + c.total);
}

/// Style overrides from a `classDef`. Only the properties upstream consumes
/// for treemap nodes are kept (`fill`, `stroke`, `color`).
class TreemapClass {
  const TreemapClass({this.fill, this.stroke, this.color});
  final Color? fill;
  final Color? stroke;
  final Color? color;
}

class Treemap {
  const Treemap(this.roots, this.title, {this.classes = const {}});
  final List<TreemapNode> roots;
  final String? title;
  final Map<String, TreemapClass> classes;
}

/// Typed values from upstream's `config.treemap` interface and defaults.
///
/// Treemap is not yet included in upstream's generated config schema. Its
/// configuration is declared beside the renderer in `types.ts` and
/// `defaultConfig.ts`.
class TreemapConfig {
  const TreemapConfig({
    this.padding = 10,
    this.diagramPadding = 8,
    this.showValues = true,
    this.nodeWidth = 100,
    this.nodeHeight = 40,
    @Deprecated(
      'Mermaid.js 12.4.1 and this scene renderer do not read this setting.',
    )
    this.borderWidth = 1,
    @Deprecated(
      'Mermaid.js 12.4.1 and this scene renderer do not read this setting.',
    )
    this.valueFontSize = 12,
    @Deprecated(
      'Mermaid.js 12.4.1 and this scene renderer do not read this setting.',
    )
    this.labelFontSize = 14,
    this.valueFormat = ',',
  });

  final double padding;
  final double diagramPadding;
  final bool showValues;
  final double nodeWidth;
  final double nodeHeight;

  /// Retained for source compatibility; not read by the Mermaid.js renderer.
  @Deprecated(
    'Mermaid.js 12.4.1 and this scene renderer do not read this setting.',
  )
  final double borderWidth;

  /// Retained for source compatibility; not read by the Mermaid.js renderer.
  @Deprecated(
    'Mermaid.js 12.4.1 and this scene renderer do not read this setting.',
  )
  final double valueFontSize;

  /// Retained for source compatibility; not read by the Mermaid.js renderer.
  @Deprecated(
    'Mermaid.js 12.4.1 and this scene renderer do not read this setting.',
  )
  final double labelFontSize;
  final String valueFormat;

  factory TreemapConfig.fromSource(String source) {
    final values = resolveDiagramConfig(source, 'treemap');
    return TreemapConfig(
      padding: nonNegativeDouble(values, 'padding', 10),
      diagramPadding: nonNegativeDouble(values, 'diagramPadding', 8),
      showValues: boolValue(values, 'showValues', true),
      nodeWidth: positiveDouble(values, 'nodeWidth', 100),
      nodeHeight: positiveDouble(values, 'nodeHeight', 40),
      valueFormat: stringValue(values, 'valueFormat', ','),
    );
  }
}

Treemap parseTreemap(String source) {
  var title = frontmatterTitle(source);
  final text = stripMetadata(source);
  final lines = text.split('\n');
  final roots = <TreemapNode>[];
  final classes = <String, TreemapClass>{};
  final stack = <(int, TreemapNode)>[];
  var seenHeader = false;
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i];
    final c = line.indexOf('%%');
    if (c >= 0) line = line.substring(0, c);
    if (line.trim().isEmpty) continue;
    if (!seenHeader) {
      if (!_treemapHeader.hasMatch(line)) {
        throw MermaidParseException('expected "treemap" header', line: i + 1);
      }
      seenHeader = true;
      continue;
    }
    final indent = line.length - line.trimLeft().length;
    final content = line.trim();

    // classDef <name> <styles>[;]
    final cd = _classDefLine.firstMatch(content);
    if (cd != null) {
      classes[cd.group(1)!] = _parseClass(cd.group(2) ?? '');
      continue;
    }

    // `title <text>` directive (body) sets the diagram title when frontmatter
    // didn't already provide one. accTitle/accDescr are accepted and ignored.
    final tm = _titleOptionalLine.firstMatch(content);
    if (tm != null) {
      final t = tm.group(1)?.trim();
      if ((title == null || title.isEmpty) && t != null && t.isNotEmpty) {
        title = t;
      }
      continue;
    }
    if (_accLine.hasMatch(content)) continue;

    final parsed = _parseItem(content);
    if (parsed == null) continue;
    final node = parsed;
    while (stack.isNotEmpty && indent <= stack.last.$1) {
      stack.removeLast();
    }
    if (stack.isEmpty) {
      roots.add(node);
    } else {
      stack.last.$2.children.add(node);
    }
    // Only sections can have children; don't push leaves on the stack.
    if (!node.isLeafNode) stack.add((indent, node));
  }
  if (!seenHeader) throw const MermaidParseException('empty treemap source');
  return Treemap(roots, title, classes: classes);
}

/// Parses one treemap row into a node, or null if it doesn't match.
///
/// Grammar (Langium): `Section = STRING (:::ID)?`,
/// `Leaf = STRING (':'|',') NUMBER (:::ID)?`. STRING is quoted; NUMBER allows
/// digits, `_`, `.`, `,`.
TreemapNode? _parseItem(String content) {
  // "name" or 'name', optional ': value' / ', value', optional ':::class'.
  final m = _quotedItem.firstMatch(content);
  if (m == null) {
    // Tolerate an unquoted bare label (lenient fallback for our hand parser).
    final bare = _bareItem.firstMatch(content);
    if (bare == null) return null;
    final hasValue = bare.group(2) != null;
    return TreemapNode(
      bare.group(1)!.trim(),
      hasValue ? _parseNumber(bare.group(2)!) : 0.0,
      isLeafNode: hasValue,
      cssClass: bare.group(3),
    );
  }
  final label = m.group(1) ?? m.group(2) ?? '';
  final valueStr = m.group(3);
  final hasValue = valueStr != null;
  return TreemapNode(
    label,
    hasValue ? _parseNumber(valueStr) : 0.0,
    isLeafNode: hasValue,
    cssClass: m.group(4),
  );
}

/// Upstream `NUMBER2 = /[0-9_\.\,]+/`; thousands separators and underscores are
/// stripped before parsing.
double _parseNumber(String s) {
  final cleaned = s.replaceAll(',', '').replaceAll('_', '');
  return double.tryParse(cleaned) ?? 0.0;
}

/// Parses a classDef style string (`fill:#f00,stroke:#000,color:#fff`).
TreemapClass _parseClass(String styleText) {
  Color? fill, stroke, color;
  for (final part in styleText.split(_styleSeparator)) {
    final kv = part.split(':');
    if (kv.length < 2) continue;
    final key = kv[0].trim().toLowerCase();
    final value = kv.sublist(1).join(':').trim();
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
  return TreemapClass(fill: fill, stroke: stroke, color: color);
}

// --- Theme color scales ---------------------------------------------------
// Built from the shared MermaidTheme ordinal palette so non-default themes
// (dark/forest/neutral) adapt automatically. Default-theme values equal the
// previously-inlined constants for the fills, so default rendering is
// preserved.
//
// colorScale range = [transparent, cScale0..cScale11] (leaf/section fills).
List<Color?> _scaleRange(MermaidTheme theme) => <Color?>[null, ...theme.cScale];

// colorScalePeer range = [transparent, cScalePeer0..11] (border colors).
List<Color?> _peerRange(MermaidTheme theme) => <Color?>[
  null,
  ...theme.cScalePeer,
];

// colorScaleLabel range = [cScaleLabel0..11] (section/leaf text colors).
List<Color> _labelRange(MermaidTheme theme) => theme.cScaleLabel;

/// d3 `scaleOrdinal`: assigns range entries to domain keys in first-seen order,
/// cycling through the range.
class _OrdinalScale {
  _OrdinalScale(this.range);
  final List<Color?> range;
  final _index = <String, int>{};
  var _next = 0;

  Color? operator [](String key) {
    final i = _index.putIfAbsent(key, () => _next++);
    return range[i % range.length];
  }
}

/// d3-format `,`: a format without a type is `~g` with precision 12, so the
/// value prints like JS `toPrecision(12)` with insignificant zeros removed
/// (`1e+20`, `1234.5`), and the integer part is grouped by thousands.
String _fmt(double v) {
  if (!v.isFinite) return v.toString();
  final s = v.toStringAsPrecision(12);
  final e = s.indexOf('e');
  var mantissa = e < 0 ? s : s.substring(0, e);
  final exponent = e < 0 ? '' : s.substring(e);
  final dot = mantissa.indexOf('.');
  if (dot >= 0) {
    mantissa = mantissa.replaceFirst(_trailingZeros, '');
    if (mantissa.endsWith('.')) {
      mantissa = mantissa.substring(0, mantissa.length - 1);
    }
  }
  final intEnd = mantissa.contains('.')
      ? mantissa.indexOf('.')
      : mantissa.length;
  return '${_group(mantissa.substring(0, intEnd))}'
      '${mantissa.substring(intEnd)}$exponent';
}

final _trailingZeros = RegExp(r'0+$');

String _formatValue(double value, String pattern) {
  final currency = pattern.startsWith(r'$');
  final spec = currency ? pattern.substring(1) : pattern;
  final match = _formatSpec.firstMatch(spec);
  var text = _fmt(value);
  if (match != null) {
    final precision = int.tryParse(match.group(2) ?? '6') ?? 6;
    if (precision <= 20) {
      final kind = match.group(3);
      text = switch (kind) {
        '%' => '${(value * 100).toStringAsFixed(precision)}%',
        'e' => value.toStringAsExponential(precision),
        'g' => value.toStringAsPrecision(math.max(1, precision)),
        _ => value.toStringAsFixed(precision),
      };
      if (match.group(1) != null && kind != 'e') {
        text = _groupFormattedNumber(text);
      }
    }
  }
  return currency ? '${String.fromCharCode(36)}$text' : text;
}

/// Groups only the leading integer portion of a formatted number.
///
/// The formatter may append a percent suffix or an exponent. Those characters
/// must not affect where thousands separators are inserted.
String _groupFormattedNumber(String text) {
  final match = _numberWithSuffix.firstMatch(text);
  if (match == null) return text;
  return '${_group(match.group(1)!)}${match.group(2)!}';
}

String _group(String intPart) {
  final neg = intPart.startsWith('-');
  var digits = neg ? intPart.substring(1) : intPart;
  final buf = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buf.write(',');
    buf.write(digits[i]);
  }
  return neg ? '-$buf' : buf.toString();
}

const _sectionHeaderHeight = 25.0;
const _sectionInnerPadding = 10.0;
const _goldenRatio = 1.618033988749895;

RenderScene layoutTreemap(
  Treemap map, {
  required TextMeasurer measurer,
  required MermaidTheme theme,
  TreemapConfig config = const TreemapConfig(),
}) {
  final nodes = <SceneNode>[];
  // Mermaid's default treemap config supplies nodeWidth=100 and nodeHeight=40;
  // the renderer multiplies both by SECTION_INNER_PADDING (10).
  final w = config.nodeWidth * _sectionInnerPadding;
  final h = config.nodeHeight * _sectionInnerPadding;
  var titleH = 0.0;
  if (map.title != null && map.title!.isNotEmpty) titleH = 30;

  // A synthetic root holds all top-level nodes (upstream `getRoot`).
  final root = TreemapNode('', 0)..children.addAll(map.roots);

  // Sort every node's children by total value, descending (d3 `.sort`).
  void sortTree(TreemapNode n) {
    n.children.sort((a, b) => b.total.compareTo(a.total));
    for (final c in n.children) {
      sortTree(c);
    }
  }

  sortTree(root);

  final colorScale = _OrdinalScale(_scaleRange(theme));
  final peerScale = _OrdinalScale(_peerRange(theme));
  // colorScaleLabel keyed the same way (first-seen order), no leading slot.
  final labelRange = _labelRange(theme);
  final labelIndex = <String, int>{};
  var labelNext = 0;
  Color labelColor(String name) {
    final i = labelIndex.putIfAbsent(name, () => labelNext++);
    return labelRange[i % labelRange.length];
  }

  // Prime the ordinal scales in upstream's first-seen (pre-order) order so the
  // synthetic root's empty name takes the leading `transparent` slot and the
  // first real section maps to cScale0/cScalePeer0/cScaleLabel0.
  void primeColors(TreemapNode n) {
    colorScale[n.label];
    peerScale[n.label];
    labelColor(n.label);
    for (final c in n.children) {
      primeColors(c);
    }
  }

  primeColors(root);

  // Count leaves to pick the font-fit regime (upstream `isComplexTreemap`).
  var leafCount = 0;
  void countLeaves(TreemapNode n) {
    if (n.isLeaf) {
      leafCount++;
    } else {
      for (final c in n.children) {
        countLeaves(c);
      }
    }
  }

  countLeaves(root);
  final isComplex = leafCount > 20;
  final baseLabelFont = isComplex ? 16.0 : 38.0;
  final baseValueFont = isComplex ? 14.0 : 28.0;
  final minLabelFont = isComplex ? 4.0 : 8.0;
  final minValueFont = isComplex ? 4.0 : 6.0;
  final labelPad = isComplex ? 2.0 : 4.0;
  final minDisplay = isComplex ? 8.0 : 10.0;
  final spacing = isComplex ? 1.0 : 2.0;

  // D3's golden-ratio squarifier. [rect] is the tiling area after the parent's
  // directional padding has been applied; inner padding becomes half-padding
  // on each child, exactly as d3-hierarchy's padding stack does.
  List<Rect> squarify(List<TreemapNode> children, Rect rect) {
    final gap = config.padding;
    final n = children.length;
    final placed = List<Rect?>.filled(n, null);
    if (n == 0) return const [];
    var remainingValue = children.fold(0.0, (a, c) => a + math.max(c.total, 0));
    if (rect.width <= 0 || rect.height <= 0 || remainingValue <= 0) {
      return [
        for (var i = 0; i < n; i++) Rect.fromLTWH(rect.left, rect.top, 0, 0),
      ];
    }

    var x = rect.left, y = rect.top, fw = rect.width, fh = rect.height;
    var i0 = 0;
    while (i0 < n) {
      final dx = fw;
      final dy = fh;
      var i1 = i0;
      var sumValue = math.max(children[i1++].total, 0);
      while (sumValue == 0 && i1 < n) {
        sumValue = math.max(children[i1++].total, 0);
      }
      var minValue = sumValue;
      var maxValue = sumValue;
      final alpha =
          math.max(dy / dx, dx / dy) / (remainingValue * _goldenRatio);
      var beta = sumValue * sumValue * alpha;
      var minRatio = math.max(maxValue / beta, beta / minValue);

      for (; i1 < n; i1++) {
        final nodeValue = math.max(children[i1].total, 0);
        sumValue += nodeValue;
        minValue = math.min(minValue, nodeValue);
        maxValue = math.max(maxValue, nodeValue);
        beta = sumValue * sumValue * alpha;
        final newRatio = math.max(maxValue / beta, beta / minValue);
        if (newRatio > minRatio) {
          sumValue -= nodeValue;
          break;
        }
        minRatio = newRatio;
      }

      if (dx < dy) {
        final rh = remainingValue == 0 ? dy : dy * sumValue / remainingValue;
        var cx = x;
        for (var i = i0; i < i1; i++) {
          // d3 `treemapDice`: `k = parent.value && (x1 - x0) / parent.value`,
          // so a zero-valued row yields k = 0 and every child collapses to
          // zero width rather than each taking the whole row.
          final cw = sumValue == 0
              ? 0.0
              : dx * math.max(children[i].total, 0) / sumValue;
          placed[i] = Rect.fromLTWH(cx, y, cw, rh);
          cx += cw;
        }
        y += rh;
        fh -= rh;
      } else {
        final rw = remainingValue == 0 ? dx : dx * sumValue / remainingValue;
        var cy = y;
        for (var i = i0; i < i1; i++) {
          // d3 `treemapSlice`, same zero-value rule as `treemapDice` above.
          final ch = sumValue == 0
              ? 0.0
              : dy * math.max(children[i].total, 0) / sumValue;
          placed[i] = Rect.fromLTWH(x, cy, rw, ch);
          cy += ch;
        }
        x += rw;
        fw -= rw;
      }
      remainingValue -= sumValue;
      i0 = i1;
    }

    // Apply the inner gap by shrinking each cell symmetrically by gap/2,
    // approximating d3's paddingInner spacing between siblings.
    final half = gap / 2;
    return [
      for (final r0 in placed)
        if (r0 == null)
          Rect.fromLTWH(rect.left, rect.top, 0, 0)
        else
          Rect.fromLTWH(
            r0.left + half,
            r0.top + half,
            math.max(0, r0.width - gap),
            math.max(0, r0.height - gap),
          ),
    ];
  }

  // Draws one node's children into [rect]. [rect] is the area available to the
  // node's children (header already removed for sections by the caller).
  void layout(TreemapNode node, Rect rect) {
    final kids = node.children;
    if (kids.isEmpty) return;
    final rects = squarify(kids, rect);
    for (var ki = 0; ki < kids.length; ki++) {
      final child = kids[ki];
      final cellRect = rects[ki];
      final cls = child.cssClass != null ? map.classes[child.cssClass] : null;

      if (child.isLeaf) {
        // Leaves inherit the parent section's color (colorScale(parent.name)).
        final base = colorScale[node.label] ?? Color.transparent;
        final fillColor = cls?.fill ?? base.withOpacity(0.3);
        final strokeColor = cls?.stroke ?? base;
        nodes.add(
          SceneShape(
            geometry: RectGeometry(cellRect),
            fill: SceneFill(fillColor),
            stroke: SceneStroke(color: strokeColor, width: 3),
          ),
        );
        _drawLeafText(
          nodes: nodes,
          measurer: measurer,
          theme: theme,
          rect: cellRect,
          label: child.label,
          value: child.value,
          textColor: cls?.color ?? labelColor(child.label),
          baseLabelFont: baseLabelFont,
          baseValueFont: baseValueFont,
          minLabelFont: minLabelFont,
          minValueFont: minValueFont,
          labelPad: labelPad,
          minDisplay: minDisplay,
          spacing: spacing,
          showValue: config.showValues,
          valueFormat: config.valueFormat,
        );
      } else {
        // Section: body rect (colorScale @0.6 + peer stroke @0.4) under a
        // header band carrying a bold label and a right-aligned italic value.
        final base = colorScale[child.label] ?? Color.transparent;
        final peer = peerScale[child.label] ?? Color.transparent;
        final bodyFill = cls?.fill ?? base.withOpacity(0.6);
        final bodyStroke = cls?.stroke ?? peer.withOpacity(0.4);
        nodes.add(
          SceneShape(
            geometry: RectGeometry(cellRect),
            fill: SceneFill(bodyFill),
            stroke: SceneStroke(color: bodyStroke, width: 2),
          ),
        );

        final lblColor = cls?.color ?? labelColor(child.label);
        _drawSectionHeader(
          nodes: nodes,
          measurer: measurer,
          theme: theme,
          rect: cellRect,
          label: child.label,
          value: child.total,
          labelColor: lblColor,
          showValue: config.showValues,
          valueFormat: config.valueFormat,
        );

        // D3 subtracts half the sibling padding before tiling, then restores it
        // when each child is positioned. Since [squarify] performs the latter,
        // this rect uses 5px/30px rather than applying the full padding twice.
        final halfInner = config.padding / 2;
        final left = _sectionInnerPadding - halfInner;
        final top = _sectionHeaderHeight + _sectionInnerPadding - halfInner;
        final inner = Rect.fromLTWH(
          cellRect.left + left,
          cellRect.top + top,
          math.max(0, cellRect.width - 2 * left),
          math.max(0, cellRect.height - top - left),
        );
        if (inner.width > 0 && inner.height > 0) {
          layout(child, inner);
        }
      }
    }
  }

  // The synthetic root is a branch too. Its header remains invisible, but D3
  // still reserves the same top and outer padding before laying out sections.
  final halfInner = config.padding / 2;
  final rootTileRect = Rect.fromLTWH(
    _sectionInnerPadding - halfInner,
    titleH + _sectionHeaderHeight + _sectionInnerPadding - halfInner,
    w - 2 * (_sectionInnerPadding - halfInner),
    h -
        (_sectionHeaderHeight + _sectionInnerPadding - halfInner) -
        (_sectionInnerPadding - halfInner),
  );
  layout(root, rootTileRect);

  if (titleH > 0) {
    final titleStyle = SceneTextStyle(
      fontFamily: theme.fontFamily,
      fontSize: 14,
    );
    final ts = measurer.measure(map.title!, titleStyle);
    nodes.add(
      SceneText(
        text: map.title!,
        bounds: Rect.fromLTWH(
          w / 2 - ts.width / 2,
          titleH / 2 - ts.height / 2,
          ts.width,
          ts.height,
        ),
        style: titleStyle,
        color: theme.titleColor,
      ),
    );
  }

  final m = config.diagramPadding;
  return RenderScene(
    size: Size(w + 2 * m, h + titleH + 2 * m),
    background: theme.background,
    nodes: [for (final n in nodes) translateSceneNode(n, m, m)],
  );
}

/// Draws a section header: bold label (12px, clipped/truncated) at x=6 and a
/// right-aligned italic value (10px) at x=w-10, both vertically centered in the
/// 25px header band.
void _drawSectionHeader({
  required List<SceneNode> nodes,
  required TextMeasurer measurer,
  required MermaidTheme theme,
  required Rect rect,
  required String label,
  required double value,
  required Color labelColor,
  required bool showValue,
  required String valueFormat,
}) {
  if (rect.width <= 0 || rect.height <= 0) return;
  final headerH = math.min(_sectionHeaderHeight, rect.height);
  final centerY = rect.top + headerH / 2;

  final valueStyle = SceneTextStyle(
    fontFamily: theme.fontFamily,
    fontSize: 10,
    italic: true,
  );
  final valueText = _formatValue(value, valueFormat);
  final valueSize = measurer.measure(valueText, valueStyle);
  final renderValue = showValue && value != 0;

  // Space available for the label (mirrors upstream's estimate).
  final totalW = rect.width;
  const labelX = 6.0;
  double spaceForLabel;
  if (renderValue) {
    final valueEndsAt = totalW - 10;
    const estValueW = 30.0;
    const gap = 10.0;
    spaceForLabel = (valueEndsAt - estValueW - gap) - labelX;
  } else {
    spaceForLabel = totalW - labelX - 6;
  }
  spaceForLabel = math.max(15.0, spaceForLabel);

  final labelStyle = SceneTextStyle(
    fontFamily: theme.fontFamily,
    fontSize: 12,
    fontWeight: 700,
  );
  var shown = label;
  var lw = measurer.measure(shown, labelStyle).width;
  if (lw > spaceForLabel) {
    // Truncate with an ellipsis until it fits.
    var cut = label;
    while (cut.isNotEmpty) {
      cut = cut.substring(0, cut.length - 1);
      final candidate = '$cut...';
      if (measurer.measure(candidate, labelStyle).width <= spaceForLabel) {
        shown = candidate;
        break;
      }
      if (cut.isEmpty) {
        shown = measurer.measure('...', labelStyle).width <= spaceForLabel
            ? '...'
            : '';
      }
    }
    lw = measurer.measure(shown, labelStyle).width;
  }
  if (shown.isNotEmpty) {
    final lh = measurer.measure(shown, labelStyle).height;
    nodes.add(
      SceneText(
        text: shown,
        bounds: Rect.fromLTWH(rect.left + labelX, centerY - lh / 2, lw, lh),
        style: labelStyle,
        color: labelColor,
        align: SceneTextAlign.left,
      ),
    );
  }

  if (renderValue && valueSize.width <= totalW) {
    nodes.add(
      SceneText(
        text: valueText,
        bounds: Rect.fromLTWH(
          rect.left + totalW - 10 - valueSize.width,
          centerY - valueSize.height / 2,
          valueSize.width,
          valueSize.height,
        ),
        style: valueStyle,
        color: labelColor,
        align: SceneTextAlign.right,
      ),
    );
  }
}

/// Ports upstream's leaf label/value auto-fit: shrink the label font to fit the
/// cell width, then the combined label+value height; hide if too small. Value
/// font is `round(label*0.6)` clamped to `[minValue, baseValue]`.
void _drawLeafText({
  required List<SceneNode> nodes,
  required TextMeasurer measurer,
  required MermaidTheme theme,
  required Rect rect,
  required String label,
  required double value,
  required Color textColor,
  required double baseLabelFont,
  required double baseValueFont,
  required double minLabelFont,
  required double minValueFont,
  required double labelPad,
  required double minDisplay,
  required double spacing,
  required bool showValue,
  required String valueFormat,
}) {
  final availW = rect.width - 2 * labelPad;
  final availH = rect.height - 2 * labelPad;
  if (availW < minDisplay || availH < minDisplay) return;
  if (label.isEmpty) return;

  var labelFont = baseLabelFont;
  SceneTextStyle labelStyle() =>
      SceneTextStyle(fontFamily: theme.fontFamily, fontSize: labelFont);

  double measureLabelW() => measurer.measure(label, labelStyle()).width;

  // 1. Shrink to fit width.
  while (measureLabelW() > availW && labelFont > minLabelFont) {
    labelFont--;
  }

  double valueFont() => math.max(
    minValueFont,
    math.min(baseValueFont, (labelFont * 0.6).roundToDouble()),
  );

  // 2. Shrink to fit combined height.
  var combined = labelFont + spacing + valueFont();
  while (combined > availH && labelFont > minLabelFont) {
    labelFont--;
    final vf = valueFont();
    if (vf < minValueFont && labelFont == minLabelFont) break;
    combined = labelFont + spacing + vf;
  }

  // 3. Visibility checks. `isComplexTreemap` (>20 leaves) uses base label 16;
  // the simple regime uses 38. Complex ignores width overflow; simple hides on
  // overflow (faithful to upstream's two branches).
  final tooNarrow = measureLabelW() > availW;
  final isComplexRegime = baseLabelFont <= 20;
  final hide = isComplexRegime
      ? (labelFont < minLabelFont || availH < minLabelFont)
      : (tooNarrow || labelFont < minLabelFont || availH < labelFont);
  if (hide) return;

  final labelMetrics = measurer.measure(label, labelStyle());
  final centerY = rect.top + rect.height / 2;
  nodes.add(
    SceneText(
      text: label,
      bounds: Rect.fromLTWH(
        rect.left + (rect.width - labelMetrics.width) / 2,
        centerY - labelFont / 2,
        labelMetrics.width,
        labelFont,
      ),
      style: labelStyle(),
      color: textColor,
    ),
  );

  // Value below the label (dominant-baseline: hanging in upstream).
  final vf = valueFont();
  final valueText = _formatValue(value, valueFormat);
  final valueStyle = SceneTextStyle(fontFamily: theme.fontFamily, fontSize: vf);
  final vm = measurer.measure(valueText, valueStyle);
  final valueTop = centerY + labelFont / 2 + spacing;
  final maxBottom = rect.bottom - 4;
  if (showValue &&
      value != 0 &&
      vm.width <= availW &&
      valueTop + vf <= maxBottom &&
      vf >= minValueFont) {
    nodes.add(
      SceneText(
        text: valueText,
        bounds: Rect.fromLTWH(
          rect.left + (rect.width - vm.width) / 2,
          valueTop,
          vm.width,
          vf,
        ),
        style: valueStyle,
        color: textColor,
      ),
    );
  }
}
