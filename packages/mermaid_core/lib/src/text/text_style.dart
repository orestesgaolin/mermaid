/// Backend-agnostic text style description used for measurement and painting.
library;

/// Font settings for measuring and painting text.
class SceneTextStyle {
  /// Creates a style of [fontFamily] and [fontSize], with optional weight,
  /// italic and line height.
  const SceneTextStyle({
    required this.fontFamily,
    required this.fontSize,
    this.fontWeight = 400,
    this.italic = false,
    this.lineHeight,
  });

  /// CSS-style family list, e.g. `"trebuchet ms", verdana, arial, sans-serif`.
  /// Backends pick the first family they can resolve.
  final String fontFamily;

  /// Font size in logical pixels.
  final double fontSize;

  /// 100..900, CSS semantics (400 normal, 700 bold).
  final int fontWeight;

  /// Whether the text is italic.
  final bool italic;

  /// Line height as a multiple of [fontSize] (CSS `line-height`). Null keeps
  /// the measurer's default (1.2); the mermaid.js 12 `redux-color` labels
  /// use 1.5.
  final double? lineHeight;

  /// A copy of this style with the given fields replaced. A null argument keeps
  /// the current value.
  SceneTextStyle copyWith({
    String? fontFamily,
    double? fontSize,
    int? fontWeight,
    bool? italic,
    double? lineHeight,
  }) => SceneTextStyle(
    fontFamily: fontFamily ?? this.fontFamily,
    fontSize: fontSize ?? this.fontSize,
    fontWeight: fontWeight ?? this.fontWeight,
    italic: italic ?? this.italic,
    lineHeight: lineHeight ?? this.lineHeight,
  );

  @override
  bool operator ==(Object other) =>
      other is SceneTextStyle &&
      other.fontFamily == fontFamily &&
      other.fontSize == fontSize &&
      other.fontWeight == fontWeight &&
      other.italic == italic &&
      other.lineHeight == lineHeight;

  @override
  int get hashCode =>
      Object.hash(fontFamily, fontSize, fontWeight, italic, lineHeight);
}
