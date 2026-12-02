import 'package:mermaid_core/mermaid_core.dart';
import 'package:test/test.dart';

import 'support/scene.dart';

// mermaid.js 12 lays class, ER and requirement diagrams out with ELK
// (`layout: elk` by default): orthogonal routes, ports spread along the box
// sides, and markers drawn along the segment that enters the box.

const _elk = Mermaid(measurer: ApproximateTextMeasurer());
const _dagre = Mermaid(
  measurer: ApproximateTextMeasurer(),
  layout: MermaidLayout.dagre,
);

const _er = '''
erDiagram
  CUSTOMER ||--o{ ORDER : places
  ORDER ||--|{ LINE_ITEM : contains
  PRODUCT ||--o{ LINE_ITEM : "ordered in"
''';

const _class = '''
classDiagram
  namespace Shapes {
    class Shape
    class Circle
  }
  class Animal
  class Dog
  class Cat
  Animal <|-- Dog
  Animal <|-- Cat
  Shape <|-- Circle
  Dog *-- Cat : owns
  Cat o-- Shape
''';

const _requirement = '''
requirementDiagram
  requirement r1 {
    id: 1
    text: the first
  }
  requirement r2 {
    id: 2
    text: the second
  }
  element e1 {
    type: simulation
  }
  element e2 {
    type: test
  }
  e1 - satisfies -> r2
  e2 - verifies -> r2
  r1 - contains -> r2
''';

Rect _box(RenderScene scene, String id) =>
    sceneBounds([groupsOf(scene.nodes).firstWhere((g) => g.id == id)])!;

/// Relation groups: the line first, then its markers.
List<SceneGroup> _edges(RenderScene scene) => [
  for (final g in groupsOf(scene.nodes))
    if (g.role == SceneGroupRole.edge && g.children.first is SceneShape) g,
];

List<Point> _route(SceneGroup edge) => edgeRoute(
  ((edge.children.first as SceneShape).geometry as PathGeometry).commands,
);

bool _axisAligned(Point a, Point b) =>
    (a.x - b.x).abs() < 0.01 || (a.y - b.y).abs() < 0.01;

/// Every marker of [edge] is centred on the axis of the first or the last
/// segment of its route, so it points along the line that enters the box.
void _expectMarkersOnEndSegments(SceneGroup edge) {
  final route = _route(edge);
  final ends = [(route[0], route[1]), (route.last, route[route.length - 2])];
  for (final marker in edge.children.skip(1)) {
    final c = sceneBounds([marker])!.center;
    final onAxis = ends.any((end) {
      final (tip, next) = end;
      final vertical = (tip.x - next.x).abs() < 0.01;
      return vertical ? (c.x - tip.x).abs() < 0.5 : (c.y - tip.y).abs() < 0.5;
    });
    expect(onAxis, isTrue, reason: '${edge.id}: marker at $c, route $route');
  }
}

void _expectOrthogonal(RenderScene scene) {
  final edges = _edges(scene);
  expect(edges, isNotEmpty);
  for (final edge in edges) {
    final route = _route(edge);
    for (var i = 1; i < route.length; i++) {
      expect(
        _axisAligned(route[i - 1], route[i]),
        isTrue,
        reason: '${edge.id}: $route',
      );
    }
    _expectMarkersOnEndSegments(edge);
  }
}

bool _hasCurves(RenderScene scene) => _edges(scene).any(
  (e) => ((e.children.first as SceneShape).geometry as PathGeometry).commands
      .any((c) => c is CubicTo),
);

void main() {
  group('ER diagram', () {
    test('routes relationships orthogonally with ELK by default', () {
      final scene = _elk.render(_er);
      _expectOrthogonal(scene);
      expect(_hasCurves(_dagre.render(_er)), isTrue);
    });

    test('spreads the two relationships entering one entity', () {
      final scene = _elk.render(_er);
      final item = _box(scene, 'LINE_ITEM');
      final routes = [
        for (final e in _edges(scene))
          if (e.id!.contains('LINE_ITEM')) _route(e),
      ];
      final ends = [for (final r in routes) r.last];
      expect(ends, hasLength(2));
      for (final r in routes) {
        // Each enters the top side square on.
        expect(r.last.y, closeTo(item.top, 3));
        expect(r[r.length - 2].x, closeTo(r.last.x, 0.01));
      }
      expect((ends[0].x - ends[1].x).abs(), greaterThan(20));
    });
  });

  group('class diagram', () {
    test('routes relations orthogonally with ELK by default', () {
      final scene = _elk.render(_class);
      _expectOrthogonal(scene);
      expect(_hasCurves(_dagre.render(_class)), isTrue);
    });

    test('lays a namespace out as an ELK container around its classes', () {
      final scene = _elk.render(_class);
      final ns = _box(scene, 'namespace_Shapes');
      for (final id in ['Shape', 'Circle']) {
        final box = _box(scene, id);
        expect(
          ns.left <= box.left &&
              ns.top <= box.top &&
              ns.right >= box.right &&
              ns.bottom >= box.bottom,
          isTrue,
          reason: id,
        );
      }
      for (final id in ['Animal', 'Dog', 'Cat']) {
        final c = _box(scene, id).center;
        expect(ns.contains(c), isFalse, reason: id);
      }
      // The aggregation from Cat crosses the namespace border square on and
      // ends on the top of Shape.
      final route = _route(
        _edges(scene).singleWhere((e) => e.id!.contains('Cat_Shape')),
      );
      final shape = _box(scene, 'Shape');
      expect(route.last.y, closeTo(shape.top, 3));
      final crossing = [
        for (var i = 1; i < route.length; i++)
          if ((route[i - 1].y - ns.top) * (route[i].y - ns.top) < 0)
            (route[i - 1], route[i]),
      ];
      expect(crossing, hasLength(1));
      expect(crossing.single.$1.x, closeTo(crossing.single.$2.x, 0.01));
    });
  });

  group('requirement diagram', () {
    test('routes relations orthogonally with ELK by default', () {
      final scene = _elk.render(_requirement);
      _expectOrthogonal(scene);
      // Dagre routes leave the boxes at an angle.
      final dagreRoutes = _edges(_dagre.render(_requirement)).map(_route);
      expect(
        dagreRoutes.any(
          (r) =>
              !_axisAligned(r[0], r[1]) ||
              !_axisAligned(r.last, r[r.length - 2]),
        ),
        isTrue,
      );
    });

    test('spreads the relations entering one requirement', () {
      final scene = _elk.render(_requirement);
      final r2 = _box(scene, 'r2');
      final ends = [
        for (final e in _edges(scene))
          if (e.semanticLabel != 'contains') _route(e).last,
      ];
      expect(ends, hasLength(2));
      expect((ends[0].x - ends[1].x).abs(), greaterThan(20));
      for (final end in ends) {
        expect(end.y, closeTo(r2.top, 3));
      }
    });
  });
}
