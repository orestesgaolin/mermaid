import 'package:elk/elk.dart';
import 'package:test/test.dart';

void main() {
  // Captured from elkjs with the same three positioned rectangles.
  final bounds = {
    'fixed': (220, 160),
    'box': (95, 105),
    'sporeOverlap': (146, 84),
    'sporeCompaction': (84, 62.94736842105263),
  };
  final positions = <String, List<(num, num)>>{
    'fixed': [(60, 70), (70, 80), (170, 100)],
    'box': [(15, 60), (50, 15), (15, 15)],
    'sporeOverlap': [(8, 8), (32, 46), (118, 38)],
    'sporeCompaction': [(8, 8), (18, 18), (56, 24.94736842105263)],
  };
  for (final entry in bounds.entries) {
    test('${entry.key} node positions and bounds match elkjs', () {
      final graph = ElkGraph.fromJson({
        'id': 'r',
        'layoutOptions': {
          'org.eclipse.elk.algorithm': 'org.eclipse.elk.${entry.key}',
        },
        'children': [
          for (final (id, w, x, y) in [
            ('a', 40, 60, 70),
            ('b', 30, 70, 80),
            ('c', 20, 170, 100),
          ])
            {'id': id, 'width': w, 'height': 30, 'x': x, 'y': y},
        ],
        'edges': [
          {
            'id': 'ab',
            'sources': ['a'],
            'targets': ['b'],
          },
        ],
      });
      final result = const Elk().layout(graph);
      expect(result.width, closeTo(entry.value.$1, 1e-8));
      expect(result.height, closeTo(entry.value.$2, 1e-8));
      for (var i = 0; i < 3; i++) {
        final expected = positions[entry.key]![i];
        expect(result.children[i].x, closeTo(expected.$1, 1e-8));
        expect(result.children[i].y, closeTo(expected.$2, 1e-8));
      }
    });
  }
  test('seeded random layout matches elkjs node and bend coordinates', () {
    final r = const Elk().layout(
      ElkGraph(
        layoutOptions: const ElkLayoutOptions(
          algorithm: 'elk.random',
          rawOptions: {'randomSeed': 7},
        ),
        children: const [
          ElkNode(id: 'a', width: 40, height: 30),
          ElkNode(id: 'b', width: 30, height: 30),
        ],
        edges: const [
          ElkEdge(id: 'e', sources: ['a'], targets: ['b']),
        ],
      ),
    );
    expect(r.width, closeTo(159.91996946329792, 1e-6));
    expect(r.height, closeTo(99.03123690837924, 1e-6));
    expect(r.children.first.x, closeTo(58.78346428709877, 1e-6));
    expect(r.children.last.y, closeTo(23.103522448577557, 1e-6));
    final bend = r.edges.single.sections.single.bendPoints.single;
    expect(bend.x, closeTo(89.12921235915297, 1e-6));
    expect(bend.y, closeTo(43.525501976676196, 1e-6));
  });
  test(
    'box packs a compound with a layered interior and translates its edge',
    () {
      final graph = ElkGraph.fromJson({
        'id': 'root',
        'layoutOptions': {'elk.algorithm': 'box'},
        'children': [
          {
            'id': 'p',
            'children': [
              {'id': 'a', 'width': 20, 'height': 30},
              {'id': 'b', 'width': 40, 'height': 30},
            ],
            'edges': [
              {
                'id': 'ab',
                'sources': ['a'],
                'targets': ['b'],
              },
            ],
          },
          {'id': 'c', 'width': 60, 'height': 30},
        ],
        'edges': [
          {
            'id': 'pc',
            'sources': ['p'],
            'targets': ['c'],
          },
        ],
      });
      final r = const Elk().layout(graph), p = r.nodesById['p']!;
      expect((r.width, r.height), (134, 129));
      expect((p.x, p.y, p.width, p.height), (15, 60, 104, 54));
      expect((p.children[1].x, p.children[1].y), (52, 12));
      final section = r.edges.singleWhere((e) => e.id == 'ab').sections.single;
      expect(
        (
          section.startPoint.x,
          section.startPoint.y,
          section.endPoint.x,
          section.endPoint.y,
        ),
        (47, 87, 67, 87),
      );
    },
  );
  test('fixed provider applies explicit shape positions and vector chain', () {
    final graph = ElkGraph.fromJson({
      'layoutOptions': {'elk.algorithm': 'fixed'},
      'children': [
        {
          'id': 'a',
          'layoutOptions': {
            'elk.position': '(40,50)',
            'elk.nodeSize.constraints': 'MINIMUM_SIZE',
            'elk.nodeSize.minimum': '(36,38)',
          },
          'ports': [
            {
              'id': 'p',
              'width': 4,
              'height': 5,
              'layoutOptions': {'elk.position': '(35,21)'},
            },
          ],
        },
        {'id': 'b', 'width': 12, 'height': 8, 'x': 3, 'y': 9},
      ],
      'edges': [
        {
          'id': 'e',
          'sources': ['a'],
          'targets': ['b'],
          'layoutOptions': {'elk.bendPoints': '(30,40);(140,90);(0,0)'},
        },
      ],
    });
    final r = const Elk().layout(graph),
        n = r.children.first,
        p = n.ports.single,
        b = r.edges.single.sections.single.bendPoints.single;
    expect((r.width, r.height), (170, 120));
    expect((n.x, n.y, n.width, n.height), (40, 50, 36, 38));
    expect((p.x, p.y), (35, 21));
    expect((b.x, b.y), (140, 90));
  });
  test(
    'SPOrE compacts rectangles positioned by the requested box provider',
    () {
      final graph = ElkGraph.fromJson({
        'layoutOptions': {
          'elk.algorithm': 'sporeCompaction',
          'elk.underlyingLayoutAlgorithm': 'box',
        },
        'children': [
          for (final (id, w) in [('a', 20), ('b', 40), ('c', 30)])
            {'id': id, 'width': w, 'height': 30},
        ],
      });
      final r = const Elk().layout(graph);
      expect(r.width, closeTo(89.55555555555556, 1e-8));
      expect(r.height, 98);
      expect(r.children.first.x, closeTo(16.555555555555557, 1e-8));
      expect(r.children.last.y, 15);
    },
  );
}
