/// Pure Dart port of mermaid: detection, parsing, layout, and a
/// backend-agnostic render scene.
///
/// [Mermaid] turns diagram source into a [RenderScene]. Paint the scene with
/// a renderer such as `mermaid_flutter`, or write it as SVG with
/// [renderSceneToSvg]. The per-diagram parsers, models and layouts are
/// internal.
library;

export 'src/color.dart';
export 'src/defaults.dart' show MermaidAppearance, MermaidLayout;
export 'src/diagrams/flowchart/flow_restyle.dart';
export 'src/geometry.dart';
export 'src/icons/icon_registry.dart' show IconDef, IconPack, registerIconPack;
export 'src/ir/scene.dart' hide mathSceneGroupId;
export 'src/ir/scene_utils.dart'
    show RenderSceneBounds, sceneBounds, geometryBounds, distanceToPath;
export 'src/mermaid.dart';
export 'src/parse_error.dart';
export 'src/render/svg_renderer.dart';
export 'src/text/approximate_text_measurer.dart';
export 'src/text/text_measurer.dart';
export 'src/text/text_style.dart';
export 'src/theme/theme.dart';
