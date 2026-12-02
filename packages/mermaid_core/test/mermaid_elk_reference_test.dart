import 'dart:convert';

import 'package:mermaid_core/mermaid_core.dart';
import 'package:test/test.dart';

import 'support/fixtures.dart';

// Relative node centers measured in the SVGs returned by Mermaid.js. The
// reference run verified an elk.layered call for each of the ten inputs.
void main() {
  final reference = jsonDecode(readFixture('mermaid_elk_ordering.json')) as Map;
  final renderer = Mermaid(measurer: const ApproximateTextMeasurer());
  for (final example in reference['cases'] as List) {
    test('Mermaid.js ELK node order for ${example['name']}', () {
      final scene = renderer.render(example['source'] as String);
      final bounds = {
        for (final group in scene.nodes.whereType<SceneGroup>())
          if (group.id != null) group.id!: sceneBounds(group.children),
      };
      for (final axis in ['leftToRight', 'topToBottom']) {
        for (final chain in example[axis] as List) {
          for (var i = 1; i < chain.length; i++) {
            final a = bounds[chain[i - 1]]!.center;
            final b = bounds[chain[i]]!.center;
            final horizontal = axis == 'leftToRight';
            expect(
              horizontal ? a.x : a.y,
              lessThan(horizontal ? b.x : b.y),
              reason: '$axis: ${chain[i - 1]} before ${chain[i]}',
            );
          }
        }
      }
    });
  }
}
