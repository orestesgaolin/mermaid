import 'package:elk/elk.dart';
import 'package:test/test.dart';

import 'support/provider_fixture.dart';

void main() {
  // Captured with stock ELK 0.12.2 using public_layout/JsonLayout.java.
  for (final c in providerFixture('radial_phases_jvm') as List) {
    test('ELK radial phases and packing geometry for ${c['name']}', () {
      final result = const Elk().layout(ElkGraph.fromJson(c['graph']));
      void compare(List<double> actual, dynamic expected, String element) {
        expect(actual.length, expected.length, reason: element);
        for (final (i, v) in actual.indexed) {
          expect(
            v,
            closeTo(expected[i], 1e-8),
            reason: '$element coordinate $i',
          );
        }
      }

      compare([result.width, result.height], c['bounds'], 'root');
      final nodes = result.nodesById;
      expect(nodes.keys, c['nodes'].keys);
      for (final n in nodes.values) {
        compare([n.x, n.y, n.width, n.height], c['nodes'][n.id], n.id);
        final expectedAngle = c['angles'][n.id],
            angle = n.computedLayoutOptions['radial.rotation.targetAngle'];
        expect(
          angle,
          expectedAngle == null ? isNull : closeTo(expectedAngle, 1e-8),
        );
        expect(n.computedLayoutOptions['radial.orderId'], c['orderIds'][n.id]);
        for (final (i, l) in n.labels.indexed) {
          compare(
            [l.x, l.y, l.width, l.height],
            c['nodeLabels'][n.id][i],
            'node label ${n.id}',
          );
        }
        for (final p in n.ports) {
          compare([p.x, p.y, p.width, p.height], c['ports'][p.id], p.id);
        }
      }
      for (final e in result.edges) {
        final expected = c['edges'][e.id];
        if (expected == null) {
          expect(e.sections, isEmpty);
        } else {
          final pts = e.sections.single.points;
          expect(pts.length, expected.length);
          for (final (i, p) in pts.indexed) {
            compare([p.x, p.y], expected[i], e.id);
          }
        }
      }
    });
  }
}
