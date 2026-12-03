/// The mermaid.js 12 default look of requirement diagrams (`redux-color`
/// theme, `neo` look). Reference values come from mermaid.js 12.4.1 renders.
library;

import 'support/scene.dart';

import 'package:mermaid_core/mermaid_core.dart';
import 'package:mermaid_core/src/diagrams/requirement/requirement.dart';
import 'package:test/test.dart';

RenderScene _neo(String body) => layoutRequirementDiagram(
  parseRequirementDiagram('requirementDiagram\n$body'),
  measurer: const ApproximateTextMeasurer(),
  theme: MermaidTheme.reduxColorTheme,
);

SceneGroup _node(RenderScene scene, String id) =>
    groupsOf(scene.nodes).firstWhere((g) => g.id == id);

SceneShape _box(RenderScene scene, String id) =>
    shapesOf(_node(scene, id).children).first;

Rect _rect(SceneShape s) => (s.geometry as RectGeometry).rect;

// `req-mini`: e1 is declared between the requirements in the source.
const _mini = '''
  requirement r1 {
    id: 1
    text: the first
    risk: high
    verifymethod: test
  }
  element e1 {
    type: simulation
  }
  functionalRequirement r2 {
    id: 1.1
    text: second
  }
  element e2 {
    type: word doc
    docRef: x/y
  }
  e1 - satisfies -> r1
  r1 - contains -> r2
  e2 - traces -> r2''';

void main() {
  test('requirements take palette slots before elements', () {
    final scene = _neo(_mini);
    // The same diagram with e1 declared after the requirements.
    final reordered = _neo(
      _mini
          .replaceFirst('  element e1 {\n    type: simulation\n  }\n', '')
          .replaceFirst(
            '  element e2 {',
            '  element e1 {\n    type: simulation\n  }\n  element e2 {',
          ),
    );
    final strokes = [
      for (final id in ['r1', 'r2', 'e1', 'e2']) _box(scene, id).stroke!.color,
    ];
    expect(strokes.toSet(), hasLength(4));
    // Moving e1 after r2 in the source does not change any slot.
    for (final id in ['r1', 'r2', 'e1', 'e2']) {
      expect(_box(reordered, id).stroke!.color, _box(scene, id).stroke!.color);
      expect(_box(reordered, id).fill!.color, _box(scene, id).fill!.color);
    }
  });

  test('style fill wins and keeps the palette border', () {
    final styled = _neo('$_mini\n  style r2 fill:#f96');
    final plain = _neo(_mini);
    expect(_box(styled, 'r2').fill!.color, const Color(0xffff9966));
    expect(_box(styled, 'r2').stroke!.color, _box(plain, 'r2').stroke!.color);
    // That border is r2's own slot.
    expect(
      _box(styled, 'r2').stroke!.color,
      isNot(_box(styled, 'r1').stroke!.color),
    );
  });

  test('box sizes, text rows and divider follow mermaid 12', () {
    final scene = _neo(_mini);
    // mermaid.js 12.4.1 (`req-mini`): r1 166 px and e1 103 px high.
    expect(_rect(_box(scene, 'r1')).height, 166);
    expect(_rect(_box(scene, 'e1')).height, 103);

    final box = _rect(_box(scene, 'r1'));
    final texts = textsOf(_node(scene, 'r1').children).toList();
    final type = texts.firstWhere((t) => t.text == '<<Requirement>>');
    final name = texts.firstWhere((t) => t.text == 'r1');
    final id = texts.firstWhere((t) => t.text == 'ID: 1');
    expect(type.style.italic, isFalse);
    expect(name.style.fontWeight, 700);
    expect(type.bounds.top - box.top, 9.5);
    expect(name.bounds.top - box.top, 30.5);
    expect(id.bounds.top - box.top, 71.5);
    // Body rows start half the padding in from the left.
    expect(id.bounds.left - box.left, 10);

    final divider = shapesOf(
      _node(scene, 'r1').children,
    ).firstWhere((s) => s.geometry is PathGeometry);
    final y = ((divider.geometry as PathGeometry).commands.first as MoveTo).p.y;
    expect(y - box.top, 62);
    expect(divider.stroke!.color, _box(scene, 'r1').stroke!.color);
    expect(divider.stroke!.width, 2);
    expect(divider.shadow, isNull);
    expect(_box(scene, 'r1').shadow, isNotNull);
  });

  test('relations are 2 px, dashed 10/7, labels on white', () {
    final scene = _neo(_mini);
    final edges = groupsOf(
      scene.nodes,
    ).where((g) => g.role == SceneGroupRole.edge).toList();
    final satisfies = edges.firstWhere((g) => g.semanticLabel == 'satisfies');
    final contains = edges.firstWhere((g) => g.semanticLabel == 'contains');
    final line = shapesOf(satisfies.children).first;
    expect(line.stroke!.width, 2);
    expect(line.stroke!.dash, [10, 7]);
    expect(shapesOf(contains.children).first.stroke!.dash, isNull);

    // The arrow tip sits on the target border.
    final arrow = shapesOf(satisfies.children).last;
    final tip = ((arrow.geometry as PathGeometry).commands[1] as LineTo).p;
    expect(tip.y, closeTo(_rect(_box(scene, 'r1')).top, 0.01));

    // The contains circle is centred 10 px out from the source border.
    final circle =
        shapesOf(
              contains.children,
            ).firstWhere((s) => s.geometry is CircleGeometry).geometry
            as CircleGeometry;
    expect(circle.radius, 9);
    expect(
      circle.center.y - _rect(_box(scene, 'r1')).bottom,
      closeTo(10, 0.01),
    );

    final label = groupsOf(scene.nodes).firstWhere(
      (g) =>
          g.role == SceneGroupRole.edgeLabel &&
          textsOf(g.children).first.text == '<<satisfies>>',
    );
    final background = shapesOf(label.children).first;
    expect(background.fill!.color, Color.white);
    expect(_rect(background).size, textsOf(label.children).first.bounds.size);
  });

  test('a long body row wraps near the width mermaid 12 gives it', () {
    // mermaid.js 12 wraps a row at `calculateTextWidth(row) + 50`, so this
    // 110-character row takes two lines in a box about 700 px wide.
    const text =
        'really long text to test overflow. really long text to test '
        'overflow. really long text to test overflow.';
    final scene = _neo('''
  designConstraint test_req6 {
    id: 1.2.3
    text: $text
  }''');
    final box = _rect(_box(scene, 'test_req6'));
    final row = textsOf(
      _node(scene, 'test_req6').children,
    ).where((t) => text.contains(t.text.trim()) || t.text.contains('Text:'));
    final rowBounds = row.map((t) => t.bounds).reduce((a, b) => a.union(b));
    final lineHeight = textsOf(
      _node(scene, 'test_req6').children,
    ).firstWhere((t) => t.text.startsWith('ID:')).bounds.height;
    expect(box.width, greaterThan(500));
    expect(rowBounds.height, closeTo(2 * lineHeight, 1));
  });
}
