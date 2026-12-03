import 'package:elk/elk.dart';
import 'package:test/test.dart';

import 'support/provider_fixture.dart';

void main() {
  final cases = providerFixture('spore_reference') as List;
  for (final c in cases) {
    // Java and elkjs break these equal-cost ties differently. The JVM
    // positions are exercised by shape_and_compaction_jvm_test.dart.
    if (const {'repeated growth', 'triangulated edges'}.contains(c['name'])) {
      continue;
    }
    test('SPOrE matches elkjs for ${c['name']}', () {
      final result = const Elk().layout(ElkGraph.fromJson(c['input']));
      expect(result.width, closeTo(c['width'], 1e-8));
      expect(result.height, closeTo(c['height'], 1e-8));
      for (final (i, n) in result.children.indexed) {
        expect(n.x, closeTo(c['positions'][i][0], 1e-8), reason: n.id);
        expect(n.y, closeTo(c['positions'][i][1], 1e-8), reason: n.id);
      }
    });
  }
}
