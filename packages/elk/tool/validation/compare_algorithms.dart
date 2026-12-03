// Compare flat gallery layouts to a fresh elkjs snapshot. See apps/website/README.md.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:elk/elk.dart';

typedef Json = Map<String, dynamic>;

/// A different route topology cannot be summarized as a coordinate delta.
double? _maxDelta<K>(Map<K, List<num>> actual, Map<K, List<num>> expected) {
  if (actual.length != expected.length) return null;
  var delta = 0.0;
  for (final entry in expected.entries) {
    final values = actual[entry.key];
    if (values == null || values.length != entry.value.length) return null;
    for (var i = 0; i < values.length; i++) {
      if (!values[i].isFinite || !entry.value[i].isFinite) return null;
      delta = math.max(delta, (values[i] - entry.value[i]).abs().toDouble());
    }
  }
  return delta;
}

void main(List<String> args) {
  final precise = args.length == 2 && args.first == '--precise';
  if (args.length != 1 && !precise) {
    throw ArgumentError('Expected an elkjs snapshot JSON file.');
  }
  final cases = jsonDecode(File(args.last).readAsStringSync()) as Json;
  stdout.writeln('provider\treference\tbounds delta\tnode delta\tedge delta');
  for (final entry in cases.entries) {
    final snapshot = entry.value as Json;
    final graph = ElkGraph.fromJson(snapshot['input'] as Json);
    final algorithm = graph.layoutOptions.algorithm;
    if (algorithm == 'layered') continue;
    final reference = snapshot['output'] as Json;
    final dart = const Elk().layout(graph);
    final bounds = _maxDelta(
      {
        'root': [dart.width, dart.height],
      },
      {
        'root': [reference['width'] as num, reference['height'] as num],
      },
    );
    final nodes = _maxDelta(
      {
        for (final node in dart.children)
          node.id: [node.x, node.y, node.width, node.height],
      },
      {
        for (final node in reference['children'] as List)
          node['id'] as String: [
            for (final k in ['x', 'y', 'width', 'height']) node[k] as num,
          ],
      },
    );
    final dartRoutes = <(String, int?), List<num>>{};
    final refRoutes = <(String, int?), List<num>>{};
    for (final edge in dart.edges) {
      dartRoutes[(edge.id, null)] = [];
      for (final (index, section) in edge.sections.indexed) {
        dartRoutes[(edge.id, index)] = [
          for (final p in section.points) ...[p.x, p.y],
        ];
      }
    }
    for (final edge in reference['edges'] as List) {
      final id = edge['id'] as String;
      refRoutes[(id, null)] = [];
      final sections = edge['sections'] as List? ?? [];
      for (final (index, section) in sections.indexed) {
        final points = [
          section['startPoint'],
          ...?section['bendPoints'] as List?,
          section['endPoint'],
        ];
        refRoutes[(id, index)] = [
          for (final p in points) ...[p['x'] as num, p['y'] as num],
        ];
      }
    }
    final edges = _maxDelta(dartRoutes, refRoutes);
    final metrics = [bounds, nodes, edges];
    final version = snapshot['version'] as String;
    final label = version.startsWith('Java ELK ')
        ? version
        : "${snapshot['engine'] ?? 'elkjs'} $version";
    stdout.writeln(
      [
        algorithm,
        label,
        ...metrics.map(
          (d) => d == null
              ? 'shape mismatch'
              : precise
              ? d.toString()
              : d.toStringAsFixed(6),
        ),
      ].join('\t'),
    );
    if (metrics.any((d) => d == null || d > 1e-6)) exitCode = 1;
  }
}
