/// Every graph in an INCLUDE_CHILDREN hierarchy has its own random generator
/// (ELK's GraphConfigurator sets `new Random(randomSeed)` on each LGraph).
/// The barycenter heuristic of a nested graph must not draw from its
/// parent's generator, or the parent's tie-breaking perturbations change.
/// The input is the graph that mermaid.js 12.4.1 passes to elk.layout for a
/// class diagram with a namespace (DEPTH_FIRST cycle breaking, so no cycle
/// breaker creates the generators).
library;

import 'dart:convert';
import 'dart:io';

import 'package:elk/elk.dart';
import 'package:test/test.dart';

void main() {
  final fixture = [
    File('test/fixtures/nested_graph_random_elkjs.json'),
    File('packages/elk/test/fixtures/nested_graph_random_elkjs.json'),
  ].firstWhere((file) => file.existsSync());
  final data = jsonDecode(fixture.readAsStringSync()) as Map<String, dynamic>;

  test('elkjs ${data['elkjsVersion']}: nested graph sweeps with its own '
      'random generator', () {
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
    // Within 1e-6, like the Java comparison: one coordinate differs from
    // elkjs in the last bit.
    for (final MapEntry(key: id, value: box) in expected.entries) {
      expect(actual[id], [
        for (final v in box) closeTo(v, 1e-6),
      ], reason: '$id x, y, width, height');
    }
    // The order elkjs picks: Dog (with its note) left of Cat.
    expect(actual['Dog']![0], lessThan(actual['Cat']![0]));
  });
}
