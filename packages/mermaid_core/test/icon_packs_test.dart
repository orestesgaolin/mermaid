/// Icon packs an app registers from an Iconify icon set, and the icon names
/// flowchart and mindmap resolve against them.
library;

import 'package:mermaid_core/mermaid_core.dart';
import 'package:test/test.dart';

import 'support/scene.dart';

const _measurer = ApproximateTextMeasurer();

/// A small Iconify set in the `@iconify-json/*` `icons.json` shape: a set
/// size, one icon with its own width, and two aliases.
const _iconify = {
  'prefix': 'fa7-solid',
  'width': 512,
  'height': 512,
  'icons': {
    'book': {'body': '<path d="M0 0H512V512H0Z"/>'},
    'truck': {'body': '<path d="M0 0H640V512H0Z"/>', 'width': 640},
  },
  'aliases': {
    'book-alias': {'parent': 'book'},
    'book-flipped': {'parent': 'book', 'hFlip': true},
  },
};

/// Bounds of the shapes of [group] that are about [size] high: the icon.
List<Rect> _iconBoxes(SceneGroup group, double size) => [
  for (final shape in shapesOf(group.children))
    if ((geometryBounds(shape.geometry).height - size).abs() < 0.01)
      geometryBounds(shape.geometry),
];

void main() {
  setUpAll(
    () => registerIconPack(IconPack.fromIconifyJson(_iconify, prefix: 'fa')),
  );

  test('an Iconify set keeps icon sizes and resolves plain aliases', () {
    final pack = IconPack.fromIconifyJson(_iconify);
    expect(pack.prefix, 'fa7-solid');
    expect([pack.icons['book']!.width, pack.icons['book']!.height], [512, 512]);
    expect(pack.icons['truck']!.width, 640);
    expect(pack.icons['book-alias']!.body, pack.icons['book']!.body);
    expect(pack.icons, isNot(contains('book-flipped')));
  });

  test('flowchart fa:fa-truck draws the registered wide icon', () {
    final scene = Mermaid(
      measurer: _measurer,
    ).render('flowchart LR\n  A["fa:fa-truck Truck"]\n');
    final node = groupsOf(scene.nodes).firstWhere((g) => g.id == 'A');
    final em = textsOf(node.children).single.style.fontSize;
    final icon = _iconBoxes(node, em).single;
    expect(icon.width, closeTo(em * 640 / 512, 0.01));
  });

  for (final ref in ['fa fa-book', 'fas fa-book', 'fa-solid fa-book']) {
    test('mindmap ::icon($ref) resolves to fa:book like flowchart', () {
      final scene = Mermaid(
        measurer: _measurer,
      ).render('mindmap\n  root\n    Read\n    ::icon($ref)\n');
      final node = groupsOf(scene.nodes).firstWhere((g) => g.id == 'mind_Read');
      expect(_iconBoxes(node, 20), hasLength(1));
    });
  }
}
