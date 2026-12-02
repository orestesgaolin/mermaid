/// The bundled Recursive font measures like the font mermaid-cli 12 embeds.
///
/// Expected widths are Chrome's `measureText` of the
/// `@fontsource-variable/recursive` 5.3.0 latin wght subset at 14px, the
/// face mermaid-cli 12.2 inlines into its SVGs.
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mermaid_core/mermaid_core.dart' as core;
import 'package:mermaid_flutter/mermaid_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final loader = FontLoader(kRecursiveFontFamily);
    // Read from disk: tests run from the package directory or the workspace
    // root, and the root's test asset bundle does not hold package fonts.
    for (final file in ['Recursive-Regular.ttf', 'Recursive-Bold.ttf']) {
      final path = [
        'fonts/$file',
        'packages/mermaid_flutter/fonts/$file',
      ].firstWhere((candidate) => File(candidate).existsSync());
      final bytes = File(path).readAsBytesSync();
      loader.addFont(Future.value(ByteData.view(bytes.buffer)));
    }
    await loader.load();
  });

  test('the redux-color font family resolves to the bundled font', () {
    final style = textStyleFromSpec(
      const core.SceneTextStyle(
        fontFamily: '"Recursive Variable", arial, sans-serif',
        fontSize: 14,
      ),
    );
    expect(style.fontFamily, kRecursiveFontFamily);
    expect(style.fontFamilyFallback, contains('arial'));
  });

  for (final (text, weight, chrome) in [
    ('Hello World', 400, 81.059),
    ('Shared Business Logic Server', 400, 204.257),
    ('+calculateArea() : double', 400, 175.697),
    ('Vehicle', 700, 50.679),
    ('Requirement name', 700, 129.498),
  ]) {
    test('"$text" at weight $weight measures like Chrome', () {
      final size = const FlutterTextMeasurer().measure(
        text,
        core.SceneTextStyle(
          fontFamily: '"Recursive Variable", arial, sans-serif',
          fontSize: 14,
          fontWeight: weight,
        ),
      );
      // The measurer rounds up so painted text never clips, and the static
      // instances carry integer advances where Chrome's are fractional.
      expect(size.width, inInclusiveRange(chrome, chrome + 1.5));
    });
  }
}
