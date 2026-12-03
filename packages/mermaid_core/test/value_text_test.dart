import 'package:mermaid_core/mermaid_core.dart';
import 'package:test/test.dart';

import 'support/scene.dart';

// Expected strings are the text that mermaid-cli 12.4.1 (`mmdc`) renders for
// the same sources.
void main() {
  const mermaid = Mermaid(measurer: ApproximateTextMeasurer());

  List<String> texts(String source) => [
    for (final text in textsOf(mermaid.render(source).nodes)) text.text,
  ];

  group('pie legend values', () {
    test('print a value above 2^63 in full, like JS String(number)', () {
      final legend = texts(
        'pie showData\n"A" : 100000000000000000000\n"B" : 5',
      );
      expect(legend, containsAll(['A [100000000000000000000]', 'B [5]']));
    });

    test('keep the digits of fractions', () {
      final legend = texts('pie showData\n"A" : 1234.5678\n"B" : 0.125');
      expect(legend, containsAll(['A [1234.5678]', 'B [0.125]']));
    });
  });

  group('treemap values with the default "," format', () {
    test('print a value above 2^63 in exponent form', () {
      final values = texts(
        'treemap-beta\n"Root"\n    "A": 100000000000000000000\n    "B": 5',
      );
      // mermaid.js: section Root and leaf A both read 1e+20.
      expect(values.where((t) => t == '1e+20'), hasLength(2));
    });

    test('round to 12 significant digits', () {
      final values = texts('treemap-beta\n"Root"\n    "A": 0.1\n    "B": 0.2');
      // 0.1 + 0.2 is 0.30000000000000004 in floating point.
      expect(values, containsAll(['0.3', '0.2', '0.1']));
      expect(values, isNot(contains('0.30000000000000004')));
    });

    test('group the integer part by thousands', () {
      final values = texts(
        'treemap-beta\n"Root"\n    "A": 1234567.5\n    "B": 1000000.30000000004',
      );
      expect(
        values,
        containsAll(['2,234,567.8', '1,234,567.5', '1,000,000.3']),
      );
    });
  });
}
