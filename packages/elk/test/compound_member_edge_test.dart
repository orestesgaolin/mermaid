/// Edges between a compound node and one of its own descendants.
///
/// elkjs 0.12.2 routes `two → c2` from the west border of `two` to `c2`,
/// and `c1 → two` from `c1` to the east border of `two`, both inside `two`.
/// Before, the engine dropped such edges and returned no route.
library;

import 'package:elk/elk.dart';
import 'package:test/test.dart';

ElkGraph _graph() => ElkGraph.fromJson({
  'id': 'root',
  'layoutOptions': {
    'elk.hierarchyHandling': 'INCLUDE_CHILDREN',
    'elk.algorithm': 'elk.layered',
    'elk.direction': 'RIGHT',
    'spacing.baseValue': 40,
  },
  'children': [
    {
      'id': 'three',
      'children': [
        {'id': 'c3', 'width': 152, 'height': 44},
      ],
    },
    {
      'id': 'two',
      'children': [
        {'id': 'c1', 'width': 152, 'height': 44},
        {'id': 'c2', 'width': 152, 'height': 44},
      ],
    },
  ],
  'edges': [
    {
      'id': 'c1-c2',
      'sources': ['c1'],
      'targets': ['c2'],
    },
    {
      'id': 'three-two',
      'sources': ['three'],
      'targets': ['two'],
    },
    {
      'id': 'two-c2',
      'sources': ['two'],
      'targets': ['c2'],
    },
    {
      'id': 'c1-two',
      'sources': ['c1'],
      'targets': ['two'],
    },
  ],
});

List<ElkPoint> _route(ElkResult result, String id) {
  final edge = result.edges.singleWhere((e) => e.id == id);
  expect(edge.sections, hasLength(1), reason: '$id has a route');
  final s = edge.sections.single;
  return [s.startPoint, ...s.bendPoints, s.endPoint];
}

void main() {
  final result = const ElkLayered().layout(_graph());
  final two = result.nodesById['two']!;
  final c1 = result.nodesById['c1']!;
  final c2 = result.nodesById['c2']!;

  void expectInsideTwo(List<ElkPoint> route) {
    for (final p in route) {
      expect(p.x, inInclusiveRange(two.x, two.x + two.width));
      expect(p.y, inInclusiveRange(two.y, two.y + two.height));
    }
  }

  test('an edge from a compound to its member starts on the compound '
      'border and ends on the member', () {
    final route = _route(result, 'two-c2');
    expect(route.first.x, closeTo(two.x, 1e-6), reason: 'west border');
    expect(route.last.x, closeTo(c2.x, 1e-6), reason: 'west side of c2');
    expect(route.last.y, inInclusiveRange(c2.y, c2.y + c2.height));
    expectInsideTwo(route);
  });

  test('an edge from a member to its compound ends on the compound '
      'border', () {
    final route = _route(result, 'c1-two');
    expect(route.first.x, closeTo(c1.x + c1.width, 1e-6), reason: 'east of c1');
    expect(route.first.y, inInclusiveRange(c1.y, c1.y + c1.height));
    expect(
      route.last.x,
      closeTo(two.x + two.width, 1e-6),
      reason: 'east border',
    );
    expectInsideTwo(route);
  });
}
