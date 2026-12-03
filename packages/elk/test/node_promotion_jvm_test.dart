import 'package:test/test.dart';
import 'support/provider_fixture.dart';
import 'support/reference_geometry.dart';

// Captured from Java ELK 0.12.2 using the public_layout/JsonLayout.java driver.
// Each example compares the entire layout through the public ELK entry point.
void main() {
  for (final sample in providerFixture('node_promotion_jvm') as List) {
    test('${sample['name']} matches Java ELK 0.12.2', () {
      expectReferenceGeometry(sample as Map<String, dynamic>);
    });
  }
}
