import 'result.dart';

/// ELK vectors can be encoded as point objects or as a vector chain string.
List<ElkPoint> inputPoints(Object? value) {
  if (value is Map && value['x'] is num && value['y'] is num) {
    return [
      ElkPoint((value['x'] as num).toDouble(), (value['y'] as num).toDouble()),
    ];
  }
  if (value is List) return value.expand(inputPoints).toList();
  if (value is! String) return const [];
  final values = RegExp(
    r'[-+]?(?:\d*\.\d+|\d+)(?:[eE][-+]?\d+)?',
  ).allMatches(value).map((m) => double.parse(m[0]!)).toList();
  if (values.length.isOdd) return const [];
  return [
    for (var i = 0; i < values.length; i += 2)
      ElkPoint(values[i], values[i + 1]),
  ];
}
