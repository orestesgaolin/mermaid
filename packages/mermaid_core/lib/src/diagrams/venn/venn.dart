/// Venn diagram (`venn-beta`): named sets drawn as overlapping translucent
/// circles sized area-proportionally from per-subset weights, with optional
/// union intersection labels, free text nodes and per-target style overrides.
///
/// This is a pragmatic port of mermaid.js' `vennRenderer.ts` (which delegates
/// circle packing to `@upsetjs/venn.js`). We reimplement the area-proportional
/// layout analytically: radii derive from `sqrt(size/pi)`, pairwise distances
/// are solved so the circular lens area matches the requested overlap size, and
/// 3+ set configurations are placed with a small constraint relaxation pass.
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
import 'venn_layout.dart';

final _vennHeader = RegExp(r'^venn-beta\b');
final _textOnlyLine = RegExp('^text\\s+(.+)\$');
final _titleLine = RegExp(r'^title\s+(.+)$');
final _textLine = RegExp(r'^text\s+([\w,"\s]+?)\s+(\S.*)$');
final _styleLine = RegExp(r'^style\s+([\w,"\s]+?)\s+(\S.*)$');
final _textIdLabel = RegExp(r'^(.+?)\s*\[(?:"([^"]*)"|([^\]]*))\]\s*$');
final _nonNumericChars = RegExp(r'[^0-9.\-]');

/// A single subset entry: one or more member set ids, an area weight and an
/// optional label. Mirrors upstream `VennData`.
class VennSubset {
  const VennSubset(this.sets, this.size, this.label);

  /// Sorted member set ids. Length 1 ⇒ a base set; length ≥2 ⇒ a union region.
  final List<String> sets;

  /// Area weight driving the proportional layout.
  final double size;

  /// Optional region label (`union A,B["label"]`).
  final String? label;

  String get key => sets.join('|');
}

/// A free text node attached to a region (`text A,B id["label"]`).
class VennTextNode {
  const VennTextNode(this.sets, this.id, this.label);
  final List<String> sets;
  final String id;
  final String? label;

  String get key => sets.join('|');
}

/// A `style` directive: target region keys → CSS-like declarations.
class VennStyle {
  const VennStyle(this.targets, this.styles);
  final List<String> targets;
  final Map<String, String> styles;

  String get key => targets.join('|');
}

class VennDiagram {
  const VennDiagram(
    this.sets,
    this.subsets,
    this.textNodes,
    this.styles,
    this.title,
  );

  /// Declared base set ids, in declaration order.
  final List<String> sets;

  /// All subset entries (base sets + unions), in declaration order.
  final List<VennSubset> subsets;
  final List<VennTextNode> textNodes;
  final List<VennStyle> styles;
  final String? title;

  /// Backwards-compatible view: union member-csv → label (non-empty labels).
  Map<String, String> get unions {
    final m = <String, String>{};
    for (final s in subsets) {
      if (s.sets.length >= 2) m[s.sets.join(',')] = s.label ?? '';
    }
    return m;
  }
}

/// Typed layout values from `config.venn`.
class VennConfig {
  const VennConfig({
    this.width = 800,
    this.height = 450,
    this.padding = 8,
    this.circlePadding,
    this.useDebugLayout = false,
  });

  final double width;
  final double height;

  /// `venn.padding`: upstream fits the layout that places text nodes with it.
  final double padding;

  /// Padding of the drawn circles. Upstream draws them with the venn.js
  /// default of 15 and ignores `venn.padding`; we use `venn.padding` when the
  /// source sets it, and 15 otherwise.
  final double? circlePadding;
  final bool useDebugLayout;

  factory VennConfig.fromSource(String source) {
    final values = resolveDiagramConfig(source, 'venn');
    final setPadding = nonNegativeDouble(values, 'padding', -1);
    return VennConfig(
      width: positiveDouble(values, 'width', 800),
      height: positiveDouble(values, 'height', 450),
      padding: setPadding < 0 ? 8 : setPadding,
      circlePadding: setPadding < 0 ? null : setPadding,
      useDebugLayout: boolValue(values, 'useDebugLayout', false),
    );
  }
}

String _normalizeText(String text) {
  final trimmed = text.trim();
  if (trimmed.length >= 2 && trimmed.startsWith('"') && trimmed.endsWith('"')) {
    return trimmed.substring(1, trimmed.length - 1);
  }
  return trimmed;
}

/// Splits a comma-separated identifier list, honoring optional quotes.
List<String> _parseIdentifierList(String raw) {
  return raw
      .split(',')
      .map((s) => _normalizeText(s))
      .where((s) => s.isNotEmpty)
      .toList();
}

VennDiagram parseVenn(String source) {
  final title0 = frontmatterTitle(source);
  final text = stripMetadata(source);
  final lines = text.split('\n');
  final sets = <String>[];
  final knownSets = <String>{};
  final subsets = <VennSubset>[];
  final textNodes = <VennTextNode>[];
  final styles = <VennStyle>[];
  String? title = title0;
  var seenHeader = false;
  // The most recently declared set/union, for indented `text` attachment.
  List<String>? currentSets;
  var indentMode = false;

  // Captures an optional `["label"]` then optional `:NUMERIC` tail.
  const labelSize =
      r'(?:\s*\[(?:"([^"]*)"|([^\]]*))\])?\s*(?::\s*([+-]?(?:\d+(?:\.\d+)?|\.\d+)))?';

  for (var i = 0; i < lines.length; i++) {
    final rawLine = lines[i];
    var line = rawLine.trim();
    final c = line.indexOf('%%');
    if (c >= 0) line = line.substring(0, c).trim();
    if (line.isEmpty) continue;

    if (!seenHeader) {
      if (!_vennHeader.hasMatch(line)) {
        throw MermaidParseException('expected "venn-beta" header', line: i + 1);
      }
      seenHeader = true;
      continue;
    }

    // Indented `text` line: attach to the most recent set/union.
    final indented =
        rawLine.isNotEmpty && (rawLine[0] == ' ' || rawLine[0] == '\t');
    if (indentMode && indented) {
      final tm = _textOnlyLine.firstMatch(line);
      if (tm != null) {
        final cs = currentSets;
        if (cs == null) {
          throw MermaidParseException('text requires a set', line: i + 1);
        }
        final id = _parseTextId(tm.group(1)!);
        textNodes.add(VennTextNode(cs, id.id, id.label));
        continue;
      }
    }

    var m = _titleLine.firstMatch(line);
    if (m != null) {
      title = _normalizeText(m.group(1)!);
      continue;
    }

    m = RegExp('^set\\s+(\\S+?)$labelSize\\s*\$').firstMatch(line);
    if (m != null) {
      final id = _normalizeText(m.group(1)!);
      final label = m.group(2) ?? m.group(3);
      final size = m.group(4) != null ? double.parse(m.group(4)!) : 10.0;
      final list = [id];
      sets.add(id);
      knownSets.add(id);
      subsets.add(
        VennSubset(list, size, label == null ? null : _normalizeText(label)),
      );
      currentSets = list;
      indentMode = true;
      continue;
    }

    m = RegExp('^union\\s+([\\w,"\\s]+?)$labelSize\\s*\$').firstMatch(line);
    if (m != null) {
      final list = _parseIdentifierList(m.group(1)!)..sort();
      if (list.length < 2) {
        throw MermaidParseException(
          'union requires multiple identifiers',
          line: i + 1,
        );
      }
      final unknown = list.where((s) => !knownSets.contains(s)).toList();
      if (unknown.isNotEmpty) {
        throw MermaidParseException(
          'unknown set identifier: ${unknown.join(', ')}',
          line: i + 1,
        );
      }
      final label = m.group(2) ?? m.group(3);
      final size = m.group(4) != null
          ? double.parse(m.group(4)!)
          : 10.0 / math.pow(list.length, 2);
      subsets.add(
        VennSubset(list, size, label == null ? null : _normalizeText(label)),
      );
      currentSets = list;
      indentMode = true;
      continue;
    }

    // Non-indented `text <sets> id["label"]`.
    m = _textLine.firstMatch(line);
    if (m != null) {
      final targets = _parseIdentifierList(m.group(1)!)..sort();
      final id = _parseTextId(m.group(2)!);
      textNodes.add(VennTextNode(targets, id.id, id.label));
      continue;
    }

    // `style <targets> key:value, key:value`.
    m = _styleLine.firstMatch(line);
    if (m != null) {
      final targets = _parseIdentifierList(m.group(1)!)..sort();
      final decls = _parseStyleDeclarations(m.group(2)!);
      styles.add(VennStyle(targets, decls));
      continue;
    }
  }
  if (!seenHeader) throw const MermaidParseException('empty venn source');
  return VennDiagram(sets, subsets, textNodes, styles, title);
}

class _TextId {
  const _TextId(this.id, this.label);
  final String id;
  final String? label;
}

_TextId _parseTextId(String raw) {
  final m = _textIdLabel.firstMatch(raw.trim());
  if (m != null) {
    return _TextId(
      _normalizeText(m.group(1)!),
      _normalizeText(m.group(2) ?? m.group(3) ?? ''),
    );
  }
  return _TextId(_normalizeText(raw), null);
}

Map<String, String> _parseStyleDeclarations(String raw) {
  final out = <String, String>{};
  for (final part in raw.split(',')) {
    final idx = part.indexOf(':');
    if (idx < 0) continue;
    final k = part.substring(0, idx).trim();
    final v = _normalizeText(part.substring(idx + 1));
    if (k.isNotEmpty) out[k] = v;
  }
  return out;
}

// --- HSL helpers mirroring khroma's adjust/darken/lighten -------------------

class _Hsl {
  _Hsl(this.h, this.s, this.l);
  double h; // 0..360
  double s; // 0..1
  double l; // 0..1
}

_Hsl _toHsl(Color c) {
  final r = c.red / 255, g = c.green / 255, b = c.blue / 255;
  final max = math.max(r, math.max(g, b));
  final min = math.min(r, math.min(g, b));
  final l = (max + min) / 2;
  var h = 0.0, s = 0.0;
  final d = max - min;
  if (d != 0) {
    s = l > 0.5 ? d / (2 - max - min) : d / (max + min);
    if (max == r) {
      h = (g - b) / d + (g < b ? 6 : 0);
    } else if (max == g) {
      h = (b - r) / d + 2;
    } else {
      h = (r - g) / d + 4;
    }
    h *= 60;
  }
  return _Hsl(h, s, l);
}

double _hue2rgb(double p, double q, double t) {
  if (t < 0) t += 1;
  if (t > 1) t -= 1;
  if (t < 1 / 6) return p + (q - p) * 6 * t;
  if (t < 1 / 2) return q;
  if (t < 2 / 3) return p + (q - p) * (2 / 3 - t) * 6;
  return p;
}

Color _fromHsl(_Hsl c, int alpha) {
  final h = (c.h % 360) / 360, s = c.s.clamp(0.0, 1.0), l = c.l.clamp(0.0, 1.0);
  if (s == 0) {
    final v = (l * 255).round();
    return Color.fromARGB(alpha, v, v, v);
  }
  final q = l < 0.5 ? l * (1 + s) : l + s - l * s;
  final p = 2 * l - q;
  final r = _hue2rgb(p, q, h + 1 / 3);
  final g = _hue2rgb(p, q, h);
  final b = _hue2rgb(p, q, h - 1 / 3);
  return Color.fromARGB(
    alpha,
    (r * 255).round(),
    (g * 255).round(),
    (b * 255).round(),
  );
}

/// khroma `darken(c, amount)` — lightness minus `amount` percentage points.
Color _darken(Color c, double amount) {
  final hsl = _toHsl(c);
  hsl.l = (hsl.l - amount / 100).clamp(0.0, 1.0);
  return _fromHsl(hsl, c.alpha);
}

/// khroma `lighten(c, amount)`.
Color _lighten(Color c, double amount) {
  final hsl = _toHsl(c);
  hsl.l = (hsl.l + amount / 100).clamp(0.0, 1.0);
  return _fromHsl(hsl, c.alpha);
}

bool _isDark(Color c) {
  // khroma isDark: relative luminance < 0.5 (perceived).
  final lum = (0.2126 * c.red + 0.7152 * c.green + 0.0722 * c.blue) / 255;
  return lum < 0.5;
}

// --- Layout geometry --------------------------------------------------------

/// Synthesizes the missing pairwise (2-set) intersections for any union with
/// ≥3 members, so 3+ way overlaps render a visible shared region. Mirrors
/// upstream `ensurePairwiseSubsets`. Returns a new list; never mutates input.
List<VennSubset> _ensurePairwiseSubsets(List<VennSubset> subsets) {
  final existing = subsets.map((s) => s.key).toSet();
  final singleSizes = <String, double>{};
  for (final s in subsets) {
    if (s.sets.length == 1) singleSizes[s.sets[0]] = s.size;
  }
  final synthetic = <VennSubset>[];
  for (final s in subsets) {
    if (s.sets.length < 3) continue;
    final members = [...s.sets]..sort();
    for (var i = 0; i < members.length - 1; i++) {
      for (var j = i + 1; j < members.length; j++) {
        final pair = [members[i], members[j]];
        final key = pair.join('|');
        if (existing.contains(key)) continue;
        existing.add(key);
        final a = singleSizes[pair[0]];
        final b = singleSizes[pair[1]];
        final size = (a != null && b != null) ? math.min(a, b) / 4 : 2.5;
        synthetic.add(VennSubset(pair, size, ''));
      }
    }
  }
  return synthetic.isEmpty ? subsets : [...subsets, ...synthetic];
}

// --- Rendering --------------------------------------------------------------

RenderScene layoutVenn(
  VennDiagram d, {
  required TextMeasurer measurer,
  required MermaidTheme theme,
  VennConfig config = const VennConfig(),
}) {
  final svgWidth = config.width;
  final svgHeight = config.height;
  final scale = svgWidth / 1600.0;
  final padding = config.padding;

  // Upstream reserves a `48 * scale` band for the title and centres the
  // title text on `y = 32 * scale`; the `.venn-title` stylesheet fixes its
  // font at 32px, overriding the scaled `font-size` attribute.
  final titleText = (d.title?.isNotEmpty ?? false) ? d.title! : null;
  final titleStyle = TextStyleSpec(fontFamily: theme.fontFamily, fontSize: 32);
  final titleSize = titleText == null
      ? null
      : measurer.measure(titleText, titleStyle);
  final titleHeight = titleSize == null ? 0.0 : 48.0 * scale;

  final themeDark = _isDark(theme.background);
  // Upstream intersection/text-node fill = `vennSetTextColor`.
  final setTextColor = theme.vennSetTextColor;
  final vennColors = theme.venn;

  final styleByKey = <String, Map<String, String>>{};
  for (final s in d.styles) {
    styleByKey.putIfAbsent(s.key, () => <String, String>{}).addAll(s.styles);
  }

  final renderSubsets = _ensurePairwiseSubsets(d.subsets);

  // venn.js lays the circles out in the box under the title band; the
  // renderer then moves that box down by the band height.
  final areas = [for (final s in renderSubsets) VennArea(s.sets, s.size)];
  final local = vennLayout(
    areas,
    width: svgWidth,
    height: svgHeight - titleHeight,
    padding: config.circlePadding ?? 15,
  );
  final fitted = {
    for (final e in local.entries)
      e.key: VennCircle(e.value.x, e.value.y + titleHeight, e.value.radius),
  };
  // venn.js puts each area label at the floored text centre.
  final labelCentres = {
    for (final e in vennTextCentres(local, areas).entries)
      e.key: Point(
        e.value.x.floorToDouble(),
        e.value.y.floorToDouble() + titleHeight,
      ),
  };
  Point? labelPoint(String key) => labelCentres[key];

  // Text nodes follow a second layout of the same areas fitted with
  // `venn.padding` (upstream `venn.layout`).
  final textLayout = config.circlePadding == null && padding != 15
      ? vennLayout(
          areas,
          width: svgWidth,
          height: svgHeight - titleHeight,
          padding: padding,
        )
      : local;
  final textCircles = {
    for (final e in textLayout.entries)
      e.key: VennCircle(e.value.x, e.value.y + titleHeight, e.value.radius),
  };
  final textCentres = {
    for (final e in vennTextCentres(textLayout, areas).entries)
      e.key: Point(e.value.x, e.value.y + titleHeight),
  };

  final nodes = <SceneNode>[];

  // Background fill rect so the diagram has a stable canvas size.
  // (We rely on RenderScene.size; no explicit rect needed.)

  // Set circles.
  for (var i = 0; i < d.sets.length; i++) {
    final id = d.sets[i];
    final circle = fitted[id];
    if (circle == null) continue;
    final custom = styleByKey[id];
    final baseColor =
        _resolveColor(custom?['fill']) ?? vennColors[i % vennColors.length];
    final fillOpacity = _parseOpacity(custom?['fill-opacity']) ?? 0.1;
    final strokeColor = _resolveColor(custom?['stroke']) ?? baseColor;
    final strokeWidth = _parseNum(custom?['stroke-width']) ?? (5 * scale);

    nodes.add(
      SceneShape(
        geometry: CircleGeometry(Point(circle.x, circle.y), circle.radius),
        fill: Fill(baseColor.withOpacity(fillOpacity)),
        stroke: Stroke(
          color: strokeColor.withOpacity(0.95),
          width: strokeWidth,
        ),
      ),
    );

    // Set label: font 48*scale, colored darken/lighten(baseColor,30).
    final labelColor =
        _resolveColor(custom?['color']) ??
        (themeDark ? _lighten(baseColor, 30) : _darken(baseColor, 30));
    final labelText = _setLabel(d.subsets, id);
    final labelStyle = TextStyleSpec(
      fontFamily: theme.fontFamily,
      fontSize: 48 * scale,
    );
    final ls = measurer.measure(labelText, labelStyle);
    final lp = labelPoint(id) ?? Point(circle.x, circle.y);
    nodes.add(
      SceneText(
        text: labelText,
        bounds: Rect.fromCenter(lp, ls.width, ls.height),
        style: labelStyle,
        color: labelColor,
      ),
    );
  }

  // Intersection (union) regions: label seated at the overlap centroid, font
  // 48*scale, fill `vennSetTextColor` (fallback primaryText). Region path is
  // only filled when a custom `fill` style is present (upstream fill-opacity 0).
  for (final sub in d.subsets) {
    if (sub.sets.length < 2) continue;
    final memberCircles = sub.sets
        .map((s) => fitted[s])
        .whereType<VennCircle>()
        .toList();
    if (memberCircles.length != sub.sets.length) continue;
    final centroid =
        labelPoint(sub.key) ?? _intersectionCentroid(memberCircles);
    final custom = styleByKey[sub.key];

    final customFill = _resolveColor(custom?['fill']);
    if (customFill != null) {
      // Approximate the shared region with a circle at the centroid sized to
      // the smallest member, so a styled intersection has a visible fill.
      final r = memberCircles.map((c) => c.radius).reduce(math.min) * 0.5;
      nodes.add(
        SceneShape(
          geometry: CircleGeometry(centroid, r),
          fill: Fill(customFill),
        ),
      );
    }

    final label = sub.label;
    if (label != null && label.isNotEmpty) {
      final color = _resolveColor(custom?['color']) ?? setTextColor;
      final style = TextStyleSpec(
        fontFamily: theme.fontFamily,
        fontSize: 48 * scale,
      );
      final ls = measurer.measure(label, style);
      nodes.add(
        SceneText(
          text: label,
          bounds: Rect.fromCenter(centroid, ls.width, ls.height),
          style: style,
          color: color,
        ),
      );
    }
  }

  // Free text nodes: grid placement inside each region (font 40*scale).
  _placeTextNodes(
    d,
    textCircles,
    textCentres,
    styleByKey,
    scale,
    measurer,
    theme,
    setTextColor,
    nodes,
    useDebugLayout: config.useDebugLayout,
  );

  final children = <SceneNode>[...nodes];

  // Title centred on `y = 32 * scale` (upstream `dominant-baseline:
  // middle`) and on the viewBox width (`x="50%"`). The line box is taller
  // than the 32px glyphs, so it moves down only as far as needed to stay
  // inside the viewBox.
  if (titleText != null && titleSize != null) {
    children.add(
      SceneText(
        text: titleText,
        bounds: Rect.fromCenter(
          Point(svgWidth / 2, math.max(32 * scale, titleSize.height / 2)),
          titleSize.width,
          titleSize.height,
        ),
        style: titleStyle,
        color: theme.vennTitleTextColor,
      ),
    );
  }

  final bounds =
      sceneBounds(children) ?? Rect.fromLTWH(0, 0, svgWidth, svgHeight);
  // Use the upstream viewBox size, expanded if any content overflows it.
  final right = math.max(svgWidth, bounds.right);
  final bottom = math.max(svgHeight, bounds.bottom);
  final left = math.min(0.0, bounds.left);
  final top = math.min(0.0, bounds.top);
  return RenderScene(
    size: Size(right - left, bottom - top),
    background: theme.background,
    nodes: [for (final nd in children) translateSceneNode(nd, -left, -top)],
  );
}

String _setLabel(List<VennSubset> subsets, String id) {
  for (final s in subsets) {
    if (s.sets.length == 1 && s.sets[0] == id) {
      final l = s.label;
      if (l != null && l.isNotEmpty) return l;
    }
  }
  return id;
}

/// Centroid of the overlap region: the average of the two nearest boundary
/// midpoints, approximated as the size-weighted mean of member centres.
Point _intersectionCentroid(List<VennCircle> circles) {
  var sx = 0.0, sy = 0.0;
  for (final c in circles) {
    sx += c.x;
    sy += c.y;
  }
  return Point(sx / circles.length, sy / circles.length);
}

void _placeTextNodes(
  VennDiagram d,
  Map<String, VennCircle> fitted,
  Map<String, Point> textCentres,
  Map<String, Map<String, String>> styleByKey,
  double scale,
  TextMeasurer measurer,
  MermaidTheme theme,
  Color setTextColor,
  List<SceneNode> out, {
  required bool useDebugLayout,
}) {
  if (d.textNodes.isEmpty) return;
  final byArea = <String, List<VennTextNode>>{};
  for (final n in d.textNodes) {
    byArea.putIfAbsent(n.key, () => <VennTextNode>[]).add(n);
  }
  for (final entry in byArea.entries) {
    final memberIds = entry.key.split('|');
    final memberCircles = memberIds
        .map((s) => fitted[s])
        .whereType<VennCircle>()
        .toList();
    if (memberCircles.length != memberIds.length) continue;
    final center =
        textCentres[entry.key] ?? _intersectionCentroid(memberCircles);
    final minR = memberCircles.map((c) => c.radius).reduce(math.min);
    var innerRadius = double.infinity;
    for (final c in memberCircles) {
      final dist = math.sqrt(
        (center.x - c.x) * (center.x - c.x) +
            (center.y - c.y) * (center.y - c.y),
      );
      innerRadius = math.min(innerRadius, c.radius - dist);
    }
    if (!innerRadius.isFinite || innerRadius <= 0) innerRadius = minR * 0.6;

    final nodes = entry.value;
    final innerWidth = math.max(80 * scale, innerRadius * 2 * 0.95);
    final innerHeight = math.max(60 * scale, innerRadius * 2 * 0.95);
    // Offset down if the region carries its own union label.
    final hasLabel = d.subsets.any(
      (s) => s.key == entry.key && (s.label?.isNotEmpty ?? false),
    );
    final labelOffsetBase = hasLabel
        ? math.min(32 * scale, innerRadius * 0.25)
        : 0.0;
    final labelOffset =
        labelOffsetBase + (nodes.length <= 2 ? 30 * scale : 0.0);
    final startX = center.x - innerWidth / 2;
    final startY = center.y - innerHeight / 2 + labelOffset;
    final cols = math.max(1, math.sqrt(nodes.length).ceil());
    final rows = math.max(1, (nodes.length / cols).ceil());
    final cellW = innerWidth / cols;
    final cellH = innerHeight / rows;

    if (useDebugLayout) {
      out.add(
        SceneShape(
          geometry: CircleGeometry(center, innerRadius),
          stroke: Stroke(
            color: const Color(0xff800080),
            width: 1.5 * scale,
            dash: [6 * scale, 4 * scale],
          ),
        ),
      );
    }

    final style = TextStyleSpec(
      fontFamily: theme.fontFamily,
      fontSize: 40 * scale,
    );
    for (var i = 0; i < nodes.length; i++) {
      final node = nodes[i];
      final col = i % cols;
      final row = i ~/ cols;
      final x = startX + cellW * (col + 0.5);
      final y = startY + cellH * (row + 0.5);
      if (useDebugLayout) {
        out.add(
          SceneShape(
            geometry: RectGeometry(
              Rect.fromLTWH(
                startX + cellW * col,
                startY + cellH * row,
                cellW,
                cellH,
              ),
            ),
            stroke: Stroke(
              color: const Color(0xff008080),
              width: scale,
              dash: [4 * scale, 3 * scale],
            ),
          ),
        );
      }
      final text = (node.label != null && node.label!.isNotEmpty)
          ? node.label!
          : node.id;
      final color =
          _resolveColor(styleByKey[node.id]?['color']) ?? setTextColor;
      final ts = measurer.measure(text, style);
      out.add(
        SceneText(
          text: text,
          bounds: Rect.fromCenter(Point(x, y), ts.width, ts.height),
          style: style,
          color: color,
        ),
      );
    }
  }
}

Color? _resolveColor(String? css) {
  if (css == null || css.trim().isEmpty) return null;
  return Color.tryParse(css.trim());
}

double? _parseNum(String? s) {
  if (s == null) return null;
  return double.tryParse(s.replaceAll(_nonNumericChars, ''));
}

double? _parseOpacity(String? s) {
  if (s == null) return null;
  return double.tryParse(s.trim());
}
