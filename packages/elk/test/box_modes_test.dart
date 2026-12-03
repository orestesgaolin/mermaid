import 'package:elk/elk.dart';
import 'package:test/test.dart';

import 'support/provider_fixture.dart';

void main() {
  for (final sample in providerFixture('box_modes') as List) {
    final graph = ElkGraph.fromJson(sample['input'] as Map<String, dynamic>);
    final mode = graph.layoutOptions.option('box.packingMode');
    final expand = graph.layoutOptions.option('expandNodes');
    test('box $mode expandNodes=$expand matches elkjs rectangles', () {
      final result = const Elk().layout(graph);
      expect(result.width, closeTo(sample['width'] as num, 1e-6));
      expect(result.height, closeTo(sample['height'] as num, 1e-6));
      expect(result.children, hasLength((sample['rectangles'] as List).length));
      for (final (i, n) in result.children.indexed) {
        final expected = sample['rectangles'][i] as List;
        for (final (j, actual) in [n.x, n.y, n.width, n.height].indexed) {
          expect(
            actual,
            closeTo(expected[j] as num, 1e-6),
            reason: 'node ${n.id}, coordinate $j',
          );
        }
      }
    });
  }
}
