/// Minimal date parsing/formatting for gantt charts — covers the dateFormat
/// and axisFormat subsets that real-world mermaid gantt sources use, without
/// a dayjs-equivalent dependency.
library;

final _durationSpec = RegExp(r'^(\d+(?:\.\d+)?)(ms|s|m|h|d|w)$');

/// dayjs customParseFormat tokens, longest first, with the pattern each one
/// matches (`match1to2` is greedy and does not backtrack, as in dayjs).
const _dateTokens = <(String, String)>[
  ('YYYY', r'\d{4}'),
  ('SSS', r'\d{3}'),
  ('YY', r'\d\d'),
  ('MM', r'\d\d?'),
  ('DD', r'\d\d?'),
  ('HH', r'\d\d?'),
  ('hh', r'\d\d?'),
  ('mm', r'\d\d?'),
  ('ss', r'\d\d?'),
  ('SS', r'\d\d'),
  ('M', r'\d\d?'),
  ('D', r'\d\d?'),
  ('H', r'\d\d?'),
  ('h', r'\d\d?'),
  ('m', r'\d\d?'),
  ('s', r'\d\d?'),
  ('S', r'\d'),
  ('X', r'[+-]?\d+(?:\.\d+)?'),
  ('x', r'[+-]?\d+'),
  ('A', r'[AaPp][Mm]'),
  ('a', r'[AaPp][Mm]'),
];

/// Parses [text] according to a dayjs-style [format] (the customParseFormat
/// subset mermaid gantt sources use: `YYYY YY M MM D DD H HH h hh m mm s ss
/// S SS SSS X x A a` with literal separators). Fields the format leaves out
/// default to 1970-01-01 00:00:00, so `dateFormat s` places tasks by second.
/// Returns null when the text does not match.
DateTime? parseGanttDate(String text, String format) {
  final values = <String, num>{};
  var ti = 0; // index in text
  var fi = 0; // index in format
  while (fi < format.length) {
    (String, String)? token;
    for (final t in _dateTokens) {
      if (format.startsWith(t.$1, fi)) {
        token = t;
        break;
      }
    }
    if (token != null) {
      final m = RegExp(token.$2).matchAsPrefix(text, ti);
      if (m == null) return null;
      final raw = m.group(0)!;
      values[token.$1] = token.$1 == 'A' || token.$1 == 'a'
          ? (raw.toLowerCase() == 'pm' ? 1 : 0)
          : num.parse(raw);
      ti = m.end;
      fi += token.$1.length;
    } else {
      if (ti >= text.length || text[ti] != format[fi]) return null;
      ti++;
      fi++;
    }
  }
  if (ti != text.length) return null;
  if (values['X'] case final seconds?) {
    return DateTime.fromMillisecondsSinceEpoch((seconds * 1000).round());
  }
  if (values['x'] case final millis?) {
    return DateTime.fromMillisecondsSinceEpoch(millis.toInt());
  }
  int field(List<String> keys, int fallback) {
    for (final k in keys) {
      if (values[k] case final v?) return v.toInt();
    }
    return fallback;
  }

  var year = field(['YYYY'], 1970);
  if (values['YY'] case final yy?) {
    // dayjs: two-digit years above 68 are 19xx.
    year = yy.toInt() + (yy > 68 ? 1900 : 2000);
  }
  var hour = field(['HH', 'H', 'hh', 'h'], 0);
  final pm = values['A'] ?? values['a'];
  if (pm != null) {
    if (pm == 1 && hour < 12) hour += 12;
    if (pm == 0 && hour == 12) hour = 0;
  }
  final fraction = values['SSS'] ?? values['SS'] ?? values['S'];
  final millis = fraction == null
      ? 0
      : values.containsKey('SSS')
      ? fraction.toInt()
      : values.containsKey('SS')
      ? fraction.toInt() * 10
      : fraction.toInt() * 100;
  return DateTime(
    year,
    field(['MM', 'M'], 1),
    field(['DD', 'D'], 1),
    hour,
    field(['mm', 'm'], 0),
    field(['ss', 's'], 0),
    millis,
  );
}

/// Parses durations like `30m`, `4h`, `1d`, `2w` (mermaid taskDuration).
Duration? parseGanttDuration(String text) {
  final m = _durationSpec.firstMatch(text.trim());
  if (m == null) return null;
  final v = double.parse(m.group(1)!);
  return switch (m.group(2)!) {
    'ms' => Duration(microseconds: (v * 1000).round()),
    's' => Duration(milliseconds: (v * 1000).round()),
    'm' => Duration(milliseconds: (v * 60 * 1000).round()),
    'h' => Duration(milliseconds: (v * 3600 * 1000).round()),
    'd' => Duration(milliseconds: (v * 24 * 3600 * 1000).round()),
    _ => Duration(milliseconds: (v * 7 * 24 * 3600 * 1000).round()),
  };
}

const _monthsShort = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];
const _daysShort = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _monthsLong = [
  'January', 'February', 'March', 'April', 'May', 'June', //
  'July', 'August', 'September', 'October', 'November', 'December',
];
const _daysLong = [
  'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', //
  'Sunday',
];

/// strftime-lite used for axis labels (d3-time-format tokens): %Y %y %m %d
/// %e %j %b %B %a %A %w %H %I %p %M %S %L plus literal characters.
String formatGanttDate(DateTime d, String format) {
  final out = StringBuffer();
  for (var i = 0; i < format.length; i++) {
    if (format[i] != '%' || i + 1 >= format.length) {
      out.write(format[i]);
      continue;
    }
    i++;
    out.write(switch (format[i]) {
      'Y' => d.year.toString().padLeft(4, '0'),
      'm' => d.month.toString().padLeft(2, '0'),
      'd' => d.day.toString().padLeft(2, '0'),
      'e' => d.day.toString(),
      'b' => _monthsShort[d.month - 1],
      'a' => _daysShort[d.weekday - 1],
      'B' => _monthsLong[d.month - 1],
      'A' => _daysLong[d.weekday - 1],
      'y' => (d.year % 100).toString().padLeft(2, '0'),
      'j' => (d.difference(DateTime(d.year)).inDays + 1).toString().padLeft(
        3,
        '0',
      ),
      'H' => d.hour.toString().padLeft(2, '0'),
      'I' => ((d.hour + 11) % 12 + 1).toString().padLeft(2, '0'),
      'p' => d.hour < 12 ? 'AM' : 'PM',
      'M' => d.minute.toString().padLeft(2, '0'),
      'S' => d.second.toString().padLeft(2, '0'),
      'L' => d.millisecond.toString().padLeft(3, '0'),
      'w' => (d.weekday % 7).toString(),
      '%' => '%',
      _ => format[i],
    });
  }
  return out.toString();
}
