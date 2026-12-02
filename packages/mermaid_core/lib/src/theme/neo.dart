/// Shared pieces of the mermaid.js 12 `neo` look and the `redux-color`
/// palette, so every diagram paints them the same way.
///
/// Values from mermaid.js 12.4.1 (`rendering-util/insertLookDefs.ts`,
/// `diagrams/common/colorThemeGate.ts`, `themes/theme-redux-color.js`).
library;

import '../color.dart';
import '../ir/scene.dart';
import '../text/text_style.dart';
import 'theme.dart';

/// Black at 6% opacity (`flood-opacity: 0.06`).
const _shadowColor = Color(0x0f000000);

/// The node and cluster drop shadow of the `neo` look: a hard copy of the
/// shape moved (+4, +4), no blur (`#<id>-drop-shadow`). Null when [theme] is
/// not `neo` or turns node shadows off.
SceneShadow? neoNodeShadow(MermaidTheme theme) =>
    theme.look == MermaidLook.neo && theme.nodeShadow
    ? const SceneShadow(color: _shadowColor, dx: 4, dy: 4)
    : null;

/// The small `neo` shadow (+2, +2) that state start and end circles use
/// (`#<id>-drop-shadow-small`).
SceneShadow? neoSmallShadow(MermaidTheme theme) =>
    theme.look == MermaidLook.neo && theme.nodeShadow
    ? const SceneShadow(color: _shadowColor, dx: 2, dy: 2)
    : null;

/// Border colour of palette slot [index] (`color-<index % 12>`), or null
/// when [theme] has no per-item palette.
Color? paletteBorder(MermaidTheme theme, int index) => theme.hasItemPalette
    ? theme.borderColorArray[index % theme.borderColorArray.length]
    : null;

/// Background colour of palette slot [index], or null when [theme] has no
/// per-item palette.
Color? paletteBackground(MermaidTheme theme, int index) =>
    theme.bkgColorArray.isEmpty
    ? null
    : theme.bkgColorArray[index % theme.bkgColorArray.length];

/// The label text style of [theme]: its font, size and line height.
TextStyleSpec themeTextStyle(MermaidTheme theme, {int fontWeight = 400}) =>
    TextStyleSpec(
      fontFamily: theme.fontFamily,
      fontSize: theme.fontSize,
      fontWeight: fontWeight,
      lineHeight: theme.textLineHeight,
    );
