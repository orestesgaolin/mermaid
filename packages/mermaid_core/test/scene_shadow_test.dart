/// Drop shadows on scene shapes (the mermaid.js 12 `neo` look).
library;

import 'package:mermaid_core/mermaid_core.dart';
import 'package:mermaid_core/src/ir/scene_utils.dart' show translateSceneNode;
import 'package:test/test.dart';

const _shadow = SceneShadow(color: Color(0x40000000), dx: 2, dy: 3, blur: 4);

SceneShape _box(double x) => SceneShape(
  geometry: RectGeometry(Rect.fromLTWH(x, 0, 10, 10)),
  fill: const SceneFill(Color(0xffffffff)),
  shadow: _shadow,
);

void main() {
  test('SVG writes one feDropShadow filter shared by equal shadows', () {
    final svg = renderSceneToSvg(
      RenderScene(size: const Size(40, 20), nodes: [_box(0), _box(20)]),
    );
    expect(RegExp('<filter ').allMatches(svg), hasLength(1));
    expect(
      svg,
      contains(
        '<feDropShadow dx="2" dy="3" stdDeviation="4" '
        'flood-color="#000000" flood-opacity="0.25"/>',
      ),
    );
    final id = RegExp(r'<filter id="([^"]+)"').firstMatch(svg)!.group(1);
    expect(RegExp('filter="url\\(#$id\\)"').allMatches(svg), hasLength(2));
  });

  test('moving a scene keeps the shadow', () {
    final moved = translateSceneNode(_box(0), 5, 5) as SceneShape;
    expect(moved.shadow, _shadow);
    expect(
      _box(0).copyWith(fill: const SceneFill(Color(0xff000000))).shadow,
      _shadow,
    );
  });
}
