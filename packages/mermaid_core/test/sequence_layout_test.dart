/// Structural tests for the sequence diagram layout.
library;

import 'support/scene.dart';

import 'support/fixtures.dart';

import 'package:mermaid_core/mermaid_core.dart' show Mermaid;
import 'package:mermaid_core/src/diagrams/sequence/sequence_layout.dart';
import 'package:mermaid_core/src/diagrams/sequence/sequence_parser.dart';
import 'package:mermaid_core/src/geometry.dart';
import 'package:mermaid_core/src/ir/scene.dart';
import 'package:mermaid_core/src/ir/scene_utils.dart';
import 'package:mermaid_core/src/text/approximate_text_measurer.dart';
import 'package:mermaid_core/src/theme/theme.dart';
import 'package:test/test.dart';

RenderScene layout(String body) => layoutSequence(
  parseSequence('sequenceDiagram\n$body'),
  measurer: const ApproximateTextMeasurer(),
  theme: MermaidTheme.defaultTheme,
);

Iterable<SceneGroup> groups(RenderScene s, String prefix) => flattenScene(
  s.nodes,
).whereType<SceneGroup>().where((g) => (g.id ?? '').startsWith(prefix));

Rect geometryBounds(ShapeGeometry g) {
  Rect points(List<Point> pts) {
    var r = Rect.fromLTWH(pts.first.x, pts.first.y, 0, 0);
    for (final p in pts) {
      r = r.union(Rect.fromLTWH(p.x, p.y, 0, 0));
    }
    return r;
  }

  return switch (g) {
    RectGeometry(:final rect) => rect,
    CircleGeometry(:final center, :final radius) => Rect.fromCenter(
      center,
      radius * 2,
      radius * 2,
    ),
    EllipseGeometry(:final center, :final rx, :final ry) => Rect.fromCenter(
      center,
      rx * 2,
      ry * 2,
    ),
    PolygonGeometry(points: final pts) => points(pts),
    PathGeometry(:final commands) => points([
      for (final c in commands)
        ...switch (c) {
          MoveTo(:final p) => [p],
          LineTo(:final p) => [p],
          QuadTo(:final c, :final p) => [c, p],
          CubicTo(:final c1, :final c2, :final p) => [c1, c2, p],
          ClosePath() => const <Point>[],
        },
    ]),
  };
}

Rect groupBounds(SceneGroup g) {
  Rect? acc;
  for (final n in flattenScene(g.children)) {
    final b = switch (n) {
      SceneShape(:final geometry) => geometryBounds(geometry),
      SceneText(:final bounds) => bounds,
      _ => null,
    };
    if (b != null) acc = acc == null ? b : acc.union(b);
  }
  return acc!;
}

void main() {
  test('fixture 01 wraps explicit wrap labels into a compact scene', () {
    final source = readFixture('upstream_sequence/01.mmd');
    final scene = layoutSequence(
      parseSequence(source),
      measurer: const ApproximateTextMeasurer(),
      theme: MermaidTheme.defaultTheme,
    );
    final texts = flattenScene(scene.nodes).whereType<SceneText>().toList();

    expect(texts.any((text) => text.text.startsWith('wrap:')), isFalse);
    expect(texts.any((text) => text.text.startsWith('nowrap:')), isFalse);
    final wrappedMessage = texts.singleWhere(
      (text) => text.text.startsWith('John! Are you still debating'),
    );
    expect(wrappedMessage.text.split('\n'), hasLength(greaterThan(1)));
    final unwrappedNote = texts.singleWhere(
      (text) => text.text.startsWith("John's trying hard"),
    );
    expect(unwrappedNote.text, isNot(contains('\n')));

    // Wrapping is what keeps the scene compact: a `wrap:` message is laid out
    // inside the gap between its two participants (centre distance plus
    // 2 * wrapPadding), never at its full single-line width.
    double centerX(String id) => groupBounds(
      groups(scene, 'actor_$id').firstWhere((g) => g.id == 'actor_$id'),
    ).center.x;
    const wrapPadding = 10.0;
    final wrapBudget =
        (centerX('John') - centerX('Bob')).abs() + 2 * wrapPadding;
    expect(wrappedMessage.bounds.width, lessThanOrEqualTo(wrapBudget));
    final unwrappedWidth = const ApproximateTextMeasurer()
        .measure(
          wrappedMessage.text.replaceAll('\n', ' '),
          wrappedMessage.style,
        )
        .width;
    expect(wrappedMessage.bounds.width, lessThan(unwrappedWidth));
  });

  test('columns ordered left to right, boxes mirrored top and bottom', () {
    final s = layout('participant A\nparticipant B\nparticipant C\nA->>B: x');
    double centerX(String id) => groupBounds(
      groups(s, 'actor_$id').firstWhere((g) => g.id == 'actor_$id'),
    ).center.x;
    expect(centerX('A'), lessThan(centerX('B')));
    expect(centerX('B'), lessThan(centerX('C')));
    // Mirrored bottom boxes exist and sit below the top ones.
    final top = groupBounds(groups(s, 'actor_A').first);
    final bottom = groupBounds(groups(s, 'actor_A_bottom').single);
    expect(bottom.top, greaterThan(top.bottom));
  });

  test('messages are y-ordered by statement order', () {
    final s = layout('A->>B: one\nB->>A: two\nA->>B: three');
    final ys = groups(s, 'msg_').map((g) => groupBounds(g).bottom).toList();
    expect(ys.length, 3);
    expect(ys[0], lessThan(ys[1]));
    expect(ys[1], lessThan(ys[2]));
  });

  test('message arrow spans between the two lifelines', () {
    final s = layout('participant A\nparticipant B\nA->>B: hello');
    final ax = groupBounds(groups(s, 'actor_A').first).center.x;
    final bx = groupBounds(groups(s, 'actor_B').first).center.x;
    final msg = groupBounds(groups(s, 'msg_A_B').single);
    expect(msg.left, closeTo(ax, 30));
    expect(msg.right, closeTo(bx, 30));
  });

  test('activation bar spans the +/- pair', () {
    final s = layout('A->>+B: go\nB-->>-A: done');
    // The activation rect is a 10px-wide standalone shape.
    final bars = flattenScene(s.nodes).whereType<SceneShape>().where(
      (n) =>
          n.geometry is RectGeometry &&
          ((n.geometry as RectGeometry).rect.width - 10).abs() < 0.1,
    );
    expect(bars, hasLength(1));
    final bar = (bars.single.geometry as RectGeometry).rect;
    final msgs = groups(s, 'msg_').map(groupBounds).toList();
    expect(bar.top, lessThanOrEqualTo(msgs[1].top + 1));
    expect(bar.bottom, greaterThanOrEqualTo(msgs[1].bottom - 6));
  });

  test('auth activations align badges and leave side-note clearance', () {
    final s = layout('''
autonumber
actor U as User
participant W as Web App
participant S as Auth Service
U->>+W: Login request
W->>+S: Validate credentials
Note right of S: Check password hash
alt valid
    S-->>W: Token
    W-->>U: Welcome!
else invalid
    S-->>-W: 401
    W-->>-U: Try again
end
''');

    double actorCenter(String id) => groupBounds(
      groups(s, 'actor_$id').firstWhere((group) => group.id == 'actor_$id'),
    ).center.x;

    final bars = flattenScene(s.nodes)
        .whereType<SceneShape>()
        .map((shape) => shape.geometry)
        .whereType<RectGeometry>()
        .map((geometry) => geometry.rect)
        .where((rect) => (rect.width - 10).abs() < 0.1)
        .toList();
    final webBar = bars.singleWhere(
      (rect) => (rect.center.x - actorCenter('W')).abs() < 0.1,
    );
    final authBar = bars.singleWhere(
      (rect) => (rect.center.x - actorCenter('S')).abs() < 0.1,
    );
    expect(webBar.center.x, closeTo(actorCenter('W'), 1e-9));
    expect(authBar.center.x, closeTo(actorCenter('S'), 1e-9));

    Rect badge(String number) => flattenScene(
      s.nodes,
    ).whereType<SceneText>().singleWhere((text) => text.text == number).bounds;
    expect(badge('2').center.x, closeTo(webBar.center.x, 1e-9));
    expect(badge('3').center.x, closeTo(authBar.center.x, 1e-9));

    // `Note right of` starts actorMargin/2 right of the lifeline, which clears
    // the half-width of the activation bar drawn on that lifeline.
    const actorMargin = 50.0;
    const activationWidth = 10.0;
    final note = groupBounds(groups(s, 'note').single);
    expect(note.left, closeTo(actorCenter('S') + actorMargin / 2, 1e-9));
    expect(
      note.left - authBar.right,
      closeTo(actorMargin / 2 - activationWidth / 2, 1e-9),
    );
  });

  test('a created participant exposes both its top and bottom box', () {
    final s = layout(
      'participant A\nparticipant B\n'
      'A->>B: hello\n'
      'create participant C\n'
      'B->>C: made you\n',
    );
    final ids = flattenScene(s.nodes)
        .whereType<SceneGroup>()
        .map((group) => group.id)
        .whereType<String>()
        .toList();
    // Both boxes used to be emitted as `actor_C_bottom`, which dropped
    // `actor_C` from the public hover/tap surface entirely.
    expect(ids.where((id) => id == 'actor_C'), hasLength(1));
    expect(ids.where((id) => id == 'actor_C_bottom'), hasLength(1));
    expect(s.nodeBounds.keys, contains('actor_C'));

    final top = groupBounds(
      groups(s, 'actor_C').firstWhere((group) => group.id == 'actor_C'),
    );
    final bottom = groupBounds(groups(s, 'actor_C_bottom').single);
    expect(bottom.top, greaterThan(top.bottom));
    // The created box starts below the diagram top, unlike a declared one.
    final declared = groupBounds(
      groups(s, 'actor_A').firstWhere((group) => group.id == 'actor_A'),
    );
    expect(top.top, greaterThan(declared.bottom));
  });

  test('an arrow into an active participant stops on its bar', () {
    // Upstream ends a message on the target's activation-bar edge
    // (`stopx = isArrowToRight ? toLeft : toRight`), not on its lifeline, and
    // nested bars step right by half an activation width each. The sending
    // side already did this; the tip ignored it.
    final s = layout(
      'participant A\nparticipant B\n'
      'A->>B: on the lifeline\n'
      'activate B\n'
      'activate B\n'
      'A->>B: on the nested bar\n'
      'deactivate B\n'
      'deactivate B\n',
    );
    final arrows = groups(s, 'msg_').map(groupBounds).toList()
      ..sort((a, b) => a.top.compareTo(b.top));
    expect(arrows, hasLength(2));

    // The nested bar is drawn at [x, x + activationWidth]; the tip moves with
    // its centre, half an activation width right of the bare lifeline.
    const activationWidth = 10.0;
    expect(
      arrows[1].right - arrows[0].right,
      closeTo(activationWidth / 2, 1e-9),
    );
  });

  test('note over two participants spans both lifelines', () {
    final s = layout(
      'participant A\nparticipant B\nA->>B: x\n'
      'Note over A,B: across',
    );
    final ax = groupBounds(groups(s, 'actor_A').first).center.x;
    final bx = groupBounds(groups(s, 'actor_B').first).center.x;
    final note = groupBounds(groups(s, 'note').single);
    expect(note.left, lessThan(ax));
    expect(note.right, greaterThan(bx));
  });

  test('loop frame encloses its messages', () {
    final s = layout('loop forever\nA->>B: ping\nB-->>A: pong\nend');
    final frame = groupBounds(groups(s, 'frame_loop').single);
    for (final m in groups(s, 'msg_')) {
      final b = groupBounds(m);
      expect(frame.top, lessThan(b.top));
      expect(frame.bottom, greaterThan(b.bottom));
    }
    // Keyword tab text present.
    expect(
      flattenScene(s.nodes).whereType<SceneText>().any((t) => t.text == 'loop'),
      isTrue,
    );
  });

  test('nested rect backgrounds paint parent before child', () {
    final s = layout('''
box rgb(10, 20, 30) Group
participant A
participant B
end
rect rgb(200, 220, 100)
  rect rgb(200, 255, 200)
    A->>B: inside
  end
  A->>B: parent only
end
rect rgb(100, 110, 120)
  A->>B: sibling
end
''');
    const participantColor = 0xff0a141e;
    const parentColor = 0xffc8dc64;
    const childColor = 0xffc8ffc8;
    const siblingColor = 0xff646e78;
    final coloredRects = s.nodes.whereType<SceneShape>().where(
      (shape) => shape.geometry is RectGeometry && shape.fill != null,
    );
    final colors = coloredRects
        .map((shape) => shape.fill!.color.value)
        .toList();
    expect(
      colors,
      containsAllInOrder([
        participantColor,
        parentColor,
        childColor,
        siblingColor,
      ]),
    );

    Rect rectOf(int color) =>
        (coloredRects
                    .singleWhere((shape) => shape.fill!.color.value == color)
                    .geometry
                as RectGeometry)
            .rect;
    final parent = rectOf(parentColor);
    final child = rectOf(childColor);
    final sibling = rectOf(siblingColor);
    expect(child.top, greaterThan(parent.top));
    expect(child.bottom, lessThan(parent.bottom));
    expect(child.left, lessThan(parent.right));
    expect(child.right, greaterThan(parent.left));
    expect(sibling.top, greaterThan(parent.bottom));
  });

  test('alt divider renders bracketed label', () {
    final s = layout('alt ok\nA->>B: a\nelse failed\nA->>B: b\nend');
    expect(
      flattenScene(
        s.nodes,
      ).whereType<SceneText>().any((t) => t.text == '[failed]'),
      isTrue,
    );
  });

  test('self message stays right of the lifeline', () {
    final s = layout('A->>A: think');
    final ax = groupBounds(groups(s, 'actor_A').first).center.x;
    final msg = groupBounds(groups(s, 'msg_A_A').single);
    expect(msg.right, greaterThan(ax + 20));
  });

  test('autonumber emits number badges', () {
    final s = layout('autonumber\nA->>B: one\nB->>A: two');
    final texts = flattenScene(
      s.nodes,
    ).whereType<SceneText>().map((t) => t.text);
    expect(texts, containsAll(['1', '2']));
  });

  test('scene bounds enclose everything with margin', () {
    final s = layout(
      'A->>B: x\nNote left of A: way left\nloop l\nA->>B: y\nend',
    );
    for (final n in flattenScene(s.nodes)) {
      final b = switch (n) {
        SceneShape(geometry: RectGeometry(:final rect)) => rect,
        SceneText(:final bounds) => bounds,
        _ => null,
      };
      if (b == null) continue;
      expect(b.left, greaterThanOrEqualTo(-0.5));
      expect(b.top, greaterThanOrEqualTo(-0.5));
      expect(b.right, lessThanOrEqualTo(s.size.width + 0.5));
      expect(b.bottom, lessThanOrEqualTo(s.size.height + 0.5));
    }
  });

  test('actor keyword draws a stick figure (circle head)', () {
    final s = layout('actor A\nA->>B: x');
    final actorGroup = groups(s, 'actor_A').first;
    expect(
      flattenScene(
        actorGroup.children,
      ).whereType<SceneShape>().any((n) => n.geometry is CircleGeometry),
      isTrue,
    );
  });

  group('mermaid.js 12 neo look (redux-color)', () {
    const redux = MermaidTheme.reduxColorTheme;
    // The default `Mermaid` renderer resolves sequence diagrams to
    // redux-color + neo, as mermaid.js 12 does.
    RenderScene render(String body) => Mermaid(
      measurer: const ApproximateTextMeasurer(),
    ).render('sequenceDiagram\n$body');

    SceneShape actorRect(RenderScene s, String id) => groups(s, 'actor_$id')
        .firstWhere((g) => g.id == 'actor_$id')
        .children
        .whereType<SceneShape>()
        .single;

    test('participants take palette slots in order, actors included', () {
      final s = render(
        'actor U\nparticipant A\nparticipant B\nU->>A: hi\nA->>B: yo',
      );
      // `actor U` takes slot 0, so A is slot 1 and B slot 2.
      final a = actorRect(s, 'A');
      final b = actorRect(s, 'B');
      expect(a.stroke!.color, redux.borderColorArray[1]);
      expect(a.fill!.color, redux.bkgColorArray[1]);
      expect(b.stroke!.color, redux.borderColorArray[2]);
      expect(b.fill!.color, redux.bkgColorArray[2]);
      // The stick figure of U is drawn in slot 0's border colour.
      final figure = shapesOf(
        groups(s, 'actor_U').firstWhere((g) => g.id == 'actor_U').children,
      ).where((n) => n.stroke != null);
      expect(figure.map((n) => n.stroke!.color).toSet(), {
        redux.borderColorArray[0],
      });
    });

    test('participant box is 74 tall, rx 6, 2px border, with shadow', () {
      final s = render('participant A\nparticipant B\nA->>B: x');
      final box = actorRect(s, 'A');
      final geometry = box.geometry as RectGeometry;
      expect(geometry.rect.height, 74);
      expect(geometry.rx, 6);
      expect(box.stroke!.width, 2);
      expect(box.shadow, isNotNull);
      expect(box.shadow!.dx, 4);
      expect(box.shadow!.dy, 4);
    });

    test('a two-line participant label grows every actor row', () {
      final s = render('participant A as One<br/>Two\nparticipant B\nA->>B: x');
      // 44 glyph band + 12 gaps + two 18px lines.
      expect((actorRect(s, 'B').geometry as RectGeometry).rect.height, 92);
    });

    test('stick figure fits the 44px glyph band above its label', () {
      final s = render('actor U\nparticipant A\nU->>A: x');
      final group = groups(s, 'actor_U').firstWhere((g) => g.id == 'actor_U');
      final head = shapesOf(
        group.children,
      ).map((n) => n.geometry).whereType<CircleGeometry>().single;
      final top = (actorRect(s, 'A').geometry as RectGeometry).rect.top;
      expect(head.radius, closeTo(10.15, 0.01));
      expect(head.center.y - top, closeTo(10.15, 0.01));
      final label = textsOf(group.children).single;
      expect(label.bounds.center.y - top, closeTo(59, 0.5));
    });

    test('activation bars take the palette of their participant', () {
      final s = render('participant A\nparticipant B\nA->>+B: x\nB-->>-A: y');
      final bar = shapesOf(s.nodes).firstWhere((n) {
        final g = n.geometry;
        return g is RectGeometry && g.rect.width == 10;
      });
      expect(bar.stroke!.color, redux.borderColorArray[1]);
      expect(bar.fill!.color, redux.bkgColorArray[1]);
      expect(bar.shadow, isNull);
    });

    test('message lines stop 3px short and dotted lines dash 3,3', () {
      final s = render('participant A\nparticipant B\nA->>B: x\nB-->>A: y');
      final lifelineX = {
        for (final id in ['A', 'B'])
          id: groupBounds(
            groups(s, 'actor_$id').firstWhere((g) => g.id == 'actor_$id'),
          ).center.x,
      };
      SceneShape line(String id) => shapesOf(
        groups(s, id).single.children,
      ).firstWhere((n) => n.geometry is PathGeometry);
      double endX(SceneShape shape) =>
          ((shape.geometry as PathGeometry).commands.last as LineTo).p.x;
      expect(endX(line('msg_A_B')), closeTo(lifelineX['B']! - 3, 0.01));
      expect(endX(line('msg_B_A')), closeTo(lifelineX['A']! + 3, 0.01));
      expect(line('msg_B_A').stroke!.dash, [3, 3]);
      // Arrowheads follow signalColor, not the black lineColor.
      final head = shapesOf(
        groups(s, 'msg_A_B').single.children,
      ).firstWhere((n) => n.geometry is PolygonGeometry);
      expect(head.fill!.color, redux.signalColor);
      expect(head.fill!.color, isNot(redux.lineColor));
    });

    test('lifelines are 2px wide', () {
      final s = render('participant A\nparticipant B\nA->>B: x');
      final lifelines = shapesOf(s.nodes).where((n) {
        final g = n.geometry;
        return g is PathGeometry &&
            g.commands.length == 2 &&
            n.stroke?.color == redux.actorLineColor &&
            (g.commands[0] as MoveTo).p.x == (g.commands[1] as LineTo).p.x;
      });
      expect(lifelines, hasLength(2));
      expect(lifelines.map((n) => n.stroke!.width).toSet(), {2});
    });

    test('loop label tab is 35 tall with a centred weight-400 keyword', () {
      final s = render(
        'participant A\nparticipant B\nloop Every minute\nA->>B: x\nend',
      );
      final labels = groups(s, 'framelabel_loop').single.children;
      final tab = labels.whereType<SceneShape>().single;
      final tabBounds = geometryBounds(tab.geometry);
      expect(tabBounds.height, 35);
      expect(tab.shadow, isNull);
      final keyword = labels.whereType<SceneText>().firstWhere(
        (t) => t.text == 'loop',
      );
      expect(keyword.style.fontWeight, 400);
      expect(keyword.bounds.center.x, closeTo(tabBounds.center.x, 0.01));
    });

    test('alt section titles have no background chip', () {
      final s = render(
        'participant A\nparticipant B\nalt ok\nA->>B: x\nelse fail\nB->>A: y\nend',
      );
      final labels = groups(s, 'framelabel_alt').single.children;
      expect(
        labels.whereType<SceneText>().map((t) => t.text),
        contains('[fail]'),
      );
      // Only the label tab is a shape.
      expect(labels.whereType<SceneShape>(), hasLength(1));
    });

    test('sequence text is 16px Recursive, notes weight 400', () {
      final s = render(
        'participant A\nparticipant B\nA->>B: hello\nNote right of B: n',
      );
      final texts = textsOf(
        s.nodes,
      ).where((t) => t.text == 'hello' || t.text == 'n' || t.text == 'A');
      // `A` twice: the top and the mirrored bottom box.
      expect(texts, hasLength(4));
      for (final t in texts) {
        expect(t.style.fontSize, 16);
        expect(t.style.fontFamily, redux.fontFamily);
        expect(t.style.fontWeight, 400);
      }
      final note = shapesOf(groups(s, 'note').single.children).single;
      expect(note.shadow, isNull);
      expect(note.stroke!.color, redux.noteBorderColor);
    });

    test('autonumber badge is an r=12 circle in signalColor', () {
      final s = render('autonumber\nparticipant A\nparticipant B\nA->>B: x');
      final badge = shapesOf(
        groups(s, 'msg_A_B').single.children,
      ).where((n) => n.geometry is CircleGeometry).single;
      expect((badge.geometry as CircleGeometry).radius, 12);
      expect(badge.fill!.color, redux.signalColor);
    });
  });

  group('mermaid.js parity fixes', () {
    RenderScene render(String body) => Mermaid(
      measurer: const ApproximateTextMeasurer(),
    ).render('sequenceDiagram\n$body');

    List<String> badges(RenderScene s) => [
      for (final g in groups(s, 'msg_'))
        for (final t in flattenScene(g.children).whereType<SceneText>())
          if (int.tryParse(t.text) != null) t.text,
    ];

    for (final (name, draw) in [('classic', layout), ('neo', render)]) {
      test('$name: autonumber switched on later counts every earlier '
          'message', () {
        final s = draw(
          'A->>B: one\nB->>A: two\nautonumber\nA->>B: three\n'
          'autonumber off\nB->>A: four\nautonumber\nA->>B: five\n'
          'autonumber 100\nB->>A: six\nA->>B: seven',
        );
        expect(badges(s), ['3', '5', '100', '101']);
      });

      test('$name: a self message label sits above the loop, centred on '
          'the lifeline', () {
        final s = draw('participant A\nparticipant B\nA->>A: think\nA->>B: x');
        final ax = groupBounds(
          groups(s, 'actor_A').firstWhere((g) => g.id == 'actor_A'),
        ).center.x;
        final msg = groups(s, 'msg_A_A').single;
        final label = flattenScene(
          msg.children,
        ).whereType<SceneText>().single.bounds;
        final path =
            shapesOf(msg.children).firstWhere((n) => n.fill == null).geometry
                as PathGeometry;
        final start = (path.commands.first as MoveTo).p;
        final loop = geometryBounds(path);
        expect(label.center.x, closeTo(ax, 0.5));
        // The label is above the point where the loop leaves the lifeline.
        expect(label.bottom, lessThanOrEqualTo(start.y));
        // The loop leaves the lifeline to the right and comes back to it.
        expect(start.x, closeTo(ax, 0.5));
        expect(loop.right, greaterThan(ax + 30));
      });

      test('$name: single-side notes are at least the participant width', () {
        final s = draw(
          'participant A\nparticipant B\nA->>B: hi\n'
          'Note right of B: ok\nNote left of A: hm\nNote over B: x',
        );
        final actorWidth = groupBounds(
          groups(s, 'actor_B').firstWhere((g) => g.id == 'actor_B'),
        ).width;
        final widths = [
          for (final g in groups(s, 'note'))
            geometryBounds(shapesOf(g.children).first.geometry).width,
        ];
        expect(widths, hasLength(3));
        for (final w in widths) {
          expect(w, closeTo(actorWidth, 1));
        }
      });
    }

    test('participant types draw their own glyph, labelled with the id', () {
      final s = render(
        'participant B@{ "type": "boundary" }\n'
        'participant C@{ "type": "control" }\n'
        'participant E@{ "type": "entity" }\n'
        'participant D@{ "type": "database" }\n'
        'participant L@{ "type": "collections" }\n'
        'participant Q@{ "type": "queue" }\n'
        'B->>C: a\nC->>E: b\nE->>D: c\nD->>L: d\nL->>Q: e',
      );
      SceneGroup top(String id) =>
          groups(s, 'actor_$id').firstWhere((g) => g.id == 'actor_$id');
      List<SceneShape> shapes(String id) => shapesOf(top(id).children).toList();
      String label(String id) =>
          flattenScene(top(id).children).whereType<SceneText>().single.text;

      // Six columns, no stray participant named after the raw declaration.
      expect(
        groups(s, 'actor_').where((g) => !g.id!.endsWith('_bottom')).length,
        6,
      );
      for (final id in ['B', 'C', 'E', 'D', 'L', 'Q']) {
        expect(label(id), id);
      }

      // Boundary: an r=22 circle with a bar to its left.
      final boundaryCircle = shapes(
        'B',
      ).map((n) => n.geometry).whereType<CircleGeometry>().single;
      expect(boundaryCircle.radius, 22);
      final bar = geometryBounds(shapes('B').first.geometry);
      expect(bar.left, closeTo(boundaryCircle.center.x - 55, 0.01));
      expect(bar.height, closeTo(20, 0.01));

      // Control: an r=22 circle with an arrowhead on its top.
      final control = shapes('C');
      final controlCircle = control.first.geometry as CircleGeometry;
      final head = geometryBounds(control[1].geometry);
      expect(head.top, lessThan(controlCircle.center.y - controlCircle.radius));
      expect(head.left, lessThan(controlCircle.center.x));

      // Entity: an r=22 circle standing on a line.
      final entity = shapes('E');
      final entityCircle = entity.first.geometry as CircleGeometry;
      final base = geometryBounds(entity[1].geometry);
      expect(base.top, closeTo(entityCircle.center.y + 22, 0.01));
      expect(base.width, closeTo(44, 0.01));

      // Database: a 50px wide cylinder in the 44px glyph band.
      final database = shapes('D');
      final cylinder = geometryBounds(database.first.geometry);
      expect(cylinder.width, closeTo(50, 0.01));
      expect(cylinder.height, closeTo(44, 0.01));
      expect(database[1].geometry, isA<EllipseGeometry>());

      // Collections: two rects, the front one 6px down and left.
      final rects = [
        for (final n in shapes('L'))
          if (n.geometry case RectGeometry(:final rect)) rect,
      ];
      expect(rects, hasLength(2));
      expect(rects[1].left - rects[0].left, closeTo(-6, 0.01));
      expect(rects[1].top - rects[0].top, closeTo(6, 0.01));

      // Queue: a horizontal cylinder as wide as the column.
      final queue = geometryBounds(shapes('Q').first.geometry);
      expect(queue.width, closeTo(150, 0.01));
      expect(queue.height, lessThan(queue.width));
    });

    test('a typed participant takes its own palette slot only once', () {
      const redux = MermaidTheme.reduxColorTheme;
      final s = render(
        'participant A\nA->>DB: q\nparticipant DB@{ "type": "database" }\n'
        'participant Z\nDB->>Z: r',
      );
      final strokes = [
        for (final id in ['A', 'DB', 'Z'])
          shapesOf(
            groups(
              s,
              'actor_$id',
            ).firstWhere((g) => g.id == 'actor_$id').children,
          ).first.stroke!.color,
      ];
      expect(strokes, [
        redux.borderColorArray[0],
        redux.borderColorArray[1],
        redux.borderColorArray[2],
      ]);
    });

    test('classic: a database is drawn at the mermaid.js 11 offsets', () {
      final s = layout('participant D@{ "type": "database" }\nD->>B: q');
      final top = groups(s, 'actor_D').firstWhere((g) => g.id == 'actor_D');
      final label = flattenScene(
        top.children,
      ).whereType<SceneText>().single.bounds;
      final cylinder = geometryBounds(shapesOf(top.children).first.geometry);
      // mermaid.js 11: cylinder 50 x 57 at the top, label centre 67.5 below
      // the row top.
      expect(cylinder.width, closeTo(50, 0.01));
      expect(label.center.y - cylinder.top, closeTo(67.5 - 7.14, 0.1));
    });
  });
}
