import 'package:elk/elk.dart';
import 'package:test/test.dart';

void main() {
  test('crowded port gaps reproduce the Java ELK 0.12.2 coordinates', () {
    final graph = ElkGraph.fromJson({
      'id': 'r',
      'layoutOptions': {'elk.algorithm': 'layered', 'elk.direction': 'RIGHT'},
      'children': [
        {
          'id': 'n',
          'width': 61,
          'height': 41,
          'layoutOptions': {
            'elk.portConstraints': 'FIXED_ORDER',
            'elk.nodeSize.constraints': '[]',
          },
          'ports': [
            for (var i = 0; i < 5; i++)
              {
                'id': '$i',
                'width': 5,
                'height': 5,
                'layoutOptions': {'elk.port.side': 'EAST'},
              },
          ],
        },
      ],
    });
    final result = const Elk().layout(graph);
    // Exact equality matters. A one-ULP difference changes the winning BK
    // alignment in the upstream Ptolemy hierarchical TrafficLight model.
    expect(
      [for (final p in result.children.single.ports) p.y],
      [
        2.666666666666667,
        10.333333333333334,
        18.0,
        25.666666666666668,
        33.333333333333336,
      ],
    );
  });

  for (final constrained in [false, true]) {
    test(
      'an unlabeled west port leaves room above the first label, constraints $constrained',
      () {
        final graph = ElkGraph.fromJson({
          'id': 'r',
          'layoutOptions': {
            'elk.algorithm': 'layered',
            'elk.direction': 'RIGHT',
          },
          'children': [
            {'id': 'a', 'width': 38, 'height': 30},
            {
              'id': 'b',
              'width': 72,
              'height': 32,
              'layoutOptions': {
                'elk.portConstraints': 'FIXED_SIDE',
                if (constrained) 'elk.nodeSize.constraints': '[]',
              },
              'ports': [
                {
                  'id': 'west',
                  'width': 5,
                  'height': 5,
                  'layoutOptions': {'elk.port.side': 'WEST'},
                  'labels': [
                    {'text': 'P', 'width': 13, 'height': 7},
                  ],
                },
              ],
            },
          ],
          'edges': [
            {
              'id': 'ab',
              'sources': ['a'],
              'targets': ['b'],
            },
          ],
        });
        final port = const Elk().layout(graph).nodesById['b']!.ports.single;
        final label = port.labels.single;
        expect([port.x, port.y, label.x, label.y], [-5, 18, -14, -8]);
      },
    );
  }
}
