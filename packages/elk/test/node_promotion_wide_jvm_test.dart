import 'package:elk/src/api/options.dart';
import 'package:elk/src/layered/lgraph.dart';
import 'package:elk/src/layered/node_promotion.dart';
import 'package:elk/src/layered/p3_layer_sweep_crossing_minimizer.dart'
    show modelOrder;
import 'package:test/test.dart';

import 'support/provider_fixture.dart';

// OpenJDK reference with NodePromotion's ascending comparator. A single
// layer isolates its initial ordering: moving to another layer is impossible.
void main() {
  for (final sample in providerFixture('node_promotion_wide_jvm') as List) {
    final expected = sample['output'];
    test('mixed layer of ${sample['input'].length} nodes', () {
      final graph = LGraph();
      final layer = Layer(graph);
      graph.layers.add(layer);
      for (final int value in sample['input']) {
        final node = LNode(graph)
          ..layer = layer
          ..identifier = '$value';
        if (value % (sample['mod'] as int) != 0) {
          node.setProperty(modelOrder, value);
        }
        layer.nodes.add(node);
      }
      final promotion = NodePromotion(
        ElkLayoutOptions.fromElkJson({
          'elk.layered.layering.nodePromotion.strategy':
              'MODEL_ORDER_RIGHT_TO_LEFT',
        }),
      );
      if (expected == null) {
        expect(() => promotion.process(graph), throwsArgumentError);
      } else {
        promotion.process(graph);
        expect(
          graph.layers.single.nodes.map((n) => int.parse(n.identifier!)),
          expected,
        );
      }
    });
  }
}
