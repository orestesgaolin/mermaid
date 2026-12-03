import 'package:mermaid_core/mermaid_core.dart';
import 'package:test/test.dart';

// Expected values come from mermaid-cli 12.4.1 (`mmdc`) renders of the same
// sources: node boxes are read from each `g.node` translate and path.
void main() {
  const mermaid = Mermaid(measurer: ApproximateTextMeasurer());

  String twoNodes(String direction, {String frontmatter = ''}) =>
      '''
${frontmatter}requirementDiagram
direction $direction
requirement a {
}
element b {
}
b - satisfies -> a
''';

  test('direction LR puts the source left of its target on one row', () {
    final scene = mermaid.render(twoNodes('LR'));
    final a = scene.boundsOfNode('a')!;
    final b = scene.boundsOfNode('b')!;
    // mermaid.js: both centres at y 39 in a 78 px high diagram; b ends at
    // x 122.0, a starts at x 297.2 (gap 175.2).
    expect(a.center.y, closeTo(39, 0.5));
    expect(b.center.y, closeTo(39, 0.5));
    expect(scene.size.height, closeTo(78, 0.5));
    expect(a.left - b.right, closeTo(175.2, 3));
  });

  test('direction RL puts the source right of its target', () {
    final scene = mermaid.render(twoNodes('RL'));
    final a = scene.boundsOfNode('a')!;
    final b = scene.boundsOfNode('b')!;
    // mermaid.js: a ends at x 153.8, b starts at x 329.0 (gap 175.2).
    expect(a.center.y, closeTo(b.center.y, 0.5));
    expect(b.left - a.right, closeTo(175.2, 3));
  });

  test('direction BT puts the sources below their target', () {
    final scene = mermaid.render('''
requirementDiagram
direction BT
requirement r1 {
id: 1
text: first
risk: high
verifymethod: test
}
element e1 {
type: sim
}
element e2 {
type: x
}
e1 - satisfies -> r1
e2 - traces -> r1
''');
    final r1 = scene.boundsOfNode('r1')!;
    final e1 = scene.boundsOfNode('e1')!;
    final e2 = scene.boundsOfNode('e2')!;
    // mermaid.js: r1 spans y 8..174, e1 and e2 span y 275..378 side by side.
    expect(r1.top, closeTo(8, 0.5));
    expect(e1.top - r1.bottom, closeTo(101, 1));
    expect(e2.top, closeTo(e1.top, 0.5));
    expect(e1.right, lessThan(e2.left));
  });

  test('direction LR also applies to the dagre layout', () {
    final scene = mermaid.render(
      twoNodes('LR', frontmatter: '---\nconfig:\n  layout: dagre\n---\n'),
    );
    final a = scene.boundsOfNode('a')!;
    final b = scene.boundsOfNode('b')!;
    // mermaid.js: b ends at x 118.0, a starts at x 263.2 (gap 145.2).
    expect(a.center.y, closeTo(b.center.y, 0.5));
    expect(a.left - b.right, closeTo(145.2, 3));
  });
}
