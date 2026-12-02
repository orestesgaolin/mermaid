/// Measures flowchart nodes, lays them out with the selected engine, and
/// emits a render scene with routed edges.
///
/// Geometry conventions follow upstream mermaid:
/// - node shape sizing math is ported from
///   `rendering-util/rendering-elements/shapes/*` (question, hexagon,
///   cylinder, circle, doubleCircle, stadium, subroutine, lean/trapezoid,
///   rectLeftInvArrow),
/// - boundary clipping uses ports of `rendering-elements/intersect/*`
///   (rect, ellipse/circle, polygon, line),
/// - edge paths use d3-shape's curveBasis algorithm.
library;

import 'dart:math' as math;

import '../../color.dart';
import '../../config_values.dart';
import '../../directives.dart';
import '../../geometry.dart';
import '../../icons/icon_registry.dart';
import '../../ir/scene.dart';
import '../../ir/scene_utils.dart';
import '../../line_jumps.dart';
import '../../math/tex_math.dart';
import '../../text/markdown_label.dart';
import '../../text/text_measurer.dart';
import '../../text/text_style.dart';
import '../../theme/neo.dart';
import '../../theme/theme.dart';

import 'package:elk/elk.dart' as elk;

import '../../vendor/dagre/dart_dagre.dart' as dagre;
import 'elk_adapter.dart';
import 'flow_model.dart';
import 'layout_engines.dart';

/// Upstream flowchart defaults (defaultConfig.ts / flowchart schema).
/// Icon glyph square + gap to the label below it, for `@{ icon: }` nodes.
const double _iconSize = 36;
const double _iconGap = 4;
const double _clusterPadding = 8;
const double _doubleCircleGap = 5;
const double _subroutineFrame = 8;

/// mermaid.js 12 flowchart defaults (`flowchart.wrappingWidth`,
/// `flowchart.minNodeWidth`), applied with the `neo` look.
const double _neoWrappingWidth = 120;
const double _neoMinNodeWidth = 120;

/// Extra width offered to the painter from space already reserved inside a
/// node. Flutter web can resolve a fallback font between measurement and
/// paint; without a little tolerance, a label measured as one line can wrap
/// to two while the node keeps its one-line height.
const double _labelPaintTolerance = 16;

/// A preferred identifier/word boundary may widen the label this far beyond
/// [_wrappingWidth]. This avoids hard-breaking a complete component merely to
/// enforce the soft target (notably with Flutter test's wide Ahem font).
/// Layout values resolved from `config.flowchart`.
class FlowchartConfig {
  const FlowchartConfig({
    double? nodeSpacing,
    double? rankSpacing,
    this.curve = 'basis',
    this.padding = 15,
    double? wrappingWidth,
    this.minNodeWidth,
    this.diagramPadding = 8,
    this.titleTopMargin = 0,
    this.subGraphTitleMarginTop = 0,
    this.subGraphTitleMarginBottom = 0,
  }) : nodeSpacing = nodeSpacing ?? 50,
       rankSpacing = rankSpacing ?? 50,
       wrappingWidth = wrappingWidth ?? 200,
       _wrappingWidthOverride = wrappingWidth,
       _nodeSpacingOverride = nodeSpacing,
       _rankSpacingOverride = rankSpacing;

  final double nodeSpacing;
  final double rankSpacing;
  final String curve;
  final double padding;
  final double wrappingWidth;

  /// Explicit `flowchart.minNodeWidth`; null uses the look's default (120
  /// for `neo`, none for `classic`).
  final double? minNodeWidth;
  final double diagramPadding;
  final double titleTopMargin;
  final double subGraphTitleMarginTop;
  final double subGraphTitleMarginBottom;
  final double? _wrappingWidthOverride;
  final double? _nodeSpacingOverride;
  final double? _rankSpacingOverride;

  /// Wrap width of node labels and subgraph titles. mermaid.js 12 lowers the
  /// `flowchart.wrappingWidth` default from 200 to 120; the `neo` look of
  /// this port stands for that default, so an unset value follows it.
  double nodeWrappingWidth(MermaidTheme theme) =>
      _wrappingWidthOverride ??
      (theme.look == MermaidLook.neo ? _neoWrappingWidth : wrappingWidth);

  /// Smallest label-box width a node shape is sized from (mermaid.js 12
  /// `flowchart.minNodeWidth`, 120). Only the `neo` look applies it.
  double effectiveMinNodeWidth(MermaidTheme theme) =>
      theme.look == MermaidLook.neo ? minNodeWidth ?? _neoMinNodeWidth : 0;

  factory FlowchartConfig.fromSource(String source) {
    final values = resolveDiagramConfig(source, 'flowchart');
    final subGraphTitleMargin = values['subGraphTitleMargin'] is Map
        ? (values['subGraphTitleMargin'] as Map).map(
            (key, value) => MapEntry('$key', value),
          )
        : const <String, Object?>{};
    return FlowchartConfig(
      nodeSpacing: nonNegativeDoubleOrNull(values, 'nodeSpacing'),
      rankSpacing: nonNegativeDoubleOrNull(values, 'rankSpacing'),
      curve: enumValue(values, 'curve', const {
        'basis',
        'bumpX',
        'bumpY',
        'cardinal',
        'catmullRom',
        'linear',
        'monotoneX',
        'monotoneY',
        'natural',
        'step',
        'stepAfter',
        'stepBefore',
        'rounded',
      }, 'basis'),
      padding: nonNegativeDouble(values, 'padding', 15),
      // Null when unset, so the look can pick its own default.
      wrappingWidth: values.containsKey('wrappingWidth')
          ? positiveDouble(values, 'wrappingWidth', 200)
          : null,
      minNodeWidth: nonNegativeDoubleOrNull(values, 'minNodeWidth'),
      diagramPadding: nonNegativeDouble(values, 'diagramPadding', 8),
      titleTopMargin: nonNegativeDouble(values, 'titleTopMargin', 0),
      subGraphTitleMarginTop: nonNegativeDouble(subGraphTitleMargin, 'top', 0),
      subGraphTitleMarginBottom: nonNegativeDouble(
        subGraphTitleMargin,
        'bottom',
        0,
      ),
    );
  }
}

/// Text and dimensions after resolving portable flowchart label breaks.
///
/// SceneText must contain the resolved newlines because Flutter and SVG cannot
/// otherwise agree on soft-wrap opportunities. In particular, Flutter does not
/// treat `_` as a word boundary while identifiers commonly use it as one.
class _WrappedLabel {
  const _WrappedLabel(this.text, this.size);

  final String text;
  final Size size;
}

_WrappedLabel _wrapLabel(
  String text,
  TextStyleSpec style,
  TextMeasurer measurer,
  double wrappingWidth,
) {
  // A single line that fits is its own wrapped form, measured once.
  if (!text.contains('\n')) {
    final size = measurer.measure(text, style);
    if (size.width <= wrappingWidth) return _WrappedLabel(text, size);
  }
  final lines = <String>[];
  for (final hardLine in text.split('\n')) {
    lines.addAll(_wrapLabelLine(hardLine, style, measurer, wrappingWidth));
  }
  final resolved = lines.join('\n');
  return _WrappedLabel(resolved, measurer.measure(resolved, style));
}

List<String> _wrapLabelLine(
  String line,
  TextStyleSpec style,
  TextMeasurer measurer,
  double wrappingWidth,
) {
  if (measurer.measure(line, style).width <= wrappingWidth) return [line];

  final preferredWrapWidth = wrappingWidth * 1.5;

  var remaining = line.runes.map(String.fromCharCode).toList();
  final result = <String>[];
  while (remaining.isNotEmpty) {
    if (measurer.measure(remaining.join(), style).width <= wrappingWidth) {
      result.add(remaining.join());
      break;
    }

    var fitting = 0;
    for (var i = 1; i <= remaining.length; i++) {
      if (measurer.measure(remaining.take(i).join(), style).width >
          wrappingWidth) {
        break;
      }
      fitting = i;
    }
    // A positive max width should fit at least one rune, but guarantee forward
    // progress for unusual measurers or very large glyph metrics.
    if (fitting == 0) fitting = 1;

    var split = 0;
    for (var i = 0; i < fitting; i++) {
      if (_preferredLabelBreak(remaining[i])) split = i + 1;
    }

    final preferredWidth = split == 0
        ? 0.0
        : measurer.measure(remaining.take(split).join(), style).width;
    if (split == 0 || preferredWidth < wrappingWidth * 0.6) {
      // The only strict boundary may be so early that it creates an avoidable
      // extra line (for example `br_`). Prefer the first nearby later boundary
      // and let the node widen within the documented limit.
      for (var i = fitting; i < remaining.length; i++) {
        final candidate = remaining.take(i + 1).join();
        if (measurer.measure(candidate, style).width > preferredWrapWidth) {
          break;
        }
        if (_preferredLabelBreak(remaining[i])) {
          split = i + 1;
          break;
        }
      }
    }

    if (split == 0) {
      split = fitting;
      // Avoid a tiny final fragment when a hard break is unavoidable — but
      // never by creating an equally tiny first fragment. Moving the break
      // left lengthens the tail to exactly [_minimumFragment] runes, so the
      // line left behind has to clear that same bar (otherwise a 4+1 split
      // would become a 1+4 split, which is no better).
      final tail = remaining.length - split;
      final shrink = _minimumFragment - tail;
      if (tail > 0 &&
          tail < _minimumFragment &&
          split - shrink >= _minimumFragment) {
        split -= shrink;
      }
    }

    final part = remaining.take(split).join().trimRight();
    if (part.isNotEmpty) result.add(part);
    remaining = remaining.skip(split).toList();
    while (remaining.isNotEmpty && _isLabelWhitespace(remaining.first)) {
      remaining.removeAt(0);
    }
  }
  return result.isEmpty ? [''] : result;
}

/// Wraps [text] like the HTML labels of mermaid.js 12 (`max-width` on a
/// `<div>` shown as a table): lines break only at the browser's break
/// opportunities (see [_cssLineSegments]). A word longer than
/// [wrappingWidth] stays whole, `snake_case` identifiers included, and
/// widens the label: the table cannot be narrower than its widest word, so
/// every line then fills up to that width.
_WrappedLabel _wrapLabelAtSpaces(
  String text,
  TextStyleSpec style,
  TextMeasurer measurer,
  double wrappingWidth,
) {
  final hardLines = [
    for (final line in text.split('\n')) _cssLineSegments(line),
  ];
  var width = wrappingWidth;
  for (final segments in hardLines) {
    for (final segment in segments) {
      width = math.max(
        width,
        measurer.measure(segment.trimRight(), style).width,
      );
    }
  }
  final lines = <String>[];
  for (final segments in hardLines) {
    var line = '';
    for (final segment in segments) {
      final candidate = line + segment;
      if (line.isEmpty ||
          measurer.measure(candidate.trimRight(), style).width <= width) {
        line = candidate;
      } else {
        lines.add(line.trimRight());
        line = segment;
      }
    }
    lines.add(line.trimRight());
  }
  final resolved = lines.join('\n');
  return _WrappedLabel(resolved, measurer.measure(resolved, style));
}

/// Splits [line] after each line-break opportunity of a simplified Unicode
/// line breaking algorithm (UAX #14), as a browser applies it: after spaces
/// (which stay on the segment before), after a hyphen not followed by a
/// digit, and before an opening bracket that follows punctuation (`].[`).
List<String> _cssLineSegments(String line) {
  final chars = line.runes.map(String.fromCharCode).toList();
  bool isWordChar(String c) =>
      RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(c);
  final segments = <String>[];
  var current = StringBuffer();
  for (var i = 0; i < chars.length; i++) {
    final c = chars[i];
    current.write(c);
    final next = i + 1 < chars.length ? chars[i + 1] : null;
    if (next == null) break;
    final breakAfter =
        (c == ' ' && next != ' ') ||
        (c == '-' && next != ' ' && !RegExp(r'\d').hasMatch(next)) ||
        ('([{'.contains(next) &&
            c != ' ' &&
            !isWordChar(c) &&
            !'([{'.contains(c));
    if (breakAfter) {
      segments.add(current.toString());
      current = StringBuffer();
    }
  }
  if (current.isNotEmpty) segments.add(current.toString());
  return segments;
}

/// A legacy Font Awesome icon in a label: `fa:fa-car`, `fab:fa-github`.
final _faIcon = RegExp(r'(fa[bklrs]?):fa-([\w-]+)');
final _labelBlanks = RegExp(r'[ \t]+');

/// A piece of an [_IconLabel] line: [text], or the icon [ref] when set.
class _LabelRun {
  const _LabelRun.text(this.text) : ref = null, iconWidth = 0;
  const _LabelRun.icon(String this.ref, this.iconWidth) : text = '';

  final String text;
  final String? ref;
  final double iconWidth;
}

/// A plain node label with legacy Font Awesome icons that resolve in the
/// icon registry. mermaid.js (`replaceIconSubstring`) draws `fa:fa-car` as
/// the registered icon `fa:car`: an inline `<svg class="label-icon">` 1em
/// high (`vertical-align: -0.125em`) in the text flow. An icon without a
/// registered pack is left out, as the parser does for every label.
class _IconLabel {
  _IconLabel._(this.lines, this.lineHeight, this.size, this.style);

  final List<List<_LabelRun>> lines;
  final double lineHeight;
  final Size size;
  final TextStyleSpec style;

  /// Lays out [source] (a label with its icon tokens kept) with lines
  /// filled up to [wrappingWidth], or to its widest word when that is wider,
  /// like the HTML label of mermaid.js. Null when no icon resolves.
  static _IconLabel? layout(
    String source,
    TextStyleSpec style,
    TextMeasurer measurer,
    double wrappingWidth,
  ) {
    String refOf(Match m) => '${m[1]}:${m[2]}';
    if (!_faIcon.allMatches(source).any((m) => lookupIcon(refOf(m)) != null)) {
      return null;
    }
    final em = style.fontSize;
    double measureText(String text) =>
        text.isEmpty ? 0 : measurer.measure(text, style).width;
    double widthOf(List<_LabelRun> runs) {
      var width = 0.0;
      for (final run in _joined(runs)) {
        width += run.ref != null ? run.iconWidth : measureText(run.text);
      }
      return width;
    }

    // Break segments per hard line: text after each break opportunity, and
    // each icon on its own (an inline-block has a break opportunity around).
    final hardLines = <List<_LabelRun>>[];
    for (final line in source.split('\n')) {
      final items = <_LabelRun>[];
      var text = StringBuffer();
      var last = 0;
      void flushText() {
        final collapsed = text.toString().replaceAll(_labelBlanks, ' ');
        text = StringBuffer();
        if (collapsed.isEmpty) return;
        if (collapsed.startsWith(' ') &&
            (items.isEmpty || items.last.text.endsWith(' '))) {
          if (collapsed.length > 1) {
            items.add(_LabelRun.text(collapsed.substring(1)));
          }
        } else {
          items.add(_LabelRun.text(collapsed));
        }
      }

      for (final m in _faIcon.allMatches(line)) {
        text.write(line.substring(last, m.start));
        last = m.end;
        final def = lookupIcon(refOf(m));
        if (def == null) continue;
        flushText();
        items.add(_LabelRun.icon(refOf(m), em * def.width / def.height));
      }
      text.write(line.substring(last));
      flushText();
      final segments = <_LabelRun>[
        for (final item in items)
          if (item.ref != null)
            item
          else
            for (final segment in _cssLineSegments(item.text))
              _LabelRun.text(segment),
      ];
      hardLines.add(segments);
    }

    var width = wrappingWidth;
    for (final segments in hardLines) {
      for (final segment in segments) {
        width = math.max(width, widthOf([_trimmedRun(segment)]));
      }
    }
    final lines = <List<_LabelRun>>[];
    for (final segments in hardLines) {
      var line = <_LabelRun>[];
      for (final segment in segments) {
        final candidate = [...line, segment];
        if (line.isEmpty || widthOf(_trimLine(candidate)) <= width) {
          line = candidate;
        } else {
          lines.add(_trimLine(line));
          line = [segment];
        }
      }
      lines.add(_trimLine(line));
    }
    final lineHeight = measurer.measure('X', style).height;
    var labelWidth = 0.0;
    for (final line in lines) {
      labelWidth = math.max(labelWidth, widthOf(line));
    }
    return _IconLabel._(
      [for (final line in lines) _joined(line)],
      lineHeight,
      Size(labelWidth, lineHeight * lines.length),
      style,
    );
  }

  /// The label's text runs and icons, centred on [center].
  List<SceneNode> render(Point center, TextMeasurer measurer, Color color) {
    double measureText(String text) =>
        text.isEmpty ? 0 : measurer.measure(text, style).width;
    final em = style.fontSize;
    final out = <SceneNode>[];
    var top = center.y - size.height / 2;
    for (final line in lines) {
      final widths = [
        for (final run in line)
          run.ref != null ? run.iconWidth : measureText(run.text),
      ];
      var x = center.x - widths.fold(0.0, (a, b) => a + b) / 2;
      final middle = top + lineHeight / 2;
      for (var i = 0; i < line.length; i++) {
        final run = line[i];
        if (run.ref != null) {
          // 1em high; `vertical-align: -0.125em` lowers it a little below
          // the centre of the line box.
          out.addAll(
            renderIcon(
              run.ref!,
              Rect.fromLTWH(x, middle - em / 2 + em * 0.0625, widths[i], em),
              color,
            ),
          );
        } else {
          final text = run.text.trim();
          if (text.isNotEmpty) {
            final lead =
                measureText(run.text) - measureText(run.text.trimLeft());
            final textWidth = measureText(text);
            out.add(
              SceneText(
                text: text,
                bounds: Rect.fromCenter(
                  Point(x + lead + textWidth / 2, middle),
                  textWidth + _labelPaintTolerance,
                  lineHeight,
                ),
                style: style,
                color: color,
              ),
            );
          }
        }
        x += widths[i];
      }
      top += lineHeight;
    }
    return out;
  }
}

/// [run] without blanks at its ends (an icon run unchanged).
_LabelRun _trimmedRun(_LabelRun run) =>
    run.ref != null ? run : _LabelRun.text(run.text.trim());

/// [runs] with the blanks at the start and the end of the line removed.
List<_LabelRun> _trimLine(List<_LabelRun> runs) {
  final out = [...runs];
  while (out.isNotEmpty && out.first.ref == null) {
    final text = out.first.text.trimLeft();
    if (text.isNotEmpty) {
      out.first = _LabelRun.text(text);
      break;
    }
    out.removeAt(0);
  }
  while (out.isNotEmpty && out.last.ref == null) {
    final text = out.last.text.trimRight();
    if (text.isNotEmpty) {
      out.last = _LabelRun.text(text);
      break;
    }
    out.removeLast();
  }
  return out;
}

/// [runs] with adjacent text runs joined, so text is measured as a whole.
List<_LabelRun> _joined(List<_LabelRun> runs) {
  final out = <_LabelRun>[];
  for (final run in runs) {
    if (run.ref == null && out.isNotEmpty && out.last.ref == null) {
      out.last = _LabelRun.text(out.last.text + run.text);
    } else {
      out.add(run);
    }
  }
  return out;
}

/// Shortest label fragment a hard break may leave on its own line.
const int _minimumFragment = 4;

/// Distance from the top of a cluster rect to the top of its title block.
///
/// Upstream draws the title as an HTML label with `line-height: 1.5`, so a
/// single-line title's visual box is taller than the measured text and the
/// text is centred inside it. A title with explicit line breaks already
/// measures at least as tall as that box, and centring it would push it above
/// the cluster border, so it sits flush at the top instead. The cluster's
/// reserved top band is [_clusterPadding] plus the measured title height, so a
/// non-negative offset always keeps the whole title inside the rect.
double _clusterTitleOffset(double fontSize, Size titleSize) =>
    math.max(0, (fontSize * 1.5 - titleSize.height) / 2);

/// [rect] made at least [minWidth] wide about its centre.
Rect _widenedToTitle(Rect rect, double minWidth) => rect.width >= minWidth
    ? rect
    : Rect.fromLTWH(
        rect.center.x - minWidth / 2,
        rect.top,
        minWidth,
        rect.height,
      );

bool _preferredLabelBreak(String rune) =>
    rune == '_' || rune == '-' || _isLabelWhitespace(rune);

bool _isLabelWhitespace(String rune) => RegExp(r'^\s$').hasMatch(rune);

/// Lays out [graph] and returns its scene.
///
/// [engine] is `dagre`, `elk` or `tidy-tree`; [lineHops] applies to `elk`.
RenderScene layoutFlowchart(
  FlowGraph graph, {
  required TextMeasurer measurer,
  required MermaidTheme theme,
  String engine = 'elk',
  elk.ElkLayoutOptions? elkOptions,
  bool straightenElkEdges = true,
  bool orientFeedbackEdges = true,
  ElkLineHops lineHops = ElkLineHops.arc,
  FlowchartConfig config = const FlowchartConfig(),
}) {
  ensureBuiltinIconPacks();
  // The theme's font, size and line height (redux-color: 1.5).
  final baseStyle = themeTextStyle(theme);
  final fragment = _layoutGraph(
    graph,
    measurer,
    theme,
    baseStyle,
    engine,
    config: config,
    elkOptions: elkOptions ?? resolveElkConfig(''),
    straightenElkEdges: straightenElkEdges,
    orientFeedbackEdges: orientFeedbackEdges,
    lineHops: lineHops,
    originalLinkIndices: List<int>.generate(graph.edges.length, (i) => i),
    // mermaid.js 12 (flowDb.ts) gives each subgraph a palette slot in
    // declaration order, a parent before its children; that is the order of
    // [FlowGraph.subgraphs].
    clusterSlots: {
      for (var i = 0; i < graph.subgraphs.length; i++) graph.subgraphs[i].id: i,
    },
  );
  var sceneNodes = fragment.nodes;
  var bounds = fragment.bounds;

  // Diagram title above the content.
  final title = graph.title;
  if (title != null && title.isNotEmpty) {
    // `.flowchartTitleText`: fixed 18px, normal weight, fill = textColor.
    final titleStyle = baseStyle.copyWith(fontSize: 18, fontWeight: 400);
    // Resolve soft wraps here: the measured size assumes a wrapped block, and
    // the backends only break on explicit `\n`.
    final wrappedTitle = _wrapLabel(
      title,
      titleStyle,
      measurer,
      config.wrappingWidth,
    );
    final titleSize = wrappedTitle.size;
    final titleNode = SceneText(
      text: wrappedTitle.text,
      bounds: Rect.fromLTWH(
        bounds.center.x - titleSize.width / 2,
        bounds.top - config.titleTopMargin - titleSize.height,
        titleSize.width,
        titleSize.height,
      ),
      style: titleStyle,
      color: theme.textColor,
    );
    sceneNodes = [...sceneNodes, titleNode];
    bounds = bounds.union(titleNode.bounds);
  }

  // Translate so the min corner sits at (padding, padding).
  final dx = config.diagramPadding - bounds.left;
  final dy = config.diagramPadding - bounds.top;
  sceneNodes = [for (final n in sceneNodes) translateSceneNode(n, dx, dy)];

  return RenderScene(
    size: Size(
      bounds.width + 2 * config.diagramPadding,
      bounds.height + 2 * config.diagramPadding,
    ),
    background: theme.background,
    nodes: sceneNodes,
  );
}

/// Laid-out content in local coordinates (not yet translated to padding).
class _Fragment {
  _Fragment(this.nodes, this.bounds);

  final List<SceneNode> nodes;
  final Rect bounds;
}

/// A subgraph whose effective direction differs from its parent's; it is laid
/// out recursively and participates in the parent layout as one big node.
class _IsolatedCluster {
  _IsolatedCluster({
    required this.subgraph,
    required this.fragment,
    required this.titleText,
    required this.titleSize,
    this.titleRich,
    required this.width,
    required this.height,
  });

  final FlowSubgraph subgraph;
  final _Fragment fragment;

  /// Cluster title with soft wraps resolved to `\n`, matching [titleSize].
  final String titleText;

  /// Styled runs when the title uses `<b>`/`<i>` emphasis tags.
  final MarkdownLabelLayout? titleRich;
  final Size titleSize;
  final double width;
  final double height;

  // Upstream reserves a title band equal to the label height; the title sits
  // flush at the cluster top (subGraphTitleMargin.top default 0) and the node
  // area starts below it.
  double get titleBand => titleSize.height;
}

_Fragment _layoutGraph(
  FlowGraph graph,
  TextMeasurer measurer,
  MermaidTheme theme,
  TextStyleSpec baseStyle,
  String engine, {
  required FlowchartConfig config,
  required elk.ElkLayoutOptions elkOptions,
  required bool straightenElkEdges,
  required bool orientFeedbackEdges,
  required ElkLineHops lineHops,
  required List<int> originalLinkIndices,
  required Map<String, int> clusterSlots,
}) {
  final neo = theme.look == MermaidLook.neo;
  final nodeWrap = config.nodeWrappingWidth(theme);
  final minNodeWidth = config.effectiveMinNodeWidth(theme);
  final wrapFor = neo ? _wrapLabelAtSpaces : _wrapLabel;
  _Shape shapeFor(FlowNodeShape shape, Size label) => neo
      ? _Shape.forNeoNode(
          shape,
          label,
          padding: config.padding,
          minWidth: minNodeWidth,
          radius: theme.nodeRadius,
        )
      : _Shape.forNode(shape, label, padding: config.padding);
  // --- 0. Subgraphs with their own direction become recursive fragments. ---
  // dagre has no per-cluster rankdir, so (like upstream mermaid) such a
  // subgraph is laid out separately and inserted into the parent layout as a
  // single fixed-size node.
  final sgs = graph.subgraphs;
  final effDir = List<FlowDirection>.filled(sgs.length, graph.direction);
  final isolated = List<bool>.filled(sgs.length, false);
  for (var i = 0; i < sgs.length; i++) {
    final parent = sgs[i].parentIndex;
    final parentDir = parent == null ? graph.direction : effDir[parent];
    effDir[i] = sgs[i].direction ?? parentDir;
    isolated[i] = effDir[i] != parentDir;
  }
  bool hasIsolatedAncestor(int i) {
    for (var p = sgs[i].parentIndex; p != null; p = sgs[p].parentIndex) {
      if (isolated[p]) return true;
    }
    return false;
  }

  bool isDescendantOf(int i, int root) {
    for (var p = sgs[i].parentIndex; p != null; p = sgs[p].parentIndex) {
      if (p == root) return true;
    }
    return false;
  }

  final removedSubgraphs = <int>{};
  final absorbedBy = <String, int>{}; // node id -> isolated root index
  final isolatedClusters = <int, _IsolatedCluster>{};
  for (var root = 0; root < sgs.length; root++) {
    if (!isolated[root] || hasIsolatedAncestor(root)) continue;
    final descIdx = [
      for (var i = 0; i < sgs.length; i++)
        if (isDescendantOf(i, root)) i,
    ];
    removedSubgraphs
      ..add(root)
      ..addAll(descIdx);
    // Nested subgraph ids are members too: an edge that names a nested
    // cluster (`b --> nested`) belongs to the fragment, and an outside edge
    // to it resolves to this cluster's synthetic node.
    final memberIds = <String>{
      ...sgs[root].nodeIds,
      for (final d in descIdx) ...[...sgs[d].nodeIds, sgs[d].id],
    };
    for (final id in memberIds) {
      absorbedBy[id] = root;
    }

    // Nested subgraphs move into the sub-graph with remapped parent indices
    // (descIdx is ascending, so parents are remapped before their children).
    final remap = <int, int>{};
    final subSgs = <FlowSubgraph>[];
    for (final d in descIdx) {
      remap[d] = subSgs.length;
      final orig = sgs[d];
      subSgs.add(
        FlowSubgraph(
          id: orig.id,
          title: orig.title,
          nodeIds: orig.nodeIds,
          direction: orig.direction,
          classes: orig.classes,
          parentIndex: orig.parentIndex == root
              ? null
              : remap[orig.parentIndex!],
        ),
      );
    }
    final subEdges = <FlowEdge>[];
    final subLinkIndices = <int>[];
    for (var i = 0; i < graph.edges.length; i++) {
      final edge = graph.edges[i];
      if (memberIds.contains(edge.from) && memberIds.contains(edge.to)) {
        subEdges.add(edge);
        subLinkIndices.add(originalLinkIndices[i]);
      }
    }
    final fragment = _layoutGraph(
      FlowGraph(
        direction: effDir[root],
        nodes: {
          for (final e in graph.nodes.entries)
            if (memberIds.contains(e.key)) e.key: e.value,
        },
        edges: subEdges,
        subgraphs: subSgs,
        classDefs: graph.classDefs,
      ),
      measurer,
      theme,
      baseStyle,
      // Isolated-direction sub-fragments inherit the top engine, so an elk
      // diagram lays its nested clusters out with elk too (tidy-tree, which
      // doesn't model clusters, stays on dagre for the fragment).
      engine == 'elk' ? 'elk' : 'dagre',
      config: config,
      elkOptions: elkOptions,
      straightenElkEdges: straightenElkEdges,
      orientFeedbackEdges: orientFeedbackEdges,
      lineHops: lineHops,
      originalLinkIndices: subLinkIndices,
      clusterSlots: clusterSlots,
    );
    final titleRich = layoutHtmlLabel(
      sgs[root].title,
      baseStyle,
      measurer,
      wrappingWidth: nodeWrap,
    );
    final wrappedTitle = sgs[root].title.isEmpty
        ? const _WrappedLabel('', Size.zero)
        : titleRich != null
        ? _WrappedLabel(titleRich.plainText, titleRich.size)
        : wrapFor(sgs[root].title.text, baseStyle, measurer, nodeWrap);
    final titleSize = wrappedTitle.size;
    final cluster = _IsolatedCluster(
      subgraph: sgs[root],
      fragment: fragment,
      titleText: wrappedTitle.text,
      titleSize: titleSize,
      titleRich: titleRich,
      width:
          math.max(fragment.bounds.width, titleSize.width) +
          2 * _clusterPadding,
      height:
          fragment.bounds.height +
          2 * _clusterPadding +
          (titleSize.height > 0
              ? titleSize.height +
                    4 +
                    config.subGraphTitleMarginTop +
                    config.subGraphTitleMarginBottom
              : 0),
    );
    isolatedClusters[root] = cluster;
  }

  /// Maps an edge endpoint to the node that represents it in this layout
  /// (the isolated cluster's synthetic node for absorbed members).
  String resolveId(String id) =>
      absorbedBy.containsKey(id) ? sgs[absorbedBy[id]!].id : id;

  bool isAbsorbedEdge(FlowEdge e) =>
      absorbedBy.containsKey(e.from) && absorbedBy[e.from] == absorbedBy[e.to];

  final subgraphIndexById = <String, int>{
    for (var i = 0; i < sgs.length; i++) sgs[i].id: i,
  };

  // --- 1+2. Resolve styles, measure labels, compute shape boxes. -----------
  final placed = <String, _PlacedNode>{};
  final syntheticIds = <String>{};
  for (final node in graph.nodes.values) {
    if (absorbedBy.containsKey(node.id)) continue;
    // An edge endpoint naming a subgraph makes the parser auto-create a
    // phantom node with the subgraph's id; the cluster wins.
    if (subgraphIndexById.containsKey(node.id)) continue;
    final style = _resolveNodeStyle(node, graph, theme);
    if (node.icon == null && (node.markdown || node.label.isStyled)) {
      final richLabel = layoutStyledLabel(
        node.label,
        baseStyle,
        measurer,
        wrappingWidth: nodeWrap,
      );
      placed[node.id] = _PlacedNode(
        node: node,
        style: style,
        labelSize: richLabel.size,
        richLabel: richLabel,
        shape: shapeFor(node.shape, richLabel.size),
      );
      continue;
    }
    // A label containing `$$...$$` is laid out as math (whole or inline-mixed).
    final ml = layoutLabel(
      node.label.text,
      baseStyle,
      measurer,
      style.textColor,
    );
    if (ml != null) {
      placed[node.id] = _PlacedNode(
        node: node,
        style: style,
        labelSize: ml.size,
        math: ml,
        shape: shapeFor(node.shape, ml.size),
      );
      continue;
    }
    final iconLabel = node.icon == null && node.iconLabel != null
        ? _IconLabel.layout(node.iconLabel!, baseStyle, measurer, nodeWrap)
        : null;
    if (iconLabel != null) {
      placed[node.id] = _PlacedNode(
        node: node,
        style: style,
        labelSize: iconLabel.size,
        iconLabel: iconLabel,
        shape: shapeFor(node.shape, iconLabel.size),
      );
      continue;
    }
    final wrappedLabel = wrapFor(
      // Icon nodes paint the label as one plain text block.
      node.label.text,
      baseStyle,
      measurer,
      nodeWrap,
    );
    final textSize = wrappedLabel.size;
    // An icon reserves a square area above the label; inflate the sizing box.
    final hasIcon = node.icon != null && lookupIcon(node.icon!) != null;
    final boxSize = hasIcon
        ? Size(
            math.max(textSize.width, _iconSize + 8),
            textSize.height + _iconSize + _iconGap,
          )
        : textSize;
    placed[node.id] = _PlacedNode(
      node: node,
      style: style,
      labelSize: boxSize,
      textSize: hasIcon ? textSize : null,
      paintText: wrappedLabel.text,
      shape: shapeFor(node.shape, boxSize),
    );
  }
  for (final cluster in isolatedClusters.values) {
    final id = cluster.subgraph.id;
    syntheticIds.add(id);
    placed[id] = _PlacedNode(
      node: FlowNode(id: id, label: cluster.subgraph.title),
      style: _resolveNodeStyle(
        FlowNode(id: id, label: cluster.subgraph.title),
        graph,
        theme,
      ),
      labelSize: Size.zero,
      shape: _RectShape(cluster.width, cluster.height),
    );
  }

  // The parser lists each node in one subgraph only (the first to close
  // with it, as upstream makeUniq does). For a hand-built graph that lists
  // a node at several levels, the innermost subgraph wins (subgraphs are
  // ordered outermost-first).
  final parentOf = <String, String>{};
  for (var i = 0; i < sgs.length; i++) {
    if (removedSubgraphs.contains(i)) continue;
    for (final id in sgs[i].nodeIds) {
      if (placed.containsKey(id)) parentOf[id] = sgs[i].id;
    }
  }
  // Synthetic cluster nodes nest under their nearest surviving ancestor.
  for (final entry in isolatedClusters.entries) {
    for (
      var p = sgs[entry.key].parentIndex;
      p != null;
      p = sgs[p].parentIndex
    ) {
      if (!removedSubgraphs.contains(p)) {
        parentOf[entry.value.subgraph.id] = sgs[p].id;
        break;
      }
    }
  }

  // --- 3. Build the dagre graph. -------------------------------------------
  final g = dagre.DagreGraph();
  // Mermaid adds subgraphs in reverse declaration order before ordinary
  // vertices. Preserve that insertion order because dagre uses it to break
  // ties between otherwise symmetrical sibling clusters.
  for (var i = sgs.length - 1; i >= 0; i--) {
    if (removedSubgraphs.contains(i)) continue;
    var p = sgs[i].parentIndex;
    while (p != null && removedSubgraphs.contains(p)) {
      p = sgs[p].parentIndex;
    }
    g.addNode(dagre.DagreNode(sgs[i].id, parent: p != null ? sgs[p].id : null));
  }
  for (final p in placed.values) {
    g.addNode(
      dagre.DagreNode(
        p.node.id,
        width: p.shape.width,
        height: p.shape.height,
        parent: parentOf[p.node.id],
      ),
    );
  }
  // Dagre cannot target a compound cluster directly; edges to a (non-
  // isolated) subgraph id are routed to a representative member node and the
  // painted path is clipped back to the cluster rect (upstream does the same
  // in mermaid-graphlib adjustClustersAndEdges).
  String? representativeOf(int sgIndex) {
    for (final id in sgs[sgIndex].nodeIds) {
      final r = resolveId(id);
      if (placed.containsKey(r)) return r;
    }
    for (var i = 0; i < sgs.length; i++) {
      if (sgs[i].parentIndex == sgIndex) {
        final r = representativeOf(i);
        if (r != null) return r;
      }
    }
    return null;
  }

  /// For edge endpoints that name a compound subgraph: (dagre node id,
  /// cluster id to clip against).
  (String, String?) resolveEndpoint(String rawId) {
    final id = resolveId(rawId);
    if (placed.containsKey(id)) return (id, null);
    final sgIndex = subgraphIndexById[id];
    if (sgIndex != null && !removedSubgraphs.contains(sgIndex)) {
      // An empty subgraph has no member to stand in for it; it is a plain
      // dagre node itself, so the edge ends there, clipped to its rect.
      return (representativeOf(sgIndex) ?? id, id);
    }
    return (id, null);
  }

  final edgeLabelSizes = <int, Size>{};
  // Edge label text with soft wraps resolved to `\n`, so the SVG and Flutter
  // backends break it at the same places the measured size assumed.
  final edgeLabelText = <int, String>{};
  final edgeMath = <int, MathLayout>{};
  final edgeRich = <int, MarkdownLabelLayout>{};
  for (var i = 0; i < graph.edges.length; i++) {
    final e = graph.edges[i];
    if (isAbsorbedEdge(e)) continue;
    Size? labelSize;
    final label = e.label;
    if (label != null && label.isNotEmpty) {
      final ml = layoutLabel(label.text, baseStyle, measurer, theme.textColor);
      if (ml != null) {
        edgeMath[i] = ml;
        labelSize = ml.size;
      } else if (layoutHtmlLabel(
            label,
            baseStyle,
            measurer,
            wrappingWidth: config.wrappingWidth,
          )
          case final rich?) {
        edgeRich[i] = rich;
        labelSize = rich.size;
      } else {
        final wrapped = wrapFor(
          label.text,
          baseStyle,
          measurer,
          config.wrappingWidth,
        );
        edgeLabelText[i] = wrapped.text;
        labelSize = wrapped.size;
      }
      edgeLabelSizes[i] = labelSize;
    }
    final (from, clusterFrom) = resolveEndpoint(e.from);
    final (to, clusterTo) = resolveEndpoint(e.to);
    // Self-loops are routed manually after layout (dagre would thread them
    // through a degenerate dummy chain).
    if (from == to && clusterFrom == null && clusterTo == null) continue;
    g.addEdge(
      dagre.DagreEdge(
        from,
        to,
        id: 'e$i',
        minLen: e.minLen.toDouble(),
        width: labelSize?.width ?? 0,
        height: labelSize?.height ?? 0,
        labelPos: dagre.LabelPosition.center,
      ),
    );
  }

  // --- 4. Run layout. -------------------------------------------------------
  // `elk` runs the real ELK layered algorithm (standalone `elk`
  // package, via elk_adapter) over the same compound graph: genuinely
  // different placement from dagre plus orthogonal edge routing, with full
  // cluster support. Everything else uses the vendored dagre.
  final useElk = engine == 'elk';
  dagre.DagreResult? result;
  ElkLayoutResult? elkResult;
  // Subgraph title sizes, so ELK reserves a top band for each (matching
  // upstream mermaid-layout-elk, which passes the title as a node label).
  final clusterTitleStyle = baseStyle.copyWith(fontWeight: 400);
  // Titles with `<b>`/`<i>` emphasis tags, laid out as styled runs.
  final clusterTitleRich = <String, MarkdownLabelLayout>{
    for (var i = 0; i < sgs.length; i++)
      if (!removedSubgraphs.contains(i))
        sgs[i].id: ?layoutHtmlLabel(sgs[i].title, clusterTitleStyle, measurer),
  };
  // mermaid.js 12 gives ELK the title box 2px shorter than measured
  // (`getMeasuredLabelData`: `labelBBox.height - 2`), so with ELK's 5px label
  // spacing and the 24px padding a one-line title band is 48px, not 50px.
  Size elkTitleSize(Size measured) =>
      neo ? Size(measured.width, math.max(0, measured.height - 2)) : measured;
  final clusterLabels = <String, (String, Size)>{
    for (var i = 0; i < sgs.length; i++)
      if (!removedSubgraphs.contains(i) && sgs[i].title.isNotEmpty)
        sgs[i].id: (
          sgs[i].title.text,
          elkTitleSize(
            clusterTitleRich[sgs[i].id]?.size ??
                measurer.measure(sgs[i].title.text, clusterTitleStyle),
          ),
        ),
  };
  if (useElk) {
    final effectiveElkOptions = elkOptions.copyWith(
      spacingNodeNode:
          elkOptions.spacingNodeNode ?? config._nodeSpacingOverride,
      spacingNodeNodeBetweenLayers:
          elkOptions.spacingNodeNodeBetweenLayers ??
          config._rankSpacingOverride,
    );
    elkResult = layoutWithElk(
      g,
      direction: graph.direction,
      options: effectiveElkOptions,
      clusterLabels: clusterLabels,
      clusterOptions: {
        for (var i = 0; i < sgs.length; i++)
          if (!removedSubgraphs.contains(i))
            sgs[i].id: mermaidElkClusterOptions(
              effectiveElkOptions,
              hierarchy: elk.ElkHierarchyHandling.includeChildren,
            ),
      },
      clusterTitleMargins:
          config.subGraphTitleMarginTop + config.subGraphTitleMarginBottom,
      edgeLabelText: {
        for (final i in edgeLabelSizes.keys) 'e$i': graph.edges[i].label!.text,
      },
      straightenEdges: straightenElkEdges,
      orientFeedbackEdges: orientFeedbackEdges,
    );
    for (final p in placed.values) {
      final c = elkResult.center(p.node.id);
      if (c != null) p.center = c;
    }
  } else {
    result = dagre.layout(
      g,
      dagre.DagreConfig(
        rankDir: _rankDir(graph.direction),
        nodeSep: config.nodeSpacing,
        rankSep: config.rankSpacing,
      ),
    );
    for (final p in placed.values) {
      p.center = result.graph.nodeMap[p.node.id]!.position!.center;
    }
  }

  // The explicit tidy-tree engine replaces Dagre placement on flat graphs.
  final useTidyTree = engine == 'tidy-tree' && sgs.isEmpty;
  if (useTidyTree) {
    final ids = [
      for (final p in placed.values)
        if (!syntheticIds.contains(p.node.id)) p.node.id,
    ];
    final sizes = {
      for (final p in placed.values)
        p.node.id: Size(p.shape.width, p.shape.height),
    };
    final tEdges = [
      for (final e in graph.edges)
        if (placed.containsKey(e.from) && placed.containsKey(e.to))
          (e.from, e.to),
    ];
    final flow = switch (graph.direction) {
      FlowDirection.bt => TreeFlow.bottomTop,
      FlowDirection.lr => TreeFlow.leftRight,
      FlowDirection.rl => TreeFlow.rightLeft,
      _ => TreeFlow.topBottom,
    };
    final centers = tidyTreeLayout(
      ids,
      sizes,
      tEdges,
      flow: flow,
      siblingGap: config.nodeSpacing,
      levelGap: config.rankSpacing,
    );
    centers.forEach((id, c) => placed[id]?.center = c);
  }

  // --- 5. Emit scene nodes (in dagre coordinate space; translated later). ---
  final clusterGroups = <SceneNode>[];
  final edgeGroups = <SceneNode>[];
  final edgeLabelGroups = <SceneNode>[];
  final nodeGroups = <SceneNode>[];

  // Clusters, outermost first so nested ones paint on top.
  final clusterRects = <String, Rect>{};
  final clusterTitleSizes = <String, Size>{
    for (var i = 0; i < sgs.length; i++)
      if (!removedSubgraphs.contains(i))
        sgs[i].id: sgs[i].title.isEmpty
            ? Size.zero
            : clusterTitleRich[sgs[i].id]?.size ??
                  measurer.measure(sgs[i].title.text, clusterTitleStyle),
  };
  // Dagre's compound boundary includes its own generous top margin. Mermaid
  // paints the visible border around the title band and first member instead.
  // Resolve that top edge inside-out so an outer cluster also encloses a
  // nested cluster's title.
  final visibleClusterTops = <String, double>{};
  final visibleClusterBottoms = <String, double>{};
  // A subgraph without members is a plain zero-size dagre node. Mermaid
  // draws it as a zero-height rect at that point, title width + 8 wide,
  // with the title below the line.
  final emptyClusters = <String>{
    for (var i = 0; i < sgs.length; i++)
      if (!removedSubgraphs.contains(i) &&
          !placed.values.any((p) => parentOf[p.node.id] == sgs[i].id) &&
          !Iterable<int>.generate(sgs.length).any(
            (c) => !removedSubgraphs.contains(c) && sgs[c].parentIndex == i,
          ))
        sgs[i].id,
  };
  if (!useElk) {
    for (final id in emptyClusters) {
      final pos = result!.graph.nodeMap[id]?.position;
      if (pos == null) continue;
      visibleClusterTops[id] = pos.center.y;
      visibleClusterBottoms[id] = pos.center.y + clusterTitleSizes[id]!.height;
    }
    for (var i = sgs.length - 1; i >= 0; i--) {
      if (removedSubgraphs.contains(i)) continue;
      final sg = sgs[i];
      if (emptyClusters.contains(sg.id)) continue;
      final contentTops = <double>[
        for (final p in placed.values)
          if (parentOf[p.node.id] == sg.id) p.center.y - p.shape.height / 2,
        for (var child = 0; child < sgs.length; child++)
          if (!removedSubgraphs.contains(child) &&
              sgs[child].parentIndex == i &&
              visibleClusterTops.containsKey(sgs[child].id))
            visibleClusterTops[sgs[child].id]!,
      ];
      final contentBottoms = <double>[
        for (final p in placed.values)
          if (parentOf[p.node.id] == sg.id) p.center.y + p.shape.height / 2,
        for (var child = 0; child < sgs.length; child++)
          if (!removedSubgraphs.contains(child) &&
              sgs[child].parentIndex == i &&
              visibleClusterBottoms.containsKey(sgs[child].id))
            visibleClusterBottoms[sgs[child].id]!,
      ];
      if (contentTops.isNotEmpty) {
        visibleClusterTops[sg.id] =
            contentTops.reduce(math.min) -
            _clusterPadding -
            clusterTitleSizes[sg.id]!.height -
            config.subGraphTitleMarginTop;
      }
      if (contentBottoms.isNotEmpty) {
        visibleClusterBottoms[sg.id] =
            contentBottoms.reduce(math.max) +
            _clusterPadding +
            clusterTitleSizes[sg.id]!.height +
            config.subGraphTitleMarginBottom;
      }
    }
  }
  for (var sgIndex = 0; sgIndex < sgs.length; sgIndex++) {
    final sg = sgs[sgIndex];
    if (removedSubgraphs.contains(sgIndex)) {
      // Isolated clusters draw their own chrome below (their dagre entry is
      // a regular node, not a compound cluster).
      continue;
    }
    final pos = useElk
        ? elkResult!.rect(sg.id)
        : result!.graph.nodeMap[sg.id]?.position;
    if (pos == null) continue;
    final titleSize = clusterTitleSizes[sg.id]!;
    // For ELK the rect already includes a reserved top band for the title (we
    // passed the title as a node label), so the title sits *inside* the rect.
    // Dagre doesn't reserve it, so the rect is grown upward by the title height.
    final rect = emptyClusters.contains(sg.id)
        ? Rect.fromLTWH(
            pos.center.x - (titleSize.width + 8) / 2,
            pos.center.y,
            titleSize.width + 8,
            0,
          )
        : useElk
        // mermaid.js 12 draws the `neo` cluster at ELK's own bounds (24px
        // padding round the members, observed `fc-sub`).
        ? pos.inflate(neo ? 0 : _clusterPadding)
        : neo
        // mermaid.js 12 draws the `neo` cluster at dagre's compound bounds
        // (rankSep / 2 above and below the members, the border nodes' inset
        // at the sides) with the title inside the top band, widened to the
        // title + 8 when that is wider (cluster `rect`).
        ? _widenedToTitle(pos, titleSize.width + _clusterPadding)
        : Rect.fromLTRB(
            pos.left - _clusterPadding,
            visibleClusterTops[sg.id] ??
                pos.top -
                    _clusterPadding -
                    titleSize.height -
                    config.subGraphTitleMarginTop -
                    config.subGraphTitleMarginBottom,
            pos.right + _clusterPadding,
            visibleClusterBottoms[sg.id] ??
                pos.bottom + _clusterPadding + titleSize.height,
          );
    final titleTop =
        rect.top +
        config.subGraphTitleMarginTop +
        _clusterTitleOffset(clusterTitleStyle.fontSize, titleSize);
    clusterRects[sg.id] = rect;
    final clusterStyle = _resolveClusterStyle(
      sg,
      graph,
      theme,
      clusterSlots[sg.id],
    );
    clusterGroups.add(
      SceneGroup(
        id: sg.id,
        role: SceneGroupRole.cluster,
        semanticLabel: sg.title.isEmpty ? null : sg.title.text,
        children: [
          SceneShape(
            geometry: RectGeometry(rect),
            fill: Fill(clusterStyle.fill),
            stroke: clusterStyle.sceneStroke,
            shadow: clusterStyle.shadow,
          ),
          if (clusterTitleRich[sg.id] case final rich?)
            ...rich.render(
              Point(rect.center.x, titleTop + titleSize.height / 2),
              clusterStyle.textColor,
            )
          else if (sg.title.isNotEmpty)
            SceneText(
              // Title sits flush at the cluster top (subGraphTitleMargin.top = 0).
              text: sg.title.text,
              bounds: Rect.fromLTWH(
                rect.center.x - titleSize.width / 2,
                titleTop,
                titleSize.width,
                titleSize.height,
              ),
              style: clusterTitleStyle,
              color: clusterStyle.textColor,
            ),
        ],
      ),
    );
  }

  // Isolated-direction clusters: chrome plus the recursively laid-out
  // fragment translated into the synthetic node's final rect.
  for (final cluster in isolatedClusters.values) {
    final p = placed[cluster.subgraph.id]!;
    final rect = Rect.fromCenter(p.center, cluster.width, cluster.height);
    final clusterStyle = _resolveClusterStyle(
      cluster.subgraph,
      graph,
      theme,
      clusterSlots[cluster.subgraph.id],
    );
    final children = <SceneNode>[
      SceneShape(
        geometry: RectGeometry(rect),
        fill: Fill(clusterStyle.fill),
        stroke: clusterStyle.sceneStroke,
        shadow: clusterStyle.shadow,
      ),
      if (cluster.titleRich case final rich?)
        ...rich.render(
          Point(
            rect.center.x,
            rect.top +
                config.subGraphTitleMarginTop +
                _clusterTitleOffset(
                  clusterTitleStyle.fontSize,
                  cluster.titleSize,
                ) +
                cluster.titleSize.height / 2,
          ),
          clusterStyle.textColor,
        )
      else if (cluster.subgraph.title.isNotEmpty)
        SceneText(
          // Title sits flush at the cluster top (subGraphTitleMargin.top = 0).
          text: cluster.titleText,
          bounds: Rect.fromLTWH(
            rect.center.x - cluster.titleSize.width / 2,
            rect.top +
                config.subGraphTitleMarginTop +
                _clusterTitleOffset(
                  clusterTitleStyle.fontSize,
                  cluster.titleSize,
                ),
            cluster.titleSize.width,
            cluster.titleSize.height,
          ),
          style: clusterTitleStyle,
          color: clusterStyle.textColor,
        ),
    ];
    final dx = rect.left + _clusterPadding - cluster.fragment.bounds.left;
    final dy =
        rect.top +
        _clusterPadding +
        cluster.titleBand +
        config.subGraphTitleMarginTop +
        config.subGraphTitleMarginBottom -
        cluster.fragment.bounds.top;
    children.addAll([
      for (final n in cluster.fragment.nodes) translateSceneNode(n, dx, dy),
    ]);
    clusterGroups.add(
      SceneGroup(
        id: cluster.subgraph.id,
        role: SceneGroupRole.cluster,
        semanticLabel: cluster.subgraph.title.isEmpty
            ? null
            : cluster.subgraph.title.text,
        children: children,
      ),
    );
  }

  // Edges and their labels.
  final selfLoopCount = <String, int>{};
  final edgeLabelObstacles = edgeLabelSizes.isEmpty
      ? const <Rect>[]
      : [
          for (final p in placed.values)
            if (!syntheticIds.contains(p.node.id))
              Rect.fromCenter(
                p.center,
                p.shape.width,
                p.shape.height,
              ).inflate(4),
        ];
  // Group edges by unordered endpoint pair so straight-line engines (tidy-tree)
  // can fan out parallel/antiparallel edges instead of overlapping them into a
  // single line with arrowheads at both ends.
  String pairKey(String a, String b) =>
      a.compareTo(b) <= 0 ? '$a\u0000$b' : '$b\u0000$a';
  // Only tidy-tree reads the groups.
  final pairEdges = <String, List<int>>{};
  for (var i = 0; useTidyTree && i < graph.edges.length; i++) {
    final e = graph.edges[i];
    if (isAbsorbedEdge(e) || e.from == e.to) continue;
    (pairEdges[pairKey(e.from, e.to)] ??= []).add(i);
  }
  final elkRoutes = <(int, LineJumpEdge)>[];
  for (var i = 0; i < graph.edges.length; i++) {
    final e = graph.edges[i];
    if (isAbsorbedEdge(e)) continue; // Rendered inside the cluster fragment.
    final linkIndex = originalLinkIndices[i];
    final groupId = 'edge_${e.from}_${e.to}_$i';
    final metadata = SceneEdgeMetadata(
      fromId: e.from,
      toId: e.to,
      linkIndex: linkIndex,
    );
    if (e.stroke == EdgeStroke.invisible) {
      // Keep an (empty) group so the edge still participates in spacing and
      // hit-testing structure, but paint nothing.
      edgeGroups.add(
        SceneGroup(
          id: groupId,
          role: SceneGroupRole.edge,
          edge: metadata,
          children: const [],
        ),
      );
      continue;
    }
    final (fromId, clusterFrom) = resolveEndpoint(e.from);
    final (toId, clusterTo) = resolveEndpoint(e.to);
    final source = clusterFrom != null
        ? _clusterEndpointNode(clusterRects[clusterFrom]!)
        : placed[fromId]!;
    final target = clusterTo != null
        ? _clusterEndpointNode(clusterRects[clusterTo]!)
        : placed[toId]!;
    final style = _resolveEdgeStyle(e, theme);

    if (fromId == toId && clusterFrom == null && clusterTo == null) {
      final loopIndex = selfLoopCount[fromId] ?? 0;
      selfLoopCount[fromId] = loopIndex + 1;
      final (loopNodes, labelCenter) = _selfLoop(
        source,
        e,
        style,
        loopIndex,
        edgeLabelSizes[i],
        neo: neo,
      );
      edgeGroups.add(
        SceneGroup(
          id: groupId,
          role: SceneGroupRole.edge,
          semanticLabel: e.label?.text,
          edge: metadata,
          children: loopNodes,
        ),
      );
      final labelSize = edgeLabelSizes[i];
      if (labelSize != null) {
        edgeLabelGroups.add(
          _edgeLabelGroup(
            e,
            i,
            linkIndex,
            labelCenter,
            labelSize,
            baseStyle,
            theme,
            math: edgeMath[i],
            rich: edgeRich[i],
            paintText: edgeLabelText[i],
          ),
        );
      }
      continue;
    }

    // elk routes its own orthogonal polyline; dagre supplies one through its
    // dummy chain.
    List<Point> points;
    if (useElk) {
      points = elkResult!.edgePoints('e$i') ?? [source.center, target.center];
    } else {
      final dagreEdge = result!.graph.findEdgeById('e$i')!;
      points = List<Point>.from(dagreEdge.points);
    }
    if (points.length < 2) {
      points = [source.center, target.center];
    }
    // Alternate engines route their own edges from the recomputed centers.
    if (useTidyTree) {
      points = [source.center, target.center];
      // Fan out edges that share an endpoint pair (e.g. B-->D and D-->B) by
      // bending each one perpendicular to the center line, so they render as
      // distinct curves instead of overlapping into a single segment.
      final group = pairEdges[pairKey(e.from, e.to)];
      if (group != null && group.length > 1) {
        final pos = group.indexOf(i);
        final spread = pos - (group.length - 1) / 2.0;
        if (spread != 0) {
          // Use ONE canonical perpendicular for the whole pair (from the
          // group's first edge), not each edge's own source→target direction.
          // For antiparallel edges (B→D and D→B) the per-edge perpendicular
          // flips with the direction and cancels the spread sign — bending
          // both to the same side and overlapping them. A shared axis fans
          // them to opposite sides.
          final ref = graph.edges[group.first];
          final refFrom = placed[resolveEndpoint(ref.from).$1]?.center;
          final refTo = placed[resolveEndpoint(ref.to).$1]?.center;
          final dir = (refFrom != null && refTo != null)
              ? _direction(refFrom, refTo)
              : _direction(source.center, target.center);
          final perp = Point(-dir.y, dir.x);
          final mid = Point(
            (source.center.x + target.center.x) / 2,
            (source.center.y + target.center.y) / 2,
          );
          points = [source.center, mid + perp * (spread * 28.0), target.center];
        }
      }
    }
    // Cluster endpoints: the dagre path runs to a representative node deep
    // inside the cluster; cut it back so it meets the cluster border.
    if (clusterTo != null) {
      points = _cutAtRect(points, clusterRects[clusterTo]!, fromEnd: true);
    }
    if (clusterFrom != null) {
      points = _cutAtRect(points, clusterRects[clusterFrom]!, fromEnd: false);
    }
    // Dagre sizes a compound node around its members, while the painted
    // cluster grows upward to make room for its title. Move the final bend
    // outside that visible rect when an edge enters a member from outside;
    // otherwise the diagonal segment cuts through the yellow title band.
    if (!useElk && clusterTo == null) {
      final enteredCluster = _enteredTargetCluster(
        fromId,
        toId,
        parentOf,
        clusterRects,
      );
      if (enteredCluster != null) {
        final adjusted = _bendBeforeCluster(
          points,
          clusterRects[enteredCluster]!,
          graph.direction,
        );
        points = adjusted;
      }
    }
    // Clip ends to the actual shape boundary (dagre only clips to the
    // bounding rect). For elk's orthogonal routes, clip *along the segment's
    // own axis* so the attach stays perpendicular (a centre-based clip lands on
    // a diamond's slanted edge and bends the segment); dagre's curved edges
    // keep the centre-based clip.
    final next0 = points.length > 1 ? points[1] : target.center;
    final prevN = points.length > 1 ? points[points.length - 2] : source.center;
    // A cluster end is already on the border (see [_cutAtRect]).
    if (clusterFrom == null || useElk) {
      points[0] = useElk
          ? _clipPerpendicular(source.shape, source.center, points[0], next0)
          : source.shape.intersect(source.center, next0);
    }
    if (clusterTo == null || useElk) {
      points[points.length - 1] = useElk
          ? _clipPerpendicular(
              target.shape,
              target.center,
              points[points.length - 1],
              prevN,
            )
          : target.shape.intersect(target.center, prevN);
    }

    final children = <SceneNode>[];

    // Arrow markers shorten the path so the line does not poke through them.
    // The `neo` look shortens the path less (upstream `markerOffsets`) and
    // instead leaves the stroke out under the marker (see [_neoMarkerGap]).
    final endTip = points.last;
    final endDir = _direction(points[points.length - 2], endTip);
    if (e.headTo != ArrowHead.none) {
      points[points.length - 1] =
          endTip -
          endDir *
              (neo ? _neoMarkerOffset(e.headTo) : _markerShorten(e.headTo));
    }
    final startTip = points.first;
    final startDir = _direction(points[1], startTip);
    if (e.headFrom != ArrowHead.none) {
      points[0] =
          startTip -
          startDir *
              (neo ? _neoMarkerOffset(e.headFrom) : _markerShorten(e.headFrom));
    }
    final markerEnd = points.last;
    final markerStart = points.first;

    // Dagre can place the first routing bend on the side opposite the target
    // when a short edge competes with several long skip edges. A basis curve
    // through that bend starts by moving away from the target, then folds back
    // into a near-hairpin. Apply this after clipping so it measures progress
    // from the visible edge start, not Dagre's node-center route.
    final interpolation = e.interpolate ?? config.curve;
    if (!useElk && interpolation == 'basis') {
      points = _softenBasisStart(points);
    }

    final drawPoints = neo
        ? _trimPolyline(
            points,
            start: _neoMarkerGap(e.headFrom),
            end: _neoMarkerGap(e.headTo),
          )
        : points;
    if (useElk) {
      elkRoutes.add((
        edgeGroups.length,
        LineJumpEdge(
          points: [startTip, ...points.sublist(1, points.length - 1), endTip],
          drawPoints: List.of(drawPoints),
        ),
      ));
    }
    // The label anchors to the full route; the stroke may leave out the
    // ends under `neo` markers.
    final pathGeometry = PathGeometry(
      _edgeCurve(points, useElk ? 'linear' : interpolation),
    );
    final strokeGeometry = identical(drawPoints, points)
        ? pathGeometry
        : PathGeometry(
            // Rounded and hopped below, once every route is known.
            _edgeCurve(drawPoints, useElk ? 'linear' : interpolation),
          );
    children.add(
      SceneShape(
        geometry: strokeGeometry,
        stroke: Stroke(
          color: style.color,
          width: style.width,
          dash: style.dash,
        ),
        paintRole: ScenePaintRole.edgeStroke,
      ),
    );
    if (e.headTo != ArrowHead.none) {
      children.addAll(
        _withPaintRole(
          neo
              ? _neoMarker(
                  e.headTo,
                  markerEnd,
                  endDir,
                  style.markerColor,
                  atStart: false,
                )
              : _marker(e.headTo, endTip, endDir, style.markerColor),
          ScenePaintRole.edgeMarker,
        ),
      );
    }
    if (e.headFrom != ArrowHead.none) {
      children.addAll(
        _withPaintRole(
          neo
              ? _neoMarker(
                  e.headFrom,
                  markerStart,
                  startDir,
                  style.markerColor,
                  atStart: true,
                )
              : _marker(e.headFrom, startTip, startDir, style.markerColor),
          ScenePaintRole.edgeMarker,
        ),
      );
    }
    edgeGroups.add(
      SceneGroup(
        id: groupId,
        role: SceneGroupRole.edge,
        semanticLabel: e.label?.text,
        edge: metadata,
        children: children,
      ),
    );

    final labelSize = edgeLabelSizes[i];
    if (labelSize != null) {
      // Anchor the label to the final painted path. Dagre's label coordinates
      // describe its route before shape clipping, marker shortening, and our
      // curve interpolation, so long skip edges can otherwise leave the label
      // far from the visible midpoint.
      //
      // ELK reserves a place for the label in its own layer (a label dummy),
      // and mermaid-layout-elk puts the label there, so use it when present.
      final elkLabel = useElk ? elkResult!.labelCenter('e$i') : null;
      final anchor = elkLabel == null ? _pathArcMidpoint(pathGeometry) : null;
      final labelCenter =
          elkLabel ??
          _nudgeEdgeLabel(
            anchor!.point,
            anchor.tangent,
            labelSize,
            edgeLabelObstacles,
          );
      edgeLabelGroups.add(
        _edgeLabelGroup(
          e,
          i,
          linkIndex,
          labelCenter,
          labelSize,
          baseStyle,
          theme,
          math: edgeMath[i],
          rich: edgeRich[i],
          paintText: edgeLabelText[i],
        ),
      );
    }
  }

  if (elkRoutes.isNotEmpty) {
    final paths = roundedEdgePathsWithJumps([
      for (final (_, route) in elkRoutes) route,
    ], hops: lineHops);
    for (var k = 0; k < elkRoutes.length; k++) {
      final index = elkRoutes[k].$1;
      final group = edgeGroups[index] as SceneGroup;
      final stroke = group.children.first as SceneShape;
      edgeGroups[index] = SceneGroup(
        id: group.id,
        role: group.role,
        semanticLabel: group.semanticLabel,
        edge: group.edge,
        children: [
          stroke.copyWith(geometry: PathGeometry(paths[k])),
          ...group.children.skip(1),
        ],
      );
    }
  }

  // Nodes.
  for (final p in placed.values) {
    if (syntheticIds.contains(p.node.id)) continue;
    final children = <SceneNode>[
      ..._withPaintRole(
        p.shape.build(p.center, p.style),
        ScenePaintRole.nodeBody,
      ),
    ];
    if (p.math != null) {
      // Math label: paint glyphs/rules centered in the node.
      final lc = p.shape.labelCenter(p.center);
      final origin = Point(
        lc.x - p.math!.size.width / 2,
        lc.y - p.math!.size.height / 2,
      );
      children.addAll(
        _withPaintRole(p.math!.render(origin), ScenePaintRole.nodeLabel),
      );
    } else if (p.richLabel != null) {
      children.addAll(
        _withPaintRole(
          p.richLabel!.render(p.shape.labelCenter(p.center), p.style.textColor),
          ScenePaintRole.nodeLabel,
        ),
      );
    } else if (p.iconLabel != null) {
      children.addAll(
        _withPaintRole(
          p.iconLabel!.render(
            p.shape.labelCenter(p.center),
            measurer,
            p.style.textColor,
          ),
          ScenePaintRole.nodeLabel,
        ),
      );
    } else if (p.textSize != null) {
      // Icon node: glyph in the reserved top square, label beneath it.
      final lc = p.shape.labelCenter(p.center);
      final contentTop = lc.y - p.labelSize.height / 2;
      children.addAll(
        _withPaintRole(
          renderIcon(
            p.node.icon!,
            Rect.fromLTWH(
              p.center.x - _iconSize / 2,
              contentTop,
              _iconSize,
              _iconSize,
            ),
            p.style.textColor,
          ),
          ScenePaintRole.nodeLabel,
        ),
      );
      children.add(
        SceneText(
          text: p.paintText ?? p.node.label.text,
          bounds: Rect.fromCenter(
            Point(
              p.center.x,
              contentTop + _iconSize + _iconGap + p.textSize!.height / 2,
            ),
            p.textSize!.width,
            p.textSize!.height,
          ),
          style: baseStyle,
          color: p.style.textColor,
          paintRole: ScenePaintRole.nodeLabel,
        ),
      );
    } else {
      final horizontalSlack = math.max(0, p.shape.width - p.labelSize.width);
      final paintWidth =
          p.labelSize.width +
          math.min(_labelPaintTolerance, horizontalSlack / 2);
      children.add(
        SceneText(
          text: p.paintText ?? p.node.label.text,
          bounds: Rect.fromCenter(
            p.shape.labelCenter(p.center),
            paintWidth,
            p.labelSize.height,
          ),
          style: baseStyle,
          color: p.style.textColor,
          paintRole: ScenePaintRole.nodeLabel,
        ),
      );
    }
    nodeGroups.add(
      SceneGroup(
        id: p.node.id,
        semanticLabel: p.node.label.text,
        link: p.node.link,
        tooltip: p.node.tooltip,
        children: children,
      ),
    );
  }

  // Z-order: clusters, edges, edge labels, nodes.
  final sceneNodes = <SceneNode>[
    ...clusterGroups,
    ...edgeGroups,
    ...edgeLabelGroups,
    ...nodeGroups,
  ];
  return _Fragment(
    sceneNodes,
    sceneBounds(sceneNodes) ?? const Rect.fromLTWH(0, 0, 0, 0),
  );
}

SceneGroup _edgeLabelGroup(
  FlowEdge e,
  int idIndex,
  int linkIndex,
  Point labelCenter,
  Size labelSize,
  TextStyleSpec baseStyle,
  MermaidTheme theme, {
  MathLayout? math,
  MarkdownLabelLayout? rich,
  // Label text with soft wraps already resolved to `\n`; falls back to the
  // edge's raw label.
  String? paintText,
}) {
  // mermaid.js 12 `neo`: an opaque box exactly the size of the text, with
  // square corners (`.labelBkg` / `.edgeLabel` background).
  final neo = theme.look == MermaidLook.neo;
  final pad = neo ? 0.0 : 2.0;
  final radius = neo ? 0.0 : 2.0;
  final bg = Rect.fromCenter(
    labelCenter,
    labelSize.width + 2 * pad,
    labelSize.height + 2 * pad,
  );
  return SceneGroup(
    id: 'edgelabel_${e.from}_${e.to}_$idIndex',
    role: SceneGroupRole.edgeLabel,
    edge: SceneEdgeMetadata(fromId: e.from, toId: e.to, linkIndex: linkIndex),
    children: [
      SceneShape(
        // Solid background: ELK routes the edge straight through the label, so a
        // translucent box (upstream's `.edgeLabel rect { opacity: 0.5 }`) lets
        // the line bleed through and the text becomes unreadable. Force the
        // label background fully opaque so it always reads cleanly.
        geometry: RectGeometry(bg, rx: radius, ry: radius),
        fill: Fill(theme.edgeLabelBackground.withOpacity(1)),
      ),
      if (math != null)
        ...math.render(
          Point(
            labelCenter.x - math.size.width / 2,
            labelCenter.y - math.size.height / 2,
          ),
        )
      else if (rich != null)
        ...rich.render(labelCenter, theme.textColor)
      else
        SceneText(
          text: paintText ?? e.label!.text,
          bounds: Rect.fromCenter(
            labelCenter,
            labelSize.width,
            labelSize.height,
          ),
          style: baseStyle,
          color: theme.textColor,
        ),
    ],
  );
}

/// Pseudo placed-node standing in for a compound cluster at an edge
/// endpoint, so boundary clipping can reuse the rect intersect.
_PlacedNode _clusterEndpointNode(Rect rect) => _PlacedNode(
  node: const FlowNode(id: '', label: LabelText.empty),
  style: _NodeStyle(
    fill: Color.transparent,
    stroke: Color.transparent,
    strokeWidth: 0,
    textColor: Color.transparent,
  ),
  labelSize: Size.zero,
  shape: _RectShape(rect.width, rect.height),
)..center = rect.center;

/// Port of upstream `cutPathAtIntersect` (rendering-elements/edges.js):
/// keeps the path up to the first point inside [rect] and ends it where the
/// segment into [rect] crosses its border. With [fromEnd] false the path is
/// cut at its start instead (an edge that leaves a cluster).
///
/// The border point lies on the path's own segment. Intersecting from the
/// cluster centre instead moves the end sideways and the curve hooks back to
/// reach it when the cluster centre is far from the path.
List<Point> _cutAtRect(List<Point> pts, Rect rect, {required bool fromEnd}) {
  final list = fromEnd ? pts : pts.reversed.toList();
  final out = <Point>[];
  for (final p in list) {
    // dagre ends an edge at a zero-height node (an empty subgraph) with a
    // NaN point; it stands for the cluster itself.
    final finite = p.x.isFinite && p.y.isFinite;
    if (finite && !rect.contains(p)) {
      out.add(p);
      continue;
    }
    if (out.isNotEmpty) {
      out.add(_entryPoint(out.last, finite ? p : rect.center, rect));
    }
    break;
  }
  if (out.length < 2) return pts;
  return fromEnd ? out : out.reversed.toList();
}

/// Where the segment from [outside] to [inside] enters [rect].
Point _entryPoint(Point outside, Point inside, Rect rect) {
  final dx = inside.x - outside.x;
  final dy = inside.y - outside.y;
  var t = 0.0;
  if (dx > 0 && outside.x < rect.left) {
    t = math.max(t, (rect.left - outside.x) / dx);
  }
  if (dx < 0 && outside.x > rect.right) {
    t = math.max(t, (rect.right - outside.x) / dx);
  }
  if (dy > 0 && outside.y < rect.top) {
    t = math.max(t, (rect.top - outside.y) / dy);
  }
  if (dy < 0 && outside.y > rect.bottom) {
    t = math.max(t, (rect.bottom - outside.y) / dy);
  }
  return Point(outside.x + dx * t, outside.y + dy * t);
}

/// Returns the outermost target cluster crossed by an edge whose source is
/// outside that cluster. A shared ancestor is not crossed.
String? _enteredTargetCluster(
  String sourceId,
  String targetId,
  Map<String, String> parentOf,
  Map<String, Rect> clusterRects,
) {
  final sourceAncestors = <String>{};
  String? current = parentOf[sourceId];
  while (current != null) {
    sourceAncestors.add(current);
    current = parentOf[current];
  }

  String? entered;
  current = parentOf[targetId];
  while (current != null && !sourceAncestors.contains(current)) {
    if (clusterRects.containsKey(current)) entered = current;
    current = parentOf[current];
  }
  return entered;
}

/// Pulls the first point of the terminal axis-aligned run outside the visible
/// cluster, so the rounded edge completes its bend before the title band.
List<Point> _bendBeforeCluster(
  List<Point> points,
  Rect cluster,
  FlowDirection direction,
) {
  if (points.length < 2) return points;

  final vertical =
      direction == FlowDirection.tb || direction == FlowDirection.bt;
  final end = points.last;
  final clearance = 3 * _clusterPadding;
  final bend = switch (direction) {
    FlowDirection.tb => Point(end.x, cluster.top - clearance),
    FlowDirection.bt => Point(end.x, cluster.bottom + clearance),
    FlowDirection.lr => Point(cluster.left - clearance, end.y),
    FlowDirection.rl => Point(cluster.right + clearance, end.y),
  };
  final border = switch (direction) {
    FlowDirection.tb => Point(end.x, cluster.top),
    FlowDirection.bt => Point(end.x, cluster.bottom),
    FlowDirection.lr => Point(cluster.left, end.y),
    FlowDirection.rl => Point(cluster.right, end.y),
  };

  bool aligned(Point p) =>
      vertical ? (p.x - end.x).abs() < 0.001 : (p.y - end.y).abs() < 0.001;

  var firstAligned = points.length - 1;
  while (firstAligned > 0 && aligned(points[firstAligned - 1])) {
    firstAligned--;
  }

  // A straight run that already starts before the bend line enters the
  // cluster head-on; moving its first point would delete the run (a long
  // vertical dummy chain became one diagonal).
  if (firstAligned < points.length - 1) {
    final runStart = points[firstAligned];
    final beforeBend = switch (direction) {
      FlowDirection.tb => runStart.y <= bend.y,
      FlowDirection.bt => runStart.y >= bend.y,
      FlowDirection.lr => runStart.x <= bend.x,
      FlowDirection.rl => runStart.x >= bend.x,
    };
    if (beforeBend) {
      return [
        for (var i = 0; i < points.length; i++)
          i > firstAligned &&
                  i < points.length - 1 &&
                  aligned(points[i]) &&
                  _isPast(points[i], bend, direction)
              ? border
              : points[i],
      ];
    }
  }

  final before = points[firstAligned == 0 ? 0 : firstAligned - 1];
  final progressesTowardTarget = switch (direction) {
    FlowDirection.tb => bend.y > before.y,
    FlowDirection.bt => bend.y < before.y,
    FlowDirection.lr => bend.x > before.x,
    FlowDirection.rl => bend.x < before.x,
  };
  if (!progressesTowardTarget) return points;

  final adjusted = List<Point>.from(points);
  if (firstAligned == points.length - 1) {
    adjusted.insert(firstAligned, bend);
    adjusted.insert(firstAligned + 1, border);
  } else {
    adjusted[firstAligned] = bend;
    for (var i = firstAligned + 1; i < adjusted.length - 1; i++) {
      if (aligned(adjusted[i])) adjusted[i] = border;
    }
  }
  return adjusted;
}

/// Whether [p] lies past [line] in the flow [direction].
bool _isPast(Point p, Point line, FlowDirection direction) =>
    switch (direction) {
      FlowDirection.tb => p.y > line.y,
      FlowDirection.bt => p.y < line.y,
      FlowDirection.lr => p.x > line.x,
      FlowDirection.rl => p.x < line.x,
    };

/// Routes a self-edge as a compact loop on the right side of the node,
/// mirroring mermaid's look. Returns the scene nodes and the label center.
(List<SceneNode>, Point) _selfLoop(
  _PlacedNode p,
  FlowEdge e,
  _EdgeStyle style,
  int loopIndex,
  Size? labelSize, {
  required bool neo,
}) {
  final c = p.center;
  final start = p.shape.intersect(
    c,
    Point(c.x + p.shape.width, c.y - p.shape.height / 2),
  );
  final end = p.shape.intersect(
    c,
    Point(c.x + p.shape.width, c.y + p.shape.height / 2),
  );
  final ext = 40.0 + loopIndex * 16;
  final c1 = Point(start.x + ext, start.y - ext * 0.35);
  final c2 = Point(end.x + ext, end.y + ext * 0.35);

  final children = <SceneNode>[];
  var pathEnd = end;
  final endDir = _direction(c2, end);
  if (e.headTo != ArrowHead.none) {
    pathEnd =
        end -
        endDir * (neo ? _neoMarkerOffset(e.headTo) : _markerShorten(e.headTo));
  }
  var pathStart = start;
  final startDir = _direction(c1, start);
  if (e.headFrom != ArrowHead.none) {
    pathStart =
        start -
        startDir *
            (neo ? _neoMarkerOffset(e.headFrom) : _markerShorten(e.headFrom));
  }
  // `neo` leaves the stroke out under the markers.
  final strokeStart = neo
      ? pathStart - startDir * _neoMarkerGap(e.headFrom)
      : pathStart;
  final strokeEnd = neo ? pathEnd - endDir * _neoMarkerGap(e.headTo) : pathEnd;
  children.add(
    SceneShape(
      geometry: PathGeometry([MoveTo(strokeStart), CubicTo(c1, c2, strokeEnd)]),
      stroke: Stroke(color: style.color, width: style.width, dash: style.dash),
      paintRole: ScenePaintRole.edgeStroke,
    ),
  );
  if (e.headTo != ArrowHead.none) {
    children.addAll(
      _withPaintRole(
        neo
            ? _neoMarker(
                e.headTo,
                pathEnd,
                endDir,
                style.markerColor,
                atStart: false,
              )
            : _marker(e.headTo, end, endDir, style.markerColor),
        ScenePaintRole.edgeMarker,
      ),
    );
  }
  if (e.headFrom != ArrowHead.none) {
    children.addAll(
      _withPaintRole(
        neo
            ? _neoMarker(
                e.headFrom,
                pathStart,
                startDir,
                style.markerColor,
                atStart: true,
              )
            : _marker(e.headFrom, start, startDir, style.markerColor),
        ScenePaintRole.edgeMarker,
      ),
    );
  }
  // Cubic apex (t = 0.5): (p0 + 3c1 + 3c2 + p3) / 8.
  final apexX = (start.x + 3 * c1.x + 3 * c2.x + end.x) / 8;
  final labelCenter = Point(
    apexX + 6 + (labelSize?.width ?? 0) / 2,
    (start.y + end.y) / 2,
  );
  return (children, labelCenter);
}

dagre.RankDir _rankDir(FlowDirection d) => switch (d) {
  FlowDirection.tb => dagre.RankDir.ttb,
  FlowDirection.bt => dagre.RankDir.btt,
  FlowDirection.lr => dagre.RankDir.ltr,
  FlowDirection.rl => dagre.RankDir.rtl,
};

// --- Style resolution -------------------------------------------------------

class _NodeStyle {
  _NodeStyle({
    required this.fill,
    required this.stroke,
    required this.strokeWidth,
    required this.textColor,
  });

  Color fill;
  Color stroke;
  double strokeWidth;
  Color textColor;
  List<double>? dash;

  /// Drop shadow of the body shapes (the `neo` look), kept when `classDef`
  /// or `style` restyle the node.
  SceneShadow? shadow;

  Stroke get sceneStroke =>
      Stroke(color: stroke, width: strokeWidth, dash: dash);

  /// Applies CSS-like `classDef`/`style` properties over the current values.
  void apply(Map<String, String>? props) {
    if (props == null) return;
    props.forEach((key, value) {
      switch (key.trim()) {
        case 'fill':
          fill = Color.tryParse(value) ?? fill;
        case 'stroke':
          stroke = Color.tryParse(value) ?? stroke;
        case 'color':
          textColor = Color.tryParse(value) ?? textColor;
        case 'stroke-width':
          strokeWidth = _parsePx(value) ?? strokeWidth;
        case 'stroke-dasharray':
          dash = _parseDashArray(value) ?? dash;
      }
    });
  }
}

_NodeStyle _resolveNodeStyle(
  FlowNode node,
  FlowGraph graph,
  MermaidTheme theme,
) {
  final style = _NodeStyle(
    fill: theme.mainBkg,
    stroke: theme.nodeBorder,
    // mermaid.js 12 `neo`: every node outline is `strokeWidth` (2px).
    strokeWidth: theme.look == MermaidLook.neo ? theme.strokeWidth : 1,
    textColor: theme.textColor,
  )..shadow = neoNodeShadow(theme);

  style.apply(graph.classDefs['default']);
  for (final c in node.classes) {
    style.apply(graph.classDefs[c]);
  }
  style.apply(node.styles);
  return style;
}

/// The chrome of a subgraph box. As in mermaid.js FlowDB.getData, a cluster
/// takes the classes assigned to it (not `default`) and the `style` of the
/// vertex with its id; `color` styles the title.
///
/// In the mermaid.js 12 `neo` look the cluster takes palette slot [slot]
/// (`flowchart/styles.ts`, border and background of `color-<slot % 12>`),
/// without a palette the `neo` border `nodeBorder`, and a drop shadow. The
/// user's classes and style still win over the palette.
_NodeStyle _resolveClusterStyle(
  FlowSubgraph sg,
  FlowGraph graph,
  MermaidTheme theme,
  int? slot,
) {
  final neo = theme.look == MermaidLook.neo;
  final style = _NodeStyle(
    fill: neo && slot != null
        ? paletteBackground(theme, slot) ?? theme.clusterBkg
        : theme.clusterBkg,
    stroke: !neo
        ? theme.clusterBorder
        : (slot == null ? null : paletteBorder(theme, slot)) ??
              theme.nodeBorder,
    strokeWidth: 1,
    textColor: theme.titleColor,
  )..shadow = neoNodeShadow(theme);
  final vertex = graph.nodes[sg.id];
  for (final c in {...sg.classes, ...?vertex?.classes}) {
    style.apply(graph.classDefs[c]);
  }
  style.apply(vertex?.styles);
  return style;
}

class _EdgeStyle {
  _EdgeStyle({
    required this.color,
    required this.width,
    required this.markerColor,
    this.dash,
  });

  final Color color;
  final double width;
  final Color markerColor;
  final List<double>? dash;
}

_EdgeStyle _resolveEdgeStyle(FlowEdge edge, MermaidTheme theme) {
  var color = theme.lineColor;
  var markerColor = theme.arrowheadColor;
  var width = switch (edge.stroke) {
    EdgeStroke.thick => 3.5,
    _ => 2.0,
  };
  // mermaid.js 12 `neo` draws dotted edges as 2px dashes with 2px gaps.
  List<double>? dash = edge.stroke == EdgeStroke.dotted
      ? (theme.look == MermaidLook.neo ? const [2, 2] : const [3, 3])
      : null;
  edge.styles.forEach((key, value) {
    switch (key.trim()) {
      case 'stroke':
        final c = Color.tryParse(value);
        if (c != null) {
          color = c;
          markerColor = c;
        }
      case 'stroke-width':
        width = _parsePx(value) ?? width;
      case 'stroke-dasharray':
        dash = _parseDashArray(value) ?? dash;
    }
  });
  return _EdgeStyle(
    color: color,
    width: width,
    markerColor: markerColor,
    dash: dash,
  );
}

double? _parsePx(String value) =>
    double.tryParse(value.trim().replaceAll(RegExp(r'px$'), ''));

List<double>? _parseDashArray(String value) {
  final parts = value
      .split(RegExp(r'[,\s]+'))
      .where((p) => p.isNotEmpty)
      .map(double.tryParse)
      .toList();
  if (parts.isEmpty || parts.any((p) => p == null)) return null;
  return parts.cast<double>();
}

// --- Shapes -----------------------------------------------------------------

class _PlacedNode {
  _PlacedNode({
    required this.node,
    required this.style,
    required this.labelSize,
    required this.shape,
    this.textSize,
    this.paintText,
    this.math,
    this.richLabel,
    this.iconLabel,
  });

  final FlowNode node;
  final _NodeStyle style;

  /// Box used to size the shape (inflated to include the icon when present).
  final Size labelSize;

  /// The label's own measured size; differs from [labelSize] only when an
  /// icon reserves space above the text. Null ⇒ same as [labelSize].
  final Size? textSize;

  /// Plain label text with portable, explicit line breaks for paint backends.
  final String? paintText;

  /// Set when the label is a `$$...$$` math span rendered with primitives.
  final MathLayout? math;

  /// Styled inline runs for a Mermaid quoted-backtick Markdown label.
  final MarkdownLabelLayout? richLabel;

  /// Set when the label has legacy Font Awesome icons drawn from the registry.
  final _IconLabel? iconLabel;
  final _Shape shape;
  Point center = Point.zero;
}

/// Clips an orthogonal (ELK) edge end to [shape] while keeping the last segment
/// perpendicular. Instead of probing from the node centre toward [next] (which,
/// for a diamond, lands on a slanted edge and bends the segment), probe along
/// the segment's own axis: same x for a vertical segment, same y for a
/// horizontal one. [end] is ELK's boundary point; [next] is the adjacent bend.
Point _clipPerpendicular(_Shape shape, Point center, Point end, Point next) {
  final dx = (next.x - end.x).abs();
  final dy = (next.y - end.y).abs();
  final vertical = dx <= dy;
  final probe = vertical ? Point(next.x, center.y) : Point(center.x, next.y);
  if (shape is _PolygonShape) {
    // For a polygon with slanted edges (diamond, hexagon, trapezoid, …) the
    // probe trick must NOT move the polygon: probing from `probe` as the centre
    // shifts the whole shape along the cross axis, so a ray at the segment's
    // x/y lands on a *displaced* boundary (e.g. off to the side of a diamond's
    // vertex, leaving a visible gap). Keep the polygon at its true centre and
    // cast the perpendicular ray from `probe`, so the attach lands on the real
    // (possibly slanted) boundary at the segment's own axis.
    return _intersectPolygon(center, shape.points, next, rayFrom: probe);
  }
  return shape.intersect(probe, next);
}

/// A sized node shape: provides the dagre box, the scene geometry and the
/// boundary intersection used for edge clipping.
sealed class _Shape {
  double get width;
  double get height;

  List<SceneNode> build(Point c, _NodeStyle style);

  /// Point where the segment from [c] (shape center) towards [outside]
  /// crosses the shape boundary.
  Point intersect(Point c, Point outside);

  Point labelCenter(Point c) => c;

  /// Sizing math ported from upstream shape constructors.
  factory _Shape.forNode(
    FlowNodeShape shape,
    Size label, {
    required double padding,
  }) {
    final p = padding;
    final lw = label.width;
    final lh = label.height;
    switch (shape) {
      case FlowNodeShape.rect:
      case FlowNodeShape.plain:
        // squareRect.ts: labelPaddingX = padding * 2 (=30), labelPaddingY =
        // padding (=15). drawRect.ts: total = bbox + 2*labelPadding →
        // width = lw + 4*p (=+60), height = lh + 2*p (=+30).
        return _RectShape(lw + 4 * p, lh + 2 * p);
      case FlowNodeShape.rounded:
        return _RectShape(lw + 2 * p, lh + 2 * p, rx: 5);
      case FlowNodeShape.stadium:
        // stadium.ts: w = bbox.width + h / 4 + padding
        final h = lh + 2 * p;
        return _RectShape(lw + 2 * p + h / 4, h, rx: h / 2);
      case FlowNodeShape.subroutine:
        return _SubroutineShape(lw + 2 * p + 2 * _subroutineFrame, lh + 2 * p);
      case FlowNodeShape.cylinder:
        // cylinder.ts: rx = w / 2, ry = rx / (2.5 + w / 50)
        final w = lw + 2 * p;
        final rx = w / 2;
        final ry = rx / (2.5 + w / 50);
        return _CylinderShape(w, lh + 2 * p + 3 * ry, ry);
      case FlowNodeShape.circle:
        // circle.ts: radius = bbox.width / 2 + halfPadding (halfPadding = p/2).
        return _CircleShape(lw / 2 + p / 2);
      case FlowNodeShape.doubleCircle:
        // doubleCircle.ts: inner radius = bbox.width / 2 + halfPadding,
        // gap 5, outer = inner + gap.
        return _DoubleCircleShape(
          lw / 2 + p / 2 + _doubleCircleGap,
          _doubleCircleGap,
        );
      case FlowNodeShape.ellipse:
        return _EllipseShape(lw / 2 + p, lh / 2 + p);
      case FlowNodeShape.diamond:
        // question.ts: s = (w + padding) + (h + padding)
        final s = lw + lh + 2 * p;
        return _PolygonShape(s, s, [
          Point(0, -s / 2),
          Point(s / 2, 0),
          Point(0, s / 2),
          Point(-s / 2, 0),
        ]);
      case FlowNodeShape.hexagon:
        // hexagon.ts: h = bbox.height + padding, m = h / 4,
        // w = bbox.width + 2 * m + padding
        final h = lh + p;
        final m = h / 4;
        final w = lw + 2 * m + p;
        return _PolygonShape(w, h, [
          Point(-w / 2 + m, -h / 2),
          Point(w / 2 - m, -h / 2),
          Point(w / 2, 0),
          Point(w / 2 - m, h / 2),
          Point(-w / 2 + m, h / 2),
          Point(-w / 2, 0),
        ]);
      case FlowNodeShape.leanRight:
        // leanRight.ts parallelogram, slant 3h/6 = h/2 each side.
        final h = lh + p;
        final w = lw + p;
        final tw = w + h;
        return _PolygonShape(tw, h, [
          Point(-tw / 2, h / 2),
          Point(w / 2, h / 2),
          Point(tw / 2, -h / 2),
          Point(-w / 2, -h / 2),
        ]);
      case FlowNodeShape.leanLeft:
        final h = lh + p;
        final w = lw + p;
        final tw = w + h;
        return _PolygonShape(tw, h, [
          Point(-w / 2, h / 2),
          Point(tw / 2, h / 2),
          Point(w / 2, -h / 2),
          Point(-tw / 2, -h / 2),
        ]);
      case FlowNodeShape.trapezoid:
        final h = lh + p;
        final w = lw + p;
        final tw = w + h;
        return _PolygonShape(tw, h, [
          Point(-tw / 2, h / 2),
          Point(tw / 2, h / 2),
          Point(w / 2, -h / 2),
          Point(-w / 2, -h / 2),
        ]);
      case FlowNodeShape.invTrapezoid:
        final h = lh + p;
        final w = lw + p;
        final tw = w + h;
        return _PolygonShape(tw, h, [
          Point(-w / 2, h / 2),
          Point(w / 2, h / 2),
          Point(tw / 2, -h / 2),
          Point(-tw / 2, -h / 2),
        ]);
      case FlowNodeShape.asymmetric:
        // rectLeftInvArrow.ts: notch depth h / 4 on the left edge.
        final h = lh + p;
        final w = lw + p;
        final tw = w + h / 4;
        return _PolygonShape(tw, h, [
          Point(-tw / 2, -h / 2),
          Point(-tw / 2 + h / 4, 0),
          Point(-tw / 2, h / 2),
          Point(tw / 2, h / 2),
          Point(tw / 2, -h / 2),
        ]);
      case FlowNodeShape.document:
        return _DocumentShape(lw + 2 * p, lh + 2 * p + 6);
      case FlowNodeShape.triangle:
        final w = lw + 2 * p;
        final h = lh + 2 * p;
        return _PolygonShape(w, h, [
          Point(0, -h / 2),
          Point(w / 2, h / 2),
          Point(-w / 2, h / 2),
        ]);
      case FlowNodeShape.flippedTriangle:
        final w = lw + 2 * p;
        final h = lh + 2 * p;
        return _PolygonShape(w, h, [
          Point(-w / 2, -h / 2),
          Point(w / 2, -h / 2),
          Point(0, h / 2),
        ]);
      case FlowNodeShape.slopedRect:
        final w = lw + 2 * p;
        final h = lh + 2 * p;
        final s = h / 5;
        return _PolygonShape(w, h, [
          Point(-w / 2, -h / 2 + s),
          Point(w / 2, -h / 2),
          Point(w / 2, h / 2),
          Point(-w / 2, h / 2),
        ]);
      case FlowNodeShape.card:
        final w = lw + 2 * p;
        final h = lh + 2 * p;
        final n = h / 4;
        return _PolygonShape(w, h, [
          Point(-w / 2 + n, -h / 2),
          Point(w / 2, -h / 2),
          Point(w / 2, h / 2),
          Point(-w / 2, h / 2),
          Point(-w / 2, -h / 2 + n),
        ]);
      case FlowNodeShape.notchedPentagon:
        final w = lw + 2 * p;
        final h = lh + 2 * p;
        final n = h / 4;
        return _PolygonShape(w, h, [
          Point(-w / 2 + n, -h / 2),
          Point(w / 2 - n, -h / 2),
          Point(w / 2, -h / 2 + n),
          Point(w / 2, h / 2),
          Point(-w / 2, h / 2),
          Point(-w / 2, -h / 2 + n),
        ]);
      case FlowNodeShape.bolt:
        final w = lw + 2 * p + 10;
        final h = lh + 2 * p;
        return _PolygonShape(w, h, [
          Point(-w / 6, -h / 2),
          Point(w / 2, -h / 6),
          Point(w / 10, -h / 6),
          Point(w / 6, h / 2),
          Point(-w / 2, h / 6),
          Point(-w / 10, h / 6),
        ]);
      case FlowNodeShape.hourglass:
        // Bowtie: a 4-point self-crossing ring fills as two triangles.
        final s = math.max(lw, lh) + 2 * p;
        return _PolygonShape(s, s, [
          Point(-s / 2, -s / 2),
          Point(s / 2, -s / 2),
          Point(-s / 2, s / 2),
          Point(s / 2, s / 2),
        ]);
      case FlowNodeShape.linedRect:
        // Vertical line a short way in from the left (lined/stacked process).
        final w = lw + 2 * p + 8;
        final h = lh + 2 * p;
        return _DecoratedRectShape(w, h, [
          [Point(-w / 2 + 8, -h / 2), Point(-w / 2 + 8, h / 2)],
        ]);
      case FlowNodeShape.dividedRect:
        final w = lw + 2 * p;
        final h = lh + 2 * p + 8;
        return _DecoratedRectShape(w, h, [
          [Point(-w / 2, -h / 2 + 12), Point(w / 2, -h / 2 + 12)],
        ]);
      case FlowNodeShape.windowPane:
        final w = lw + 2 * p + 8;
        final h = lh + 2 * p + 8;
        return _DecoratedRectShape(w, h, [
          [Point(-w / 2 + 10, -h / 2), Point(-w / 2 + 10, h / 2)],
          [Point(-w / 2, -h / 2 + 10), Point(w / 2, -h / 2 + 10)],
        ]);
      case FlowNodeShape.crossedCircle:
        return _CrossedCircleShape(math.max(lw, lh) / 2 + p);
      case FlowNodeShape.forkJoin:
        // A thin filled bar.
        return _ForkJoinShape(math.max(lw + 2 * p, 70), 14);
      case FlowNodeShape.textShape:
        return _TextShape(lw + 2 * p, lh + 2 * p);
    }
  }

  /// Shape sizes of the mermaid.js 12 `neo` look: fixed paddings per shape
  /// (`rendering-elements/shapes/*.ts`, `node.look === 'neo' ? a : b`) and a
  /// label box at least [minWidth] wide (`flowchart.minNodeWidth`, skipped
  /// for circles, `shapes/util.ts`). Shapes without neo constants keep their
  /// classic size from [_Shape.forNode].
  factory _Shape.forNeoNode(
    FlowNodeShape shape,
    Size label, {
    required double padding,
    required double minWidth,
    required double radius,
  }) {
    final p = padding;
    final lh = label.height;
    // circle.ts / doubleCircle.ts: the label diagonal plus 16, no min width.
    final labelRadius = math.sqrt(label.width * label.width + lh * lh) / 2;
    final lw = math.max(label.width, minWidth);
    switch (shape) {
      case FlowNodeShape.rect:
      case FlowNodeShape.plain:
        // squareRect.ts: labelPaddingX 16, labelPaddingY 12.
        return _RectShape(lw + 32, lh + 24);
      case FlowNodeShape.rounded:
        // roundedRect.ts: padding on both axes, rx = theme radius.
        return _RectShape(lw + 2 * p, lh + 2 * p, rx: radius);
      case FlowNodeShape.stadium:
        // stadium.ts stadiumDimensions: paddingX 40, paddingY 24; the
        // sampled end arcs (50 points) sit inside the pill's circles.
        final h = lh + 24;
        final inscribed = h * math.cos(math.pi / 98);
        final capWidth = math.sqrt(
          math.max(0, inscribed * inscribed - lh * lh),
        );
        final w = math.max(
          math.max(lw + h / 4 + 40, 1.5 * h + (h - inscribed)),
          lw + 40 + h - capWidth,
        );
        return _RectShape(w, h, rx: h / 2);
      case FlowNodeShape.subroutine:
        // subroutine.ts: labelPaddingX 28 (once), labelPaddingY 12 (once).
        return _SubroutineShape(lw + 2 * _subroutineFrame + 28, lh + 12);
      case FlowNodeShape.cylinder:
        // cylinder.ts: padding 24 on both axes; body lh + 24 + ry plus caps.
        final w = lw + 24;
        final rx = w / 2;
        final ry = rx / (2.5 + w / 50);
        return _CylinderShape(w, lh + 24 + 3 * ry, ry);
      case FlowNodeShape.circle:
        return _CircleShape(labelRadius + 16);
      case FlowNodeShape.doubleCircle:
        // Gap 12 between the rings (classic 5).
        return _DoubleCircleShape(labelRadius + 16 + 12, 12);
      case FlowNodeShape.hexagon:
        // hexagon.ts: f = 3.5, h = lh + 70, w = lw + 2m + 32.
        final h = lh + 70;
        final m = h / 3.5;
        final w = lw + 2 * m + 32;
        return _PolygonShape(w, h, [
          Point(-w / 2 + m, -h / 2),
          Point(w / 2 - m, -h / 2),
          Point(w / 2, 0),
          Point(w / 2 - m, h / 2),
          Point(-w / 2 + m, h / 2),
          Point(-w / 2, 0),
        ]);
      case FlowNodeShape.leanRight:
      case FlowNodeShape.leanLeft:
      case FlowNodeShape.trapezoid:
        // leanRight.ts / leanLeft.ts / trapezoid.ts: labelPaddingX = 2P,
        // each padding added once; the slant adds h.
        return _Shape.forNode(shape, Size(lw + p, lh), padding: p);
      case FlowNodeShape.invTrapezoid:
        // invertedTrapezoid.ts adds both paddings twice: w = lw + 4P,
        // h = lh + 2P.
        return _Shape.forNode(shape, Size(lw + 3 * p, lh + p), padding: p);
      case FlowNodeShape.asymmetric:
        // rectLeftInvArrow.ts: X 21, Y 12 (both twice), notch h / 4.
        final h = lh + 24;
        final w = lw + 42;
        final tw = w + h / 4;
        return _PolygonShape(tw, h, [
          Point(-tw / 2, -h / 2),
          Point(-tw / 2 + h / 4, 0),
          Point(-tw / 2, h / 2),
          Point(tw / 2, h / 2),
          Point(tw / 2, -h / 2),
        ]);
      case FlowNodeShape.document:
        // waveEdgedRectangle.ts: X 16, Y 12, wave amplitude h / 4.
        final h = lh + 24;
        final amplitude = h / 4;
        return _DocumentShape(
          lw + 32,
          h + 2 * amplitude,
          amplitude: amplitude,
          labelOffset: p - 12 - amplitude,
        );
      case FlowNodeShape.card:
        // card.ts: X 28, Y 24 (both twice), notch 12.
        final w = lw + 56;
        final h = lh + 48;
        const n = 12.0;
        return _PolygonShape(w, h, [
          Point(-w / 2 + n, -h / 2),
          Point(w / 2, -h / 2),
          Point(w / 2, h / 2),
          Point(-w / 2, h / 2),
          Point(-w / 2, -h / 2 + n),
        ]);
      case FlowNodeShape.triangle:
      case FlowNodeShape.flippedTriangle:
        // triangle.ts / flippedTriangle.ts: w = lw + 2P, h = w + lh.
        final w = lw + 2 * p;
        final h = w + lh;
        final apexDown = shape == FlowNodeShape.flippedTriangle;
        return _PolygonShape(
          w,
          h,
          apexDown
              ? [Point(-w / 2, -h / 2), Point(w / 2, -h / 2), Point(0, h / 2)]
              : [Point(0, -h / 2), Point(w / 2, h / 2), Point(-w / 2, h / 2)],
        );
      case FlowNodeShape.slopedRect:
      case FlowNodeShape.notchedPentagon:
        // slopedRect.ts / trapezoidalPentagon.ts: 16 / 12 on both sides.
        return _Shape.forNode(
          shape,
          Size(lw + 32 - 2 * p, lh + 24 - 2 * p),
          padding: p,
        );
      case FlowNodeShape.windowPane:
        // windowPane.ts: 16 / 12 on both sides plus the 10px pane offset.
        final w = lw + 32 + 10;
        final h = lh + 24 + 10;
        return _DecoratedRectShape(w, h, [
          [Point(-w / 2 + 10, -h / 2), Point(-w / 2 + 10, h / 2)],
          [Point(-w / 2, -h / 2 + 10), Point(w / 2, -h / 2 + 10)],
        ]);
      case FlowNodeShape.linedRect:
        // shadedProcess.ts: 16 / 12 on both sides, one 8px frame.
        final w = lw + 32 + 8;
        final h = lh + 24;
        return _DecoratedRectShape(w, h, [
          [Point(-w / 2 + 8, -h / 2), Point(-w / 2 + 8, h / 2)],
        ]);
      case FlowNodeShape.forkJoin:
      case FlowNodeShape.crossedCircle:
        // No minimum width: a bar and a round shape.
        return _Shape.forNode(shape, label, padding: p);
      default:
        return _Shape.forNode(shape, Size(lw, lh), padding: p);
    }
  }
}

class _RectShape implements _Shape {
  _RectShape(this.width, this.height, {this.rx = 0});

  @override
  final double width;
  @override
  final double height;
  final double rx;

  @override
  List<SceneNode> build(Point c, _NodeStyle style) => [
    SceneShape(
      geometry: RectGeometry(Rect.fromCenter(c, width, height), rx: rx, ry: rx),
      fill: Fill(style.fill),
      stroke: style.sceneStroke,
      shadow: style.shadow,
    ),
  ];

  @override
  Point intersect(Point c, Point outside) =>
      _intersectRect(c, width, height, outside);

  @override
  Point labelCenter(Point c) => c;
}

class _SubroutineShape implements _Shape {
  _SubroutineShape(this.width, this.height);

  @override
  final double width;
  @override
  final double height;

  @override
  List<SceneNode> build(Point c, _NodeStyle style) {
    final rect = Rect.fromCenter(c, width, height);
    final x1 = rect.left + _subroutineFrame;
    final x2 = rect.right - _subroutineFrame;
    return [
      SceneShape(
        geometry: RectGeometry(rect),
        fill: Fill(style.fill),
        stroke: style.sceneStroke,
        shadow: style.shadow,
      ),
      SceneShape(
        geometry: PathGeometry([
          MoveTo(Point(x1, rect.top)),
          LineTo(Point(x1, rect.bottom)),
          MoveTo(Point(x2, rect.top)),
          LineTo(Point(x2, rect.bottom)),
        ]),
        stroke: style.sceneStroke,
      ),
    ];
  }

  @override
  Point intersect(Point c, Point outside) =>
      _intersectRect(c, width, height, outside);

  @override
  Point labelCenter(Point c) => c;
}

class _CylinderShape implements _Shape {
  _CylinderShape(this.width, this.height, this.ry);

  @override
  final double width;
  @override
  final double height;
  final double ry;

  static const double _kappa = 0.5522847498;

  @override
  List<SceneNode> build(Point c, _NodeStyle style) {
    final rx = width / 2;
    final top = c.y - height / 2;
    final bottom = c.y + height / 2;
    final left = c.x - rx;
    final right = c.x + rx;
    final k = _kappa;
    final topMid = top + ry;
    final bottomMid = bottom - ry;
    final cmds = <PathCommand>[
      MoveTo(Point(left, topMid)),
      // Lower half of the top ellipse.
      CubicTo(
        Point(left, topMid + k * ry),
        Point(c.x - k * rx, top + 2 * ry),
        Point(c.x, top + 2 * ry),
      ),
      CubicTo(
        Point(c.x + k * rx, top + 2 * ry),
        Point(right, topMid + k * ry),
        Point(right, topMid),
      ),
      // Upper half of the top ellipse (back to start).
      CubicTo(
        Point(right, topMid - k * ry),
        Point(c.x + k * rx, top),
        Point(c.x, top),
      ),
      CubicTo(
        Point(c.x - k * rx, top),
        Point(left, topMid - k * ry),
        Point(left, topMid),
      ),
      // Left wall.
      LineTo(Point(left, bottomMid)),
      // Bottom bulge.
      CubicTo(
        Point(left, bottomMid + k * ry),
        Point(c.x - k * rx, bottom),
        Point(c.x, bottom),
      ),
      CubicTo(
        Point(c.x + k * rx, bottom),
        Point(right, bottomMid + k * ry),
        Point(right, bottomMid),
      ),
      // Right wall.
      LineTo(Point(right, topMid)),
    ];
    return [
      SceneShape(
        geometry: PathGeometry(cmds),
        fill: Fill(style.fill),
        stroke: style.sceneStroke,
        shadow: style.shadow,
      ),
    ];
  }

  @override
  Point intersect(Point c, Point outside) {
    // cylinder.ts: rect intersection, with the y adjusted onto the
    // elliptical cap when the hit is on the top/bottom edge.
    final pos = _intersectRect(c, width, height, outside);
    final rx = width / 2;
    final x = pos.x - c.x;
    if (rx != 0 &&
        (x.abs() < width / 2 ||
            (x.abs() == width / 2 && (pos.y - c.y).abs() > height / 2 - ry))) {
      var y = ry * ry * (1 - (x * x) / (rx * rx));
      if (y > 0) y = math.sqrt(y);
      y = ry - y;
      if (outside.y - c.y > 0) y = -y;
      return Point(pos.x, pos.y + y);
    }
    return pos;
  }

  @override
  Point labelCenter(Point c) => Point(c.x, c.y + ry / 2);
}

class _CircleShape implements _Shape {
  _CircleShape(this.radius);

  final double radius;

  @override
  double get width => radius * 2;
  @override
  double get height => radius * 2;

  @override
  List<SceneNode> build(Point c, _NodeStyle style) => [
    SceneShape(
      geometry: CircleGeometry(c, radius),
      fill: Fill(style.fill),
      stroke: style.sceneStroke,
      shadow: style.shadow,
    ),
  ];

  @override
  Point intersect(Point c, Point outside) =>
      _intersectEllipse(c, radius, radius, outside);

  @override
  Point labelCenter(Point c) => c;
}

class _DoubleCircleShape implements _Shape {
  _DoubleCircleShape(this.outerRadius, this.gap);

  final double outerRadius;
  final double gap;

  @override
  double get width => outerRadius * 2;
  @override
  double get height => outerRadius * 2;

  @override
  List<SceneNode> build(Point c, _NodeStyle style) => [
    SceneShape(
      geometry: CircleGeometry(c, outerRadius),
      fill: Fill(style.fill),
      stroke: style.sceneStroke,
      shadow: style.shadow,
    ),
    SceneShape(
      geometry: CircleGeometry(c, outerRadius - gap),
      fill: Fill(style.fill),
      stroke: style.sceneStroke,
      shadow: style.shadow,
    ),
  ];

  @override
  Point intersect(Point c, Point outside) =>
      _intersectEllipse(c, outerRadius, outerRadius, outside);

  @override
  Point labelCenter(Point c) => c;
}

class _EllipseShape implements _Shape {
  _EllipseShape(this.rx, this.ry);

  final double rx;
  final double ry;

  @override
  double get width => rx * 2;
  @override
  double get height => ry * 2;

  @override
  List<SceneNode> build(Point c, _NodeStyle style) => [
    SceneShape(
      geometry: EllipseGeometry(c, rx, ry),
      fill: Fill(style.fill),
      stroke: style.sceneStroke,
      shadow: style.shadow,
    ),
  ];

  @override
  Point intersect(Point c, Point outside) =>
      _intersectEllipse(c, rx, ry, outside);

  @override
  Point labelCenter(Point c) => c;
}

class _PolygonShape implements _Shape {
  _PolygonShape(this.width, this.height, this.points);

  @override
  final double width;
  @override
  final double height;

  /// Points relative to the shape center, y-down, clockwise.
  final List<Point> points;

  @override
  List<SceneNode> build(Point c, _NodeStyle style) => [
    SceneShape(
      geometry: PolygonGeometry([for (final p in points) p + c]),
      fill: Fill(style.fill),
      stroke: style.sceneStroke,
      shadow: style.shadow,
    ),
  ];

  @override
  Point intersect(Point c, Point outside) =>
      _intersectPolygon(c, points, outside);

  @override
  Point labelCenter(Point c) => c;
}

/// A rectangle plus extra decoration line segments (relative to center).
/// Used for lined/divided/window-pane v11 shapes.
class _DecoratedRectShape implements _Shape {
  _DecoratedRectShape(this.width, this.height, this.lines);

  @override
  final double width;
  @override
  final double height;

  /// Each entry is a [start, end] pair relative to the shape center.
  final List<List<Point>> lines;

  @override
  List<SceneNode> build(Point c, _NodeStyle style) => [
    SceneShape(
      geometry: RectGeometry(Rect.fromCenter(c, width, height)),
      fill: Fill(style.fill),
      stroke: style.sceneStroke,
      shadow: style.shadow,
    ),
    for (final seg in lines)
      SceneShape(
        geometry: PathGeometry([MoveTo(seg[0] + c), LineTo(seg[1] + c)]),
        stroke: style.sceneStroke,
      ),
  ];

  @override
  Point intersect(Point c, Point outside) =>
      _intersectRect(c, width, height, outside);

  @override
  Point labelCenter(Point c) => c;
}

/// A rectangle with a wavy bottom edge (v11 `document`).
class _DocumentShape implements _Shape {
  _DocumentShape(this.width, this.height, {this.amplitude, this.labelOffset});

  @override
  final double width;
  @override
  final double height;

  /// Sine amplitude of the bottom edge in the `neo` look
  /// (waveEdgedRectangle.ts, 0.8 cycles); null draws the classic curve.
  final double? amplitude;

  /// Vertical label offset from the centre, with [amplitude].
  final double? labelOffset;

  @override
  List<SceneNode> build(Point c, _NodeStyle style) {
    final l = c.x - width / 2, r = c.x + width / 2;
    final t = c.y - height / 2, b = c.y + height / 2;
    if (amplitude case final a?) {
      // The wave runs around a base line `a` above the bottom, from the
      // right corner back to the left one.
      final base = b - a;
      const steps = 50;
      final frequency = 2 * math.pi * 0.8 / width;
      final wave = [
        for (var i = steps; i >= 0; i--)
          Point(
            l + width * i / steps,
            base + a * math.sin(frequency * width * i / steps),
          ),
      ];
      return [
        SceneShape(
          geometry: PathGeometry([
            MoveTo(Point(l, t)),
            LineTo(Point(r, t)),
            for (final point in wave) LineTo(point),
            const ClosePath(),
          ]),
          fill: Fill(style.fill),
          stroke: style.sceneStroke,
          shadow: style.shadow,
        ),
      ];
    }
    final wave = height * 0.12;
    return [
      SceneShape(
        geometry: PathGeometry([
          MoveTo(Point(l, t)),
          LineTo(Point(r, t)),
          LineTo(Point(r, b - wave)),
          CubicTo(
            Point(r - width / 4, b - wave * 2.5),
            Point(l + width / 4, b + wave),
            Point(l, b - wave),
          ),
          const ClosePath(),
        ]),
        fill: Fill(style.fill),
        stroke: style.sceneStroke,
        shadow: style.shadow,
      ),
    ];
  }

  @override
  Point intersect(Point c, Point outside) =>
      _intersectRect(c, width, height, outside);

  @override
  Point labelCenter(Point c) => labelOffset == null
      ? Point(c.x, c.y - height * 0.05)
      : Point(c.x, c.y + labelOffset!);
}

/// A circle with an inscribed X (v11 `crossed-circle` / `summary`).
class _CrossedCircleShape implements _Shape {
  _CrossedCircleShape(this.radius);

  final double radius;
  @override
  double get width => radius * 2;
  @override
  double get height => radius * 2;

  @override
  List<SceneNode> build(Point c, _NodeStyle style) {
    final d = radius * 0.7071;
    return [
      SceneShape(
        geometry: CircleGeometry(c, radius),
        fill: Fill(style.fill),
        stroke: style.sceneStroke,
        shadow: style.shadow,
      ),
      SceneShape(
        geometry: PathGeometry([
          MoveTo(Point(c.x - d, c.y - d)),
          LineTo(Point(c.x + d, c.y + d)),
          MoveTo(Point(c.x + d, c.y - d)),
          LineTo(Point(c.x - d, c.y + d)),
        ]),
        stroke: style.sceneStroke,
      ),
    ];
  }

  @override
  Point intersect(Point c, Point outside) =>
      _intersectEllipse(c, radius, radius, outside);

  @override
  Point labelCenter(Point c) => c;
}

/// A thin filled bar (v11 `fork` / `join`).
class _ForkJoinShape implements _Shape {
  _ForkJoinShape(this.width, this.height);

  @override
  final double width;
  @override
  final double height;

  @override
  List<SceneNode> build(Point c, _NodeStyle style) => [
    SceneShape(
      geometry: RectGeometry(Rect.fromCenter(c, width, height)),
      fill: Fill(style.stroke), // filled bar
      stroke: style.sceneStroke,
    ),
  ];

  @override
  Point intersect(Point c, Point outside) =>
      _intersectRect(c, width, height, outside);

  @override
  Point labelCenter(Point c) => c;
}

/// Label only — no border or fill (v11 `text`).
class _TextShape implements _Shape {
  _TextShape(this.width, this.height);

  @override
  final double width;
  @override
  final double height;

  @override
  List<SceneNode> build(Point c, _NodeStyle style) => const [];

  @override
  Point intersect(Point c, Point outside) =>
      _intersectRect(c, width, height, outside);

  @override
  Point labelCenter(Point c) => c;
}

// --- Intersections (ports of rendering-elements/intersect/*) ----------------

Point _intersectRect(Point c, double width, double height, Point point) {
  final dx = point.x - c.x;
  final dy = point.y - c.y;
  var w = width / 2;
  var h = height / 2;
  if (dx == 0 && dy == 0) return c;
  double sx, sy;
  if (dy.abs() * w > dx.abs() * h) {
    if (dy < 0) h = -h;
    sx = dy == 0 ? 0 : h * dx / dy;
    sy = h;
  } else {
    if (dx < 0) w = -w;
    sx = w;
    sy = dx == 0 ? 0 : w * dy / dx;
  }
  return Point(c.x + sx, c.y + sy);
}

Point _intersectEllipse(Point c, double rx, double ry, Point point) {
  final px = c.x - point.x;
  final py = c.y - point.y;
  final det = math.sqrt(rx * rx * py * py + ry * ry * px * px);
  if (det == 0) return Point(c.x + rx, c.y);
  var dx = (rx * ry * px / det).abs();
  if (point.x < c.x) dx = -dx;
  var dy = (rx * ry * py / det).abs();
  if (point.y < c.y) dy = -dy;
  return Point(c.x + dx, c.y + dy);
}

Point _intersectPolygon(
  Point c,
  List<Point> relativePoints,
  Point point, {
  Point? rayFrom,
}) {
  // Polygon vertices are centred at `c`; the clip ray runs from `rayFrom` (the
  // node centre by default, or a perpendicular probe) to `point`.
  final origin = rayFrom ?? c;
  final intersections = <Point>[];
  for (var i = 0; i < relativePoints.length; i++) {
    final p1 = relativePoints[i] + c;
    final p2 = relativePoints[(i + 1) % relativePoints.length] + c;
    final hit = _intersectLine(origin, point, p1, p2);
    if (hit != null) intersections.add(hit);
  }
  if (intersections.isEmpty) return c;
  intersections.sort(
    (a, b) => a.distanceTo(point).compareTo(b.distanceTo(point)),
  );
  return intersections.first;
}

/// Graphics Gems II line-line intersection, ported from intersect-line.js.
Point? _intersectLine(Point p1, Point p2, Point q1, Point q2) {
  final a1 = p2.y - p1.y;
  final b1 = p1.x - p2.x;
  final c1 = p2.x * p1.y - p1.x * p2.y;

  final r3 = a1 * q1.x + b1 * q1.y + c1;
  final r4 = a1 * q2.x + b1 * q2.y + c1;
  if (r3 != 0 && r4 != 0 && r3 * r4 > 0) return null;

  final a2 = q2.y - q1.y;
  final b2 = q1.x - q2.x;
  final c2 = q2.x * q1.y - q1.x * q2.y;

  final r1 = a2 * p1.x + b2 * p1.y + c2;
  final r2 = a2 * p2.x + b2 * p2.y + c2;
  if (r1 != 0 && r2 != 0 && r1 * r2 > 0) return null;

  final denom = a1 * b2 - a2 * b1;
  if (denom == 0) return null;

  return Point((b1 * c2 - b2 * c1) / denom, (a2 * c1 - a1 * c2) / denom);
}

// --- Edge path helpers -------------------------------------------------------

Point _direction(Point from, Point to) {
  final d = to - from;
  final len = math.sqrt(d.x * d.x + d.y * d.y);
  if (len == 0) return const Point(0, 1);
  return Point(d.x / len, d.y / len);
}

double _markerShorten(ArrowHead head) => switch (head) {
  // pointEnd marker: viewBox 0 0 10 10 scaled into an 8x8 box, so the
  // triangle spans 8px; pull the path back by its length.
  ArrowHead.point => 8,
  ArrowHead.circle => 10,
  ArrowHead.cross => 9,
  ArrowHead.none => 0,
};

/// Path shortening at an arrow end in the `neo` look (upstream
/// `markerOffsets` in `utils/lineWithOffset.ts`).
double _neoMarkerOffset(ArrowHead head) => head == ArrowHead.point ? 4 : 0;

/// Length of the stroke left out under an arrow end in the `neo` look
/// (upstream `markerOffsets2`, written as the inline `stroke-dasharray`
/// `0 S (len - S - E) E`), so the line stops under the arrowhead.
double _neoMarkerGap(ArrowHead head) => switch (head) {
  ArrowHead.point => 4,
  ArrowHead.circle || ArrowHead.cross => 12.5,
  ArrowHead.none => 0,
};

/// The `neo` look's `-margin` markers (`edgeMarker.ts`, `markers.js`), all
/// `userSpaceOnUse`. [end] is the path end the marker's ref point sits on
/// and [dir] the unit tangent pointing out of the path there.
List<SceneNode> _neoMarker(
  ArrowHead head,
  Point end,
  Point dir,
  Color color, {
  required bool atStart,
}) {
  final perp = Point(-dir.y, dir.x);
  switch (head) {
    case ArrowHead.point:
      // viewBox 0 0 11.5 14 in a 10.5 x 14 box (scale 10.5 / 11.5): 10.5 px
      // long, 12.78 px wide. The end marker's tip is on the path end
      // (refX 11.5); the start marker's tip is 1 unit past it (refX 1).
      const scale = 10.5 / 11.5;
      final tip = atStart ? end + dir * scale : end;
      final base = tip - dir * 10.5;
      return [
        SceneShape(
          geometry: PolygonGeometry([
            tip,
            base + perp * (7 * scale),
            base - perp * (7 * scale),
          ]),
          fill: Fill(color),
        ),
      ];
    case ArrowHead.circle:
      // viewBox 0 0 10 10 in a 14 x 14 box (scale 1.4), r 5: centre at
      // (refX - 5) units inside the path (end refX 12.25, start refX -2).
      final inset = (atStart ? 7.0 : 7.25) * 1.4;
      return [
        SceneShape(
          geometry: CircleGeometry(end - dir * inset, 7),
          fill: Fill(color),
        ),
      ];
    case ArrowHead.cross:
      // viewBox 0 0 15 15 in a 12 x 12 box (scale 0.8), arms 1..14, stroke
      // 2.5 units: centre at 10.2 (end refX 17.7) or 11 (start refX -3.5)
      // units inside the path.
      final center = end - dir * ((atStart ? 11.0 : 10.2) * 0.8);
      const arm = 6.5 * 0.8;
      final d1 = dir * arm + perp * arm;
      final d2 = dir * arm - perp * arm;
      return [
        SceneShape(
          geometry: PathGeometry([
            MoveTo(center - d1),
            LineTo(center + d1),
            MoveTo(center - d2),
            LineTo(center + d2),
          ]),
          stroke: Stroke(color: color, width: 2.5 * 0.8),
        ),
      ];
    case ArrowHead.none:
      return const [];
  }
}

/// [pts] without the first [start] and the last [end] px of its length.
/// Only the end points move, so the point count stays (line hops index the
/// segments); a cut never passes the neighbouring point.
List<Point> _trimPolyline(
  List<Point> pts, {
  required double start,
  required double end,
}) {
  if (pts.length < 2 || (start == 0 && end == 0)) return pts;
  final out = List.of(pts);
  Point cut(Point from, Point towards, double by) {
    final length = from.distanceTo(towards);
    if (length == 0) return from;
    final t = math.min(by, length * 0.9) / length;
    return Point(
      from.x + (towards.x - from.x) * t,
      from.y + (towards.y - from.y) * t,
    );
  }

  if (end > 0) {
    out[out.length - 1] = cut(out.last, out[out.length - 2], end);
  }
  if (start > 0) out[0] = cut(out.first, out[1], start);
  return out;
}

/// Marker geometry. [tip] is on the shape boundary, [dir] is the unit
/// tangent of the path pointing towards the tip.
List<SceneNode> _marker(ArrowHead head, Point tip, Point dir, Color color) {
  final perp = Point(-dir.y, dir.x);
  switch (head) {
    case ArrowHead.point:
      // pointEnd marker `M 0 0 L 10 5 L 0 10 z` in a 0 0 10 10 viewBox mapped
      // to an 8x8 marker (markerUnits userSpaceOnUse — does NOT scale with
      // stroke width): 8px long, half-height 4px, refX 5 puts the tip ~4px
      // past the line endpoint.
      final base = tip - dir * 8;
      return [
        SceneShape(
          geometry: PolygonGeometry([tip, base + perp * 4, base - perp * 4]),
          fill: Fill(color),
        ),
      ];
    case ArrowHead.circle:
      return [
        SceneShape(
          geometry: CircleGeometry(tip - dir * 5, 5),
          fill: Fill(color),
        ),
      ];
    case ArrowHead.cross:
      final center = tip - dir * 5;
      const arm = 4.5;
      final d1 = (dir + perp) * (arm / math.sqrt2);
      final d2 = (dir - perp) * (arm / math.sqrt2);
      return [
        SceneShape(
          geometry: PathGeometry([
            MoveTo(center - d1),
            LineTo(center + d1),
            MoveTo(center - d2),
            LineTo(center + d2),
          ]),
          stroke: Stroke(color: color, width: 2),
        ),
      ];
    case ArrowHead.none:
      return const [];
  }
}

List<SceneNode> _withPaintRole(
  Iterable<SceneNode> nodes,
  ScenePaintRole role,
) => [for (final node in nodes) _withNodePaintRole(node, role)];

SceneNode _withNodePaintRole(SceneNode node, ScenePaintRole role) =>
    switch (node) {
      SceneGroup(
        :final id,
        role: final groupRole,
        :final semanticLabel,
        :final link,
        :final tooltip,
        :final edge,
        :final children,
      ) =>
        SceneGroup(
          id: id,
          role: groupRole,
          semanticLabel: semanticLabel,
          link: link,
          tooltip: tooltip,
          edge: edge,
          children: [
            for (final child in children) _withNodePaintRole(child, role),
          ],
        ),
      SceneShape() => node.copyWith(paintRole: role),
      SceneText() => node.copyWith(paintRole: role),
    };

/// Dispatches to the d3 curve named by `linkStyle … interpolate` (basis is
/// the default). Interpolating families (natural/cardinal/catmullRom/
/// monotone/bump) are approximated by a Catmull-Rom spline through the points.
List<PathCommand> _edgeCurve(List<Point> pts, String? interpolate) {
  switch (interpolate) {
    case 'linear':
      return [
        MoveTo(pts.first),
        for (var i = 1; i < pts.length; i++) LineTo(pts[i]),
      ];
    case 'step':
    case 'stepAfter':
      return _curveStep(pts, after: true);
    case 'stepBefore':
      return _curveStep(pts, after: false);
    case 'natural':
    case 'cardinal':
    case 'catmullRom':
    case 'monotoneX':
    case 'monotoneY':
    case 'bumpX':
    case 'bumpY':
      return _curveCatmullRom(pts);
    default:
      return _curveBasis(pts);
  }
}

/// d3-shape curveStep: orthogonal segments stepping at each point.
List<PathCommand> _curveStep(List<Point> pts, {required bool after}) {
  if (pts.length < 2) return [MoveTo(pts.first)];
  final cmds = <PathCommand>[MoveTo(pts.first)];
  for (var i = 1; i < pts.length; i++) {
    final a = pts[i - 1], b = pts[i];
    if (after) {
      cmds
        ..add(LineTo(Point(b.x, a.y)))
        ..add(LineTo(b));
    } else {
      cmds
        ..add(LineTo(Point(a.x, b.y)))
        ..add(LineTo(b));
    }
  }
  return cmds;
}

/// Catmull-Rom spline passing through every point (tension 0).
List<PathCommand> _curveCatmullRom(List<Point> pts) {
  if (pts.length < 3) {
    return [
      MoveTo(pts.first),
      for (var i = 1; i < pts.length; i++) LineTo(pts[i]),
    ];
  }
  final cmds = <PathCommand>[MoveTo(pts.first)];
  for (var i = 0; i < pts.length - 1; i++) {
    final p0 = pts[i == 0 ? 0 : i - 1];
    final p1 = pts[i];
    final p2 = pts[i + 1];
    final p3 = pts[i + 2 < pts.length ? i + 2 : pts.length - 1];
    cmds.add(
      CubicTo(
        Point(p1.x + (p2.x - p0.x) / 6, p1.y + (p2.y - p0.y) / 6),
        Point(p2.x - (p3.x - p1.x) / 6, p2.y - (p3.y - p1.y) / 6),
        p2,
      ),
    );
  }
  return cmds;
}

/// d3-shape curveBasis: cubic uniform B-spline with interpolated endpoints.
List<PathCommand> _curveBasis(List<Point> pts) {
  if (pts.isEmpty) return const [];
  if (pts.length == 1) return [MoveTo(pts.first)];
  if (pts.length == 2) return [MoveTo(pts[0]), LineTo(pts[1])];
  final cmds = <PathCommand>[MoveTo(pts[0])];
  cmds.add(
    LineTo(Point((5 * pts[0].x + pts[1].x) / 6, (5 * pts[0].y + pts[1].y) / 6)),
  );
  for (var i = 2; i < pts.length; i++) {
    cmds.add(_basisSegment(pts[i - 2], pts[i - 1], pts[i]));
  }
  final n = pts.length;
  cmds.add(_basisSegment(pts[n - 2], pts[n - 1], pts[n - 1]));
  // d3-shape repeats the final point twice when closing an open basis line.
  // With all three control points equal the resulting cubic degenerates to the
  // chord (both handles land on the endpoint), so emit that segment directly.
  cmds.add(LineTo(pts[n - 1]));
  return cmds;
}

List<Point> _softenBasisStart(List<Point> points) {
  if (points.length < 3) return points;

  final start = points.first;
  final end = points.last;
  final axis = end - start;
  final axisLengthSquared = axis.x * axis.x + axis.y * axis.y;
  if (axisLengthSquared == 0) return points;

  final firstStep = points[1] - start;
  final progress =
      (firstStep.x * axis.x + firstStep.y * axis.y) / axisLengthSquared;
  const minimumProgress = 0.02;
  if (progress >= minimumProgress) return points;

  final softened = List<Point>.from(points);
  softened[1] = points[1] + axis * (minimumProgress - progress);
  return softened;
}

CubicTo _basisSegment(Point p0, Point p1, Point p) => CubicTo(
  Point((2 * p0.x + p1.x) / 3, (2 * p0.y + p1.y) / 3),
  Point((p0.x + 2 * p1.x) / 3, (p0.y + 2 * p1.y) / 3),
  Point((p0.x + 4 * p1.x + p.x) / 6, (p0.y + 4 * p1.y + p.y) / 6),
);

/// Returns the 50% arc-length point of the final emitted path.
///
/// Curves are flattened with deterministic, platform-neutral sampling. The
/// sample count follows the control-polygon length, bounded to keep layout
/// cost predictable for large diagrams.
({Point point, Point tangent}) _pathArcMidpoint(PathGeometry path) {
  final segments = <(Point, Point)>[];
  Point? current;
  Point? subpathStart;

  void addSegment(Point end) {
    final start = current;
    if (start != null && start != end) segments.add((start, end));
    current = end;
  }

  for (final command in path.commands) {
    switch (command) {
      case MoveTo(:final p):
        current = p;
        subpathStart = p;
      case LineTo(:final p):
        addSegment(p);
      case QuadTo(:final c, :final p):
        final start = current;
        if (start == null) {
          current = p;
          continue;
        }
        final steps = _curveSampleCount([start, c, p]);
        for (var i = 1; i <= steps; i++) {
          final t = i / steps;
          final u = 1 - t;
          addSegment(
            Point(
              u * u * start.x + 2 * u * t * c.x + t * t * p.x,
              u * u * start.y + 2 * u * t * c.y + t * t * p.y,
            ),
          );
        }
      case CubicTo(:final c1, :final c2, :final p):
        final start = current;
        if (start == null) {
          current = p;
          continue;
        }
        final steps = _curveSampleCount([start, c1, c2, p]);
        for (var i = 1; i <= steps; i++) {
          final t = i / steps;
          final u = 1 - t;
          addSegment(
            Point(
              u * u * u * start.x +
                  3 * u * u * t * c1.x +
                  3 * u * t * t * c2.x +
                  t * t * t * p.x,
              u * u * u * start.y +
                  3 * u * u * t * c1.y +
                  3 * u * t * t * c2.y +
                  t * t * t * p.y,
            ),
          );
        }
      case ClosePath():
        final start = subpathStart;
        if (start != null) addSegment(start);
    }
  }

  if (segments.isEmpty) {
    return (point: current ?? Point.zero, tangent: const Point(1, 0));
  }
  final lengths = <double>[];
  var total = 0.0;
  for (final segment in segments) {
    final length = _distance(segment.$1, segment.$2);
    lengths.add(length);
    total += length;
  }
  if (total == 0) {
    return (point: segments.first.$1, tangent: const Point(1, 0));
  }

  final target = total / 2;
  var walked = 0.0;
  for (var i = 0; i < segments.length; i++) {
    final length = lengths[i];
    if (walked + length >= target) {
      final segment = segments[i];
      final t = (target - walked) / length;
      return (
        point: Point(
          segment.$1.x + (segment.$2.x - segment.$1.x) * t,
          segment.$1.y + (segment.$2.y - segment.$1.y) * t,
        ),
        tangent: _direction(segment.$1, segment.$2),
      );
    }
    walked += length;
  }
  return (
    point: segments.last.$2,
    tangent: _direction(segments.last.$1, segments.last.$2),
  );
}

Point _nudgeEdgeLabel(
  Point anchor,
  Point tangent,
  Size labelSize,
  List<Rect> obstacles,
) {
  const padding = 4.0;
  Rect labelRect(Point center) => Rect.fromCenter(
    center,
    labelSize.width + padding * 2,
    labelSize.height + padding * 2,
  );
  bool isClear(Point center) {
    final rect = labelRect(center);
    return obstacles.every((obstacle) => !_rectsOverlap(rect, obstacle));
  }

  if (isClear(anchor)) return anchor;
  final normal = Point(-tangent.y, tangent.x);
  // Keep collision handling local to the arc midpoint. This prevents a return
  // to Dagre's distant reserved label coordinate on long skip edges.
  for (var distance = 8.0; distance <= 96; distance += 8) {
    final positive = anchor + normal * distance;
    if (isClear(positive)) return positive;
    final negative = anchor - normal * distance;
    if (isClear(negative)) return negative;
  }
  return anchor;
}

bool _rectsOverlap(Rect a, Rect b) =>
    a.left < b.right &&
    b.left < a.right &&
    a.top < b.bottom &&
    b.top < a.bottom;

int _curveSampleCount(List<Point> controlPolygon) {
  var length = 0.0;
  for (var i = 1; i < controlPolygon.length; i++) {
    length += _distance(controlPolygon[i - 1], controlPolygon[i]);
  }
  return (length / 8).ceil().clamp(8, 64);
}

double _distance(Point a, Point b) {
  final dx = b.x - a.x;
  final dy = b.y - a.y;
  return math.sqrt(dx * dx + dy * dy);
}
