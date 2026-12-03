import 'package:elk/elk.dart';
import 'package:test/test.dart';

import 'support/provider_fixture.dart';
import 'support/reference_geometry.dart';

void main() {
  // ELK Java 0.12.2 JsonLayout input, with List<Integer> options assigned
  // through graph.setProperty after JSON import for the typed-option cases.
  for (final c in providerFixture('wrapping_jvm') as List) {
    test('ELK wrapping geometry for ${c['name']}', () {
      var graph = ElkGraph.fromJson(c['input']);
      if (c['typedOptions'] case final Map typed) {
        graph = ElkGraph(
          id: graph.id,
          width: graph.width,
          height: graph.height,
          children: graph.children,
          edges: graph.edges,
          allowMixedHierarchyDirections: graph.allowMixedHierarchyDirections,
          layoutOptions: graph.layoutOptions.copyWith(
            rawOptions: {
              ...graph.layoutOptions.rawOptions,
              ...typed.cast<String, dynamic>(),
            },
          ),
        );
      }
      expectReferenceGeometry(c as Map<String, dynamic>, graph: graph);
    });
  }
}
