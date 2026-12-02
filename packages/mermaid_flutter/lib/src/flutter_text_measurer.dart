/// TextPainter-backed [core.TextMeasurer] plus the shared spec→TextStyle
/// mapping used by both measurement and painting (they must agree exactly,
/// otherwise layout and paint disagree about text block sizes).
library;

import 'package:flutter/painting.dart';
import 'package:mermaid_core/mermaid_core.dart' as core;

/// CSS generic family keywords that have no useful direct Flutter equivalent;
/// they are skipped so the engine's default fallback chain applies.
///
/// `monospace` is intentionally retained: Flutter's platform font manager can
/// resolve it, and dropping it silently turns syntax/data labels proportional.
const Set<String> _genericFamilies = {
  'sans-serif',
  'serif',
  'cursive',
  'fantasy',
  'system-ui',
};

/// Common platform symbol fonts used after the source's CSS family list.
/// Missing families are skipped by Flutter's font manager.
const List<String> _symbolFallbackFamilies = [
  'Arial Unicode MS',
  'Apple Symbols',
  'Segoe UI Symbol',
  'Noto Sans Symbols 2',
];

/// Parses a CSS font-family list (e.g. `"trebuchet ms", verdana, sans-serif`)
/// into a primary family and a fallback list. Quotes are stripped and generic
/// keywords are skipped.
({String? family, List<String> fallback}) parseCssFontFamily(String css) {
  final names = <String>[];
  for (final part in css.split(',')) {
    var name = part.trim();
    if (name.length >= 2 &&
        ((name.startsWith('"') && name.endsWith('"')) ||
            (name.startsWith("'") && name.endsWith("'")))) {
      name = name.substring(1, name.length - 1).trim();
    }
    if (name.isEmpty || _genericFamilies.contains(name.toLowerCase())) {
      continue;
    }
    names.add(name);
  }
  for (var i = 0; i < names.length; i++) {
    names[i] = _bundledFamily(names[i]);
  }
  return (
    family: names.isEmpty ? null : names.first,
    fallback: names.length > 1 ? List.unmodifiable(names.sublist(1)) : const [],
  );
}

/// The Recursive font bundled with this package (the mermaid.js 12
/// `redux-color` font, CSS family `"Recursive Variable"`).
const String kRecursiveFontFamily = 'packages/mermaid_flutter/Recursive';

/// Resolves CSS family names that this package ships a font for.
String _bundledFamily(String name) => switch (name.toLowerCase()) {
  'recursive variable' || 'recursive' => kRecursiveFontFamily,
  _ => name,
};

/// Maps a CSS numeric weight (100..900) to a [FontWeight].
FontWeight _fontWeightFromCss(int weight) {
  final index = (weight ~/ 100).clamp(1, 9) - 1;
  return FontWeight.values[index];
}

/// Line-height factor shared by measurement and painting.
const double _textHeightFactor = 1.2;

/// Builds the Flutter [TextStyle] for a [core.SceneTextStyle]. Both
/// [FlutterTextMeasurer] and the scene painter use this so measured and
/// painted text have identical metrics.
TextStyle textStyleFromSpec(core.SceneTextStyle spec, {Color? color}) {
  final families = parseCssFontFamily(spec.fontFamily);
  final parsed = families.fallback;
  // Most specs carry no CSS fallback list, so the shared const list is used
  // as-is instead of building one list per measured or painted text block.
  final fallback = parsed.isEmpty
      ? _symbolFallbackFamilies
      : <String>[
          ...parsed,
          for (final family in _symbolFallbackFamilies)
            if (!parsed.any(
              (known) => known.toLowerCase() == family.toLowerCase(),
            ))
              family,
        ];
  return TextStyle(
    color: color,
    fontFamily: families.family,
    fontFamilyFallback: fallback,
    fontSize: spec.fontSize,
    fontWeight: _fontWeightFromCss(spec.fontWeight),
    fontStyle: spec.italic ? FontStyle.italic : FontStyle.normal,
    height: spec.lineHeight ?? _textHeightFactor,
  );
}

/// Exact text measurement via [TextPainter], matching how `ScenePainter`
/// paints text (same style mapping, ltr, no text scaling).
class FlutterTextMeasurer implements core.TextMeasurer {
  /// Creates a measurer. It has no state, so one instance can be shared.
  const FlutterTextMeasurer();

  @override
  core.Size measure(
    String text,
    core.SceneTextStyle style, {
    double? maxWidth,
  }) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: textStyleFromSpec(style)),
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.noScaling,
    )..layout(maxWidth: maxWidth ?? double.infinity);
    final size = core.Size(
      painter.size.width.ceilToDouble(),
      painter.size.height.ceilToDouble(),
    );
    painter.dispose();
    return size;
  }
}
