/// The mermaid.js 12 default look of class diagrams (`redux-color` theme,
/// `neo` look). Reference values come from mermaid.js 12.4.1 renders.
library;

import 'support/scene.dart';

import 'package:mermaid_core/mermaid_core.dart';
import 'package:mermaid_core/src/diagrams/class_diagram/class_layout.dart';
import 'package:mermaid_core/src/diagrams/class_diagram/class_parser.dart';
import 'package:test/test.dart';

RenderScene _neo(String body) => layoutClassDiagram(
  parseClassDiagram('classDiagram\n$body'),
  measurer: const ApproximateTextMeasurer(),
  theme: MermaidTheme.reduxColorTheme,
);

SceneGroup _group(RenderScene scene, String id) =>
    groupsOf(scene.nodes).firstWhere((g) => g.id == id);

/// The outline of a class box: its first shape.
SceneShape _box(RenderScene scene, String id) =>
    shapesOf(_group(scene, id).children).first;

List<SceneShape> _dividers(RenderScene scene, String id) => [
  for (final s in shapesOf(_group(scene, id).children).skip(1))
    if (s.geometry is PathGeometry) s,
];

Rect _rect(SceneShape shape) => (shape.geometry as RectGeometry).rect;

void main() {
  test('classes take the next palette slot in declaration order', () {
    final scene = _neo(
      [for (var i = 1; i <= 14; i++) '  class C$i'].join('\n'),
    );
    final strokes = [
      for (var i = 1; i <= 14; i++) _box(scene, 'C$i').stroke!.color,
    ];
    final fills = [
      for (var i = 1; i <= 14; i++) _box(scene, 'C$i').fill!.color,
    ];
    // Twelve distinct slots, then the cycle starts again (C13 = C1).
    expect(strokes.take(12).toSet(), hasLength(12));
    expect(fills.take(12).toSet(), hasLength(12));
    expect(strokes[12], strokes[0]);
    expect(strokes[13], strokes[1]);
    expect(fills[12], fills[0]);
    // The dividers follow the box border colour.
    for (final divider in _dividers(scene, 'C2')) {
      expect(divider.stroke!.color, strokes[1]);
      expect(divider.stroke!.width, 2);
    }
  });

  test('classDef and style win over the palette but keep the slot', () {
    final styled = _neo('''
  class A:::hot
  class B
  class C
  classDef hot fill:#f96,stroke:#333
  style C stroke-width:3px''');
    final plain = _neo('  class A\n  class B\n  class C');
    expect(_box(styled, 'A').fill!.color, const Color(0xffff9966));
    expect(_box(styled, 'A').stroke!.color, const Color(0xff333333));
    // B is not shifted onto A's slot.
    expect(_box(styled, 'B').stroke!.color, _box(plain, 'B').stroke!.color);
    expect(_box(styled, 'B').fill!.color, _box(plain, 'B').fill!.color);
    // A style that sets only the width keeps the palette colours.
    expect(_box(styled, 'C').stroke!.width, 3);
    expect(_box(styled, 'C').stroke!.color, _box(plain, 'C').stroke!.color);
  });

  test('boxes cast the drop shadow, dividers do not', () {
    final scene = _neo('  class Shape {\n    +int x\n    +draw() void\n  }');
    final box = _box(scene, 'Shape');
    expect(box.shadow, isNotNull);
    expect(box.shadow!.dx, 4);
    expect(box.shadow!.dy, 4);
    final dividers = _dividers(scene, 'Shape');
    expect(dividers, hasLength(2));
    expect(dividers.every((d) => d.shadow == null), isTrue);
  });

  test('box heights follow the mermaid 12 class box', () {
    final scene = _neo('''
  class Animal {
    <<interface>>
    +String name
    +eat()
  }
  class Dog
  class Shape {
    +int x
    +draw() void
  }''');
    // mermaid.js 12.4.1 (`cls-ns`): 156, 81 and 135 px.
    expect(_rect(_box(scene, 'Animal')).height, 156);
    expect(_rect(_box(scene, 'Dog')).height, 81);
    expect(_rect(_box(scene, 'Shape')).height, 135);

    // Dividers: Shape at -22.5 / +22.5 from the centre, the empty Dog
    // compartments at +4.5 / +22.5.
    double offset(String id, SceneShape divider) {
      final center = _rect(_box(scene, id)).center.y;
      return (divider.geometry as PathGeometry).commands
              .whereType<MoveTo>()
              .first
              .p
              .y -
          center;
    }

    expect(
      [for (final d in _dividers(scene, 'Shape')) offset('Shape', d)],
      [-22.5, 22.5],
    );
    expect(
      [for (final d in _dividers(scene, 'Dog')) offset('Dog', d)],
      [4.5, 22.5],
    );
  });

  test('class names are bold and members use the theme text style', () {
    final scene = _neo('  class Shape {\n    +int x\n  }');
    final texts = textsOf(_group(scene, 'Shape').children).toList();
    final name = texts.firstWhere((t) => t.text == 'Shape');
    final member = texts.firstWhere((t) => t.text == '+int x');
    expect(name.style.fontWeight, 700);
    expect(member.style.fontWeight, 400);
    expect(member.style.fontSize, 14);
    expect(member.color, MermaidTheme.reduxColorTheme.textColor);
  });

  test('relations are 2 px, dashed ones 2 on 2 off, labels on white', () {
    final scene = _neo('  A ..> B : uses\n  C --> D');
    SceneShape line(String from, String to) => shapesOf(
      groupsOf(scene.nodes)
          .firstWhere((g) => g.id?.startsWith('rel_${from}_${to}_') ?? false)
          .children,
    ).first;
    expect(line('A', 'B').stroke!.width, 2);
    expect(line('A', 'B').stroke!.dash, [2, 2]);
    expect(line('C', 'D').stroke!.dash, isNull);

    final label = groupsOf(
      scene.nodes,
    ).firstWhere((g) => g.role == SceneGroupRole.edgeLabel);
    final background = shapesOf(label.children).first;
    final text = textsOf(label.children).first;
    expect(background.fill!.color, Color.white);
    expect((background.geometry as RectGeometry).rx, 0);
    expect(_rect(background).size, text.bounds.size);
  });

  test('the dependency head is a filled marker clear of the line end', () {
    final scene = _neo('  A --> B');
    final edge = groupsOf(
      scene.nodes,
    ).firstWhere((g) => g.role == SceneGroupRole.edge);
    final shapes = shapesOf(edge.children).toList();
    final head = shapes.last;
    expect(head.fill!.color, MermaidTheme.reduxColorTheme.lineColor);
    // The line stops 6 px before the class border, inside the head.
    final b = _rect(_box(scene, 'B'));
    final points = (head.geometry as PolygonGeometry).points;
    final tipY = points.map((p) => p.y).reduce((a, c) => a > c ? a : c);
    expect(b.top - tipY, closeTo(4, 0.01));
  });

  test('namespaces get the node border and the shadow', () {
    final scene = _neo('  namespace Shapes {\n    class Shape\n  }');
    final cluster = groupsOf(
      scene.nodes,
    ).firstWhere((g) => g.role == SceneGroupRole.cluster);
    final rect = shapesOf(cluster.children).first;
    expect(rect.stroke!.color, MermaidTheme.reduxColorTheme.nodeBorder);
    expect(rect.shadow, isNotNull);
    // The title sits at the top of the namespace.
    final title = textsOf(cluster.children).first;
    expect(title.bounds.top, _rect(rect).top);
  });

  test('notes keep their own colours with a 2 px border and a shadow', () {
    final scene = _neo('  class A\n  note for A "a note"');
    final note = shapesOf(_group(scene, '__note0').children).first;
    expect(note.stroke!.color, MermaidTheme.reduxColorTheme.noteBorderColor);
    expect(note.stroke!.width, 2);
    expect(note.shadow, isNotNull);
    // mermaid.js 12: 6 px padding around the 21 px line.
    expect(_rect(note).height, 33);
  });
}
