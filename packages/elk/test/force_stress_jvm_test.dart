import 'package:elk/elk.dart';
import 'package:test/test.dart';

import 'support/provider_fixture.dart';
import 'support/reference_geometry.dart';

// Geometry from stock Java ELK 0.12.2, invoked with the JsonLayout driver in
// tool/experiments/elk_java_to_dart/public_layout. Each fixture includes the
// graph passed to the JVM. Port and label coordinates are parent-relative.
void main() {
  for (final sample in providerFixture('force_stress_jvm') as List) {
    test('${sample['name']} matches Java ELK 0.12.2', () {
      expectReferenceGeometry(sample as Map<String, dynamic>);
    });
  }

  for (final algorithm in ['force', 'stress']) {
    test('$algorithm rejects hyperedges as the JVM does', () {
      final g = ElkGraph.fromJson({
        'layoutOptions': {'elk.algorithm': algorithm},
        'children': [
          for (final id in ['a', 'b', 'c']) {'id': id},
        ],
        'edges': [
          {
            'id': 'e',
            'sources': ['a', 'b'],
            'targets': ['c'],
          },
        ],
      });
      expect(() => const Elk().layout(g), throwsUnsupportedError);
    });

    test('$algorithm requires a port side during node micro-layout', () {
      final g = ElkGraph.fromJson({
        'layoutOptions': {'elk.algorithm': algorithm},
        'children': [
          {
            'id': 'a',
            'ports': [
              {'id': 'p', 'width': 4, 'height': 6},
            ],
          },
        ],
      });
      expect(() => const Elk().layout(g), throwsArgumentError);
    });
  }
}
