import 'package:test/test.dart';
import 'package:elk/elk.dart';
import 'support/public_geometry.dart';
import 'support/provider_fixture.dart';
import 'support/reference_geometry.dart';

// Captured from Java ELK 0.12.2 using the public_layout/JsonLayout.java driver.
// Each example compares the entire layout through the public ELK entry point.
void main() {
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
