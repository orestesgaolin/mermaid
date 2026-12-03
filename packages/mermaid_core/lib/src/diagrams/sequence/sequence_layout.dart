/// Sequence diagram layout: bespoke column-per-participant positioning,
/// ported (simplified) from upstream sequenceRenderer.ts / svgDraw.ts.
library;

import 'dart:math' as math;

import '../../color.dart';
import '../../config_values.dart';
import '../../directives.dart';
import '../../geometry.dart';
import '../../ir/scene.dart';
import '../../ir/scene_utils.dart';
import '../../text/text_measurer.dart';
import '../../text/text_style.dart';
import '../../theme/neo.dart';
import '../../theme/theme.dart';
import 'sequence_model.dart';

// Hoisted so each pattern compiles once instead of on every call.
final _leadingNumber = RegExp(r'^\s*(\d+(?:\.\d+)?)');
final _whitespaceRun = RegExp(r'\s+');

// mermaid.js 12 `neo` sequence constants (`sequence/actorBands.ts`,
// `svgDraw.js`, `sequenceRenderer.ts`).
const _neoFontSize = 16.0;

/// Height of the band that holds an actor glyph (the stick figure) above
/// its label (`GLYPH_BAND_HEIGHT`).
const _neoGlyphBand = 44.0;

/// `GLYPH_LABEL_GAP` + `LABEL_LIFELINE_GAP`.
const _neoLabelGaps = 12.0;

/// One line of 16px Recursive measures 18px in `calculateTextDimensions`.
const _neoBandLineHeight = 18 / 16;
const _neoActorRadius = 6.0;

/// Message line ends pulled back toward the sender.
const _neoMessageTrim = 3.0;

/// Loop label tab height (`labelBoxHeight + 15`).
const _neoLabelTabExtra = 15.0;

/// Extra viewBox height below the bottom actors.
const _neoBottomExtra = 30.0;

/// Layout values resolved from `config.sequence`.
class SequenceConfig {
  const SequenceConfig({
    this.activationWidth = 10,
    this.diagramMarginX = 50,
    this.diagramMarginY = 10,
    this.actorMargin = 50,
    this.actorWidth = 150,
    this.actorHeight = 65,
    this.boxMargin = 10,
    this.boxTextMargin = 5,
    this.noteMargin = 10,
    this.messageMargin = 35,
    this.messageAlign = 'center',
    this.noteAlign = 'center',
    this.mirrorActors = true,
    this.showSequenceNumbers = false,
    this.wrap = false,
    this.wrapPadding = 10,
    this.hideUnusedParticipants = false,
    this.bottomMarginAdj = 1,
    this.labelBoxWidth = 50,
    this.labelBoxHeight = 20,
    this.actorFontSize,
    this.actorFontFamily,
    this.actorFontWeight,
    this.noteFontSize,
    this.noteFontFamily,
    this.noteFontWeight,
    this.messageFontSize,
    this.messageFontFamily,
    this.messageFontWeight,
    this.rightAngles = false,
  });

  final double activationWidth;
  final double diagramMarginX;
  final double diagramMarginY;
  final double actorMargin;
  final double actorWidth;
  final double actorHeight;
  final double boxMargin;
  final double boxTextMargin;
  final double noteMargin;
  final double messageMargin;
  final String messageAlign;
  final String noteAlign;
  final bool mirrorActors;
  final bool showSequenceNumbers;
  final bool wrap;
  final double wrapPadding;
  final bool hideUnusedParticipants;
  final double bottomMarginAdj;
  final double labelBoxWidth;
  final double labelBoxHeight;
  final double? actorFontSize;
  final String? actorFontFamily;
  final int? actorFontWeight;
  final double? noteFontSize;
  final String? noteFontFamily;
  final int? noteFontWeight;
  final double? messageFontSize;
  final String? messageFontFamily;
  final int? messageFontWeight;
  final bool rightAngles;

  factory SequenceConfig.fromSource(String source) {
    final values = resolveDiagramConfig(source, 'sequence');
    return SequenceConfig(
      activationWidth: nonNegativeDouble(values, 'activationWidth', 10),
      diagramMarginX: nonNegativeDouble(values, 'diagramMarginX', 50),
      diagramMarginY: nonNegativeDouble(values, 'diagramMarginY', 10),
      actorMargin: nonNegativeDouble(values, 'actorMargin', 50),
      actorWidth: positiveDouble(values, 'width', 150),
      actorHeight: positiveDouble(values, 'height', 65),
      boxMargin: nonNegativeDouble(values, 'boxMargin', 10),
      boxTextMargin: nonNegativeDouble(values, 'boxTextMargin', 5),
      noteMargin: nonNegativeDouble(values, 'noteMargin', 10),
      messageMargin: nonNegativeDouble(values, 'messageMargin', 35),
      messageAlign: enumValue(values, 'messageAlign', const {
        'left',
        'center',
        'right',
      }, 'center'),
      noteAlign: enumValue(values, 'noteAlign', const {
        'left',
        'center',
        'right',
      }, 'center'),
      mirrorActors: boolValue(values, 'mirrorActors', true),
      showSequenceNumbers: boolValue(values, 'showSequenceNumbers', false),
      wrap: boolValue(values, 'wrap', false),
      wrapPadding: nonNegativeDouble(values, 'wrapPadding', 10),
      hideUnusedParticipants: boolValue(
        values,
        'hideUnusedParticipants',
        false,
      ),
      bottomMarginAdj: nonNegativeDouble(values, 'bottomMarginAdj', 1),
      labelBoxWidth: positiveDouble(values, 'labelBoxWidth', 50),
      labelBoxHeight: positiveDouble(values, 'labelBoxHeight', 20),
      actorFontSize: _fontSizeValue(values['actorFontSize']),
      actorFontFamily: values['actorFontFamily'] is String
          ? values['actorFontFamily'] as String
          : null,
      actorFontWeight: _fontWeightValue(values['actorFontWeight']),
      noteFontSize: _fontSizeValue(values['noteFontSize']),
      noteFontFamily: values['noteFontFamily'] is String
          ? values['noteFontFamily'] as String
          : null,
      noteFontWeight: _fontWeightValue(values['noteFontWeight']),
      messageFontSize: _fontSizeValue(values['messageFontSize']),
      messageFontFamily: values['messageFontFamily'] is String
          ? values['messageFontFamily'] as String
          : null,
      messageFontWeight: _fontWeightValue(values['messageFontWeight']),
      rightAngles: boolValue(values, 'rightAngles', false),
    );
  }
}

double? _fontSizeValue(Object? raw) {
  if (raw is num && raw > 0) return raw.toDouble();
  if (raw is String) {
    final match = _leadingNumber.firstMatch(raw);
    final value = match == null ? null : double.tryParse(match.group(1)!);
    if (value != null && value > 0) return value;
  }
  return null;
}

int? _fontWeightValue(Object? raw) {
  final value = raw is num ? raw.toInt() : int.tryParse('$raw');
  return value != null && value >= 100 && value <= 900 ? value : null;
}

RenderScene layoutSequence(
  SequenceDiagram diagram, {
  required TextMeasurer measurer,
  required MermaidTheme theme,
  SequenceConfig config = const SequenceConfig(),
}) {
  return _SequenceLayout(diagram, measurer, theme, config).run();
}

class _Column {
  _Column(this.participant, this.boxWidth, this.labelSize, this.slot);

  final SeqParticipant participant;
  final double boxWidth;
  final Size labelSize;

  /// Palette slot: the position of the participant among the drawn ones
  /// (upstream `actorKeys` index).
  final int slot;
  double x = 0; // lifeline center
}

class _OpenFrame {
  _OpenFrame(this.start, this.startY, this.sourceOrder);

  final SeqBlockStart start;
  final double startY;
  final int sourceOrder;
  final dividers = <(double, String)>[];
  double minX = double.infinity;
  double maxX = double.negativeInfinity;
  int depth = 0;

  void include(double x1, double x2) {
    minX = math.min(minX, math.min(x1, x2));
    maxX = math.max(maxX, math.max(x1, x2));
  }
}

class _ResolvedText {
  const _ResolvedText(this.text, this.size);

  final String text;
  final Size size;
}

class _SequenceLayout {
  _SequenceLayout(this.diagram, this.measurer, this.theme, this.config)
    : baseStyle = SceneTextStyle(
        fontFamily: theme.fontFamily,
        // mermaid.js 12 sets every sequence text to 16px inline, whatever the
        // root font size of the `redux-color` theme (14px) is.
        fontSize: theme.look == MermaidLook.neo ? _neoFontSize : theme.fontSize,
      );

  final SequenceDiagram diagram;
  final TextMeasurer measurer;
  final MermaidTheme theme;
  final SequenceConfig config;
  final SceneTextStyle baseStyle;

  SceneTextStyle get actorStyle => baseStyle.copyWith(
    fontFamily: config.actorFontFamily,
    fontSize: config.actorFontSize,
    fontWeight: config.actorFontWeight,
  );
  SceneTextStyle get noteStyle => baseStyle.copyWith(
    fontFamily: config.noteFontFamily,
    fontSize: config.noteFontSize,
    fontWeight: config.noteFontWeight,
  );
  SceneTextStyle get messageStyle => baseStyle.copyWith(
    fontFamily: config.messageFontFamily,
    fontSize: config.messageFontSize,
    fontWeight: config.messageFontWeight,
  );

  double get _diagramMarginX => config.diagramMarginX;
  double get _diagramMarginY => config.diagramMarginY;
  double get _actorMargin => config.actorMargin;
  double get _actorMinWidth => config.actorWidth;
  late double _actorHeight = config.actorHeight;

  /// The mermaid.js 12 `neo` look (`sequence/actorBands.ts`, `svgDraw.js`).
  bool get _neo => theme.look == MermaidLook.neo;
  double get _boxMargin => config.boxMargin;
  double get _boxTextMargin => config.boxTextMargin;
  double get _noteMargin => config.noteMargin;
  double get _messageMargin => config.messageMargin;
  double get _activationWidth => config.activationWidth;
  double get _wrapPadding => config.wrapPadding;
  double get _blockLabelHeight => config.labelBoxHeight;

  final columns = <String, _Column>{};
  final order = <String>[];

  // Output buckets in paint order.
  final participantBackgrounds = <SceneNode>[];
  final rectBackgrounds = <({int sourceOrder, SceneNode node})>[];
  final frames = <SceneNode>[]; // loop/alt/... frames (above bg, below rest)
  final frameLabels = <SceneNode>[]; // tabs + divider labels (top-most)
  final lifelines = <SceneNode>[];
  final activationNodes = <SceneNode>[];
  final eventNodes = <SceneNode>[];
  final actorNodes = <SceneNode>[];

  double y = 0;
  int _nextFrameSourceOrder = 0;

  RenderScene run() {
    _buildColumns();
    final topBoxBottom = _actorHeight;
    y = topBoxBottom;

    final openActivations = <String, List<double>>{};
    final activationRects = <(String, double, double, int)>[];
    final openFrames = <_OpenFrame>[];
    // `create`/`destroy`: top of a created participant's box, and the y where
    // a destroyed participant's lifeline ends.
    final createTop = <String, double>{};
    final destroyY = <String, double>{};
    // Upstream `sequenceRenderer.ts`: the index starts at 1 and every
    // message advances it, numbered or not, so `autonumber` switched on
    // mid-diagram continues the count. `autonumber N [S]` restarts at N.
    var sourceAutonumber = false;
    var autoValue = 1;
    var autoStep = 1;

    void includeInFrames(double x1, double x2) {
      for (final f in openFrames) {
        f.include(x1, x2);
      }
    }

    for (final event in diagram.events) {
      switch (event) {
        case SeqAutonumber():
          sourceAutonumber = event.on;
          // `msg.message.start || sequenceIndex`: 0 keeps the current value.
          if (event.start case final start? when start != 0) {
            autoValue = start;
          }
          // `autonumber N` sets the step to 1; a bare `autonumber` keeps it.
          final step = event.step ?? (event.start != null ? 1 : null);
          if (step != null && step != 0) autoStep = step;

        case SeqMessage():
          final showNumber = sourceAutonumber || config.showSequenceNumbers;
          final number = showNumber ? autoValue : null;
          autoValue += autoStep;
          if (event.from == event.to) {
            _selfMessage(event, number, includeInFrames);
          } else {
            _message(event, number, openActivations, includeInFrames);
          }

        case SeqActivation():
          final stack = openActivations.putIfAbsent(event.id, () => []);
          if (event.active) {
            stack.add(y);
          } else if (stack.isNotEmpty) {
            activationRects.add((
              event.id,
              stack.removeLast(),
              y,
              stack.length,
            ));
          }

        case SeqNote():
          _note(event, includeInFrames);

        case SeqBlockStart():
          y += _boxMargin;
          final frame = _OpenFrame(event, y, _nextFrameSourceOrder++)
            ..depth = openFrames.length;
          openFrames.add(frame);
          if (event.kind != SeqBlockKind.rect) {
            y +=
                _blockLabelHeight +
                (event.label.isEmpty
                    ? 0
                    : measurer.measure(event.label, baseStyle).height);
          }

        case SeqBlockDivider():
          y += _boxMargin;
          openFrames.last.dividers.add((y, event.label));
          y += _blockLabelHeight;

        case SeqBlockEnd():
          y += _boxMargin;
          final frame = openFrames.removeLast();
          _emitFrame(frame, y);
          y += _boxMargin;

        case SeqCreate():
          // The created participant's box sits at the current y; its lifeline
          // starts below the box.
          y += _boxMargin;
          createTop[event.id] = y;
          y += _actorHeight + _boxMargin;

        case SeqDestroy():
          destroyY[event.id] = y;
      }
    }

    // Close any activations left open at the bottom.
    openActivations.forEach((id, stack) {
      for (var i = 0; i < stack.length; i++) {
        activationRects.add((id, stack[i], y + _boxMargin, i));
      }
    });

    final bottomBoxTop = y + 2 * _boxMargin;

    for (final (id, startY, endY, depth) in activationRects) {
      // Keep the first activation centered on the lifeline. Nested
      // activations shift right by half a bar, matching message endpoint
      // calculations while keeping autonumber badges on the visible bar.
      final left =
          columns[id]!.x - _activationWidth / 2 + depth * _activationWidth / 2;
      activationNodes.add(
        SceneShape(
          geometry: RectGeometry(
            Rect.fromLTWH(left, startY, _activationWidth, endY - startY),
          ),
          fill: SceneFill(
            paletteBackground(theme, columns[id]!.slot) ??
                theme.activationBkgColor,
          ),
          stroke: SceneStroke(
            color:
                paletteBorder(theme, columns[id]!.slot) ??
                theme.activationBorderColor,
          ),
        ),
      );
    }

    // Participant grouping boxes, drawn behind the lifelines.
    for (final box in diagram.boxes) {
      final xs = [
        for (final m in box.members)
          if (columns[m] != null) columns[m]!,
      ];
      if (xs.isEmpty) continue;
      var left = double.infinity, right = -double.infinity;
      for (final c in xs) {
        left = math.min(left, c.x - c.boxWidth / 2);
        right = math.max(right, c.x + c.boxWidth / 2);
      }
      left -= _boxMargin;
      right += _boxMargin;
      final top = -_boxMargin - (box.label.isEmpty ? 0 : _blockLabelHeight);
      participantBackgrounds.add(
        SceneShape(
          geometry: RectGeometry(
            Rect.fromLTWH(
              left,
              top,
              right - left,
              bottomBoxTop - top + _boxMargin,
            ),
          ),
          fill: SceneFill(
            (box.color != null ? Color.tryParse(box.color!) : null) ??
                const Color(0x00000000),
          ),
        ),
      );
      if (box.label.isNotEmpty) {
        final size = measurer.measure(box.label, baseStyle);
        participantBackgrounds.add(
          SceneText(
            text: box.label,
            bounds: Rect.fromLTWH(
              (left + right) / 2 - size.width / 2,
              top + 2,
              size.width,
              size.height,
            ),
            style: baseStyle,
            color: theme.textColor,
          ),
        );
      }
    }

    for (final id in order) {
      final col = columns[id]!;
      final top = _lifelineStart(col.participant, createTop[id] ?? 0);
      final bottom = destroyY[id] ?? bottomBoxTop;
      lifelines.add(
        SceneShape(
          geometry: PathGeometry([
            MoveTo(Point(col.x, top)),
            LineTo(Point(col.x, bottom)),
          ]),
          // Under `neo` the unscoped CSS `line{stroke-width:2px}` wins.
          stroke: SceneStroke(
            color: theme.actorLineColor,
            width: _neo ? 2 : 0.5,
          ),
        ),
      );
      // Top box: at the create point for created participants, else the top.
      _actorBox(col, createTop[id] ?? 0);
      // mirrorActors: repeat at the bottom, unless the participant was
      // destroyed before the end.
      if (destroyY[id] == null && config.mirrorActors) {
        _actorBox(col, bottomBoxTop, isBottom: true);
      } else if (destroyY[id] != null) {
        // ✗ marker where the lifeline ends.
        final d = 6.0;
        final yy = destroyY[id]!;
        eventNodes.add(
          SceneShape(
            geometry: PathGeometry([
              MoveTo(Point(col.x - d, yy - d)),
              LineTo(Point(col.x + d, yy + d)),
              MoveTo(Point(col.x + d, yy - d)),
              LineTo(Point(col.x - d, yy + d)),
            ]),
            stroke: SceneStroke(color: theme.actorLineColor, width: 2),
          ),
        );
      }
    }

    final orderedRectBackgrounds = [...rectBackgrounds]
      ..sort((a, b) => a.sourceOrder.compareTo(b.sourceOrder));
    var nodes = <SceneNode>[
      ...participantBackgrounds,
      for (final background in orderedRectBackgrounds) background.node,
      ...frames,
      ...lifelines,
      ...activationNodes,
      ...actorNodes,
      ...eventNodes,
      ...frameLabels,
    ];
    var bounds =
        sceneBounds(nodes) ?? Rect.fromLTWH(0, 0, _actorMinWidth, _actorHeight);

    final title = diagram.title;
    if (title != null && title.isNotEmpty) {
      final style = baseStyle.copyWith(fontWeight: 700);
      final size = measurer.measure(title, style);
      final node = SceneText(
        text: title,
        bounds: Rect.fromLTWH(
          bounds.center.x - size.width / 2,
          bounds.top - size.height - 8,
          size.width,
          size.height,
        ),
        style: style,
        color: theme.titleColor,
      );
      nodes = [...nodes, node];
      bounds = bounds.union(node.bounds);
    }

    final dx = _diagramMarginX / 2 - bounds.left;
    final dy = _diagramMarginY - bounds.top;
    final bottomExtra = _neo && order.isNotEmpty ? _neoBottomExtra : 0.0;
    return RenderScene(
      size: Size(
        bounds.width + _diagramMarginX,
        bounds.height +
            2 * _diagramMarginY +
            config.bottomMarginAdj +
            bottomExtra,
      ),
      background: theme.background,
      nodes: [for (final n in nodes) translateSceneNode(n, dx, dy)],
    );
  }

  // --- columns ---------------------------------------------------------------

  void _buildColumns() {
    final used = <String>{};
    if (config.hideUnusedParticipants) {
      for (final event in diagram.events) {
        if (event case SeqMessage(:final from, :final to)) {
          used
            ..add(from)
            ..add(to);
        }
      }
    }
    for (final p in diagram.participants.values) {
      if (config.hideUnusedParticipants && !used.contains(p.id)) continue;
      final labelSize = measurer.measure(p.label, actorStyle, maxWidth: 200);
      final w = math.max(
        _actorMinWidth,
        labelSize.width + 2 * _boxTextMargin * 2,
      );
      columns[p.id] = _Column(p, w, labelSize, order.length);
      order.add(p.id);
    }
    if (order.isEmpty) {
      return;
    }
    if (_neo) {
      // Band model: glyph band, gaps and the label, at least `height`. Every
      // participant row takes the tallest one.
      for (final col in columns.values) {
        final label = measurer.measure(
          col.participant.label,
          actorStyle.copyWith(lineHeight: _neoBandLineHeight),
          maxWidth: 200,
        );
        _actorHeight = math.max(
          _actorHeight,
          _neoGlyphBand + _neoLabelGaps + label.height,
        );
      }
    }

    // Per-actor max "message width" exactly like upstream
    // getMaxMessageWidthPerActor: only messages/notes touching ADJACENT actors
    // contribute, and the width is attributed to the LEFT actor of the gap.
    // `maxMsgWidth[i]` holds the widest message held by actor order[i] toward
    // its next actor order[i+1] (gap index i). messageWidth = text + 2*wrapPad.
    final maxMsgWidth = List<double>.filled(math.max(0, order.length - 1), 0);
    void hold(int gapIndex, double width) {
      if (gapIndex < 0 || gapIndex >= maxMsgWidth.length) return;
      maxMsgWidth[gapIndex] = math.max(maxMsgWidth[gapIndex], width);
    }

    for (final event in diagram.events) {
      switch (event) {
        case SeqMessage(
          :final from,
          :final to,
          :final text,
          :final wrap,
          :final wrapSpecified,
        ):
          if (text.isEmpty) break;
          final resolved = _wraps(wrap, wrapSpecified)
              ? _resolveWrappedText(text, _actorMinWidth - 2 * _wrapPadding)
              : _ResolvedText(text, measurer.measure(text, baseStyle));
          final w = resolved.size.width + 2 * _wrapPadding;
          final ia = order.indexOf(from);
          final ib = order.indexOf(to);
          if (ia < 0 || ib < 0) break;
          if (from == to) {
            // Self message: half-width held on both adjacent sides.
            hold(ia, w / 2);
            hold(ia - 1, w / 2);
          } else if ((ia - ib).abs() == 1) {
            // Adjacent message: attribute to the left actor's gap.
            hold(math.min(ia, ib), w);
          }
        // Non-adjacent (spanning) messages do not widen columns upstream.
        case SeqNote(
          :final placement,
          :final target,
          :final target2,
          :final text,
          :final wrap,
          :final wrapSpecified,
        ):
          final resolved = _wraps(wrap, wrapSpecified)
              ? _resolveWrappedText(text, _actorMinWidth - 2 * _wrapPadding)
              : _ResolvedText(text, measurer.measure(text, baseStyle));
          final w = resolved.size.width + 2 * _wrapPadding;
          final i = order.indexOf(target);
          if (i < 0) break;
          switch (placement) {
            case NotePlacement.rightOf:
              hold(i, w);
            case NotePlacement.leftOf:
              hold(i - 1, w);
            case NotePlacement.over:
              if (target2 != null) {
                final j = order.indexOf(target2);
                if (j >= 0) {
                  final lo = math.min(i, j);
                  final hi = math.max(i, j);
                  if (hi - lo == 1) hold(lo, w - _actorMinWidth);
                }
              } else {
                // Over a single actor: half to each adjacent gap.
                hold(i - 1, w / 2);
                hold(i, w / 2);
              }
          }
        default:
          break;
      }
    }

    // calculateActorMargins: actor.margin =
    //   max(actorMargin, messageWidth + actorMargin - leftW/2 - rightW/2).
    // Center distance = leftW/2 + margin + rightW/2.
    var x = columns[order.first]!.boxWidth / 2;
    columns[order.first]!.x = x;
    for (var i = 1; i < order.length; i++) {
      final prev = columns[order[i - 1]]!;
      final cur = columns[order[i]]!;
      final msgWidth = maxMsgWidth[i - 1];
      final margin = math.max(
        _actorMargin,
        msgWidth + _actorMargin - prev.boxWidth / 2 - cur.boxWidth / 2,
      );
      final centerDist = prev.boxWidth / 2 + margin + cur.boxWidth / 2;
      x += centerDist;
      cur.x = x;
    }
  }

  // --- drawing ----------------------------------------------------------------

  void _actorBox(_Column col, double top, {bool isBottom = false}) {
    final p = col.participant;
    final rect = Rect.fromLTWH(
      col.x - col.boxWidth / 2,
      top,
      col.boxWidth,
      _actorHeight,
    );
    final children = <SceneNode>[];
    final border = paletteBorder(theme, col.slot) ?? theme.actorBorder;
    if (p.type != SeqParticipantType.participant && !p.isActor) {
      children.addAll(_typedParticipant(col, top, isBottom: isBottom));
    } else if (p.isActor && _neo) {
      children.addAll(_neoStickFigure(col, top, isBottom: isBottom, border));
    } else if (p.isActor) {
      // Stick figure above the name, matching svgDraw drawActorTypeActor
      // (default look, scale=1): head circle r=15 at top+10, torso top+25→+45,
      // arms horizontal at top+33 spanning ACTOR_TYPE_WIDTH (=36, ±18), legs
      // from the arm ends at top+60 to the torso base at top+45.
      const halfArm = 18.0; // ACTOR_TYPE_WIDTH / 2
      final cx = col.x;
      children.addAll([
        SceneShape(
          geometry: PathGeometry([
            // torso
            MoveTo(Point(cx, top + 25)),
            LineTo(Point(cx, top + 45)),
            // arms
            MoveTo(Point(cx - halfArm, top + 33)),
            LineTo(Point(cx + halfArm, top + 33)),
            // left leg
            MoveTo(Point(cx - halfArm, top + 60)),
            LineTo(Point(cx, top + 45)),
            // right leg
            MoveTo(Point(cx, top + 45)),
            LineTo(Point(cx + halfArm - 2, top + 60)),
          ]),
          stroke: SceneStroke(color: theme.actorBorder, width: 2),
        ),
        SceneShape(
          geometry: CircleGeometry(Point(cx, top + 10), 15),
          stroke: SceneStroke(color: theme.actorBorder, width: 2),
          fill: SceneFill(theme.actorBkg),
        ),
        SceneText(
          text: p.label,
          bounds: Rect.fromLTWH(
            col.x - col.labelSize.width / 2,
            top + 64,
            col.labelSize.width,
            col.labelSize.height,
          ),
          style: actorStyle,
          color: theme.actorTextColor,
        ),
      ]);
    } else {
      final radius = _neo ? _neoActorRadius : 3.0;
      children.addAll([
        SceneShape(
          geometry: RectGeometry(rect, rx: radius, ry: radius),
          fill: SceneFill(paletteBackground(theme, col.slot) ?? theme.actorBkg),
          stroke: SceneStroke(
            color: border,
            width: _neo ? theme.strokeWidth : 1,
          ),
          shadow: neoNodeShadow(theme),
        ),
        SceneText(
          text: p.label,
          bounds: Rect.fromCenter(
            rect.center,
            col.labelSize.width,
            col.labelSize.height,
          ),
          style: actorStyle,
          color: theme.actorTextColor,
        ),
      ]);
    }
    actorNodes.add(
      SceneGroup(
        // The mirrored bottom box is the only one that takes the `_bottom`
        // suffix. Deriving it from `top > 0` gave a created participant's top
        // box the bottom id too, so `actor_<id>` was missing from the public
        // node bounds and the two boxes collided in the scene.
        id: 'actor_${p.id}${isBottom ? '_bottom' : ''}',
        semanticLabel: p.label,
        children: children,
      ),
    );
  }

  /// Vertical bands of a glyph participant under `neo`
  /// (`sequence/actorBands.ts`): the glyph sits in a 44px band above the
  /// label, the header row is aligned to the lifeline start, the footer row
  /// to its top.
  ({double glyphBottom, double labelCenter}) _neoBands(
    _Column col,
    double top, {
    required bool isBottom,
  }) {
    final textHeight = measurer
        .measure(
          col.participant.label,
          actorStyle.copyWith(lineHeight: _neoBandLineHeight),
          maxWidth: 200,
        )
        .height;
    if (isBottom) {
      final glyphBottom = top + _neoLabelGaps / 2 + _neoGlyphBand;
      return (
        glyphBottom: glyphBottom,
        labelCenter: glyphBottom + _neoLabelGaps / 2 + textHeight / 2,
      );
    }
    final lifelineStart = top + _actorHeight;
    return (
      glyphBottom: lifelineStart - _neoLabelGaps - textHeight,
      labelCenter: lifelineStart - _neoLabelGaps / 2 - textHeight / 2,
    );
  }

  /// Where the lifeline of [p] starts below its top row. In the classic look
  /// the glyph participants (`drawActorType*` in `svgDraw.js`) start it lower
  /// than the 65px row.
  double _lifelineStart(SeqParticipant p, double top) {
    if (_neo) return top + _actorHeight;
    final offset = switch (p.type) {
      SeqParticipantType.boundary => 80.0,
      SeqParticipantType.control ||
      SeqParticipantType.entity ||
      SeqParticipantType.database => 75.0,
      _ => 0.0,
    };
    return top + math.max(_actorHeight, offset);
  }

  /// The mermaid.js participant types drawn with their own glyph
  /// (`drawActorTypeBoundary`, `Control`, `Entity`, `Database`,
  /// `Collections` and `Queue` in `svgDraw.js`). Under `neo` the glyphs use
  /// the 44px band and the palette colours; the classic look keeps the
  /// offsets mermaid.js 11 draws them at.
  List<SceneNode> _typedParticipant(
    _Column col,
    double top, {
    required bool isBottom,
  }) {
    final p = col.participant;
    final cx = col.x;
    final left = cx - col.boxWidth / 2;
    final border =
        (_neo ? paletteBorder(theme, col.slot) : null) ?? theme.actorBorder;
    final background =
        (_neo ? paletteBackground(theme, col.slot) : null) ?? theme.actorBkg;
    // `.actor` shapes take the theme stroke width (1 classic, 2 neo); the
    // `.actor-man` glyphs and every `line` take 2px.
    final actorStroke = SceneStroke(
      color: border,
      width: _neo ? theme.strokeWidth : 1,
    );
    final manStroke = SceneStroke(color: border, width: 2);
    final shadow = neoNodeShadow(theme);
    final bands = _neo ? _neoBands(col, top, isBottom: isBottom) : null;
    SceneText label(double centerX, double centerY) => SceneText(
      text: p.label,
      bounds: Rect.fromCenter(
        Point(centerX, centerY),
        col.labelSize.width,
        col.labelSize.height,
      ),
      style: actorStyle,
      color: theme.actorTextColor,
    );
    const r = 22.0;

    switch (p.type) {
      case SeqParticipantType.boundary:
        final cy = bands != null ? bands.glyphBottom - r : top + 33;
        return [
          SceneShape(
            geometry: PathGeometry([
              MoveTo(Point(cx - r * 2.5, cy)),
              LineTo(Point(cx - 15, cy)),
              MoveTo(Point(cx - r * 2.5, cy - 10)),
              LineTo(Point(cx - r * 2.5, cy + 10)),
            ]),
            stroke: manStroke,
            shadow: shadow,
          ),
          SceneShape(
            geometry: CircleGeometry(Point(cx, cy), r),
            fill: SceneFill(background),
            stroke: manStroke,
            shadow: shadow,
          ),
          label(cx, bands?.labelCenter ?? top + (isBottom ? 68 : 68.5)),
        ];

      case SeqParticipantType.control:
        final cy = bands != null ? bands.glyphBottom - r : top + 32;
        // The `filled-head-control` marker on a zero-length line at the top
        // of the circle: refX 11, refY 5.8, orient 172.5deg, scaled by the
        // 2px line width.
        const angle = 172.5 * math.pi / 180;
        final cosA = math.cos(angle);
        final sinA = math.sin(angle);
        Point marker(double x, double y) {
          final dx = (x - 11) * 2;
          final dy = (y - 5.8) * 2;
          return Point(
            cx + dx * cosA - dy * sinA,
            cy - r + dx * sinA + dy * cosA,
          );
        }

        return [
          SceneShape(
            geometry: CircleGeometry(Point(cx, cy), r),
            fill: SceneFill(background),
            stroke: manStroke,
            shadow: shadow,
          ),
          SceneShape(
            geometry: PolygonGeometry([
              marker(14.4, 5.6),
              marker(7.2, 10.4),
              marker(8.8, 5.6),
              marker(7.2, 0.8),
            ]),
            fill: SceneFill(background),
            stroke: SceneStroke(color: border, width: 2.4),
          ),
          label(cx, bands?.labelCenter ?? top + (isBottom ? 69 : 66.5)),
        ];

      case SeqParticipantType.entity:
        final cy = bands != null
            ? bands.glyphBottom - r
            : top + (isBottom ? 32 : 31);
        return [
          SceneShape(
            geometry: CircleGeometry(Point(cx, cy), r),
            fill: SceneFill(background),
            stroke: actorStroke,
            shadow: shadow,
          ),
          SceneShape(
            geometry: PathGeometry([
              MoveTo(Point(cx - r, cy + r)),
              LineTo(Point(cx + r, cy + r)),
            ]),
            stroke: SceneStroke(color: border, width: 2),
            shadow: shadow,
          ),
          label(cx, bands?.labelCenter ?? top + (isBottom ? 69 : 68.5)),
        ];

      case SeqParticipantType.database:
        final w = col.boxWidth / 3;
        final rx = w / 2;
        final ry = rx / (2.5 + w / 50);
        final h = bands != null ? _neoGlyphBand : w;
        final glyphTop = bands != null ? bands.glyphBottom - h : top + ry;
        final topCenter = Point(cx, glyphTop + ry);
        final bottomY = glyphTop + h - ry;
        return [
          SceneShape(
            geometry: PathGeometry([
              MoveTo(Point(cx - rx, topCenter.y)),
              LineTo(Point(cx - rx, bottomY)),
              ..._ellipseArc(Point(cx, bottomY), rx, ry, math.pi, 0),
              LineTo(Point(cx + rx, topCenter.y)),
              ..._ellipseArc(topCenter, rx, ry, 0, -math.pi),
              const ClosePath(),
            ]),
            fill: SceneFill(background),
            stroke: actorStroke,
            shadow: shadow,
          ),
          SceneShape(
            geometry: EllipseGeometry(topCenter, rx, ry),
            fill: SceneFill(background),
            stroke: actorStroke,
          ),
          label(cx, bands?.labelCenter ?? top + (isBottom ? 70 : 67.5)),
        ];

      case SeqParticipantType.collections:
        // A second rect 6px down and left, drawn over the first one.
        const offset = 6.0;
        final h = _neo ? _actorHeight - offset : _actorHeight;
        return [
          for (final dx in const [0.0, -offset])
            SceneShape(
              geometry: RectGeometry(
                Rect.fromLTWH(left + dx, top - dx, col.boxWidth, h),
              ),
              fill: SceneFill(background),
              stroke: actorStroke,
              shadow: shadow,
            ),
          label(cx - offset, top + offset + h / 2),
        ];

      case SeqParticipantType.queue:
        // A horizontal cylinder: `ry = height / 2`, `rx = ry / (2.5 +
        // height / 50)`, the right cap drawn as a full ellipse.
        final h = _actorHeight;
        final ry = h / 2;
        final rx = ry / (2.5 + h / 50);
        final cy = top + ry;
        final right = left + col.boxWidth;
        return [
          SceneShape(
            geometry: PathGeometry([
              MoveTo(Point(left + rx, top)),
              ..._ellipseArc(
                Point(left + rx, cy),
                rx,
                ry,
                -math.pi / 2,
                -3 * math.pi / 2,
              ),
              LineTo(Point(right - rx, top + h)),
              ..._ellipseArc(
                Point(right - rx, cy),
                rx,
                ry,
                math.pi / 2,
                -math.pi / 2,
              ),
              const ClosePath(),
            ]),
            fill: SceneFill(background),
            stroke: actorStroke,
            shadow: shadow,
          ),
          SceneShape(
            geometry: PathGeometry([
              MoveTo(Point(right - rx, top)),
              ..._ellipseArc(
                Point(right - rx, cy),
                rx,
                ry,
                -math.pi / 2,
                -3 * math.pi / 2,
              ),
            ]),
            stroke: actorStroke,
          ),
          label(cx, cy),
        ];

      case SeqParticipantType.participant || SeqParticipantType.actor:
        return const [];
    }
  }

  /// Cubic segments along the ellipse around [center] from angle [from] to
  /// [to] (radians, y down), at most a quarter turn each. The path must
  /// already be at the start point.
  List<PathCommand> _ellipseArc(
    Point center,
    double rx,
    double ry,
    double from,
    double to,
  ) {
    final segments = math.max(1, ((to - from).abs() / (math.pi / 2)).ceil());
    final step = (to - from) / segments;
    final k = 4 / 3 * math.tan(step / 4);
    Point at(double a) =>
        Point(center.x + rx * math.cos(a), center.y + ry * math.sin(a));
    Point tangent(double a) => Point(-rx * math.sin(a), ry * math.cos(a));
    return [
      for (var i = 0; i < segments; i++)
        () {
          final a0 = from + step * i;
          final a1 = a0 + step;
          final p0 = at(a0);
          final p1 = at(a1);
          final t0 = tangent(a0);
          final t1 = tangent(a1);
          return CubicTo(
            Point(p0.x + k * t0.x, p0.y + k * t0.y),
            Point(p1.x - k * t1.x, p1.y - k * t1.y),
            p1,
          );
        }(),
    ];
  }

  /// The `neo` stick figure: the classic figure moved down 5px and scaled
  /// into the 44px glyph band (`actorBands.ts`), label centred below it.
  /// The bottom copy sits 6px lower, as mermaid.js 12.4.1 draws it.
  List<SceneNode> _neoStickFigure(
    _Column col,
    double boxTop,
    Color border, {
    required bool isBottom,
  }) {
    const scale = _neoGlyphBand / 65;
    final top = boxTop + (isBottom ? 6 : 0);
    final cx = col.x;
    double at(double classicY) => top + (classicY + 5) * scale;
    const halfArm = 18 * scale;
    final stroke = SceneStroke(color: border, width: theme.strokeWidth);
    final label = measurer.measure(
      col.participant.label,
      actorStyle.copyWith(lineHeight: _neoBandLineHeight),
      maxWidth: 200,
    );
    final labelCenterY =
        top + _neoGlyphBand + _neoLabelGaps / 2 + label.height / 2;
    return [
      SceneShape(
        geometry: PathGeometry([
          MoveTo(Point(cx, at(25))),
          LineTo(Point(cx, at(45))),
          MoveTo(Point(cx - halfArm, at(33))),
          LineTo(Point(cx + halfArm, at(33))),
          MoveTo(Point(cx - halfArm, at(60))),
          LineTo(Point(cx, at(45))),
          MoveTo(Point(cx, at(45))),
          LineTo(Point(cx + 16 * scale, at(60))),
        ]),
        stroke: stroke,
      ),
      SceneShape(
        geometry: CircleGeometry(Point(cx, at(10)), 15 * scale),
        stroke: stroke,
        fill: SceneFill(theme.actorBkg),
      ),
      SceneText(
        text: col.participant.label,
        bounds: Rect.fromCenter(
          Point(cx, labelCenterY),
          col.labelSize.width,
          col.labelSize.height,
        ),
        style: actorStyle,
        color: theme.actorTextColor,
      ),
    ];
  }

  void _message(
    SeqMessage msg,
    int? number,
    Map<String, List<double>> activations,
    void Function(double, double) include,
  ) {
    final fromCol = columns[msg.from]!;
    final toCol = columns[msg.to]!;
    final text = _wraps(msg.wrap, msg.wrapSpecified) && msg.text.isNotEmpty
        ? _resolveWrappedText(
            msg.text,
            math.max(
              (toCol.x - fromCol.x).abs() + 2 * _wrapPadding,
              _actorMinWidth,
            ),
            messageStyle,
          )
        : _ResolvedText(
            msg.text,
            msg.text.isEmpty
                ? Size.zero
                : measurer.measure(msg.text, messageStyle),
          );
    final textSize = text.size;
    y += math.max(_messageMargin, textSize.height + 14);

    final dir = toCol.x > fromCol.x ? 1.0 : -1.0;
    // Leave the activation bar edge rather than the lifeline center.
    double edge(String id, _Column col) {
      final depth = activations[id]?.length ?? 0;
      if (depth == 0) return col.x;
      return col.x + (depth - 1) * _activationWidth / 2;
    }

    final x1 = edge(msg.from, fromCol);
    // Upstream stops the arrow on the target's activation-bar edge as well
    // (`stopx = isArrowToRight ? toLeft : toRight`), not on its lifeline.
    var x2 = edge(msg.to, toCol);
    // `neo` pulls the line end back toward the sender (not for `->`), and the
    // start too for bidirectional arrows (`sequenceRenderer.ts:1912-1922`).
    var lineStart = x1;
    if (_neo && msg.arrow != SeqArrow.solidOpen) {
      x2 -= dir * _neoMessageTrim;
      if (msg.arrow.bidirectional) lineStart += dir * _neoMessageTrim;
    }
    final children = <SceneNode>[];

    if (msg.text.isNotEmpty) {
      children.add(
        SceneText(
          text: text.text,
          bounds: Rect.fromLTWH(
            _alignedLeft(
              math.min(x1, x2),
              math.max(x1, x2),
              textSize.width,
              config.messageAlign,
            ),
            y - textSize.height - 4,
            textSize.width,
            textSize.height,
          ),
          style: messageStyle,
          color: theme.signalTextColor,
        ),
      );
    }

    children.add(
      SceneShape(
        geometry: PathGeometry([
          MoveTo(Point(lineStart, y)),
          LineTo(Point(x2, y)),
        ]),
        stroke: SceneStroke(
          color: theme.signalColor,
          width: 1.5,
          dash: msg.arrow.dotted ? _messageDash : null,
        ),
      ),
    );

    children.addAll(_head(msg.arrow, Point(x2, y), Point(dir, 0)));
    if (msg.arrow.bidirectional) {
      children.addAll(
        _head(SeqArrow.solidArrow, Point(lineStart, y), Point(-dir, 0)),
      );
    }
    if (number != null) {
      children.addAll(_numberBadge(number, Point(x1, y)));
    }

    eventNodes.add(
      SceneGroup(
        id: 'msg_${msg.from}_${msg.to}',
        role: SceneGroupRole.edge,
        semanticLabel: msg.text.isEmpty ? null : msg.text,
        children: children,
      ),
    );
    include(math.min(x1, x2), math.max(x1, x2));
    y += 4;
  }

  void _selfMessage(
    SeqMessage msg,
    int? number,
    void Function(double, double) include,
  ) {
    final col = columns[msg.from]!;
    final text = _wraps(msg.wrap, msg.wrapSpecified) && msg.text.isNotEmpty
        ? _resolveWrappedText(
            msg.text,
            _actorMinWidth - 2 * _wrapPadding,
            messageStyle,
          )
        : _ResolvedText(
            msg.text,
            msg.text.isEmpty
                ? Size.zero
                : measurer.measure(msg.text, messageStyle),
          );
    final textSize = text.size;
    // Upstream `boundMessage` / `drawMessage`: the label sits above the loop,
    // centred on the lifeline, as for a message between two participants;
    // the loop leaves the lifeline at the line height of such a message and
    // takes 30px more below it.
    y += math.max(_messageMargin, textSize.height + 14);
    final x = col.x;
    const loopHeight = 20.0;
    final children = <SceneNode>[
      if (msg.text.isNotEmpty)
        SceneText(
          text: text.text,
          bounds: Rect.fromLTWH(
            x - textSize.width / 2,
            y - textSize.height - 4,
            textSize.width,
            textSize.height,
          ),
          style: messageStyle,
          color: theme.signalTextColor,
        ),
      SceneShape(
        geometry: PathGeometry(
          config.rightAngles
              ? [
                  MoveTo(Point(x, y)),
                  LineTo(
                    Point(
                      x + math.max(_actorMinWidth / 2, textSize.width / 2),
                      y,
                    ),
                  ),
                  LineTo(
                    Point(
                      x + math.max(_actorMinWidth / 2, textSize.width / 2),
                      y + 25,
                    ),
                  ),
                  LineTo(Point(x, y + 25)),
                ]
              : [
                  MoveTo(Point(x, y)),
                  CubicTo(
                    Point(x + 60, y - 10),
                    Point(x + 60, y + 30),
                    Point(x, y + loopHeight),
                  ),
                ],
        ),
        stroke: SceneStroke(
          color: theme.signalColor,
          width: 1.5,
          dash: msg.arrow.dotted ? _messageDash : null,
        ),
      ),
      ...(config.rightAngles
          ? _head(msg.arrow, Point(x, y + 25), const Point(-1, 0))
          // The marker follows the curve end tangent, (x + 60, y + 30) to
          // (x, y + 20).
          : _head(msg.arrow, Point(x, y + loopHeight), const Point(-6, -1))),
      if (number != null) ..._numberBadge(number, Point(x, y)),
    ];
    eventNodes.add(
      SceneGroup(
        id: 'msg_${msg.from}_${msg.from}',
        role: SceneGroupRole.edge,
        semanticLabel: msg.text.isEmpty ? null : msg.text,
        children: children,
      ),
    );
    final dx = math.max(textSize.width / 2, _actorMinWidth / 2);
    include(x - dx, x + dx);
    y += 30 + 4;
  }

  /// Dotted message dash: the inline `stroke-dasharray: 3, 3` wins under
  /// `neo`.
  List<double> get _messageDash => _neo ? const [3, 3] : const [2, 2];

  /// Arrowheads follow `signalColor` under `neo`
  /// (`[id\$="-arrowhead"] path {fill: signalColor}`).
  Color get _headColor => _neo ? theme.signalColor : theme.arrowheadColor;

  List<SceneNode> _head(SeqArrow arrow, Point tip, Point dir) {
    final d = _norm(dir);
    final perp = Point(-d.y, d.x);
    switch (arrow) {
      case SeqArrow.solidArrow ||
          SeqArrow.dottedArrow ||
          SeqArrow.bidirectionalSolid ||
          SeqArrow.bidirectionalDotted:
        final base = tip - d * 10;
        return [
          SceneShape(
            geometry: PolygonGeometry([tip, base + perp * 5, base - perp * 5]),
            fill: SceneFill(_headColor),
          ),
        ];
      case SeqArrow.solidPoint || SeqArrow.dottedPoint:
        final base = tip - d * 10;
        return [
          SceneShape(
            geometry: PathGeometry([
              MoveTo(base + perp * 5),
              LineTo(tip),
              LineTo(base - perp * 5),
            ]),
            stroke: SceneStroke(color: _headColor, width: 1.5),
          ),
        ];
      case SeqArrow.solidCross || SeqArrow.dottedCross:
        final c = tip - d * 6;
        const arm = 4.5;
        final d1 = (d + perp) * (arm / math.sqrt2);
        final d2 = (d - perp) * (arm / math.sqrt2);
        return [
          SceneShape(
            geometry: PathGeometry([
              MoveTo(c - d1),
              LineTo(c + d1),
              MoveTo(c - d2),
              LineTo(c + d2),
            ]),
            stroke: SceneStroke(color: _headColor, width: 1.8),
          ),
        ];
      case SeqArrow.solidOpen || SeqArrow.dottedOpen:
        return const [];
    }
  }

  List<SceneNode> _numberBadge(int number, Point center) {
    if (_neo) {
      // `sequencenumber` marker: an r=6 circle that the unscoped CSS
      // `line{stroke-width:2px}` scales by 2 (markerUnits `strokeWidth`), so
      // it paints at r=12, in `signalColor`; 12px number
      // in `sequenceNumberColor`. Upstream asks for the generic `sans-serif`;
      // the theme font (Recursive) is used instead, because a generic family
      // does not resolve to a font in every Flutter environment.
      final style = baseStyle.copyWith(fontSize: 12);
      final text = '$number';
      final size = measurer.measure(text, style);
      return [
        SceneShape(
          geometry: CircleGeometry(center, 12),
          fill: SceneFill(theme.signalColor),
        ),
        SceneText(
          text: text,
          bounds: Rect.fromCenter(center, size.width, size.height),
          style: style,
          color: theme.background,
        ),
      ];
    }
    final text = '$number';
    final style = baseStyle.copyWith(fontSize: baseStyle.fontSize * 0.75);
    final size = measurer.measure(text, style);
    // Upstream sequenceNumber: solid dark circle with inverted text, sitting
    // on the lifeline at the message start.
    return [
      SceneShape(
        geometry: CircleGeometry(center, math.max(8, size.width / 2 + 3)),
        fill: SceneFill(theme.lineColor),
      ),
      SceneText(
        text: text,
        bounds: Rect.fromCenter(center, size.width, size.height),
        style: style,
        color: theme.background,
      ),
    ];
  }

  double _alignedLeft(
    double left,
    double right,
    double textWidth,
    String alignment, {
    double inset = 4,
  }) => switch (alignment) {
    'left' => left + inset,
    'right' => right - inset - textWidth,
    _ => (left + right - textWidth) / 2,
  };

  bool _wraps(bool wrap, bool specified) => specified ? wrap : config.wrap;

  void _note(SeqNote note, void Function(double, double) include) {
    final wraps = _wraps(note.wrap, note.wrapSpecified);
    final text = wraps
        ? _resolveWrappedText(
            note.text,
            _actorMinWidth - 2 * _wrapPadding,
            noteStyle,
          )
        : _ResolvedText(note.text, measurer.measure(note.text, noteStyle));
    final textSize = text.size;
    final col = columns[note.target]!;
    // Upstream `buildNoteModel`: a note beside or over one participant is at
    // least as wide as the participant (`width`, 150 by default).
    final w = switch (note.placement) {
      NotePlacement.rightOf when wraps => math.max(
        _actorMinWidth,
        textSize.width,
      ),
      NotePlacement.rightOf || NotePlacement.leftOf => math.max(
        wraps ? _actorMinWidth : col.boxWidth,
        textSize.width + 2 * _noteMargin,
      ),
      NotePlacement.over when note.target2 == null => math.max(
        math.max(col.boxWidth, _actorMinWidth),
        wraps ? 0.0 : textSize.width + 2 * _noteMargin,
      ),
      NotePlacement.over =>
        wraps ? _actorMinWidth : textSize.width + 2 * _noteMargin,
    };
    final h = textSize.height + 2 * _noteMargin;
    double left;
    double width = w;
    switch (note.placement) {
      case NotePlacement.rightOf:
        left = col.x + _actorMargin / 2;
      case NotePlacement.leftOf:
        left = col.x - _actorMargin / 2 - w;
      case NotePlacement.over:
        if (note.target2 != null) {
          final col2 = columns[note.target2!]!;
          final lo = math.min(col.x, col2.x) - 25;
          final hi = math.max(col.x, col2.x) + 25;
          // Center the wider of the span and the requested width over it.
          width = math.max(hi - lo, w);
          left = (lo + hi) / 2 - width / 2;
        } else {
          left = col.x - w / 2;
        }
    }
    y += _boxMargin;
    eventNodes.add(
      SceneGroup(
        id: 'note',
        role: SceneGroupRole.annotation,
        semanticLabel: note.text,
        children: [
          SceneShape(
            geometry: RectGeometry(Rect.fromLTWH(left, y, width, h)),
            fill: SceneFill(theme.noteBkgColor),
            stroke: SceneStroke(color: theme.noteBorderColor),
          ),
          SceneText(
            text: text.text,
            bounds: Rect.fromLTWH(
              _alignedLeft(
                left,
                left + width,
                textSize.width,
                config.noteAlign,
                inset: _noteMargin,
              ),
              y + _noteMargin,
              textSize.width,
              textSize.height,
            ),
            style: noteStyle,
            color: theme.noteTextColor,
            align: switch (config.noteAlign) {
              'left' => SceneTextAlign.left,
              'right' => SceneTextAlign.right,
              _ => SceneTextAlign.center,
            },
          ),
        ],
      ),
    );
    include(left, left + width);
    y += h + _boxMargin;
  }

  void _emitFrame(_OpenFrame frame, double endY) {
    if (!frame.minX.isFinite) {
      // Empty block: give it a nominal extent around the first column. A
      // diagram with no participants at all (`sequenceDiagram / loop x / end`)
      // has no column to anchor to, so fall back to the origin.
      final anchorX = order.isEmpty ? 0.0 : columns[order.first]!.x;
      frame.include(anchorX - 20, anchorX + 20);
    }
    final inset = 10.0 + frame.depth * 6;
    final rect = Rect.fromLTRB(
      frame.minX - inset,
      frame.startY,
      frame.maxX + inset,
      endY,
    );

    if (frame.start.kind == SeqBlockKind.rect) {
      final fill =
          Color.tryParse(frame.start.color ?? '') ?? const Color(0x11888888);
      rectBackgrounds.add((
        sourceOrder: frame.sourceOrder,
        node: SceneShape(geometry: RectGeometry(rect), fill: SceneFill(fill)),
      ));
      return;
    }

    final keyword = switch (frame.start.kind) {
      SeqBlockKind.loop => 'loop',
      SeqBlockKind.alt => 'alt',
      SeqBlockKind.opt => 'opt',
      SeqBlockKind.par => 'par',
      SeqBlockKind.critical => 'critical',
      SeqBlockKind.breakBlock => 'break',
      SeqBlockKind.rect => '',
    };
    // `neo` draws the keyword at weight 400, centred in a taller tab.
    final keywordStyle = _neo ? baseStyle : baseStyle.copyWith(fontWeight: 700);
    final kwSize = measurer.measure(keyword, keywordStyle);
    final tabW = math.max(
      config.labelBoxWidth,
      kwSize.width + 2 * _boxTextMargin + 8,
    );
    final tabH = _neo
        ? config.labelBoxHeight + _neoLabelTabExtra
        : math.max(config.labelBoxHeight, kwSize.height + 4);

    frames.add(
      SceneGroup(
        id: 'frame_$keyword',
        role: SceneGroupRole.cluster,
        children: [
          SceneShape(
            geometry: RectGeometry(rect),
            // Upstream .loopLine: stroke-width 2, dash 2,2, labelBoxBorderColor.
            stroke: SceneStroke(
              color: theme.labelBoxBorderColor,
              width: 2,
              dash: const [2, 2],
            ),
          ),
          for (final (dy, _) in frame.dividers)
            SceneShape(
              geometry: PathGeometry([
                MoveTo(Point(rect.left, dy)),
                LineTo(Point(rect.right, dy)),
              ]),
              stroke: SceneStroke(
                color: theme.labelBoxBorderColor,
                width: 2,
                dash: const [2, 2],
              ),
            ),
        ],
      ),
    );
    // Tab and labels paint above everything (activation bars would occlude
    // centered divider labels otherwise).
    final labelChildren = <SceneNode>[
      // Pentagon label tab, upstream labelBox genPoints with cut=7 (diagonal
      // x offset cut*1.2 = 8.4). fill=labelBoxBkgColor(=mainBkg),
      // stroke=labelBoxBorderColor.
      SceneShape(
        geometry: PolygonGeometry([
          Point(rect.left, rect.top),
          Point(rect.left + tabW, rect.top),
          Point(rect.left + tabW, rect.top + tabH - 7),
          Point(rect.left + tabW - 8.4, rect.top + tabH),
          Point(rect.left, rect.top + tabH),
        ]),
        fill: SceneFill(theme.labelBoxBkgColor),
        stroke: SceneStroke(color: theme.labelBoxBorderColor),
      ),
      SceneText(
        text: keyword,
        bounds: _neo
            // `labelText` middle at (left + width / 2, top + tabH / 2 + 2.5).
            ? Rect.fromCenter(
                Point(rect.left + tabW / 2, rect.top + tabH / 2 + 2.5),
                kwSize.width,
                kwSize.height,
              )
            : Rect.fromLTWH(
                rect.left + _boxTextMargin,
                rect.top + 2,
                kwSize.width,
                kwSize.height,
              ),
        style: keywordStyle,
        color: theme.labelTextColor,
        align: _neo ? SceneTextAlign.center : SceneTextAlign.left,
      ),
    ];
    // Block title (loopText): centered in the frame, shifted right by half the
    // labelBoxWidth (=50) like upstream drawLoop, at top + boxMargin +
    // boxTextMargin. Rendered with brackets, e.g. [is success].
    if (frame.start.label.isNotEmpty) {
      final titleText = '[${frame.start.label}]';
      final size = measurer.measure(titleText, baseStyle);
      const labelBoxWidth = 50.0;
      final cx = rect.left + labelBoxWidth / 2 + (rect.right - rect.left) / 2;
      labelChildren.add(
        SceneText(
          text: titleText,
          bounds: Rect.fromLTWH(
            cx - size.width / 2,
            _neo
                // `loopText` baseline at top + 18, as mermaid.js 12 draws it.
                ? rect.top + 18 - 0.9 * baseStyle.fontSize
                : rect.top + _boxMargin + _boxTextMargin,
            size.width,
            size.height,
          ),
          style: baseStyle,
          color: theme.loopTextColor,
          align: SceneTextAlign.center,
        ),
      );
    }
    for (final (dy, label) in frame.dividers) {
      if (label.isEmpty) continue;
      final size = measurer.measure('[$label]', baseStyle);
      // `neo` section titles have no background chip.
      if (!_neo) {
        labelChildren.add(
          SceneShape(
            geometry: RectGeometry(
              Rect.fromLTWH(
                rect.center.x - size.width / 2 - 3,
                dy + 2,
                size.width + 6,
                size.height + 2,
              ),
              rx: 2,
              ry: 2,
            ),
            fill: SceneFill(theme.edgeLabelBackground),
          ),
        );
      }
      labelChildren.add(
        SceneText(
          text: '[$label]',
          bounds: Rect.fromLTWH(
            rect.center.x - size.width / 2,
            dy + 3,
            size.width,
            size.height,
          ),
          style: baseStyle,
          color: theme.loopTextColor,
          align: SceneTextAlign.center,
        ),
      );
    }
    frameLabels.add(
      SceneGroup(
        id: 'framelabel_$keyword',
        role: SceneGroupRole.internal,
        children: labelChildren,
      ),
    );
  }

  Point _norm(Point p) {
    final len = math.sqrt(p.x * p.x + p.y * p.y);
    return len == 0 ? const Point(1, 0) : Point(p.x / len, p.y / len);
  }

  _ResolvedText _resolveWrappedText(
    String text,
    double maxWidth, [
    SceneTextStyle? textStyle,
  ]) {
    final style = textStyle ?? baseStyle;
    final lines = <String>[];
    for (final hardLine in text.split('\n')) {
      final words = hardLine.trim().split(_whitespaceRun);
      var current = '';
      for (final word in words) {
        if (word.isEmpty) continue;
        final candidate = current.isEmpty ? word : '$current $word';
        if (current.isNotEmpty &&
            measurer.measure(candidate, style).width > maxWidth) {
          lines.add(current);
          current = word;
        } else {
          current = candidate;
        }
      }
      lines.add(current);
    }
    final resolved = lines.join('\n');
    return _ResolvedText(resolved, measurer.measure(resolved, style));
  }
}
