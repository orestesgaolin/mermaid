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
      if (sample['shapes'] case final List shapes) {
        void rect(List<double> actual, List reference) {
          for (var k = 0; k < actual.length; k++) {
            compare(actual[k], reference[k]);
          }
        }

        void labels(List<ElkPositionedLabel> actual, List reference) {
          expect(actual.length, reference.length);
          for (final (j, l) in actual.indexed) {
            rect([l.x, l.y, l.width, l.height], reference[j]);
          }
        }

        expect(result.children.length, shapes.length);
        for (final (i, n) in result.children.indexed) {
          final expected = shapes[i];
          rect([n.x, n.y, n.width, n.height], expected['rect']);
          labels(n.labels, expected['labels']);
          expect(n.ports.length, expected['ports'].length);
          for (final (j, p) in n.ports.indexed) {
            final rp = expected['ports'][j];
            expect(p.id, rp['id']);
            rect([p.x, p.y, p.width, p.height], rp['rect']);
            labels(p.labels, rp['labels']);
          }
        }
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
