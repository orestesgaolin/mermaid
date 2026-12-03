import 'package:elk/elk.dart';
import 'package:test/test.dart';

import 'support/provider_fixture.dart';
import 'support/public_geometry.dart';

// Captured from Java ELK 0.12.2 with non-central anchors on both endpoints.
void main() {
  for (final sample in providerFixture('port_anchor_jvm') as List) {
    test('${sample['name']} matches Java ELK 0.12.2', () {
      final result = const Elk().layout(ElkGraph.fromJson(sample['input']));
      expect(publicGeometry(result), sample['geometry']);
    });
  }
}
