import 'package:elk/elk.dart';
import 'package:test/test.dart';

import 'support/provider_fixture.dart';

void main() {
  test('default rectpacking reproduces 60 seeded elkjs layouts', () {
    final cases = providerFixture('rectpacking_reference') as List;
    for (final (caseIndex, c) in cases.indexed) {
      final graph = ElkGraph.fromJson({
        'id': 'r',
        'layoutOptions': {'elk.algorithm': 'rectpacking'},
        'children': [
          for (final (i, n) in (c['sizes'] as List).indexed)
            {'id': '$i', 'width': n[0], 'height': n[1]},
        ],
      });
      final result = const Elk().layout(graph);
      expect(
        [result.width, result.height],
        [c['width'], c['height']],
        reason: 'case $caseIndex',
      );
      expect(
        [
          for (final n in result.children) [n.x, n.y],
        ],
        c['nodes'],
        reason: 'case $caseIndex',
      );
    }
  });

  // Captured with elkjs 0.12.2 using the same node order and input dimensions.
  for (final (name, sizes, bounds, positions) in [
    (
      'mixed rows',
      [(40, 30), (30, 40), (70, 55), (60, 30), (15, 30)],
      (200, 130),
      [(15, 15), (70, 15), (115, 15), (15, 85), (90, 85)],
    ),
    (
      'compact beside a tall rectangle',
      [(60, 120), (30, 20), (35, 20), (45, 65), (50, 40), (40, 35)],
      (195, 230),
      [(15, 15), (90, 15), (90, 50), (15, 150), (75, 150), (140, 150)],
    ),
  ]) {
    test('rectpacking matches elkjs for $name', () {
      final graph = ElkGraph.fromJson({
        'id': 'r',
        'layoutOptions': {'elk.algorithm': 'rectpacking'},
        'children': [
          for (final (i, n) in sizes.indexed)
            {'id': '$i', 'width': n.$1, 'height': n.$2},
        ],
      });
      final result = const Elk().layout(graph);
      expect((result.width, result.height), bounds);
      expect([for (final n in result.children) (n.x, n.y)], positions);
    });
  }
}
