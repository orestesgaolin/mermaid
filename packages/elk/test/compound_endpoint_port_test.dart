/// An edge that ends on a compound node itself, when other edges cross the
/// compound's border on the same side.
///
/// Java ELK gives every port of such a compound an external-port dummy
/// (`CompoundGraphPreprocessor`), so the ports are spaced like the other
/// border crossings. Reference: elkjs 0.12.2 on the same graph.
library;

import 'package:elk/elk.dart';
import 'package:test/test.dart';

ElkGraph _graph({required bool crossing}) => ElkGraph.fromJson({
  'id': 'root',
  'layoutOptions': {
    'elk.hierarchyHandling': 'INCLUDE_CHILDREN',
    'elk.algorithm': 'elk.layered',
    'elk.direction': 'DOWN',
    'spacing.baseValue': 40,
  },
  'children': [
    {
      'id': 'outer',
      'children': [
        {'id': 'da', 'width': 152, 'height': 44},
      ],
    },
    {'id': 'a', 'width': 152, 'height': 44},
  ],
  'edges': [
    {
      'id': 'outer-a',
      'sources': ['outer'],
      'targets': ['a'],
    },
    if (crossing)
      {
        'id': 'da-a',
        'sources': ['da'],
        'targets': ['a'],
      },
  ],
});

ElkPoint _start(ElkResult result, String id) =>
    result.edges.singleWhere((e) => e.id == id).sections.single.startPoint;

void main() {
  test('the port of an edge on the compound sits beside a border crossing, '
      'as in elkjs', () {
    final result = const ElkLayered().layout(_graph(crossing: true));
    final outer = result.nodesById['outer']!;
    final own = _start(result, 'outer-a');
    final crossing = _start(result, 'da-a');
    // elkjs 0.12.2: outer at x 15.33; outer-a leaves at x 113.33 from the
    // bottom border (y 80), da-a at x 103.33 from the bottom of da.
    expect(outer.x, closeTo(15.33, 0.01));
    expect(own.x, closeTo(113.33, 0.01));
    expect(own.y, closeTo(outer.y + outer.height, 0.01));
    expect(crossing.x, closeTo(103.33, 0.01));
  });

  test('without a border crossing, the port stays in the middle of its '
      'side', () {
    final result = const ElkLayered().layout(_graph(crossing: false));
    final outer = result.nodesById['outer']!;
    final own = _start(result, 'outer-a');
    expect(own.x, closeTo(outer.x + outer.width / 2, 0.01));
    expect(own.y, closeTo(outer.y + outer.height, 0.01));
  });
}
