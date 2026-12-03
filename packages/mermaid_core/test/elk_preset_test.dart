/// mermaid 12 ELK presets (`elk.preset`) for flowcharts, issue #92.
library;

import 'dart:convert';

import 'package:elk/elk.dart' as elk;
import 'package:mermaid_core/mermaid_core.dart';
import 'package:mermaid_core/src/diagrams/flowchart/flow_layout.dart';
import 'package:mermaid_core/src/diagrams/flowchart/flow_parser.dart';
import 'package:mermaid_core/src/directives.dart';
import 'package:mermaid_core/src/ir/scene_utils.dart' show sceneNodeBounds;
import 'package:test/test.dart';

import 'support/fixtures.dart';
import 'support/scene.dart';

const _mermaid = Mermaid(measurer: ApproximateTextMeasurer());

Map<String, Rect> _boxes(String source) => {
  for (final g in groupsOf(_mermaid.render(source).nodes))
    if (g.id != null &&
        !g.id!.startsWith('edge_') &&
        sceneNodeBounds(g) != null)
      g.id!: sceneNodeBounds(g)!,
};

void main() {
  // Node centers that mermaid.js 12.4.1 renders for each preset, for the
  // frontmatter and the `%%{init}%%` forms, an unknown preset name and
  // explicit keys given with a preset. The presets move nodes in different
  // ways, so a preset that is read wrongly or not at all fails the match.
  final reference =
      jsonDecode(readFixture('mermaid_elk_presets.json'))
          as Map<String, dynamic>;
  for (final example in reference['cases'] as List) {
    test('node positions match mermaid.js for ${example['name']}', () {
      final expected = {
        for (final e in (example['centers'] as Map).entries)
          e.key as String: Point(
            ((e.value as List)[0] as num).toDouble(),
            ((e.value as List)[1] as num).toDouble(),
          ),
      };
      final actual = _boxes(
        example['source'] as String,
      ).map((id, box) => MapEntry(id, box.center));
      // Compare positions relative to the mean node center; the two
      // renderers put the diagram at different offsets. The tolerance covers
      // the approximate text widths; the presets move nodes by 20 px or more.
      Point mean(Map<String, Point> c) => Point(
        c.values.map((p) => p.x).reduce((a, b) => a + b) / c.length,
        c.values.map((p) => p.y).reduce((a, b) => a + b) / c.length,
      );
      final actualCenters = {for (final id in expected.keys) id: actual[id]!};
      final eM = mean(expected), aM = mean(actualCenters);
      for (final id in expected.keys) {
        final e = expected[id]!, a = actualCenters[id]!;
        expect(a.x - aM.x, closeTo(e.x - eM.x, 4), reason: '$id x');
        expect(a.y - aM.y, closeTo(e.y - eM.y, 4), reason: '$id y');
      }
    });
  }

  test('port margins bring incoming arrows away from the node corners', () {
    const src = '''
flowchart LR
  a1 --> b1
  a2 --> b1
  a3 --> b1
  subgraph S
    b1
  end''';
    List<double> arrivals(elk.ElkLayoutOptions options) {
      final scene = layoutFlowchart(
        parseFlowchart(src),
        measurer: const ApproximateTextMeasurer(),
        theme: MermaidTheme.defaultTheme,
        engine: 'elk',
        elkOptions: options,
      );
      return [
        for (final group in groupsOf(scene.nodes))
          if ((group.id ?? '').startsWith('edge_'))
            for (final shape in group.children.whereType<SceneShape>())
              if (shape.paintRole == ScenePaintRole.edgeStroke)
                edgeRoute((shape.geometry as PathGeometry).commands).last.y,
      ];
    }

    // Java ELK 0.12.2 on Mermaid's measured input gives relative arrival
    // positions of −12, 0, 12 without margins and −11.7, 0, 11.7 with them.
    final defaults = resolveElkConfig(src);
    final withMargin = arrivals(defaults);
    final withoutMargin = arrivals(
      defaults.copyWith(
        spacingPortsSurroundingTop: 0,
        spacingPortsSurroundingBottom: 0,
      ),
    );
    for (final ys in [withMargin, withoutMargin]) {
      expect(ys, hasLength(3));
      expect(ys[0], lessThan(ys[1]));
      expect(ys[1], closeTo((ys[0] + ys[2]) / 2, 0.01));
    }
    expect(
      withMargin.last - withMargin.first,
      lessThan(withoutMargin.last - withoutMargin.first),
    );
  });
}
