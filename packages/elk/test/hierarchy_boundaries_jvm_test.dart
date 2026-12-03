import 'package:elk/elk.dart';
import 'package:test/test.dart';

import 'support/public_geometry.dart';
import 'support/provider_fixture.dart';

void main() {
  final fixtures = [
    ...providerFixture('hierarchy_boundaries_jvm') as List,
    ...providerFixture('root_shapes_jvm') as List,
    ...providerFixture('section_identifiers_jvm') as List,
  ];
  for (final sample in fixtures) {
    test('stock JVM hierarchy ${sample['name']}', () {
      final graph = ElkGraph.fromJson(sample['graph']);
      if (sample['reject'] == true) {
        expect(() => const Elk().layout(graph), throwsUnsupportedError);
        return;
      }
      final geometry = publicGeometry(
        const Elk().layout(graph),
        sectionMetadata: true,
      );
      final expected = sample['geometry'] as Map;
      expect({
        for (final k in expected.keys) k: geometry[k],
      }, coordinates(expected));
    });
  }
}

Object coordinates(dynamic value) => switch (value) {
  String text => text,
  num n => closeTo(n, 1e-6),
  List list => list.map(coordinates).toList(),
  Map map => map.map((k, v) => MapEntry(k, coordinates(v))),
  _ => throw StateError('Unknown geometry value $value'),
};
