import 'package:elk/elk.dart';
import 'package:test/test.dart';

import 'support/provider_fixture.dart';

void main() {
  final cases = providerFixture('vertiflex_reference') as List;
  for (final sample in cases) {
    test('VertiFlex ${sample['name']} matches Java ELK 0.12.2', () {
      final result = const Elk().layout(ElkGraph.fromJson(sample['input']));
      void compare(num actual, num reference) =>
          expect(actual, closeTo(reference, 1e-8));
      compare(result.width, sample['width']);
      compare(result.height, sample['height']);
      for (final (i, n) in result.children.indexed) {
        compare(n.x, sample['positions'][i][0]);
        compare(n.y, sample['positions'][i][1]);
      }
      for (final (i, edge) in result.edges.indexed) {
        final expected = sample['routes'][i] as List;
        final points = edge.sections.single.points;
        expect(points.length, expected.length);
        for (final (j, p) in points.indexed) {
          compare(p.x, expected[j][0]);
          compare(p.y, expected[j][1]);
        }
      }
    });
  }
}
