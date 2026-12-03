import 'package:elk/elk.dart';
import 'package:test/test.dart';

import 'support/provider_fixture.dart';

void main() {
  final cases = providerFixture('topdown_jvm') as Map;
  for (final entry in cases.entries) {
    test('top-down ${entry.key} matches stock Java ELK 0.12.2', () {
      final graph = ElkGraph.fromJson(
        entry.value['input'] as Map<String, dynamic>,
      );
      final actual = const Elk().layout(graph),
          expected = entry.value['output'] as Map;
      expect(actual.width, closeTo(expected['width'] as num? ?? 0, 1e-8));
      expect(actual.height, closeTo(expected['height'] as num? ?? 0, 1e-8));
      void check(List<ElkPositionedNode> nodes, List reference) {
        expect(nodes, hasLength(reference.length));
        for (final (i, n) in nodes.indexed) {
          final r = reference[i] as Map;
          expect(n.id, r['id']);
          for (final v in {
            'x': n.x,
            'y': n.y,
            'width': n.width,
            'height': n.height,
          }.entries) {
            expect(
              v.value,
              closeTo(r[v.key] as num? ?? 0, 1e-8),
              reason: '${n.id} ${v.key}',
            );
          }
          final scale = r['layoutOptions']?['topdown.scaleFactor'];
          expect(
            n.topdownScaleFactor,
            closeTo(scale == null ? 1 : double.parse('$scale'), 1e-8),
          );
          check(n.children, r['children'] as List? ?? const []);
        }
      }

      check(actual.children, expected['children'] as List? ?? const []);
      // JVM sections are parent-relative. The public Dart result also provides
      // absolute routed edges, including each ancestor's local scale.
      final actualEdges = {for (final e in actual.edges) e.id: e};
      void checkRoutes(Map node, double x, double y, double parentScale) {
        final rawScale = node['layoutOptions']?['topdown.scaleFactor'];
        final scale =
            parentScale * (rawScale == null ? 1 : double.parse('$rawScale'));
        for (final edge in node['edges'] as List? ?? const []) {
          final actual = actualEdges.remove(edge['id']);
          expect(actual, isNotNull);
          final sections = edge['sections'] as List? ?? const [];
          expect(actual!.sections, hasLength(sections.length));
          for (final (i, section) in sections.indexed) {
            final points = [
              section['startPoint'],
              ...?(section['bendPoints'] as List?),
              section['endPoint'],
            ];
            expect(actual.sections[i].points, hasLength(points.length));
            for (final (j, point) in points.indexed) {
              expect(
                actual.sections[i].points[j].x,
                closeTo(x + scale * (point['x'] as num), 1e-8),
              );
              expect(
                actual.sections[i].points[j].y,
                closeTo(y + scale * (point['y'] as num), 1e-8),
              );
            }
          }
        }
        for (final child in node['children'] as List? ?? const []) {
          checkRoutes(
            child as Map,
            x + scale * (child['x'] as num? ?? 0),
            y + scale * (child['y'] as num? ?? 0),
            scale,
          );
        }
      }

      checkRoutes(expected, 0, 0, 1);
      expect(actualEdges, isEmpty);
    });
  }
}
