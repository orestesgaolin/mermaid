import 'package:elk/elk.dart';
import 'package:test/test.dart';

import 'support/provider_fixture.dart';

void main() {
  for (final sample in providerFixture('force_stress_disco') as List) {
    test('${sample['name']} matches elkjs 0.12.2 coordinates and routes', () {
      const tolerance = 1e-6;
      final graph = ElkGraph.fromJson(sample['input'] as Map<String, dynamic>);
      final result = const Elk().layout(graph);
      expect(result.width, closeTo(sample['width'] as num, tolerance));
      expect(result.height, closeTo(sample['height'] as num, tolerance));
      for (final (i, node) in result.children.indexed) {
        expect(node.x, closeTo(sample['nodes'][i][0] as num, tolerance));
        expect(node.y, closeTo(sample['nodes'][i][1] as num, tolerance));
      }
      for (final (i, edge) in result.edges.indexed) {
        final labels = sample['labels'][i] as List;
        expect(edge.labels, hasLength(labels.length));
        for (final (j, label) in edge.labels.indexed) {
          expect(label.x, closeTo(labels[j][0] as num, tolerance));
          expect(label.y, closeTo(labels[j][1] as num, tolerance));
        }
        final expected = sample['sections'][i] as List;
        expect(edge.sections, hasLength(expected.length));
        for (final (j, section) in edge.sections.indexed) {
          expect(section.points, hasLength((expected[j] as List).length));
          for (final (k, p) in section.points.indexed) {
            expect(p.x, closeTo(expected[j][k][0] as num, tolerance));
            expect(p.y, closeTo(expected[j][k][1] as num, tolerance));
          }
        }
      }
    });
  }
}
