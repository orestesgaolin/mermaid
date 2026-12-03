import 'package:test/test.dart';

import 'support/provider_fixture.dart';
import 'support/reference_geometry.dart';

// Captured from Java ELK 0.12.2 using public_layout/JsonLayout.java.
void main() {
  for (final sample in providerFixture('hypernode_constraints_jvm') as List) {
    test('ELK hypernode and separate-layer geometry for ${sample['name']}', () {
      expectReferenceGeometry(sample as Map<String, dynamic>);
    });
  }
}
