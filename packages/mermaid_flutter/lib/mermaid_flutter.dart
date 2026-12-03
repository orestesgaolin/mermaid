/// Flutter rendering backend for the mermaid Dart port: exact text
/// measurement via TextPainter, a CustomPainter for the render scene, a
/// ready-to-use [MermaidDiagram] widget, and [MermaidView] — an interactive
/// pan/zoom viewer with on-canvas controls.
///
/// The `mermaid_core` types that the widget and PNG API takes are exported
/// from here too, so this import is enough for common use. Import
/// `package:mermaid_core/mermaid_core.dart` (prefixed, for example `as core`,
/// because its `Color`, `Point`, `Size` and `Rect` clash with Flutter) for
/// colors in paint overrides, the render scene nodes and the other core API.
library;

export 'package:mermaid_core/mermaid_core.dart'
    show
        FlowLinkPaintOverride,
        FlowNodePaintOverride,
        MermaidAppearance,
        MermaidLayout,
        MermaidParseException,
        MermaidTheme,
        RenderScene;

export 'src/flutter_text_measurer.dart' hide parseCssFontFamily;
export 'src/material_theme.dart';
export 'src/mermaid_diagram.dart';
export 'src/mermaid_view.dart';
export 'src/png_renderer.dart';
export 'src/scene_painter.dart';
