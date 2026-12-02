import 'package:mermaid_core/mermaid_core.dart';
import 'package:test/test.dart';

// Expected geometry is from mermaid.js 12.4.1 (mermaid-cli) for the same
// source: the "No" edge is one straight segment, and the "Yes" label sits on
// the vertical run above "Ship it", in the layer ELK reserves for it, not on
// the horizontal run.
const _source = '''
graph TD
    A[Start] --> B{Is it working?}
    B -->|Yes| C[Ship it]
    B -->|No| D[Debug]
    D --> B
    C --> E[Celebrate]
''';

void main() {
  final scene = const Mermaid(
    measurer: ApproximateTextMeasurer(),
  ).render(_source);
  final groups = {
    for (final group in scene.nodes.whereType<SceneGroup>())
      if (group.id != null) group.id!: group,
  };
  Rect bounds(String id) => sceneBounds(groups[id]!.children)!;
  List<Point> pathPoints(String id) {
    final stroke = groups[id]!.children.whereType<SceneShape>().first;
    return [
      for (final command in (stroke.geometry as PathGeometry).commands)
        switch (command) {
          MoveTo(:final p) || LineTo(:final p) => p,
          CubicTo(:final p) => p,
          _ => null,
        },
    ].nonNulls.toList();
  }

  test('an edge between aligned ports is one straight segment', () {
    final points = pathPoints('edge_B_D_2');
    for (final p in points) {
      expect(p.x, closeTo(points.first.x, 0.01));
    }
  });

  test('an edge label sits in its ELK label layer', () {
    final label = bounds('edgelabel_B_C_1').center;
    final decision = bounds('B');
    final target = bounds('C');
    expect(label.x, closeTo(target.center.x, 1));
    expect(label.y, greaterThan(decision.bottom));
    expect(label.y, lessThan(target.top));
  });
}
