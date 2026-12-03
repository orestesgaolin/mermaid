import 'package:elk/elk.dart';
import 'package:test/test.dart';

import 'support/provider_fixture.dart';

void main() {
  // The committed geometry was captured with elkjs 0.12.2.
  for (final reference in [
    ..._readFixtures('tree_layout_reference'),
    ..._readFixtures('mrtree_graphs'),
  ]) {
    final graph = ElkGraph.fromJson(reference['input']);
    final algorithm = graph.layoutOptions.algorithm;
    test(
      "$algorithm ${reference['name'] ?? graph.layoutOptions.direction} matches elkjs geometry",
      () {
        final result = const Elk().layout(graph);
        void check(num actual, num expected) =>
            expect(actual, closeTo(expected, 1e-8));
        check(result.width, reference['width']);
        check(result.height, reference['height']);
        for (var i = 0; i < graph.children.length; i++) {
          check(result.children[i].x, reference['nodes'][i][0]);
          check(result.children[i].y, reference['nodes'][i][1]);
        }
        for (var i = 0; i < graph.edges.length; i++) {
          final points = result.edges[i].sections
              .expand((s) => s.points)
              .toList();
          final expected = reference['edges'][i] as List;
          expect(points.length, expected.length);
          for (var j = 0; j < points.length; j++) {
            check(points[j].x, expected[j][0]);
            check(points[j].y, expected[j][1]);
          }
        }
      },
    );
  }
}

List<dynamic> _readFixtures(String name) {
  return providerFixture(name) as List;
}
