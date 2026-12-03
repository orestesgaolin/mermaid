import 'package:elk/elk.dart';
import 'package:test/test.dart';

import 'support/provider_fixture.dart';
import 'support/public_geometry.dart';

// Sampled from Java ELK 0.12.2. Each flat example changes an edge route when
// the group, preferred type, long-edge or port-order option changes.
void main() {
  for (final sample in providerFixture('group_model_order_jvm') as List) {
    test('${sample['name']} matches Java ELK 0.12.2', () {
      final graph = ElkGraph.fromJson(sample['input']);
      if (sample['error'] == true) {
        expect(() => const Elk().layout(graph), throwsUnsupportedError);
      } else {
        expect(
          publicGeometry(const Elk().layout(graph), withOptionsFrom: graph),
          _coordinates(sample['geometry']),
        );
      }
    });
  }
}

Object _coordinates(dynamic expected) => switch (expected) {
  num value => closeTo(value, 1e-6),
  List values => values.map(_coordinates).toList(),
  Map values => values.map((k, v) => MapEntry(k, _coordinates(v))),
  _ => throw StateError('Unexpected fixture value $expected'),
};
