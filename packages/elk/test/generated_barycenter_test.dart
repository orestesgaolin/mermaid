import 'dart:convert';
import 'dart:io';

import 'package:elk/src/layered/barycenter_calculation.dart';
import 'package:elk/src/layered/java_random.dart';
import 'package:elk/src/layered/lgraph.dart';
import 'package:elk/src/layered/p3_layer_sweep_crossing_minimizer.dart'
    show barycenterAssociates;
import 'package:test/test.dart';

void main() {
  final fixture = [
    File('test/fixtures/barycenter_0_12_2.json'),
    File('packages/elk/test/fixtures/barycenter_0_12_2.json'),
  ].firstWhere((file) => file.existsSync());
  final cases = jsonDecode(fixture.readAsStringSync()) as List;

  for (final row in cases.cast<Map<String, dynamic>>()) {
    final seed = row['seed'] as int;
    final connected = row['connected'] as bool;
    final forward = row['forward'] as bool;
    final ordered = row['preOrdered'] as bool;
    test('ELK 0.12.2 seed=$seed connected=$connected forward=$forward '
        'preOrdered=$ordered', () {
      final graph = LGraph();
      final ports = <LPort>[];
      List<LNode> makeLayer(int count) {
        final layer = Layer(graph)..id = graph.layers.length;
        graph.layers.add(layer);
        for (var i = 0; i < count; i++) {
          final node = LNode(graph)
            ..id = i
            ..layer = layer;
          layer.nodes.add(node);
          for (var j = 0; j < 2; j++) {
            final port = LPort(node)..id = ports.length;
            node.ports.add(port);
            ports.add(port);
          }
        }
        return layer.nodes;
      }

      final fixed = makeLayer(row['fixedCount'] as int);
      final free = makeLayer(row['freeCount'] as int);
      for (final pair in row['edges'] as List) {
        LEdge()
          ..source = ports[pair[forward ? 0 : 1] as int]
          ..target = ports[pair[forward ? 1 : 0] as int];
      }
      if (connected) {
        free[5].setProperty(barycenterAssociates, [free[1], fixed[0]]);
      }
      final states = free.map(BarycenterState.new).toList();
      final random = JavaRandom(seed);
      final engine = BarycenterCalculation(
        states,
        (row['ranks'] as List).map((v) => (v as num).toDouble()).toList(),
        random,
        barycenterAssociates,
      );
      final sweep = [for (final i in row['order'] as List) free[i as int]];
      List<List<Object?>> snapshot() => [
        for (final s in states)
          [s.barycenter, s.summedWeight, s.degree, s.visited],
      ];
      engine.calculateBarycenters(sweep, forward);
      expect(snapshot(), row['calculated']);
      engine.fillInUnknownBarycenters(sweep, ordered);
      expect(snapshot(), row['filled']);
      expect(random.nextDouble(), row['nextDouble']);
    });
  }
}
