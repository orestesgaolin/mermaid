/// Hand-written parser for mermaid gantt charts.
///
/// Grammar reference: upstream `gantt/parser/gantt.jison` + ganttDb.ts task
/// metadata resolution (tags, ids, `after` dependencies, durations).
library;

import '../../detect.dart';
import '../../parse_error.dart';
import 'gantt_dates.dart';
import 'gantt_model.dart';

final _ganttHeader = RegExp(r'^gantt\b');
final _dateFormatLine = RegExp(r'^dateFormat\s+(.+)$');
final _axisFormatLine = RegExp(r'^axisFormat\s+(.+)$');
final _titleLine = RegExp(r'^title\s+(.+)$');
final _sectionLine = RegExp(r'^section\s+(.+)$');
final _excludesLine = RegExp(r'^excludes\s+(.+)$');
final _listSeparator = RegExp(r'[\s,]+');
final _includesLine = RegExp(r'^includes\s+(.+)$');
final _todayMarkerLine = RegExp(r'^todayMarker\s+(.+)$');
final _inclusiveEndDatesLine = RegExp(r'^inclusiveEndDates\b');
final _ignoredSettingLine = RegExp(
  r'^('
  r'topAxis|weekday|tickInterval|displayMode|compact|'
  r'click|link|call|acc(Title|Descr))\b',
);
final _taskTag = RegExp(r'^(active|done|crit|milestone|vert)$');
final _whitespaceRun = RegExp(r'\s+');

GanttChart parseGanttChart(String source) {
  final frontTitle = frontmatterTitle(source);
  return _GanttParser(stripMetadata(source), frontTitle).parse();
}

class _GanttParser {
  _GanttParser(this.text, this.frontTitle);

  final String text;
  final String? frontTitle;

  String? title;
  String? axisFormat;
  var dateFormat = 'YYYY-MM-DD';
  final sections = <(String, List<_PendingTask>)>[];
  final _pending = <_PendingTask>[];
  final _byId = <String, _PendingTask>{};
  var _autoId = 0;
  final _excludeWeekdays = <int>{};
  final _excludeDates = <DateTime>{};
  final _includeDates = <DateTime>{};
  var _todayMarkerOff = false;
  var _inclusiveEndDates = false;

  GanttChart parse() {
    title = frontTitle;
    final lines = text.split('\n');
    var seenHeader = false;
    for (var i = 0; i < lines.length; i++) {
      var line = lines[i].trim();
      final comment = line.indexOf('%%');
      if (comment >= 0) line = line.substring(0, comment).trim();
      if (line.isEmpty) continue;
      if (!seenHeader) {
        if (!_ganttHeader.hasMatch(line)) {
          throw MermaidParseException('expected "gantt" header', line: i + 1);
        }
        seenHeader = true;
        continue;
      }
      _parseStatement(line, i + 1);
    }
    if (!seenHeader) {
      throw const MermaidParseException('empty gantt source');
    }
    _resolveTasks();
    return GanttChart(
      sections: [
        for (final (name, tasks) in sections)
          if (tasks.isNotEmpty)
            GanttSection(name: name, tasks: [for (final t in tasks) t.task!]),
      ],
      title: title,
      axisFormat: axisFormat,
      dateFormat: dateFormat,
      excludeWeekdays: _excludeWeekdays,
      excludeDates: _excludeDates,
      todayMarkerOff: _todayMarkerOff,
    );
  }

  static const _weekdayNames = {
    'monday': 1,
    'tuesday': 2,
    'wednesday': 3,
    'thursday': 4,
    'friday': 5,
    'saturday': 6,
    'sunday': 7,
  };

  void _parseStatement(String line, int n) {
    Match? m;

    m = _dateFormatLine.firstMatch(line);
    if (m != null) {
      dateFormat = m.group(1)!.trim();
      return;
    }
    m = _axisFormatLine.firstMatch(line);
    if (m != null) {
      axisFormat = m.group(1)!.trim();
      return;
    }
    m = _titleLine.firstMatch(line);
    if (m != null) {
      title = m.group(1)!.trim();
      return;
    }
    m = _sectionLine.firstMatch(line);
    if (m != null) {
      sections.add((m.group(1)!.trim(), []));
      return;
    }
    m = _excludesLine.firstMatch(line);
    if (m != null) {
      for (final raw in m.group(1)!.split(_listSeparator)) {
        final tok = raw.trim().toLowerCase();
        if (tok == 'weekends') {
          _excludeWeekdays.addAll({6, 7});
        } else if (_weekdayNames.containsKey(tok)) {
          _excludeWeekdays.add(_weekdayNames[tok]!);
        } else {
          final d = parseGanttDate(raw.trim(), dateFormat);
          if (d != null) _excludeDates.add(DateTime(d.year, d.month, d.day));
        }
      }
      return;
    }
    m = _includesLine.firstMatch(line);
    if (m != null) {
      // Dates listed here are never treated as excluded (override excludes).
      for (final raw in m.group(1)!.split(_listSeparator)) {
        final d = parseGanttDate(raw.trim(), dateFormat);
        if (d != null) _includeDates.add(DateTime(d.year, d.month, d.day));
      }
      return;
    }
    m = _todayMarkerLine.firstMatch(line);
    if (m != null) {
      if (m.group(1)!.trim().toLowerCase() == 'off') _todayMarkerOff = true;
      return;
    }
    if (_inclusiveEndDatesLine.hasMatch(line)) {
      _inclusiveEndDates = true;
      return;
    }
    // Recognized-but-unsupported settings: parsed and ignored.
    if (_ignoredSettingLine.hasMatch(line)) {
      return;
    }

    final colon = line.indexOf(':');
    if (colon > 0) {
      _parseTask(
        line.substring(0, colon).trim(),
        line.substring(colon + 1).trim(),
        n,
      );
      return;
    }

    throw MermaidParseException('unrecognized statement "$line"', line: n);
  }

  /// Records a task line; dates are resolved after the whole source is read
  /// (see [_resolveTasks]).
  void _parseTask(String name, String meta, int n) {
    final task = _PendingTask(
      name,
      meta,
      _pending.isEmpty ? null : _pending.last,
    );
    _pending.add(task);
    if (sections.isEmpty) sections.add(('', []));
    sections.last.$2.add(task);
  }

  /// Port of upstream ganttDb `getTasks`/`compileTasks`: tasks are compiled
  /// in declaration order over up to 10 passes, and a task whose start
  /// depends on a task that is not compiled yet (`after a1` naming a later
  /// line, or the previous task) waits for the next pass. Anything still
  /// open after that is compiled with the unresolved references dropped.
  void _resolveTasks() {
    for (final task in _pending) {
      _splitMeta(task);
      if (task.id != null) _byId[task.id!] = task;
    }
    for (var pass = 0; pass <= 10; pass++) {
      var open = false;
      for (final task in _pending) {
        if (task.task != null) continue;
        task.task = _compile(task, force: pass == 10);
        if (task.task == null) open = true;
      }
      if (!open) break;
    }
  }

  /// Splits the metadata into tags, the optional id and the timing parts.
  void _splitMeta(_PendingTask t) {
    final parts = t.meta.split(',').map((p) => p.trim()).toList();
    while (parts.isNotEmpty && _taskTag.hasMatch(parts.first)) {
      switch (parts.removeAt(0)) {
        case 'active':
          t.active = true;
        case 'done':
          t.done = true;
        case 'crit':
          t.crit = true;
        case 'vert':
          t.vert = true;
        default:
          t.milestone = true;
      }
    }
    // The first remaining part may be an id: it is one when it's neither a
    // date, a duration, nor an `after` clause, and more parts follow.
    if (parts.length > 1 &&
        parseGanttDate(parts.first, dateFormat) == null &&
        parseGanttDuration(parts.first) == null &&
        !parts.first.startsWith('after ') &&
        !parts.first.startsWith('until ')) {
      t.id = parts.removeAt(0);
    }
    t.id ??= 'task${_autoId++}';
    t.parts = parts;
  }

  /// The task for [t], or null while its start depends on a task that is
  /// not compiled yet (unless [force]).
  GanttTask? _compile(_PendingTask t, {required bool force}) {
    DateTime? start;
    DateTime? end;
    Duration? duration;
    final previousEnd = t.previous?.task?.end;
    var startsAfterPrevious = true;

    for (final part in t.parts) {
      if (part.isEmpty) continue;
      if (part.startsWith('after ')) {
        startsAfterPrevious = false;
        // Latest end among the referenced tasks.
        DateTime? latest;
        for (final ref in part.substring(6).split(_whitespaceRun)) {
          final target = _byId[ref];
          if (target == null) continue;
          final targetEnd = target.task?.end;
          if (targetEnd == null) {
            if (!force) return null;
            continue;
          }
          if (latest == null || targetEnd.isAfter(latest)) latest = targetEnd;
        }
        if (latest == null && previousEnd == null && t.previous != null) {
          if (!force) return null;
        }
        start = latest ?? previousEnd ?? DateTime(2024);
        continue;
      }
      final date = parseGanttDate(part, dateFormat);
      if (date != null) {
        if (start == null) {
          start = date;
          startsAfterPrevious = false;
        } else {
          end = date;
        }
        continue;
      }
      final dur = parseGanttDuration(part);
      if (dur != null) {
        duration = dur;
        continue;
      }
      // Unparseable metadata (typos, exotic dateFormats) is ignored, like
      // upstream's lenient task resolution; sequencing fallbacks apply.
    }
    if (startsAfterPrevious && t.previous != null && previousEnd == null) {
      if (!force) return null;
    }

    // An explicit end date is a "manual" end and is never adjusted for
    // excludes; only duration/default-derived ends are.
    final manualEnd = end != null;
    // `inclusiveEndDates`: a manually-supplied end date is inclusive, so the
    // bar runs through the end of that day (+1 day). Upstream ganttDb.
    if (manualEnd && _inclusiveEndDates) {
      end = end.add(const Duration(days: 1));
    }
    start ??= previousEnd ?? DateTime(2024);
    end ??= duration != null
        ? start.add(duration)
        : start.add(const Duration(days: 1));
    if (t.milestone) end = start;

    // Push the end past excluded days so a duration-based task keeps its full
    // count of working days. Matches upstream checkTaskDates/fixTaskDates:
    // `renderEnd` stays at the original (unextended) end, while `end` (used by
    // `after` dependents and the axis domain) moves forward.
    var renderEnd = end;
    if (!t.milestone && !manualEnd && _hasExcludes) {
      (end, renderEnd) = _fixTaskDates(start, end);
    }

    return GanttTask(
      id: t.id!,
      name: t.name,
      start: start,
      end: end,
      renderEnd: renderEnd,
      active: t.active,
      done: t.done,
      crit: t.crit,
      milestone: t.milestone,
      vert: t.vert,
    );
  }

  bool get _hasExcludes =>
      _excludeWeekdays.isNotEmpty || _excludeDates.isNotEmpty;

  /// Whether [d]'s calendar day is excluded (weekend/weekday/specific date),
  /// unless overridden by an `includes` date.
  bool _isExcluded(DateTime d) {
    final day = DateTime(d.year, d.month, d.day);
    if (_includeDates.contains(day)) return false;
    return _excludeWeekdays.contains(d.weekday) || _excludeDates.contains(day);
  }

  /// Port of upstream `fixTaskDates`: walk the day after [start] up to [end];
  /// every excluded day inside that window pushes [end] forward by one day so
  /// the task spans its full working-day count. Returns the extended sequencing
  /// end and the render end (original end, frozen at the first excluded day).
  (DateTime, DateTime) _fixTaskDates(DateTime start, DateTime end) {
    var endTime = end;
    var renderEnd = end;
    var invalid = false;
    final maxEnd = end.add(const Duration(days: 10000));
    var cur = start.add(const Duration(days: 1));
    while (!cur.isAfter(endTime)) {
      if (!invalid) renderEnd = endTime;
      invalid = _isExcluded(cur);
      if (invalid) {
        endTime = endTime.add(const Duration(days: 1));
        // Guard against an all-excluded calendar (upstream throws; we cap).
        if (endTime.isAfter(maxEnd)) break;
      }
      cur = cur.add(const Duration(days: 1));
    }
    return (endTime, renderEnd);
  }
}

/// A task line waiting for its dates to be resolved.
class _PendingTask {
  _PendingTask(this.name, this.meta, this.previous);

  final String name;
  final String meta;

  /// The task declared just before this one; an implicit start follows it.
  final _PendingTask? previous;
  String? id;
  List<String> parts = const [];
  var active = false, done = false, crit = false, milestone = false;
  var vert = false;
  GanttTask? task;
}
