import 'package:test/test.dart';
import 'package:elk/elk.dart';
import 'support/public_geometry.dart';
import 'support/provider_fixture.dart';
import 'support/reference_geometry.dart';

// Captured from Java ELK 0.12.2 using the public_layout/JsonLayout.java driver.
// Each example compares the entire layout through the public ELK entry point.
void main() {
  // SPOrE composition references use provider_parity/ParityProbe.java.
  final underlying = providerFixture('spore_underlying_jvm');
  for (final provider in (underlying['expected'] as Map).entries) {
    for (final sample in (provider.value as Map).entries) {
      test('${provider.key} preserves ${sample.key} prelayout geometry', () {
        final graph = ElkGraph.fromJson({
          ...underlying['input'] as Map<String, dynamic>,
          'layoutOptions': {
            'elk.algorithm': provider.key,
            'elk.underlyingLayoutAlgorithm': sample.key,
            'elk.randomSeed': '13',
          },
        });
        expect(
          publicGeometry(
            const Elk().layout(graph),
            withOptionsFrom: graph,
            sectionMetadata: true,
          ),
          coordinates(sample.value),
        );
      });
    }
  }
  test(
    'typed SPOrE graph uses its fixed provider padding and label positions',
    () {
      final shapes = ElkGraph.fromJson(
        underlying['input'] as Map<String, dynamic>,
      );
      final graph = ElkGraph(
        id: shapes.id,
        children: shapes.children,
        edges: shapes.edges,
        layoutOptions: const ElkLayoutOptions(
          algorithm: 'sporeOverlap',
          rawOptions: {'underlyingLayoutAlgorithm': 'fixed'},
        ),
      );
      expect(
        publicGeometry(const Elk().layout(graph), sectionMetadata: true),
        coordinates(underlying['expected']['sporeOverlap']['fixed']),
      );
    },
  );
  for (final sample in providerFixture('shape_and_compaction_jvm') as List) {
    test('${sample['name']} matches Java ELK 0.12.2', () {
      if (sample['publicGeometry'] case final Map reference) {
        final graph = ElkGraph.fromJson(sample['input']);
        expect(
          publicGeometry(const Elk().layout(graph)),
          coordinates(reference),
        );
      } else {
        expectReferenceGeometry(sample as Map<String, dynamic>);
      }
    });
  }
}

dynamic coordinates(dynamic value) => switch (value) {
  num n => closeTo(n, 1e-6),
  List items => [for (final item in items) coordinates(item)],
  Map entries => entries.map((k, v) => MapEntry(k, coordinates(v))),
  _ => value,
};
