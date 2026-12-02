/// A SEPARATE_CHILDREN compound without `elk.direction` is laid out with
/// ELK's own default direction (RIGHT, from the default aspect ratio in
/// LGraphUtil.getDirection), not with its parent's direction. A compound
/// that sets `elk.direction` keeps it.
library;

import 'dart:convert';
import 'dart:io';

import 'package:elk/elk.dart';
import 'package:test/test.dart';

void main() {
  final fixture = [
    File('test/fixtures/separate_default_direction_elkjs.json'),
    File('packages/elk/test/fixtures/separate_default_direction_elkjs.json'),
  ].firstWhere((file) => file.existsSync());
  final data = jsonDecode(fixture.readAsStringSync()) as Map<String, dynamic>;

  test('elkjs ${data['elkjsVersion']}: separate compound without a direction '
      'lays out RIGHT', () {
    final result = const ElkLayered().layout(
      ElkGraph.fromJson(Map<String, dynamic>.from(data['input'] as Map)),
    );
    final actual = <String, List<double>>{};
    void collect(List<ElkPositionedNode> nodes) {
      for (final node in nodes) {
        actual[node.id] = [node.x, node.y, node.width, node.height];
        collect(node.children);
      }
    }

    collect(result.children);
    final expected = (data['positions'] as Map).map(
      (id, box) => MapEntry(id as String, [
        for (final v in box as List) (v as num).toDouble(),
      ]),
    );
    // Within 1e-6, like the Java comparison.
    for (final MapEntry(key: id, value: box) in expected.entries) {
      expect(actual[id], [
        for (final v in box) closeTo(v, 1e-6),
      ], reason: '$id x, y, width, height');
    }
    // g has no direction: a and b side by side. h is DOWN: c above d.
    expect(actual['b']![0], greaterThan(actual['a']![0]));
    expect(actual['d']![1], greaterThan(actual['c']![1]));
  });
}
