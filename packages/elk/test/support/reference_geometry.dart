import 'package:elk/elk.dart';
import 'package:test/test.dart';

void expectReferenceGeometry(Map<String, dynamic> sample, {ElkGraph? graph}) {
  graph ??= ElkGraph.fromJson(sample['input'] as Map<String, dynamic>);
  final result = const Elk().layout(graph);
  final geometry = {
    'bounds': [result.width, result.height],
    'nodes': {
      for (final n in result.children)
        n.id: [
          [n.x, n.y, n.width, n.height],
          _labels(n.labels),
          {
            for (final p in n.ports)
              p.id: [
                [p.x, p.y, p.width, p.height],
                _labels(p.labels),
              ],
          },
        ],
    },
    if (sample['geometry'].containsKey('junctions'))
      'junctions': {
        for (final e in result.edges)
          e.id: [
            for (final p in e.junctionPoints) [p.x, p.y],
          ],
      },
    'edges': {
      for (final e in result.edges)
        e.id: [
          _labels(e.labels),
          [
            for (final section in e.sections)
              [
                for (final p in section.points) [p.x, p.y],
              ],
          ],
        ],
    },
  };
  expect(geometry, _coordinates(sample['geometry']));
}

List<List<double>> _labels(List<ElkPositionedLabel> labels) => [
  for (final l in labels) [l.x, l.y, l.width, l.height],
];

Object _coordinates(dynamic expected) => switch (expected) {
  num value => closeTo(value, 1e-6),
  List values => [for (final value in values) _coordinates(value)],
  Map values => values.map((k, v) => MapEntry(k, _coordinates(v))),
  _ => throw StateError('Unexpected fixture value $expected'),
};
