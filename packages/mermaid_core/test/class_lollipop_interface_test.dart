import 'package:mermaid_core/mermaid_core.dart';
import 'package:test/test.dart';

import 'support/scene.dart';

// `A --() I` ends at an interface node named I (upstream `classDb.ts`
// `addInterface`): its name drawn without a box, the lollipop circle
// between the line and the name. A class I, if declared, stays apart.
const _source = '''
classDiagram
  class C9
  class C10
  C9 --() C10
  C9 --() Drawable
''';

void main() {
  for (final (name, mermaid) in [
    (
      'mermaid.js 12 (ELK, neo)',
      const Mermaid(measurer: ApproximateTextMeasurer()),
    ),
    (
      'mermaid.js 11 (dagre, classic)',
      const Mermaid(
        measurer: ApproximateTextMeasurer(),
        appearance: MermaidAppearance.classic,
        layout: MermaidLayout.dagre,
      ),
    ),
  ]) {
    group(name, () {
      final scene = mermaid.render(_source);
      final groups = groupsOf(scene.nodes).toList();
      Rect bounds(SceneGroup g) => sceneBounds(g.children)!;

      test('a lollipop end names an interface node, not a class', () {
        final interfaces = groups
            .where((g) => g.id?.startsWith('__interface') ?? false)
            .toList();
        expect(interfaces.map((g) => g.semanticLabel), ['C10', 'Drawable']);
        // The interface node paints its name only: no fill, no stroke.
        for (final g in interfaces) {
          expect(
            shapesOf(
              g.children,
            ).every((s) => s.fill == null && s.stroke == null),
            isTrue,
          );
          expect(
            textsOf(g.children).map((t) => t.text).join(),
            g.semanticLabel,
          );
        }
        // `Drawable` is not a class; the declared `C10` still is.
        expect(groups.where((g) => g.id == 'Drawable'), isEmpty);
        expect(groups.where((g) => g.id == 'C10'), hasLength(1));
      });

      test(
        'the relation ends at the interface, the circle before its name',
        () {
          final c10Class = bounds(groups.singleWhere((g) => g.id == 'C10'));
          for (final (i, label) in [(0, 'C10'), (1, 'Drawable')]) {
            final node = groups.singleWhere(
              (g) =>
                  g.id?.startsWith('__interface') == true &&
                  g.semanticLabel == label,
            );
            final box = bounds(node);
            final edge = groups.singleWhere(
              (g) => g.id == 'rel_C9_${label}_$i',
            );
            final circle = shapesOf(
              edge.children,
            ).map((s) => s.geometry).whereType<CircleGeometry>().single;
            final text = textsOf(node.children).single.bounds;
            // The circle sits between C9 and the name, off the class C10.
            expect(circle.center.y, lessThan(text.top));
            expect((circle.center.x - text.center.x).abs(), lessThan(1));
            expect(text.top - (circle.center.y + circle.radius), lessThan(20));
            expect(c10Class.contains(circle.center), isFalse);
            expect(box.contains(circle.center), isFalse);
          }
        },
      );
    });
  }
}
