import 'package:jaspr/dom.dart';

/// Site colors: neutral (zinc) surfaces and text with one accent, used only
/// for links, focus rings and small highlights. No tinted backgrounds.
abstract final class SiteColors {
  /// Headings, filled controls (selected chips, primary button).
  static const ink = Color('#18181b');

  /// Body text.
  static const text = Color('#3f3f46');

  /// Secondary text: hints, captions, labels.
  static const muted = Color('#71717a');

  /// Borders and dividers.
  static const border = Color('#e4e4e7');

  /// Border of controls on hover.
  static const borderStrong = Color('#d4d4d8');

  /// Recessed surfaces: editor, pane headers, inline code.
  static const surface = Color('#fafafa');

  /// Hover background of neutral controls.
  static const hover = Color('#f4f4f5');

  /// Accent for links, focus and small highlights.
  static const accent = Color('#4f46e5');

  /// Dark code block background.
  static const code = Color('#18181b');

  /// Text on the dark code block.
  static const codeText = Color('#f4f4f5');
}

// Base document styling (font + reset) lives in `main.server.dart` so it sits
// in the shared `<head>` alongside the Inter import; component-level styles are
// defined next to each component via `@css`. This global rule-set is kept (and
// referenced by the generated server options) but intentionally empty.
@css
List<StyleRule> get styles => [];
