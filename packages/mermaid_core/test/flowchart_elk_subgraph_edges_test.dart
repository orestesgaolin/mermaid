/// ELK flowchart edges between a subgraph and a node inside it, as
/// mermaid.js 12.4.1 draws them: `two --> c2` enters `two` through its west
/// border and ends on the west side of `c2`.
library;

import 'package:mermaid_core/mermaid_core.dart';
import 'package:mermaid_core/src/ir/scene_utils.dart' show sceneNodeBounds;
import 'package:test/test.dart';

import 'support/scene.dart';

const _mermaid = Mermaid(measurer: ApproximateTextMeasurer());

const _source = '''
flowchart LR
  subgraph three
    c3
  end
  subgraph two
    c1 --> c2
  end
  three --> two
  two --> c2''';

void main() {
  test('an edge from a subgraph to its member runs inside the subgraph '
      'and ends on the member', () {
    final scene = _mermaid.render(_source);
    final groups = groupsOf(scene.nodes);
    Rect box(String id) =>
        sceneNodeBounds(groups.singleWhere((g) => g.id == id))!;
    final two = box('two');
    final c2 = box('c2');
    final route = [
      for (final shape
          in groups
              .singleWhere((g) => g.id == 'edge_two_c2_2')
              .children
              .whereType<SceneShape>())
        if (shape.paintRole == ScenePaintRole.edgeStroke)
          ...edgeRoute((shape.geometry as PathGeometry).commands),
    ];
    expect(route, isNotEmpty);

    // Starts on the west border of `two`.
    expect(route.first.x, closeTo(two.left, 1));
    expect(route.first.y, inInclusiveRange(two.top, two.bottom));
    // Ends just before the west side of `c2` (the arrowhead fills the rest).
    expect(route.last.x, inInclusiveRange(c2.left - 12, c2.left));
    expect(route.last.y, inInclusiveRange(c2.top, c2.bottom));
    // Stays inside `two` and never runs through `c2`.
    for (final p in route) {
      expect(two.contains(p), isTrue, reason: '$p inside two');
      expect(p.x, lessThanOrEqualTo(c2.left + 0.5), reason: '$p left of c2');
    }
  });

  test('an edge from a subgraph and an edge from its member to the same '
      'node leave at separate points, as in mermaid.js', () {
    final scene = _mermaid.render('''
flowchart TD
  subgraph outer
    da
  end
  outer --> a
  da --> a''');
    final groups = groupsOf(scene.nodes);
    List<Point> route(String id) => [
      for (final shape
          in groups
              .singleWhere((g) => g.id == id)
              .children
              .whereType<SceneShape>())
        if (shape.paintRole == ScenePaintRole.edgeStroke)
          ...edgeRoute((shape.geometry as PathGeometry).commands),
    ];
    final outer = sceneNodeBounds(groups.singleWhere((g) => g.id == 'outer'))!;
    final fromOuter = route('edge_outer_a_0');
    final fromMember = route('edge_da_a_1');
    // The subgraph edge starts on the bottom border of `outer`.
    expect(fromOuter.first.y, closeTo(outer.bottom, 1));
    // mermaid.js keeps the two starts apart; on the shared vertical stretch
    // below `outer` they must not run on the same line.
    expect((fromOuter.first.x - fromMember.first.x).abs(), greaterThan(5));
  });
}
