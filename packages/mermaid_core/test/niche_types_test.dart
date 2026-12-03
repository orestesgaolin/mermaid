/// Parse + render smoke tests for cynefin, venn, ishikawa, wardley,
/// eventmodeling and railroad.
library;

import 'dart:math' as math;

import 'support/scene.dart';

import 'package:mermaid_core/src/detect.dart';
import 'package:mermaid_core/src/geometry.dart';
import 'package:mermaid_core/src/mermaid.dart';
import 'package:mermaid_core/src/ir/scene.dart';
import 'package:mermaid_core/src/text/approximate_text_measurer.dart';
import 'package:mermaid_core/src/text/text_measurer.dart';
import 'package:mermaid_core/src/text/text_style.dart';
import 'package:test/test.dart';

const _m = Mermaid(measurer: ApproximateTextMeasurer());

/// A measurer whose line box is taller than [ApproximateTextMeasurer]'s, as a
/// real text painter's is. A layout that reserves space from a hard-coded font
/// size instead of from the measured text collides under it.
class _TallLineMeasurer implements TextMeasurer {
  const _TallLineMeasurer();

  @override
  Size measure(String text, SceneTextStyle style, {double? maxWidth}) {
    final s = const ApproximateTextMeasurer().measure(
      text,
      style,
      maxWidth: maxWidth,
    );
    return Size(s.width, s.height * 1.35);
  }
}

const _tall = Mermaid(measurer: _TallLineMeasurer());

Iterable<String> _texts(RenderScene s) =>
    flattenScene(s.nodes).whereType<SceneText>().map((t) => t.text);

void main() {
  test('detect recognizes all six headers', () {
    expect(detectDiagramType('cynefin-beta\n clear'), DiagramType.cynefin);
    expect(detectDiagramType('venn-beta\n set A'), DiagramType.venn);
    expect(detectDiagramType('ishikawa-beta\n P'), DiagramType.ishikawa);
    expect(detectDiagramType('wardley-beta\n title X'), DiagramType.wardley);
    expect(
      detectDiagramType('eventmodeling\n tf 01 ui A'),
      DiagramType.eventModeling,
    );
    expect(
      detectDiagramType('railroad-diagram\n a = "x" ;'),
      DiagramType.railroad,
    );
  });

  test('cynefin renders domains and items', () {
    final s = _m.render('''
cynefin-beta
  title Test
  clear
    "Restart"
  complex
    "Investigate"
''');
    expect(_texts(s), containsAll(['Clear', 'Restart', 'Investigate']));
  });

  test('venn renders sets and union label', () {
    final s = _m.render('''
venn-beta
  set Frontend
  set Backend
  union Frontend,Backend["APIs"]
''');
    expect(_texts(s), containsAll(['Frontend', 'Backend', 'APIs']));
  });

  test('venn aligns equal-set and union labels on one baseline', () {
    final s = _m.render('''
venn-beta
  set Frontend
  set Backend
  union Frontend,Backend["Full-stack"]
''');
    final labels = {
      for (final text in flattenScene(s.nodes).whereType<SceneText>())
        if (const {'Frontend', 'Backend', 'Full-stack'}.contains(text.text))
          text.text: text.bounds.center.y,
    };

    expect(labels.keys, containsAll(['Frontend', 'Backend', 'Full-stack']));
    expect(labels['Frontend'], closeTo(labels['Full-stack']!, 0.001));
    expect(labels['Backend'], closeTo(labels['Full-stack']!, 0.001));
  });

  test('venn title uses the stylesheet font size', () {
    final s = _m.render('''
venn-beta
  title Skills overlap
  set Frontend
  set Backend
''');
    final texts = flattenScene(s.nodes).whereType<SceneText>();
    final title = texts.singleWhere((text) => text.text == 'Skills overlap');
    final setLabel = texts.singleWhere((text) => text.text == 'Frontend');

    // `.venn-title` pins 32px, unlike the `48 * scale` = 24px set labels.
    expect(title.style.fontSize, 32);
    expect(title.style.fontSize, greaterThan(setLabel.style.fontSize));
    // Upstream anchors the title at x="50%" of the viewBox.
    expect(title.bounds.center.x, closeTo(s.size.width / 2, 0.001));
  });

  test('venn title band keeps the title clear of the circles', () {
    // The upstream `demos/venn.html` three-set sample.
    const source = '''
venn-beta
  title Three overlapping sets
  set A
  set B
  set C
  union A,B["AB"]
  union B,C["BC"]
  union A,C["AC"]
  union A,B,C["ABC"]
''';

    // Upstream reserves a fixed `48 * scale` = 24px band and centres the
    // 32px title on y = 16, so the line box height must not move the circles
    // or push the title glyphs into them.
    for (final entry in {'approximate': _m, 'tall lines': _tall}.entries) {
      final s = entry.value.render(source);

      // Upstream viewBox: nothing may push the scene past 800x450.
      expect(s.size.width, 800, reason: entry.key);
      expect(s.size.height, 450, reason: entry.key);

      final nodes = flattenScene(s.nodes);
      final title = nodes.whereType<SceneText>().singleWhere(
        (text) => text.text == 'Three overlapping sets',
      );
      final circles = nodes
          .whereType<SceneShape>()
          .map((shape) => shape.geometry)
          .whereType<CircleGeometry>()
          .toList();
      expect(circles, hasLength(3));

      expect(title.bounds.top, greaterThanOrEqualTo(0), reason: entry.key);
      final circlesTop = circles
          .map((c) => c.center.y - c.radius)
          .reduce((a, b) => a < b ? a : b);
      if (entry.key == 'approximate') {
        // The 32px em box of the title stays above every circle. (A line box
        // 1.35 times as tall moves the title down to keep its top in the
        // viewBox; only the circles are checked then.)
        final glyphBottom = title.bounds.center.y + title.style.fontSize / 2;
        expect(glyphBottom, lessThan(circlesTop), reason: entry.key);
      }
      // Title band 24 + venn.js padding 15, as in mermaid.js 12.4.1.
      expect(circlesTop, closeTo(39, 0.01), reason: entry.key);
    }
  });

  // Reference values from mermaid.js 12.4.1 (`@upsetjs/venn.js` 2.0.0).
  test('venn places three equal sets like venn.js: C on top', () {
    final s = _m.render('''
venn-beta
  title Three overlapping sets
  set A
  set B
  set C
  union A,B["AB"]
  union B,C["BC"]
  union A,C["AC"]
  union A,B,C["ABC"]
''');
    final nodes = flattenScene(s.nodes);
    final circles = nodes
        .whereType<SceneShape>()
        .map((shape) => shape.geometry)
        .whereType<CircleGeometry>()
        .toList();
    // Set circles are drawn in declaration order: A, B, C.
    expect(circles, hasLength(3));
    final expected = [(319.16, 307.01), (480.84, 307.01), (400.0, 166.99)];
    for (var i = 0; i < 3; i++) {
      expect(circles[i].center.x, closeTo(expected[i].$1, 0.5));
      expect(circles[i].center.y, closeTo(expected[i].$2, 0.5));
      expect(circles[i].radius, closeTo(127.99, 0.5));
    }
    final labels = {
      for (final t in nodes.whereType<SceneText>()) t.text: t.bounds.center,
    };
    // venn.js floors the text centres; the group sits 24px lower.
    const expectedLabels = {
      'A': (276.0, 331.0),
      'B': (523.0, 331.0),
      'C': (399.0, 117.0),
      'AB': (399.0, 336.0),
      'BC': (466.0, 222.0),
      'AC': (333.0, 222.0),
      'ABC': (400.0, 260.0),
    };
    for (final e in expectedLabels.entries) {
      expect(labels[e.key]!.x, closeTo(e.value.$1, 1), reason: e.key);
      expect(labels[e.key]!.y, closeTo(e.value.$2, 1), reason: e.key);
    }
  });

  test('venn lays out sets without unions as disjoint clusters', () {
    final s = _m.render('venn-beta\n  set A\n  set B\n  set C\n');
    final circles = flattenScene(s.nodes)
        .whereType<SceneShape>()
        .map((shape) => shape.geometry)
        .whereType<CircleGeometry>()
        .toList();
    expect(circles, hasLength(3));
    // A top left, B to its right, C below A; none overlap.
    expect(circles[1].center.y, closeTo(circles[0].center.y, 0.01));
    expect(circles[1].center.x, greaterThan(circles[0].center.x));
    expect(circles[2].center.x, closeTo(circles[0].center.x, 0.01));
    expect(circles[2].center.y, greaterThan(circles[0].center.y));
    for (var i = 0; i < 3; i++) {
      for (var j = i + 1; j < 3; j++) {
        final dx = circles[i].center.x - circles[j].center.x;
        final dy = circles[i].center.y - circles[j].center.y;
        final d = math.sqrt(dx * dx + dy * dy);
        expect(d, greaterThanOrEqualTo(circles[i].radius + circles[j].radius));
      }
    }
  });

  test('ishikawa renders problem head and categories', () {
    final s = _m.render('''
ishikawa-beta
    Blurry Photo
    Process
        Out of focus
    Equipment
        Dirty lens
''');
    expect(_texts(s), containsAll(['Blurry Photo', 'Process', 'Out of focus']));
  });

  test('ishikawa sub-labels sit at the free end of their bone', () {
    final s = _m.render('''
ishikawa-beta
  Slow website
    Technology
      Old servers
''');
    final nodes = flattenScene(s.nodes);
    final label = nodes.whereType<SceneText>().singleWhere(
      (text) => text.text == 'Old servers',
    );
    // The only thin horizontal segment is the sub-bone: the spine is 2px wide
    // and the cause branch is diagonal.
    final bone = nodes
        .whereType<SceneShape>()
        .where((shape) => shape.stroke?.width == 1)
        .map((shape) => shape.geometry)
        .whereType<PathGeometry>()
        .where((path) => path.commands.length == 2)
        .singleWhere(
          (path) =>
              (path.commands.first as MoveTo).p.y ==
              (path.commands.last as LineTo).p.y,
        );
    final boneEnd = (bone.commands.last as LineTo).p;
    // End-anchored with a middle dominant baseline: the label hangs to the left
    // of the bone tip and is vertically centred on it.
    expect(label.bounds.right, closeTo(boneEnd.x, 0.001));
    expect(label.bounds.center.y, closeTo(boneEnd.y, 0.001));
    expect(label.bounds.left, lessThan(boneEnd.x));
  });

  test('ishikawa cause labels are centred in their boxes', () {
    final s = _m.render('''
ishikawa-beta
  Blurry Photo
    Process
      Camera was not focused correctly
      Subject moved during exposure
    Equipment
      Dirty lens
''');
    final nodes = flattenScene(s.nodes);
    for (final name in ['Process', 'Equipment']) {
      final label = nodes.whereType<SceneText>().singleWhere(
        (text) => text.text == name,
      );
      final box = nodes
          .whereType<SceneShape>()
          .map((shape) => shape.geometry)
          .whereType<RectGeometry>()
          .map((geometry) => geometry.rect)
          .singleWhere(
            (rect) =>
                rect.top < label.bounds.center.y &&
                rect.bottom > label.bounds.center.y,
          );
      expect(
        label.bounds.center.x,
        closeTo(box.center.x, 0.001),
        reason: '$name label is off-centre horizontally',
      );
      expect(
        label.bounds.center.y,
        closeTo(box.center.y, 0.001),
        reason: '$name label is off-centre vertically',
      );
    }
  });

  test('ishikawa stacks a wrapped sub-label without overlapping lines', () {
    final s = _m.render('''
ishikawa-beta
  Blurry Photo
    Process
      Camera was not focused correctly
      Subject moved during exposure
''');
    final texts = flattenScene(s.nodes).whereType<SceneText>();
    final wrapped = texts.singleWhere(
      (text) => text.text.startsWith('Camera was not'),
    );
    final next = texts.singleWhere(
      (text) => text.text.startsWith('Subject moved'),
    );
    final oneLine = texts.singleWhere((text) => text.text == 'Process');

    // A wrapped label is taller than a single line and must not run into the
    // next label on the same branch.
    expect(wrapped.text.split('\n'), hasLength(greaterThan(1)));
    expect(wrapped.bounds.height, greaterThan(oneLine.bounds.height));
    expect(wrapped.bounds.bottom, lessThan(next.bounds.top));
  });

  test('wardley renders components and axis stages', () {
    final s = _m.render('''
wardley-beta
title Tea
component Kettle [0.43, 0.35]
component Power [0.10, 0.70]
Kettle -> Power
evolve Kettle 0.62
''');
    expect(_texts(s), containsAll(['Kettle', 'Power', 'Genesis']));
  });

  test('eventmodeling renders typed lanes', () {
    final s = _m.render('''
eventmodeling
tf 01 ui CartUI
tf 02 cmd AddItem
tf 03 evt ItemAdded
tf 04 rmo CartSummary
''');
    // Upstream conceptual swimlanes: UI/Automation, Command/Read Model, Events.
    expect(
      _texts(s),
      containsAll(['CartUI', 'AddItem', 'UI/Automation', 'Command/Read Model']),
    );

    Rect entityRect(int fill) =>
        (flattenScene(s.nodes)
                    .whereType<SceneShape>()
                    .singleWhere(
                      (shape) =>
                          shape.fill?.color.value == fill &&
                          shape.geometry is RectGeometry,
                    )
                    .geometry
                as RectGeometry)
            .rect;
    final command = entityRect(0xffbcd6fe);
    final readModel = entityRect(0xffd3f1a2);
    expect(
      command.right,
      lessThan(readModel.left),
      reason: 'returning to a populated lane should append after its boxes',
    );
  });

  test('railroad renders rule alternatives', () {
    final s = _m.render('''
railroad-diagram
digit = "0" | "1" | "2" ;
''');
    // Upstream renders the rule name with a trailing ' =' on the rail.
    expect(_texts(s), containsAll(['digit =', '0', '1', '2']));
  });
}
