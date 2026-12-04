import 'package:flutter_test/flutter_test.dart';
import 'package:website/components/diagram_showcase.dart';

void main() {
  test('every showcase sample exists and renders to SVG', () {
    final svgs = renderShowcaseSvgs();
    expect(svgs.keys, showcaseSampleIds);
    expect(svgs['flowchart'], allOf(startsWith('<svg'), contains('Start')));
    expect(svgs['sequence'], allOf(startsWith('<svg'), contains('Web App')));
    expect(svgs['class'], allOf(startsWith('<svg'), contains('Animal')));
  });
}
