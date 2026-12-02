import 'dart:convert';
import 'dart:io';

import 'package:elk/elk.dart';
import 'package:test/test.dart';

// Mermaid 12.4.1 graph passed to elkjs 0.12.2 for the nested state diagram
// in the PR comparison. Only diagram-renderer fields were removed. The expected
// rectangles below come from Java ELK 0.12.2 RecursiveGraphLayoutEngine.
Map<String, dynamic> compositeState() {
  const name = 'test/fixtures/mermaid_composite_state.json';
  final file = [
    File(name),
    File('packages/elk/$name'),
  ].firstWhere((file) => file.existsSync());
  return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
}

void main() {
  test(
    'empty edge labels retain their container origin without adding layers',
    () {
      final result = const ElkLayered().layout(
        ElkGraph.fromJson(compositeState()),
      );
      final nodes = result.nodesById;
      expect([result.width, result.height], [208, 541]);
      expect(
        [
          nodes['Idle']!.y,
          nodes['Active']!.y,
          nodes['Reading']!.y,
          nodes['Writing']!.y,
        ],
        [66, 204, 290, 468],
      );
      final title = nodes['Active']!.labels.single;
      expect(
        [title.x, title.y, title.width, title.height],
        [72.9375, 5, 38.125, 19],
      );
      final labels = {
        for (final edge in result.edges) edge.id: edge.labels.single,
      };
      expect([labels['edge0']!.x, labels['edge0']!.y], [0, 0]);
      expect([labels['edge2']!.x, labels['edge2']!.y], [12, 204]);
      expect([labels['edge3']!.x, labels['edge3']!.y], [112.4296875, 387]);
    },
  );

  test(
    'unplaced labels keep their positions and order beside a routed label',
    () {
      final source = compositeState();
      final edge = (source['edges'] as List)[1];
      final labels = edge['labels'] as List;
      labels.insert(0, {'text': '', 'width': 18, 'height': 8, 'x': 4, 'y': 7});
      labels.add({
        'text': 'disabled',
        'width': 16,
        'height': 11,
        'x': 9,
        'y': 13,
        'layoutOptions': {'elk.noLayout': true},
      });
      final result = const ElkLayered().layout(ElkGraph.fromJson(source));
      final placed = result.edges.singleWhere((e) => e.id == 'edge1').labels;
      expect(result.height, 541);
      expect(placed.map((l) => l.text), ['', 'open', 'disabled']);
      expect(
        [placed[0].x, placed[0].y, placed[0].width, placed[0].height],
        [4, 7, 18, 8],
      );
      expect(placed[1].x, closeTo(60.66666666666666, 0.000001));
      expect(placed[1].y, 143);
      expect(
        [placed[2].x, placed[2].y, placed[2].width, placed[2].height],
        [9, 13, 16, 11],
      );
    },
  );

  test('inside title uses node label padding from its parent graph', () {
    final source = compositeState();
    source['layoutOptions']['elk.nodeLabels.padding'] =
        '[top=17,left=13,bottom=11,right=9]';
    final result = const ElkLayered().layout(ElkGraph.fromJson(source));
    final title = result.nodesById['Active']!.labels.single;
    expect([result.width, result.height], [208, 553]);
    expect([title.x, title.y], [74.9375, 17]);
  });
}
