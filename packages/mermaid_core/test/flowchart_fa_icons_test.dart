/// Legacy Font Awesome icons in flowchart labels (`fa:fa-car Car`). Like
/// mermaid.js `replaceIconSubstring`, `fa:fa-car` draws the registered icon
/// `fa:car` inline, 1em high; an icon without a registered pack is left out.
library;

import 'package:mermaid_core/mermaid_core.dart';
import 'package:mermaid_core/src/icons/icon_registry.dart';
import 'package:test/test.dart';

import 'support/scene.dart';

const _measurer = ApproximateTextMeasurer();

/// A square icon (`car`) and a wide one (`truck`, 640 x 512 like Font
/// Awesome's wide glyphs).
const _pack = IconPack(
  prefix: 'fa',
  icons: {
    'car': IconDef('<path d="M0 0H512V512H0Z"/>', width: 512, height: 512),
    'truck': IconDef('<path d="M0 0H640V512H0Z"/>', width: 640, height: 512),
  },
);

SceneGroup _node(RenderScene scene, String id) =>
    groupsOf(scene.nodes).firstWhere((g) => g.id == id);

/// The icon shapes of a node: the label's filled shapes.
List<Rect> _icons(SceneGroup node) => [
  for (final shape in shapesOf(node.children))
    if (shape.paintRole == ScenePaintRole.nodeLabel)
      geometryBounds(shape.geometry),
];

Rect _body(SceneGroup node) => geometryBounds(
  shapesOf(
    node.children,
  ).firstWhere((s) => s.paintRole == ScenePaintRole.nodeBody).geometry,
);

void main() {
  setUpAll(() => registerIconPack(_pack));

  for (final layout in ['elk', 'dagre']) {
    group(layout, () {
      RenderScene render(String body) => Mermaid(
        measurer: _measurer,
      ).render('---\nconfig:\n  layout: $layout\n---\nflowchart LR\n$body');

      test('a leading icon is drawn 1em high before the text', () {
        final scene = render('  A["fa:fa-car Car"]\n');
        final node = _node(scene, 'A');
        final text = textsOf(node.children).single;
        final icons = _icons(node);
        expect(icons, hasLength(1));
        final icon = icons.single;
        final em = text.style.fontSize;
        expect(icon.height, closeTo(em, 0.01));
        expect(icon.width, closeTo(em, 0.01));
        expect(text.text, 'Car');
        expect(node.semanticLabel, 'Car');
        // The space between the icon and the word is kept.
        final textWidth = _measurer.measure('Car', text.style).width;
        final textLeft = text.bounds.center.x - textWidth / 2;
        final space = _measurer.measure(' Car', text.style).width - textWidth;
        expect(textLeft - icon.right, closeTo(space, 0.01));
        // Icon and text are centred together in the node.
        final body = _body(node);
        final right = text.bounds.center.x + textWidth / 2;
        expect((icon.left + right) / 2, closeTo(body.center.x, 0.01));
        expect(icon.center.y, closeTo(text.bounds.center.y, em * 0.1));
      });

      test('an icon in the middle splits the text, a wide icon is wider', () {
        final scene = render('  A["Text fa:fa-truck middle"]\n');
        final node = _node(scene, 'A');
        final texts = textsOf(node.children).toList();
        expect([for (final t in texts) t.text], ['Text', 'middle']);
        final icon = _icons(node).single;
        final em = texts.first.style.fontSize;
        expect(icon.width, closeTo(em * 640 / 512, 0.01));
        expect(texts.first.bounds.center.x, lessThan(icon.left));
        expect(texts.last.bounds.center.x, greaterThan(icon.right));
        expect(node.semanticLabel, 'Text middle');
      });

      test('an icon without a registered pack is left out', () {
        final scene = render('  A["fab:fa-github GitHub"]\n');
        final node = _node(scene, 'A');
        expect(_icons(node), isEmpty);
        expect(textsOf(node.children).single.text, 'GitHub');
      });
    });
  }
}
