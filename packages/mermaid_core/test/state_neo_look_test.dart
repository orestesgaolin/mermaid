/// State diagrams under the mermaid.js 12 default (`redux-color` theme,
/// `neo` look): palette-coloured composites, 2 px outlines, drop shadows,
/// barb markers and the neo note and label boxes.
library;

import 'package:mermaid_core/mermaid_core.dart';
import 'package:mermaid_core/src/diagrams/state/state_layout.dart';
import 'package:mermaid_core/src/diagrams/state/state_parser.dart';
import 'package:test/test.dart';

import 'support/scene.dart';

const _redux = MermaidTheme.reduxColorTheme;

RenderScene _layout(String body, {String engine = 'elk'}) => layoutStateDiagram(
  parseStateDiagram('stateDiagram-v2\n$body'),
  measurer: const ApproximateTextMeasurer(),
  theme: _redux,
  engine: engine,
);

SceneGroup _group(RenderScene scene, String id) => flattenScene(
  scene.nodes,
).whereType<SceneGroup>().firstWhere((g) => g.id == id);

List<SceneShape> _shapes(SceneGroup group) =>
    flattenScene(group.children).whereType<SceneShape>().toList();

/// The outer (title band) and inner (body) rects of composite [id].
(SceneShape, SceneShape) _composite(RenderScene scene, String id) {
  final rects = _shapes(
    _group(scene, id),
  ).where((s) => s.geometry is RectGeometry).toList();
  return (rects[0], rects[1]);
}

Rect _rect(SceneShape s) => (s.geometry as RectGeometry).rect;

void main() {
  group('composite palette', () {
    test('composites take palette slots in declaration order, nested ones '
        'the next slot', () {
      final scene = _layout('''
  [*] --> First
  state First {
    [*] --> Second
    state Second {
      [*] --> Third
    }
  }
  First --> Active
  state Active {
    A1
  }
''');
      for (final (id, slot) in [('First', 0), ('Second', 1), ('Active', 2)]) {
        final (outer, inner) = _composite(scene, id);
        expect(outer.stroke!.color, _redux.borderColorArray[slot], reason: id);
        expect(outer.stroke!.width, 2, reason: id);
        expect(outer.fill!.color, _redux.bkgColorArray[slot], reason: id);
        expect(inner.stroke!.color, _redux.borderColorArray[slot], reason: id);
        expect(outer.shadow, isNotNull, reason: id);
        expect((outer.geometry as RectGeometry).rx, 12, reason: id);
      }
      // Body: white at the top level, the alt grey one level down.
      expect(
        _composite(scene, 'First').$2.fill!.color,
        _redux.compositeBackground,
      );
      expect(
        _composite(scene, 'Second').$2.fill!.color,
        _redux.compositeTitleBackground,
      );
    });

    test('the body rect starts below the title and stops 4 px above the '
        'outer bottom edge', () {
      final scene = _layout('state C {\n  a\n}\n');
      final (outer, inner) = _composite(scene, 'C');
      final title = flattenScene(
        _group(scene, 'C').children,
      ).whereType<SceneText>().single;
      expect(_rect(inner).left, _rect(outer).left);
      expect(_rect(inner).right, _rect(outer).right);
      expect(_rect(inner).top, closeTo(title.bounds.bottom + 1, 1e-6));
      expect(_rect(outer).bottom - _rect(inner).bottom, closeTo(4, 1e-6));
    });

    // mermaid.js 12.4.1: each part of a body split by `--` is its own
    // dashed box (`rect.divider`) in the composite's palette colour, with
    // its own start state inside it.
    test('concurrency regions are dashed boxes in the colour of their '
        'composite, each holding its own start state', () {
      final scene = _layout('''
  state A {
    a1
  }
  state B {
    [*] --> b1
    --
    [*] --> b2
  }
''');
      final regions = flattenScene(scene.nodes)
          .whereType<SceneGroup>()
          .where((g) => g.id?.startsWith('__region_B_') ?? false)
          .toList();
      expect(regions, hasLength(2));
      final body = _composite(scene, 'B').$2;
      for (final (i, region) in regions.indexed) {
        final box = _shapes(region).single;
        expect(box.stroke!.color, _redux.borderColorArray[1]);
        expect(box.stroke!.dash, [10, 10]);
        expect(box.stroke!.width, 2);
        expect(box.fill!.color, _redux.bkgColorArray[1]);
        final rect = _rect(box);
        expect(_rect(body).contains(rect.center), isTrue);
        for (final id in ['__start_${region.id}', 'b${i + 1}']) {
          final state = flattenScene(
            _group(scene, id).children,
          ).whereType<SceneShape>().first;
          final center = switch (state.geometry) {
            CircleGeometry(:final center) => center,
            RectGeometry(:final rect) => rect.center,
            _ => throw StateError('unexpected shape'),
          };
          expect(rect.contains(center), isTrue, reason: id);
        }
      }
      final r0 = _rect(_shapes(regions[0]).single);
      final r1 = _rect(_shapes(regions[1]).single);
      expect(
        r0.right < r1.left ||
            r1.right < r0.left ||
            r0.bottom < r1.top ||
            r1.bottom < r0.top,
        isTrue,
        reason: 'regions do not overlap',
      );
    });

    // mermaid.js 12.4.1 (elkjs SEPARATE_CHILDREN): the regions are
    // disconnected components, packed in rows (aspect ratio 1.6) smallest
    // first, so three similar regions give two on top and one below.
    test('three regions under ELK pack as two rows, two then one', () {
      final scene = _layout('''
  [*] --> Active
  state Active {
    [*] --> NumLockOff
    NumLockOff --> NumLockOn : EvNumLockPressed
    --
    [*] --> CapsLockOff
    CapsLockOff --> CapsLockOn : EvCapsLockPressed
    --
    [*] --> ScrollLockOff
    ScrollLockOff --> ScrollLockOn : EvScrollLockPressed
  }
''');
      Rect region(int i) =>
          _rect(_shapes(_group(scene, '__region_Active_$i')).single);
      final (num, caps, scroll) = (region(0), region(1), region(2));
      expect(caps.top, closeTo(num.top, 0.5), reason: 'same row');
      expect(caps.left, greaterThan(num.right), reason: 'Caps right of Num');
      expect(scroll.top, greaterThan(num.bottom), reason: 'Scroll below');
      expect(scroll.left, closeTo(num.left, 0.5), reason: 'row start');
    });

    test('a styled composite spends its slot and keeps its own colours', () {
      final scene = _layout('''
  state Styled {
    s1
  }
  state Next {
    n1
  }
  classDef bad fill:#f00,stroke:#00f
  class Styled bad
''');
      final (outer, inner) = _composite(scene, 'Styled');
      expect(inner.fill!.color, const Color(0xffff0000));
      expect(inner.stroke!.color, const Color(0xff0000ff));
      expect(outer.fill!.color, _redux.compositeBackground);
      expect(_redux.borderColorArray, isNot(contains(outer.stroke!.color)));
      // The next composite takes slot 1, not slot 0.
      expect(
        _composite(scene, 'Next').$1.stroke!.color,
        _redux.borderColorArray[1],
      );
    });

    test('slots count across the whole diagram when composites are laid out '
        'on their own (dagre)', () {
      final scene = _layout('''
  [*] --> A
  state A {
    a1
  }
  state B {
    state C {
      c1
    }
  }
''', engine: 'dagre');
      for (final (id, slot) in [('A', 0), ('B', 1), ('C', 2)]) {
        expect(
          _composite(scene, id).$1.stroke!.color,
          _redux.borderColorArray[slot],
          reason: id,
        );
      }
    });

    test(
      'the slot order follows the composite blocks, not the first mention',
      () {
        final scene = _layout('''
  [*] --> Late
  state Early {
    e1
  }
  state Late {
    l1
  }
''');
        expect(
          _composite(scene, 'Early').$1.stroke!.color,
          _redux.borderColorArray[0],
        );
        expect(
          _composite(scene, 'Late').$1.stroke!.color,
          _redux.borderColorArray[1],
        );
      },
    );
  });

  group('states and pseudo-states', () {
    test('a state is 2 px #28253D, rx 5, with the node shadow and a 37 px '
        'single-line height', () {
      final scene = _layout('S1 --> S2\n');
      final rect = _shapes(
        _group(scene, 'S1'),
      ).firstWhere((s) => s.geometry is RectGeometry);
      expect(rect.stroke!.color, _redux.nodeBorder);
      expect(rect.stroke!.width, 2);
      expect((rect.geometry as RectGeometry).rx, 5);
      expect(
        rect.shadow,
        const SceneShadow(color: Color(0x0f000000), dx: 4, dy: 4),
      );
      expect(_rect(rect).height, closeTo(37, 1e-6));
      expect(_rect(rect).width, greaterThanOrEqualTo(136));
    });

    test('start and end circles get the small shadow; the end ring is the '
        'node border colour', () {
      final scene = _layout('[*] --> S1\nS1 --> [*]\n');
      final circles = flattenScene(scene.nodes)
          .whereType<SceneShape>()
          .where((s) => s.geometry is CircleGeometry && s.shadow != null)
          .toList();
      expect(circles, hasLength(2));
      for (final c in circles) {
        expect(c.shadow!.dx, 2);
        expect(c.shadow!.dy, 2);
      }
      final ring = circles.firstWhere(
        (c) => c.fill!.color == _redux.background,
      );
      expect(ring.stroke!.color, _redux.nodeBorder);
    });

    test('fork bars are 10 px thick with a 2 px outline', () {
      final scene = _layout('state f <<fork>>\n[*] --> f\nf --> A\n');
      final bar = _shapes(_group(scene, 'f')).single;
      expect(_rect(bar).height, 10);
      expect(bar.stroke!.width, 2);
    });

    test('a classDef colour paints the state label', () {
      final scene = _layout(
        'S1 --> S2\nclassDef hot fill:#f00,color:white\n'
        'class S1 hot\n',
      );
      final text = flattenScene(
        _group(scene, 'S1').children,
      ).whereType<SceneText>().single;
      expect(text.color, const Color(0xffffffff));
    });
  });

  group('transitions, labels and notes', () {
    test('transitions are 2 px with a barb whose tip stops 3.5 px before the '
        'target', () {
      final scene = _layout('A --> B\n');
      final edge = _group(scene, 'trans_A_B_0');
      final shapes = _shapes(edge);
      final line = shapes.firstWhere((s) => s.geometry is PathGeometry);
      expect(line.stroke!.width, 2);
      final barb = shapes.firstWhere((s) => s.geometry is PolygonGeometry);
      final points = (barb.geometry as PolygonGeometry).points;
      expect(points, hasLength(4));
      final target = _rect(
        _shapes(
          _group(scene, 'B'),
        ).firstWhere((s) => s.geometry is RectGeometry),
      );
      expect(target.top - points.first.y, closeTo(3.5, 1e-6));
    });

    test('ELK bends are rounded', () {
      final scene = _layout('''
  A --> B
  A --> C
  B --> D
  C --> D
''');
      final paths = flattenScene(scene.nodes)
          .whereType<SceneGroup>()
          .where((g) => g.role == SceneGroupRole.edge)
          .expand(_shapes)
          .map((s) => s.geometry)
          .whereType<PathGeometry>();
      expect(paths.expand((p) => p.commands).whereType<QuadTo>(), isNotEmpty);
    });

    test(
      'the label background is the text box, opaque edgeLabelBackground',
      () {
        final scene = _layout('A --> B : go\n');
        final label = _group(scene, 'translabel_0');
        final box = _shapes(label).single;
        final text = flattenScene(label.children).whereType<SceneText>().single;
        expect(_rect(box), text.bounds);
        expect((box.geometry as RectGeometry).rx, 0);
        expect(box.fill!.color, _redux.edgeLabelBackground);
      },
    );

    test('notes are at least 150 px wide with 15 px padding, a 2 px dark '
        'outline and the node shadow', () {
      final scene = _layout('A --> B\nnote right of A : n\n');
      final note = _shapes(_group(scene, '__note0')).single;
      expect(_rect(note).width, 150);
      final text = flattenScene(
        _group(scene, '__note0').children,
      ).whereType<SceneText>().single;
      expect(_rect(note).height, closeTo(text.bounds.height + 30, 1e-6));
      expect(note.stroke!.color, _redux.nodeBorder);
      expect(note.stroke!.width, 2);
      expect(note.shadow, isNotNull);
      final link = flattenScene(
        scene.nodes,
      ).whereType<SceneShape>().firstWhere((s) => s.stroke?.dash != null);
      expect(link.stroke!.dash, [2, 2]);
      expect(link.stroke!.width, 2);
    });

    // mermaid.js 12.4.1 lays the note link out as an ELK edge: from the
    // state to a note on its right, from a note on its left to the state.
    // The note lands one layer below or above and the link bends around.
    test('note links are routed ELK edges between the state and the note', () {
      final scene = _layout('''
  [*] --> First
  First --> Second
  Second --> Third
  note right of First : right note
  note left of Third : left note
''');
      Rect box(String id) => _rect(
        _shapes(
          _group(scene, id),
        ).firstWhere((s) => s.geometry is RectGeometry),
      );
      List<Point> ends(String id) {
        final commands =
            (_shapes(_group(scene, id)).single.geometry as PathGeometry)
                .commands;
        final last = commands.last;
        return [
          (commands.first as MoveTo).p,
          switch (last) {
            LineTo(:final p) || QuadTo(:final p) => p,
            _ => throw StateError('unexpected $last'),
          },
        ];
      }

      final first = box('First'), rightNote = box('__note0');
      final third = box('Third'), leftNote = box('__note1');
      expect(rightNote.top, greaterThan(first.bottom));
      expect(leftNote.bottom, lessThan(third.top));

      final right = ends('__notelink0');
      expect(right[0].y, closeTo(first.bottom, 1e-6));
      expect(right[1].y, closeTo(rightNote.top, 1e-6));
      final left = ends('__notelink1');
      expect(left[0].y, closeTo(leftNote.bottom, 1e-6));
      expect(left[1].y, closeTo(third.top, 1e-6));
      // The notes are beside the main column, so both links bend.
      for (final id in ['__notelink0', '__notelink1']) {
        final path = _shapes(_group(scene, id)).single.geometry as PathGeometry;
        expect(path.commands.whereType<QuadTo>(), isNotEmpty, reason: id);
      }
    });
  });
}
