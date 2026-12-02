/// Gantt chart layout: time-scaled bars grouped by section with a date axis,
/// following upstream ganttRenderer.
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
import '../../theme/theme.dart';
import 'gantt_dates.dart';
import 'gantt_model.dart';

final _tickIntervalSpec = RegExp(
  r'^([1-9][0-9]*)(millisecond|second|minute|hour|day|week|month)$',
);

// Upstream config defaults (config.schema.yaml GanttDiagramConfig).
const double _diagramPadding = 12;

/// Layout values resolved from `config.gantt`.
class GanttConfig {
  const GanttConfig({
    this.barHeight = 20,
    this.barGap = 4,
    this.axisFormat,
    this.tickInterval,
    this.topAxis = false,
    this.topPadding = 50,
    this.leftPadding = 75,
    this.rightPadding = 75,
    this.gridLineStartPadding = 35,
    this.fontSize = 11,
    this.sectionFontSize = 11,
    this.numberSectionStyles = 4,
    this.displayMode = '',
    this.weekday = 'sunday',
    this.titleTopMargin = 25,
  });

  final double barHeight;
  final double barGap;
  final String? axisFormat;
  final String? tickInterval;
  final bool topAxis;
  final double topPadding;
  final double leftPadding;
  final double rightPadding;
  final double gridLineStartPadding;
  final double fontSize;
  final double sectionFontSize;
  final int numberSectionStyles;
  final String displayMode;
  final String weekday;
  final double titleTopMargin;

  factory GanttConfig.fromSource(String source) {
    final values = resolveDiagramConfig(source, 'gantt');
    final rawTick = values['tickInterval'];
    final tickInterval =
        rawTick is String &&
            _tickIntervalSpec.hasMatch(rawTick)
        ? rawTick
        : null;
    return GanttConfig(
      barHeight: nonNegativeDouble(values, 'barHeight', 20),
      barGap: nonNegativeDouble(values, 'barGap', 4),
      axisFormat: values['axisFormat'] is String
          ? values['axisFormat'] as String
          : null,
      tickInterval: tickInterval,
      topAxis: boolValue(values, 'topAxis', false),
      topPadding: nonNegativeDouble(values, 'topPadding', 50),
      leftPadding: nonNegativeDouble(values, 'leftPadding', 75),
      rightPadding: nonNegativeDouble(values, 'rightPadding', 75),
      gridLineStartPadding: nonNegativeDouble(
        values,
        'gridLineStartPadding',
        35,
      ),
      fontSize: positiveDouble(values, 'fontSize', 11),
      sectionFontSize: positiveDouble(values, 'sectionFontSize', 11),
      numberSectionStyles: positiveDouble(
        values,
        'numberSectionStyles',
        4,
      ).round(),
      displayMode: enumValue(values, 'displayMode', const {'compact'}, ''),
      weekday: enumValue(values, 'weekday', const {
        'monday',
        'tuesday',
        'wednesday',
        'thursday',
        'friday',
        'saturday',
        'sunday',
      }, 'sunday'),
      titleTopMargin: nonNegativeDouble(values, 'titleTopMargin', 25),
    );
  }
}

// theme-default gantt colors.
const _taskFill = Color(0xff8a90dd);
const _taskBorder = Color(0xff534fbc);
const _activeFill = Color(0xffbfc7ff);
const _doneFill = Color(0xffd3d3d3);
const _doneBorder = Color(0xff808080);
// critBkgColor=red(#ff0000), critBorderColor=#ff8888 (theme-default).
const _critFill = Color(0xffff0000);
const _critBorder = Color(0xffff8888);
// Outside / dark task text = taskTextDarkColor = black.
const _taskTextDark = Color(0xff000000);
// Inside task text for normal tasks = taskTextColor = taskTextLightColor = white.
const _taskTextLight = Color(0xffffffff);
// excludeBkgColor (theme-default).
const _excludeBkgColor = Color(0xffeeeeee);
// Section band fills (theme-default), with `.section` opacity 0.2 baked in.
// section0=sectionBkgColor=rgba(102,102,255,0.49)*0.2 -> alpha ~0.098;
// section1/3=altSectionBkgColor=white@0.2; section2=sectionBkgColor2=#fff400@0.2.
const _sectionBands = <Color>[
  Color(0x196666ff),
  Color(0x33ffffff),
  Color(0x33fff400),
  Color(0x33ffffff),
];
// Grid tick stroke = gridColor (lightgrey) with `.grid .tick` opacity 0.8
// baked into the alpha channel (upstream styles.js).
const _gridColor = Color(0xccd3d3d3);

RenderScene layoutGanttChart(
  GanttChart chart, {
  required TextMeasurer measurer,
  required MermaidTheme theme,
  GanttConfig config = const GanttConfig(),
}) {
  final baseStyle = SceneTextStyle(
    fontFamily: theme.fontFamily,
    fontSize: config.fontSize,
  );
  final tasks = chart.tasks.toList();
  if (tasks.isEmpty) {
    return RenderScene(
      size: const Size(200, 60),
      background: theme.background,
      nodes: const [],
    );
  }

  var minDate = tasks.first.start;
  var maxDate = tasks.first.end;
  for (final t in tasks) {
    if (t.start.isBefore(minDate)) minDate = t.start;
    if (t.end.isAfter(maxDate)) maxDate = t.end;
  }
  if (!maxDate.isAfter(minDate)) {
    maxDate = minDate.add(const Duration(days: 1));
  }
  final spanMs = maxDate.difference(minDate).inMilliseconds;

  // Bars start at a fixed left padding (upstream leftPadding=75); section
  // names are placed within that gutter.
  final sectionStyle = baseStyle.copyWith(
    fontWeight: 700,
    fontSize: config.sectionFontSize,
  );
  final gutter = config.leftPadding;
  final chartWidth = math.max(
    1.0,
    1200 - config.leftPadding - config.rightPadding,
  );

  double xOf(DateTime d) =>
      gutter + d.difference(minDate).inMilliseconds / spanMs * chartWidth;

  // Plot right edge (upstream `w - rightPadding`), used for label overflow.
  final plotRight = gutter + chartWidth;

  final nodes = <SceneNode>[];
  final rowStride = config.barHeight + config.barGap;
  final chartTop = config.topPadding;
  var y = chartTop;

  // `vert` markers don't occupy rows; collect them and draw full-height bars
  // once the chart bottom is known (upstream vertLabels).
  final vertTasks = <GanttTask>[];

  // Section bands + bars.
  var sectionIndex = 0;
  for (final section in chart.sections) {
    final rowTasks = section.tasks.where((t) => !t.vert).toList();
    final taskRows = config.displayMode == 'compact'
        ? _compactTaskRows(rowTasks)
        : {for (var i = 0; i < rowTasks.length; i++) rowTasks[i]: i};
    final rowCount = taskRows.isEmpty
        ? 0
        : taskRows.values.reduce(math.max) + 1;
    // Section band: spans the full width, `y = rowTop - 2`, one stride per row
    // (upstream drawRects band geometry). Vert markers don't occupy rows.
    final bandHeight = rowCount * rowStride;
    nodes.add(
      SceneShape(
        geometry: RectGeometry(
          Rect.fromLTWH(
            0,
            y - 2,
            gutter + chartWidth + config.rightPadding,
            bandHeight.toDouble(),
          ),
        ),
        fill: SceneFill(
          _sectionBands[(sectionIndex % config.numberSectionStyles) %
              _sectionBands.length],
        ),
      ),
    );
    if (section.name.isNotEmpty) {
      final size = measurer.measure(section.name, sectionStyle);
      nodes.add(
        SceneText(
          text: section.name,
          bounds: Rect.fromLTWH(
            4,
            y + bandHeight / 2 - size.height / 2,
            size.width,
            size.height,
          ),
          style: sectionStyle,
          color: theme.titleColor,
          align: SceneTextAlign.left,
        ),
      );
    }
    for (final t in section.tasks) {
      if (t.vert) {
        vertTasks.add(t);
        continue;
      }
      final taskY = y + taskRows[t]! * rowStride;
      final x1 = xOf(t.start);
      // Bar is drawn to renderEnd (original duration); excluded days extend
      // `end` for sequencing/axis only, matching upstream's renderEndTime.
      final x2 = xOf(t.renderEnd);
      var fill = _taskFill;
      var border = _taskBorder;
      if (t.done) {
        fill = _doneFill;
        border = _doneBorder;
      } else if (t.active) {
        fill = _activeFill;
      }
      if (t.crit) {
        fill = t.done ? _doneFill : _critFill;
        border = _critBorder;
      }
      final children = <SceneNode>[];
      if (t.milestone) {
        // Upstream `.milestone`: a barHeight square rotated 45° scaled 0.8.
        // Half-diagonal = barHeight * 0.8 / sqrt(2) (~0.566 * barHeight).
        final cx = (x1 + x2) / 2;
        final cy = taskY + config.barHeight / 2;
        final r = config.barHeight * 0.8 / math.sqrt2;
        children.add(
          SceneShape(
            geometry: PolygonGeometry([
              Point(cx, cy - r),
              Point(cx + r, cy),
              Point(cx, cy + r),
              Point(cx - r, cy),
            ]),
            fill: SceneFill(fill),
            // Milestone inherits `.task` stroke-width 2 (upstream styles.js).
            stroke: SceneStroke(color: border, width: 2),
          ),
        );
      } else {
        children.add(
          SceneShape(
            geometry: RectGeometry(
              Rect.fromLTWH(x1, taskY, math.max(x2 - x1, 2), config.barHeight),
              rx: 3,
              ry: 3,
            ),
            fill: SceneFill(fill),
            // Task bars use stroke-width 2 (upstream `.task`/`.crit`/`.done`).
            stroke: SceneStroke(color: border, width: 2),
          ),
        );
      }
      final size = measurer.measure(t.name, baseStyle);
      final fitsInside = !t.milestone && size.width < (x2 - x1) - 8;
      // Inside text: normal tasks use taskTextColor (white); active/done/crit
      // use taskTextDarkColor (black). Outside text always taskTextOutsideColor
      // (black).
      final styled = t.active || t.done || t.crit;
      final insideColor = styled ? _taskTextDark : _taskTextLight;
      final Rect labelBounds;
      final SceneTextAlign labelAlign;
      final Color labelColor;
      if (fitsInside) {
        labelBounds = Rect.fromLTWH(
          (x1 + x2) / 2 - size.width / 2,
          taskY + config.barHeight / 2 - size.height / 2,
          size.width,
          size.height,
        );
        labelAlign = SceneTextAlign.left;
        labelColor = insideColor;
      } else {
        // Place outside-right unless it would overflow the plot, then
        // outside-left (upstream drawRects label placement).
        final rightX = (t.milestone ? x2 : x2) + 6;
        final overflowsRight = rightX + size.width > plotRight;
        if (overflowsRight) {
          labelBounds = Rect.fromLTWH(
            x1 - 6 - size.width,
            taskY + config.barHeight / 2 - size.height / 2,
            size.width,
            size.height,
          );
          labelAlign = SceneTextAlign.right;
        } else {
          labelBounds = Rect.fromLTWH(
            rightX,
            taskY + config.barHeight / 2 - size.height / 2,
            size.width,
            size.height,
          );
          labelAlign = SceneTextAlign.left;
        }
        labelColor = _taskTextDark;
      }
      children.add(
        SceneText(
          text: t.name,
          bounds: labelBounds,
          style: baseStyle,
          color: labelColor,
          align: labelAlign,
        ),
      );
      nodes.add(
        SceneGroup(id: t.id, semanticLabel: t.name, children: children),
      );
    }
    y += bandHeight;
    sectionIndex++;
  }
  final chartBottom = y;

  // `vert` markers: thin full-height vertical bars at the start date with a
  // bottom-anchored label (upstream vertical markers + vertLabels).
  for (final t in vertTasks) {
    final x = xOf(t.start);
    final width = math.max(0.08 * config.barHeight, 1.0);
    var fill = _taskFill;
    var border = _taskBorder;
    if (t.done) {
      fill = _doneFill;
      border = _doneBorder;
    } else if (t.active) {
      fill = _activeFill;
    }
    if (t.crit) {
      fill = t.done ? _doneFill : _critFill;
      border = _critBorder;
    }
    final children = <SceneNode>[
      SceneShape(
        geometry: RectGeometry(
          Rect.fromLTWH(x - width / 2, chartTop, width, chartBottom - chartTop),
        ),
        fill: SceneFill(fill),
        stroke: SceneStroke(color: border),
      ),
    ];
    if (t.name.isNotEmpty) {
      final size = measurer.measure(t.name, baseStyle);
      children.add(
        SceneText(
          text: t.name,
          bounds: Rect.fromLTWH(
            x - size.width / 2,
            chartBottom + 2,
            size.width,
            size.height,
          ),
          style: baseStyle,
          color: _taskTextDark,
          align: SceneTextAlign.center,
        ),
      );
    }
    nodes.add(SceneGroup(id: t.id, semanticLabel: t.name, children: children));
  }

  // Excluded-day shading (weekends / specific dates), behind the translucent
  // section bands. The today marker is a vertical line at the current date.
  final overlays = <SceneNode>[];
  if (chart.excludeWeekdays.isNotEmpty || chart.excludeDates.isNotEmpty) {
    // Coalesce contiguous excluded days into a single range rect filled with
    // excludeBkgColor (upstream drawExcludeDays).
    var day = DateTime(minDate.year, minDate.month, minDate.day);
    DateTime? rangeStart;
    void flush(DateTime endExclusive) {
      if (rangeStart == null) return;
      final x1 = xOf(rangeStart!);
      final x2 = xOf(endExclusive);
      overlays.add(
        SceneShape(
          geometry: RectGeometry(
            Rect.fromLTWH(x1, chartTop - 2, x2 - x1, chartBottom - chartTop),
          ),
          fill: const SceneFill(_excludeBkgColor),
        ),
      );
      rangeStart = null;
    }

    while (!day.isAfter(maxDate)) {
      final excluded =
          chart.excludeWeekdays.contains(day.weekday) ||
          chart.excludeDates.contains(day);
      if (excluded) {
        rangeStart ??= day;
      } else {
        flush(day);
      }
      day = day.add(const Duration(days: 1));
    }
    flush(day);
  }
  if (overlays.isNotEmpty) nodes.insertAll(0, overlays);
  if (!chart.todayMarkerOff) {
    final now = DateTime.now();
    if (!now.isBefore(minDate) && !now.isAfter(maxDate)) {
      final x = xOf(now);
      nodes.add(
        SceneShape(
          geometry: PathGeometry([
            MoveTo(Point(x, chartTop - 2)),
            LineTo(Point(x, chartBottom)),
          ]),
          // todayLineColor = red (theme-default).
          stroke: const SceneStroke(color: Color(0xffff0000), width: 2),
        ),
      );
    }
  }

  // Axis ticks + grid. Every tick draws a grid line; labels thin out when
  // they would collide.
  final ticks = _ticks(
    minDate,
    maxDate,
    interval: config.tickInterval,
    weekday: _weekdays[config.weekday] ?? DateTime.sunday,
  );
  final fmt =
      chart.axisFormat ??
      config.axisFormat ??
      _defaultAxisFormat(minDate, maxDate, chart.dateFormat);
  var labelEvery = 1;
  if (ticks.length > 1) {
    final spacing = xOf(ticks[1]) - xOf(ticks[0]);
    final labelW = measurer
        .measure(formatGanttDate(ticks.first, fmt), baseStyle)
        .width;
    labelEvery = math.max(1, ((labelW + 12) / spacing).ceil());
  }
  final gridNodes = <SceneNode>[];
  for (var i = 0; i < ticks.length; i++) {
    final tick = ticks[i];
    final x = xOf(tick);
    gridNodes.add(
      SceneShape(
        geometry: PathGeometry([
          MoveTo(Point(x, chartTop - config.gridLineStartPadding)),
          LineTo(Point(x, chartBottom + 4)),
        ]),
        stroke: const SceneStroke(color: _gridColor, width: 1),
      ),
    );
    if (i % labelEvery != 0) continue;
    final label = formatGanttDate(tick, fmt);
    final size = measurer.measure(label, baseStyle);
    nodes.add(
      SceneText(
        text: label,
        bounds: Rect.fromLTWH(
          x - size.width / 2,
          chartBottom + 6,
          size.width,
          size.height,
        ),
        style: baseStyle,
        color: theme.textColor,
      ),
    );
    if (config.topAxis) {
      nodes.add(
        SceneText(
          text: label,
          bounds: Rect.fromLTWH(
            x - size.width / 2,
            chartTop - 12 - size.height,
            size.width,
            size.height,
          ),
          style: baseStyle,
          color: theme.textColor,
        ),
      );
    }
  }
  // Scene order is paint order for both Flutter and SVG. Mermaid.js paints
  // excluded-day shading first, then grid lines, section bands and opaque task
  // bars. Keep that order so task fills cover the grid without hiding it under
  // excluded-day shading.
  nodes.insertAll(overlays.length, gridNodes);

  // Title: fixed font-size 18, centered on the full chart width (upstream
  // titleText at (w/2, titleTopMargin)).
  final title = chart.title;
  if (title != null && title.isNotEmpty) {
    final style = SceneTextStyle(
      fontFamily: theme.fontFamily,
      fontSize: 18,
      fontWeight: 700,
    );
    final size = measurer.measure(title, style);
    final topAxisHeight = config.topAxis
        ? measurer.measure('0', baseStyle).height + 18
        : 0.0;
    // Full chart width includes the right padding (mirrors leftPadding).
    final fullWidth = gutter + chartWidth + config.rightPadding;
    nodes.add(
      SceneText(
        text: title,
        bounds: Rect.fromLTWH(
          fullWidth / 2 - size.width / 2,
          chartTop - size.height - config.titleTopMargin - topAxisHeight,
          size.width,
          size.height,
        ),
        style: style,
        color: theme.titleColor,
      ),
    );
  }

  final bounds = sceneBounds(nodes) ?? const Rect.fromLTWH(0, 0, 100, 60);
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

/// Ticks at natural boundaries; density tracks mermaid's d3 auto ticks
/// (roughly one tick per 45-90px of chart).
const _weekdays = <String, int>{
  'monday': DateTime.monday,
  'tuesday': DateTime.tuesday,
  'wednesday': DateTime.wednesday,
  'thursday': DateTime.thursday,
  'friday': DateTime.friday,
  'saturday': DateTime.saturday,
  'sunday': DateTime.sunday,
};

Map<GanttTask, int> _compactTaskRows(List<GanttTask> tasks) {
  final rows = <GanttTask, int>{};
  final rowEnds = <DateTime>[];
  final sorted = tasks.toList()
    ..sort((a, b) {
      final start = a.start.compareTo(b.start);
      return start != 0 ? start : a.renderEnd.compareTo(b.renderEnd);
    });
  for (final task in sorted) {
    var row = rowEnds.indexWhere((end) => !task.start.isBefore(end));
    if (row < 0) {
      row = rowEnds.length;
      rowEnds.add(_compactEnd(task));
    } else {
      rowEnds[row] = _compactEnd(task);
    }
    rows[task] = row;
  }
  return rows;
}

DateTime _compactEnd(GanttTask task) => task.renderEnd.isAfter(task.start)
    ? task.renderEnd
    : task.start.add(const Duration(microseconds: 1));

List<DateTime> _ticks(
  DateTime min,
  DateTime max, {
  String? interval,
  int weekday = DateTime.sunday,
}) {
  if (interval != null) {
    final match = _tickIntervalSpec.firstMatch(interval)!;
    final count = int.parse(match.group(1)!);
    final unit = match.group(2)!;
    final out = <DateTime>[];
    var tick = min;
    Duration? duration;
    switch (unit) {
      case 'millisecond':
        duration = Duration(milliseconds: count);
      case 'second':
        duration = Duration(seconds: count);
      case 'minute':
        duration = Duration(minutes: count);
      case 'hour':
        duration = Duration(hours: count);
      case 'day':
        duration = Duration(days: count);
        final base = DateTime(1970);
        final day = DateTime(min.year, min.month, min.day);
        final remainder = day.difference(base).inDays % count;
        tick = day.subtract(Duration(days: remainder));
      case 'week':
        final day = DateTime(min.year, min.month, min.day);
        tick = day.subtract(
          Duration(days: (day.weekday - weekday) % DateTime.daysPerWeek),
        );
        final epoch = DateTime(1970);
        final epochWeekdayOffset =
            (weekday - epoch.weekday) % DateTime.daysPerWeek;
        final epochAnchor = epoch.add(Duration(days: epochWeekdayOffset));
        final weeks =
            tick.difference(epochAnchor).inDays ~/ DateTime.daysPerWeek;
        tick = tick.subtract(
          Duration(days: (weeks % count) * DateTime.daysPerWeek),
        );
      case 'month':
        final monthIndex = min.year * 12 + min.month - 1;
        final aligned = monthIndex - monthIndex % count;
        tick = DateTime(aligned ~/ 12, aligned % 12 + 1);
      default:
        break;
    }
    if (duration != null) {
      final stepMs = duration.inMilliseconds;
      final alignedMs =
          min.millisecondsSinceEpoch - min.millisecondsSinceEpoch % stepMs;
      tick = DateTime.fromMillisecondsSinceEpoch(alignedMs);
    }
    DateTime advance(DateTime value) => unit == 'month'
        ? DateTime(value.year, value.month + count)
        : value.add(duration ?? Duration(days: count * 7));
    while (tick.isBefore(min)) {
      tick = advance(tick);
    }
    while (!tick.isAfter(max)) {
      out.add(tick);
      tick = advance(tick);
    }
    return out;
  }
  return _d3TimeTicks(min, max);
}

/// d3-time `tickIntervals`: (unit, step, approximate duration in ms).
const _second = 1000, _minute = 60 * _second, _hour = 60 * _minute;
const _day = 24 * _hour, _week = 7 * _day, _month = 30 * _day;
const _year = 365 * _day;
const _tickIntervals = <(String, int, int)>[
  ('second', 1, _second),
  ('second', 5, 5 * _second),
  ('second', 15, 15 * _second),
  ('second', 30, 30 * _second),
  ('minute', 1, _minute),
  ('minute', 5, 5 * _minute),
  ('minute', 15, 15 * _minute),
  ('minute', 30, 30 * _minute),
  ('hour', 1, _hour),
  ('hour', 3, 3 * _hour),
  ('hour', 6, 6 * _hour),
  ('hour', 12, 12 * _hour),
  ('day', 1, _day),
  ('day', 2, 2 * _day),
  ('week', 1, _week),
  ('month', 1, _month),
  ('month', 3, 3 * _month),
  ('year', 1, _year),
];

/// d3-array `tickStep`.
double _tickStep(double start, double stop, int count) {
  final step0 = (stop - start).abs() / count;
  var step1 = math.pow(10, (math.log(step0) / math.ln10).floor()).toDouble();
  final error = step0 / step1;
  if (error >= math.sqrt(50)) {
    step1 *= 10;
  } else if (error >= math.sqrt(10)) {
    step1 *= 5;
  } else if (error >= math.sqrt(2)) {
    step1 *= 2;
  }
  return step1;
}

/// Port of d3 `scaleTime().domain([min, max]).ticks()` (count 10), which
/// mermaid.js gantt uses when no `tickInterval` is set: picks the interval
/// closest to span / 10 and returns its boundaries inside the domain, in
/// local time.
List<DateTime> _d3TimeTicks(DateTime min, DateTime max) {
  const count = 10;
  final startMs = min.millisecondsSinceEpoch;
  final stopMs = max.millisecondsSinceEpoch;
  final target = (stopMs - startMs).abs() / count;
  var i = 0;
  while (i < _tickIntervals.length && _tickIntervals[i].$3 <= target) {
    i++;
  }
  final String unit;
  final int step;
  if (i == _tickIntervals.length) {
    unit = 'year';
    step = math.max(
      1,
      _tickStep(startMs / _year, stopMs / _year, count).round(),
    );
  } else if (i == 0) {
    unit = 'millisecond';
    step = math.max(
      1,
      _tickStep(startMs.toDouble(), stopMs.toDouble(), count).round(),
    );
  } else {
    final pick =
        target / _tickIntervals[i - 1].$3 < _tickIntervals[i].$3 / target
        ? _tickIntervals[i - 1]
        : _tickIntervals[i];
    unit = pick.$1;
    step = pick.$2;
  }

  // Floor of [min] to the unit, then walk unit by unit, keeping boundaries
  // whose field is a multiple of [step] (d3 `interval.every`).
  DateTime floor(DateTime d) => switch (unit) {
    'millisecond' => d,
    'second' => DateTime(d.year, d.month, d.day, d.hour, d.minute, d.second),
    'minute' => DateTime(d.year, d.month, d.day, d.hour, d.minute),
    'hour' => DateTime(d.year, d.month, d.day, d.hour),
    'day' => DateTime(d.year, d.month, d.day),
    'week' => DateTime(d.year, d.month, d.day - d.weekday % 7),
    'month' => DateTime(d.year, d.month),
    _ => DateTime(d.year),
  };
  DateTime next(DateTime d) => switch (unit) {
    'millisecond' => d.add(Duration(milliseconds: step)),
    'second' => DateTime(
      d.year,
      d.month,
      d.day,
      d.hour,
      d.minute,
      d.second + 1,
    ),
    'minute' => DateTime(d.year, d.month, d.day, d.hour, d.minute + 1),
    'hour' => DateTime(d.year, d.month, d.day, d.hour + 1),
    'day' => DateTime(d.year, d.month, d.day + 1),
    'week' => DateTime(d.year, d.month, d.day + 7),
    'month' => DateTime(d.year, d.month + 1),
    _ => DateTime(d.year + 1),
  };
  bool keep(DateTime d) => switch (unit) {
    'millisecond' => d.millisecondsSinceEpoch % step == 0,
    'second' => d.second % step == 0,
    'minute' => d.minute % step == 0,
    'hour' => d.hour % step == 0,
    'day' => (d.day - 1) % step == 0,
    'week' => true,
    'month' => (d.month - 1) % step == 0,
    _ => d.year % step == 0,
  };

  var tick = floor(min);
  if (unit == 'millisecond') {
    tick = DateTime.fromMillisecondsSinceEpoch((startMs / step).ceil() * step);
  }
  final out = <DateTime>[];
  while (!tick.isAfter(max) && out.length < 1000) {
    if (!tick.isBefore(min) && keep(tick)) out.add(tick);
    tick = next(tick);
  }
  return out;
}

String _defaultAxisFormat(DateTime min, DateTime max, String? dateFormat) {
  // Upstream makeGrid uses %d when dateFormat === 'D'.
  if (dateFormat == 'D') return '%d';
  final span = max.difference(min);
  if (span <= const Duration(days: 2)) return '%H:%M';
  // Upstream default axisFormat (config.schema.yaml).
  return '%Y-%m-%d';
}
