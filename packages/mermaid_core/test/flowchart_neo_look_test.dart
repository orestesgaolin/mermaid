/// The mermaid.js 12 default look of flowcharts: theme `redux-color` with
/// look `neo` (spec parts 3, 4 and 11), under both layout engines.
library;

import 'dart:math' as math;

import 'package:mermaid_core/mermaid_core.dart';
import 'package:test/test.dart';

const _measurer = ApproximateTextMeasurer();

RenderScene _render(String source) =>
    Mermaid(measurer: _measurer).render(source);

String _withLayout(String layout, String body) =>
    '---\nconfig:\n  layout: $layout\n---\n$body';

Iterable<SceneNode> _walk(Iterable<SceneNode> nodes) sync* {
  for (final node in nodes) {
    yield node;
    if (node is SceneGroup) yield* _walk(node.children);
  }
}

SceneGroup _group(RenderScene scene, String id) =>
    _walk(scene.nodes).whereType<SceneGroup>().firstWhere((g) => g.id == id);

/// The first filled shape of a group: a node body or a cluster rect.
SceneShape _body(SceneGroup group) => _walk(
  group.children,
).whereType<SceneShape>().firstWhere((s) => s.fill != null);

Rect _rectOf(SceneShape shape) => (shape.geometry as RectGeometry).rect;

SceneGroup _edge(RenderScene scene, String from, String to) =>
    _walk(scene.nodes).whereType<SceneGroup>().firstWhere(
      (g) =>
          g.role == SceneGroupRole.edge &&
          g.edge?.fromId == from &&
          g.edge?.toId == to,
    );

SceneShape _stroke(SceneGroup edge) => edge.children
    .whereType<SceneShape>()
    .firstWhere((s) => s.paintRole == ScenePaintRole.edgeStroke);

List<SceneShape> _markers(SceneGroup edge) => edge.children
    .whereType<SceneShape>()
    .where((s) => s.paintRole == ScenePaintRole.edgeMarker)
    .toList();

Point _lastPoint(SceneShape path) {
  final last = (path.geometry as PathGeometry).commands.last;
  return switch (last) {
    MoveTo(:final p) || LineTo(:final p) || CubicTo(:final p) => p,
    QuadTo(:final p) => p,
    _ => throw StateError('unexpected $last'),
  };
}

void main() {
  for (final layout in ['elk', 'dagre']) {
    group('$layout layout', () {
      test('nodes are white with a 2px ink border and a hard drop shadow', () {
        final scene = _render(
          _withLayout(layout, 'flowchart LR\n  A[Rect] --> B(Rounded)\n'),
        );
        for (final id in ['A', 'B']) {
          final body = _body(_group(scene, id));
          expect(body.fill!.color, const Color(0xffffffff), reason: id);
          expect(body.stroke!.color, const Color(0xff28253d), reason: id);
          expect(body.stroke!.width, 2, reason: id);
          expect(
            body.shadow,
            const SceneShadow(color: Color(0x0f000000), dx: 4, dy: 4),
            reason: id,
          );
        }
        expect((_body(_group(scene, 'B')).geometry as RectGeometry).rx, 12);
      });

      test('classDef restyles a node and keeps its shadow', () {
        final scene = _render(
          _withLayout(
            layout,
            'flowchart LR\n  A --> T\n'
            '  classDef hot fill:#f96,stroke:#333,stroke-width:4px\n'
            '  class T hot\n',
          ),
        );
        final body = _body(_group(scene, 'T'));
        expect(body.fill!.color, const Color(0xffff9966));
        expect(body.stroke!.color, const Color(0xff333333));
        expect(body.stroke!.width, 4);
        expect(body.shadow, isNotNull);
      });

      test('short labels are sized from a 120px label box', () {
        final scene = _render(
          _withLayout(
            layout,
            'flowchart LR\n  A[Hi] --> B([Pill]) --> C{Q} --> D((Round))\n',
          ),
        );
        final line = _measurer.measure(
          'Hi',
          const SceneTextStyle(
            fontFamily: '"Recursive Variable", arial, sans-serif',
            fontSize: 14,
            lineHeight: 1.5,
          ),
        );
        final rect = _rectOf(_body(_group(scene, 'A')));
        // squareRect.ts neo padding: 16 / 12 on each side.
        expect(rect.width, 120 + 32);
        expect(rect.height, line.height + 24);
        // stadium.ts neo: w = 120 + h / 4 + 40 for a short label.
        final pill = _rectOf(_body(_group(scene, 'B')));
        expect(pill.width, closeTo(120 + pill.height / 4 + 40, 0.01));
        // question.ts: s = (120 + 15) + (lh + 15).
        final diamond = _body(_group(scene, 'C')).geometry as PolygonGeometry;
        final xs = diamond.points.map((p) => p.x);
        expect(
          xs.reduce(math.max) - xs.reduce(math.min),
          135 + line.height + 15,
        );
        // circle.ts neo: no minimum width; the label diagonal plus 16.
        final round = _measurer.measure(
          'Round',
          const SceneTextStyle(
            fontFamily: '"Recursive Variable", arial, sans-serif',
            fontSize: 14,
            lineHeight: 1.5,
          ),
        );
        final circle = _body(_group(scene, 'D')).geometry as CircleGeometry;
        expect(
          circle.radius,
          closeTo(
            math.sqrt(round.width * round.width + round.height * round.height) /
                    2 +
                16,
            0.01,
          ),
        );
      });

      test('arrow lines stop under the arrowhead, 4px before its tip', () {
        final scene = _render(
          _withLayout(layout, 'flowchart LR\n  A --> B\n  B -.-> C\n'),
        );
        final target = _rectOf(_body(_group(scene, 'B')));
        final edge = _edge(scene, 'A', 'B');
        final marker = _markers(edge).single.geometry as PolygonGeometry;
        final tip = marker.points.first;
        // markerOffsets: the tip sits 4px before the target border.
        expect(tip.x, closeTo(target.left - 4, 0.01));
        // pointEnd-margin: 10.5px long, 12.8px wide.
        expect(tip.x - marker.points[1].x, closeTo(10.5, 0.01));
        expect(
          (marker.points[1].y - marker.points[2].y).abs(),
          closeTo(14 * 10.5 / 11.5, 0.01),
        );
        // markerOffsets2: the stroke ends another 4px back, under the head.
        final stroke = _stroke(edge);
        expect(_lastPoint(stroke).x, closeTo(tip.x - 4, 0.01));
        expect(stroke.stroke!.color, const Color(0xff000000));
        expect(stroke.stroke!.width, 2);
        expect(_stroke(_edge(scene, 'B', 'C')).stroke!.dash, [2, 2]);
      });

      test('circle and cross ends use the margin markers', () {
        final scene = _render(
          _withLayout(layout, 'flowchart LR\n  A --o B\n  B --x C\n'),
        );
        final circleEdge = _edge(scene, 'A', 'B');
        final circle = _markers(circleEdge).single.geometry as CircleGeometry;
        final border = _rectOf(_body(_group(scene, 'B'))).left;
        // circleEnd-margin: r 7, centre 10.15px before the path end.
        expect(circle.radius, 7);
        expect(circle.center.x, closeTo(border - 10.15, 0.01));
        // The line stops 12.5px before the border, inside the circle.
        expect(_lastPoint(_stroke(circleEdge)).x, closeTo(border - 12.5, 0.01));
        final cross = _markers(_edge(scene, 'B', 'C')).single;
        expect(cross.stroke!.width, 2);
      });

      test('edge labels sit on an opaque grey box the size of the text', () {
        final scene = _render(
          _withLayout(layout, 'flowchart LR\n  A -->|yes label| B\n'),
        );
        final label = _walk(scene.nodes).whereType<SceneGroup>().firstWhere(
          (g) => g.role == SceneGroupRole.edgeLabel,
        );
        final box = label.children.whereType<SceneShape>().single;
        final text = label.children.whereType<SceneText>().single;
        expect(box.fill!.color, const Color(0xffcccccc));
        final geometry = box.geometry as RectGeometry;
        expect(geometry.rx, 0);
        expect(geometry.rect.width, text.bounds.width);
        expect(geometry.rect.height, text.bounds.height);
      });

      test('subgraphs take palette slots in declaration order', () {
        final scene = _render(
          _withLayout(
            layout,
            'flowchart TB\n'
            '  subgraph one [Outer]\n    a1 --> a2\n'
            '    subgraph inner [Inner]\n      b1 --> b2\n    end\n  end\n'
            '  subgraph two\n    c1 --> c2\n  end\n'
            '  a2 --> c1\n',
          ),
        );
        final expected = {
          'one': (const Color(0xffe879f9), const Color(0xfffdf4ff)),
          'inner': (const Color(0xff2dd4bf), const Color(0xfff0fdfa)),
          'two': (const Color(0xfffb923c), const Color(0xfffff7ed)),
        };
        expected.forEach((id, colors) {
          final rect = _body(_group(scene, id));
          expect(rect.stroke!.color, colors.$1, reason: id);
          expect(rect.fill!.color, colors.$2, reason: id);
          expect(rect.stroke!.width, 1, reason: id);
          expect(rect.shadow, isNotNull, reason: id);
        });
      });
    });
  }

  test('styled subgraphs keep their slot and the palette cycles every 12', () {
    final source = StringBuffer('flowchart LR\n');
    for (var i = 1; i <= 14; i++) {
      source.write('  subgraph S$i\n    n$i\n  end\n');
    }
    source
      ..write('  style S2 fill:#f96,stroke:#333\n')
      ..write('  classDef k fill:#bbf\n')
      ..write('  class S3 k\n');
    final scene = _render(source.toString());
    final s2 = _body(_group(scene, 'S2'));
    expect(s2.fill!.color, const Color(0xffff9966));
    expect(s2.stroke!.color, const Color(0xff333333));
    // A class only sets the fill: slot 2's orange border stays.
    final s3 = _body(_group(scene, 'S3'));
    expect(s3.fill!.color, const Color(0xffbbbbff));
    expect(s3.stroke!.color, const Color(0xfffb923c));
    // S4 keeps slot 3 (styled S2 and S3 used theirs); S13 wraps to slot 0.
    expect(_body(_group(scene, 'S4')).stroke!.color, const Color(0xff22d3ee));
    expect(_body(_group(scene, 'S13')).stroke!.color, const Color(0xffe879f9));
    expect(_body(_group(scene, 'S14')).stroke!.color, const Color(0xff2dd4bf));
  });

  test('ELK clusters sit 24px round their members', () {
    final scene = _render(
      'flowchart LR\n  subgraph S [Group]\n    C[Choice]\n  end\n',
    );
    final cluster = _rectOf(_body(_group(scene, 'S')));
    final node = _rectOf(_body(_group(scene, 'C')));
    expect(node.left - cluster.left, 24);
    expect(cluster.right - node.right, 24);
    expect(cluster.bottom - node.bottom, 24);
    // mermaid.js 12.4.1: the title band is 48px (24px padding, ELK's 5px
    // label spacing and the 21px title box made 2px shorter).
    expect(node.top - cluster.top, 48);
  });

  test('dagre clusters are drawn at the compound bounds', () {
    // mermaid.js 12.4.1 (measured): 35px at the sides and 25px (rankSep / 2)
    // above and below the members, the title inside the top band.
    final scene = _render(
      _withLayout(
        'dagre',
        'flowchart TD\n  subgraph one [Cluster One]\n    a1 --> a2\n  end\n'
            '  subgraph two\n    b1\n  end\n  a2 --> b1\n',
      ),
    );
    final one = _rectOf(_body(_group(scene, 'one')));
    final two = _rectOf(_body(_group(scene, 'two')));
    final a1 = _rectOf(_body(_group(scene, 'a1')));
    final a2 = _rectOf(_body(_group(scene, 'a2')));
    final b1 = _rectOf(_body(_group(scene, 'b1')));
    expect(a1.left - one.left, 35);
    expect(one.right - a1.right, 35);
    expect(a1.top - one.top, 25);
    expect(one.bottom - a2.bottom, 25);
    expect(b1.top - two.top, 25);
    expect(two.bottom - b1.bottom, 25);
    expect(two.top - one.bottom, 50);
    // The title stays inside the cluster.
    final title = _walk(
      _group(scene, 'one').children,
    ).whereType<SceneText>().single.bounds;
    expect(title.top, greaterThanOrEqualTo(one.top));
    expect(title.bottom, lessThanOrEqualTo(a1.top));
  });

  test('a dagre cluster is at least its title + 8 wide', () {
    final scene = _render(
      _withLayout(
        'dagre',
        'flowchart TD\n  subgraph S [A rather long cluster title for one node]\n'
            '    a\n  end\n',
      ),
    );
    final cluster = _rectOf(_body(_group(scene, 'S')));
    final title = _walk(
      _group(scene, 'S').children,
    ).whereType<SceneText>().single.bounds;
    final node = _rectOf(_body(_group(scene, 'a')));
    expect(cluster.width, closeTo(title.width + 8, 0.01));
    expect(cluster.center.x, closeTo(node.center.x, 0.01));
  });

  test('node labels wrap at 120px and break only between words', () {
    const label = 'Shared Business Logic Server:Service 1';
    final scene = _render('flowchart TD\n  A["$label"]\n');
    final text = _walk(
      _group(scene, 'A').children,
    ).whereType<SceneText>().single;
    final style = const SceneTextStyle(
      fontFamily: '"Recursive Variable", arial, sans-serif',
      fontSize: 14,
      lineHeight: 1.5,
    );
    final lines = text.text.split('\n');
    expect(lines.length, greaterThan(1));
    expect(lines.join(' '), label);
    for (final line in lines) {
      expect(
        _measurer.measure(line, style).width,
        lessThanOrEqualTo(120),
        reason: line,
      );
    }
    // A word wider than 120px stays whole and widens the node.
    final wide = _render('flowchart TD\n  A["[DBServer\\SharedDbInstance]"]\n');
    final wideText = _walk(
      _group(wide, 'A').children,
    ).whereType<SceneText>().single;
    expect(wideText.text, r'[DBServer\SharedDbInstance]');
    // So does an identifier: a browser has no break opportunity at `_`, and
    // the other words of the label fill lines up to the widened width.
    const id = 'this_is_a_very_long_identifier';
    final ident = _render('flowchart TD\n  A["short words then $id end"]\n');
    final identLines = _walk(
      _group(ident, 'A').children,
    ).whereType<SceneText>().single.text.split('\n');
    expect(identLines, ['short words then', id, 'end']);
    // An explicit flowchart.wrappingWidth replaces the 120 default.
    final configured = _render(
      '%%{init: {"flowchart": {"wrappingWidth": 400}}}%%\n'
      'flowchart TD\n  A["$label"]\n',
    );
    expect(
      _walk(
        _group(configured, 'A').children,
      ).whereType<SceneText>().single.text,
      label,
    );
  });
}
