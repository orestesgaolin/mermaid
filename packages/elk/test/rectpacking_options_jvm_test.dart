import 'package:elk/elk.dart';
import 'package:test/test.dart';

import 'support/provider_fixture.dart';

void main() {
  // Captured by passing each graph to ELK 0.12.2 RecursiveGraphLayoutEngine
  // through tool/experiments/elk_java_to_dart/public_layout/JsonLayout.java.
  final cases = providerFixture('rectpacking_options_jvm') as List;
  for (final c in cases) {
    test('rectpacking JVM geometry for ${c['name']}', () {
      final result = const Elk().layout(ElkGraph.fromJson(c['graph']));
      expect([result.width, result.height], c['bounds']);
      final nodes = result.children;
      expect([for (final n in nodes) n.id], (c['nodes'] as Map).keys);
      for (final n in nodes) {
        expect([n.x, n.y, n.width, n.height], c['nodes'][n.id], reason: n.id);
      }
    });
  }
  for (final c in providerFixture('rectpacking_nested_jvm') as List) {
    test('resizes compounds and aligns contents ${c['name']}', () {
      final result = const Elk().layout(ElkGraph.fromJson(c['graph']));
      expect([result.width, result.height], c['bounds']);
      Map<String, Object?> geometry(ElkPositionedNode n) => {
        'id': n.id,
        'rect': [n.x, n.y, n.width, n.height],
        'currentPosition': n.rectPackingCurrentPosition?.toString(),
        'children': n.children.map(geometry).toList(),
      };
      expect(result.children.map(geometry).toList(), c['children']);
      expect(
        result.edges.single.sections.single.points.map((p) => [p.x, p.y]),
        c['edge'],
      );
      expect(result.nodesById['0']!.rectPackingCurrentPosition, 1);
    });
  }
}
