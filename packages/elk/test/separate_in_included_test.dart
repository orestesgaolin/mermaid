/// A SEPARATE_CHILDREN compound inside an INCLUDE_CHILDREN hierarchy is laid
/// out on its own first (ELK's RecursiveGraphLayoutEngine), so its connected
/// components are split and packed in rows. Mermaid state diagrams rely on
/// this for concurrency regions.
library;

import 'dart:convert';
import 'dart:io';

import 'package:elk/elk.dart';
import 'package:test/test.dart';

void main() {
  final fixture = [
    File('test/fixtures/separate_in_included_elkjs.json'),
    File('packages/elk/test/fixtures/separate_in_included_elkjs.json'),
  ].firstWhere((file) => file.existsSync());
  final data = jsonDecode(fixture.readAsStringSync()) as Map<String, dynamic>;

  test('elkjs ${data['elkjsVersion']}: separate compound packs its '
      'components in rows', () {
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
    for (final MapEntry(key: id, value: box) in expected.entries) {
      expect(actual[id], box, reason: '$id x, y, width, height');
    }
  });
}
