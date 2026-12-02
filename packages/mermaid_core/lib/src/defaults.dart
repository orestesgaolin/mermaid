/// mermaid.js 12 per-diagram-type defaults, and the app-level switches to
/// override them.
///
/// Resolution follows upstream, highest first: the diagram source
/// (frontmatter or `%%{init}%%`), the app ([MermaidAppearance] /
/// [MermaidLayout] / an explicit theme on `Mermaid`), the diagram type's
/// default, the global default.
library;

import 'detect.dart';
import 'theme/theme.dart';

/// App-level appearance for diagrams whose source does not pick a `theme`
/// or `look`.
enum MermaidAppearance {
  /// Follow mermaid.js 12: flowchart, class, ER, requirement, sequence,
  /// state and venn diagrams use the `redux-color` theme and the `neo` look;
  /// every other type uses the `default` theme and the `classic` look.
  standard,

  /// The mermaid.js 11 appearance for every type: the `default` theme and
  /// the `classic` look (upstream `theme: default`, `look: classic`).
  classic,
}

/// App-level layout engine for diagrams whose source does not set `layout`.
enum MermaidLayout {
  /// Follow mermaid.js 12: ELK for flowchart, class, ER, requirement and
  /// state diagrams (class, ER and requirement layouts do not support ELK
  /// yet and use dagre); every other type keeps its own layout.
  standard,

  /// Dagre for the types mermaid.js 12 lays out with ELK by default (the
  /// mermaid.js 11 default, upstream `layout: dagre`).
  dagre,

  /// ELK (upstream `layout: elk`).
  elk,
}

/// Types that default to the `redux-color` theme and the `neo` look in
/// mermaid.js 12 (`config.schema.yaml`).
const reduxColorDiagramTypes = {
  DiagramType.flowchart,
  DiagramType.classDiagram,
  DiagramType.er,
  DiagramType.requirement,
  DiagramType.sequence,
  DiagramType.stateDiagram,
  DiagramType.venn,
};

/// Types that mermaid.js 12 lays out with ELK when no `layout` is set. Of
/// these, only flowchart and state layouts support ELK so far; class, ER
/// and requirement layouts ignore the engine and use dagre.
const elkDiagramTypes = {
  DiagramType.flowchart,
  DiagramType.classDiagram,
  DiagramType.er,
  DiagramType.requirement,
  DiagramType.stateDiagram,
};

/// The theme a diagram of [type] starts from before its source applies a
/// `theme` or `themeVariables`. An app [theme] applies to every type, like
/// `mermaid.initialize({theme})`.
MermaidTheme baseThemeFor(
  DiagramType type, {
  MermaidTheme? theme,
  MermaidAppearance appearance = MermaidAppearance.standard,
}) {
  if (theme != null) return theme;
  if (appearance == MermaidAppearance.standard &&
      reduxColorDiagramTypes.contains(type)) {
    return MermaidTheme.reduxColorTheme;
  }
  return MermaidTheme.defaultTheme;
}

/// The look of a diagram of [type] when its source sets none.
MermaidLook defaultLookFor(
  DiagramType type, {
  MermaidAppearance appearance = MermaidAppearance.standard,
}) =>
    appearance == MermaidAppearance.standard &&
            reduxColorDiagramTypes.contains(type)
        ? MermaidLook.neo
        : MermaidLook.classic;

/// The layout engine name for a diagram of [type] when its source sets none.
String defaultLayoutFor(
  DiagramType type, {
  MermaidLayout layout = MermaidLayout.standard,
}) =>
    switch (layout) {
      MermaidLayout.dagre => 'dagre',
      MermaidLayout.elk => 'elk',
      MermaidLayout.standard =>
        elkDiagramTypes.contains(type) ? 'elk' : 'dagre',
    };
