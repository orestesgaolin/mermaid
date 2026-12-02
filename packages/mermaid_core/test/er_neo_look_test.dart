/// The mermaid.js 12 default look of ER diagrams (`redux-color` theme,
/// `neo` look). Reference values come from mermaid.js 12.4.1 renders.
library;

import 'support/scene.dart';

import 'package:mermaid_core/mermaid_core.dart';
import 'package:test/test.dart';

RenderScene _neo(String body) => layoutErDiagram(
  parseErDiagram('erDiagram\n$body'),
  measurer: const ApproximateTextMeasurer(),
  theme: MermaidTheme.reduxColorTheme,
);

SceneGroup _entity(RenderScene scene, String id) =>
    groupsOf(scene.nodes).firstWhere((g) => g.id == id);

/// The entity outline: the first stroked rectangle of the group.
SceneShape _outline(RenderScene scene, String id) => shapesOf(
  _entity(scene, id).children,
).firstWhere((s) => s.geometry is RectGeometry && s.stroke != null);

/// Attribute row rectangles (stroked rectangles after the outline).
List<SceneShape> _rows(RenderScene scene, String id) => shapesOf(
  _entity(scene, id).children,
).where((s) => s.geometry is RectGeometry && s.stroke != null).skip(1).toList();

Rect _rect(SceneShape s) => (s.geometry as RectGeometry).rect;

const _customer = '''
  CUSTOMER ||--o{ ORDER : places
  ORDER ||--|{ LINE_ITEM : contains
  CUSTOMER {
    string name PK
    int age
  }
  PRODUCT ||--o{ LINE_ITEM : "ordered in"''';

void main() {
  test('entities take palette slots in first-mention order', () {
    final scene = _neo(_customer);
    final ids = ['CUSTOMER', 'ORDER', 'LINE_ITEM', 'PRODUCT'];
    final strokes = [for (final id in ids) _outline(scene, id).stroke!.color];
    final fills = [for (final id in ids) _outline(scene, id).fill!.color];
    expect(strokes.toSet(), hasLength(4));
    expect(fills.toSet(), hasLength(4));

    // The cycle wraps after twelve entities.
    final many = _neo([for (var i = 1; i <= 14; i++) '  E$i'].join('\n'));
    expect(
      _outline(many, 'E13').stroke!.color,
      _outline(many, 'E1').stroke!.color,
    );
    expect(
      _outline(many, 'E12').stroke!.color,
      isNot(_outline(many, 'E1').stroke!.color),
    );
  });

  test('rows share the slot fill; borders and dividers are 2 px', () {
    final scene = _neo(_customer);
    final outline = _outline(scene, 'CUSTOMER');
    final rows = _rows(scene, 'CUSTOMER');
    expect(rows, hasLength(2));
    for (final row in rows) {
      expect(row.fill!.color, outline.fill!.color);
      expect(row.stroke!.color, outline.stroke!.color);
      expect(row.stroke!.width, 2);
    }
    final dividers = shapesOf(
      _entity(scene, 'CUSTOMER').children,
    ).where((s) => s.geometry is PathGeometry).toList();
    expect(dividers, hasLength(2)); // type | name | keys
    for (final d in dividers) {
      expect(d.stroke!.color, outline.stroke!.color);
      expect(d.stroke!.width, 2);
    }
  });

  test('entity sizes follow mermaid 12', () {
    final scene = _neo(_customer);
    // mermaid.js 12.4.1 (`er-mini`): rows and header 39.75 px, an entity
    // without attributes 100 x 81.
    expect(_rect(_outline(scene, 'CUSTOMER')).height, 119.25);
    for (final row in _rows(scene, 'CUSTOMER')) {
      expect(_rect(row).height, 39.75);
    }
    expect(_rect(_outline(scene, 'ORDER')).size, const Size(100, 81));
  });

  test('entities cast the drop shadow below the outline', () {
    final scene = _neo(_customer);
    final shapes = shapesOf(_entity(scene, 'ORDER').children).toList();
    final shadow = shapes.first;
    final box = _rect(_outline(scene, 'ORDER'));
    expect(shadow.geometry, isA<PolygonGeometry>());
    expect(shadow.fill!.color.alpha, lessThan(0x20));
    final points = (shadow.geometry as PolygonGeometry).points;
    // The stroked box (1 px outside the outline) moved by (4, 4).
    expect(points.first, Point(box.left - 1 + 4, box.top - 1 + 4));
  });

  test('style and classDef win over the palette, the slot stays', () {
    final scene = _neo('''
  A
  B
  C
  D
  style B fill:#f96,stroke:#333
  classDef hot fill:#bbf
  C:::hot''');
    final plain = _neo('  A\n  B\n  C\n  D');
    expect(_outline(scene, 'B').fill!.color, const Color(0xffff9966));
    expect(_outline(scene, 'B').stroke!.color, const Color(0xff333333));
    // A fill-only class keeps the palette border.
    expect(_outline(scene, 'C').fill!.color, const Color(0xffbbbbff));
    expect(
      _outline(scene, 'C').stroke!.color,
      _outline(plain, 'C').stroke!.color,
    );
    // D is not shifted onto an earlier slot.
    expect(
      _outline(scene, 'D').stroke!.color,
      _outline(plain, 'D').stroke!.color,
    );
  });

  test('relationships are 2 px and reach the entity under the marker', () {
    final scene = _neo('  A ||--o{ B : has\n  C }|..|{ D : "non ident"');
    SceneGroup edge(String from) => groupsOf(
      scene.nodes,
    ).firstWhere((g) => g.id?.startsWith('rel_${from}_') ?? false);
    final solid = shapesOf(edge('A').children).first;
    final dashed = shapesOf(edge('C').children).first;
    expect(solid.stroke!.width, 2);
    expect(solid.stroke!.dash, isNull);
    expect(dashed.stroke!.dash, [2, 2]);
    // Markers are 2 px.
    for (final marker in shapesOf(edge('A').children).skip(1)) {
      expect(marker.stroke!.width, 2);
    }
    // The line starts on A's border.
    final start = (solid.geometry as PathGeometry).commands.first as MoveTo;
    expect(start.p.y, closeTo(_rect(_outline(scene, 'A')).bottom, 0.01));

    final label = groupsOf(
      scene.nodes,
    ).firstWhere((g) => g.role == SceneGroupRole.edgeLabel);
    final background = shapesOf(label.children).first;
    expect(background.fill!.color, Color.white);
    expect(_rect(background).size, textsOf(label.children).first.bounds.size);
  });

  group('parser', () {
    test('attributes on the brace lines and the ::: shorthand', () {
      final diagram = parseErDiagram('''
erDiagram
  E1 { int id PK
    string name FK "comment"
    string y }
  E2 {
    string car PK, FK
  }
  E7:::hot''');
      final e1 = diagram.entities['E1']!;
      expect([for (final a in e1.attributes) a.name], ['id', 'name', 'y']);
      expect(diagram.entities['E2']!.attributes.single.name, 'car');
      expect(diagram.entities['E2']!.attributes.single.keys, ['PK', 'FK']);
      expect(diagram.entities['E7']!.cssClasses, ['hot']);
    });
  });
}
