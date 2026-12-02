/// Immutable model for a parsed flowchart, mirroring the facts captured by
/// upstream flowDb (nodes, edges, subgraphs, class definitions) without the
/// mutable-singleton machinery.
library;

import '../../text/label_text.dart';

class FlowGraph {
  const FlowGraph({
    required this.direction,
    required this.nodes,
    required this.edges,
    this.subgraphs = const [],
    this.classDefs = const {},
    this.title,
  });

  final FlowDirection direction;

  /// Insertion-ordered by first mention, keyed by node id.
  final Map<String, FlowNode> nodes;
  final List<FlowEdge> edges;

  /// Outermost-first; nested subgraphs reference their parent by index.
  final List<FlowSubgraph> subgraphs;

  /// classDef name -> CSS-ish property map (e.g. fill, stroke, stroke-width, color).
  final Map<String, Map<String, String>> classDefs;

  /// From YAML frontmatter `title:` if present.
  final String? title;
}

enum FlowDirection { tb, bt, lr, rl }

enum FlowNodeShape {
  /// `[text]`
  rect,

  /// `(text)`
  rounded,

  /// `([text])`
  stadium,

  /// `[[text]]`
  subroutine,

  /// `[(text)]`
  cylinder,

  /// `((text))`
  circle,

  /// `(((text)))`
  doubleCircle,

  /// `>text]`
  asymmetric,

  /// `{text}`
  diamond,

  /// `{{text}}`
  hexagon,

  /// `[/text/]`
  leanRight,

  /// `[\text\]`
  leanLeft,

  /// `[/text\]`
  trapezoid,

  /// `[\text/]`
  invTrapezoid,

  /// `(-text-)`
  ellipse,

  // --- v11 `@{ shape: ... }` geometries ---

  /// `doc` / `document` — rectangle with a wavy bottom edge.
  document,

  /// `tri` / `triangle` / `extract`.
  triangle,

  /// `flip-tri` / `flipped-triangle` / `manual-file`.
  flippedTriangle,

  /// `sl-rect` / `sloped-rectangle` / `manual-input` — sloped top edge.
  slopedRect,

  /// `notch-rect` / `card` / `notched-rectangle` — folded top-left corner.
  card,

  /// `notch-pent` / `loop-limit` / `notched-pentagon`.
  notchedPentagon,

  /// `bolt` / `lightning-bolt` / `com-link`.
  bolt,

  /// `hourglass` / `collate` — bowtie.
  hourglass,

  /// `lin-rect` / `lined-rectangle` / `lined-process` / `shaded-process`.
  linedRect,

  /// `div-rect` / `divided-rectangle` / `div-proc`.
  dividedRect,

  /// `win-pane` / `internal-storage` / `window-pane`.
  windowPane,

  /// `cross-circ` / `crossed-circle` / `summary`.
  crossedCircle,

  /// `fork` / `join` — a thin filled bar.
  forkJoin,

  /// `text` — label only, no border or fill.
  textShape,

  /// Default when a node is referenced without any shape brackets.
  plain,
}

class FlowNode {
  const FlowNode({
    required this.id,
    required this.label,
    this.shape = FlowNodeShape.plain,
    this.markdown = false,
    this.classes = const [],
    this.styles = const {},
    this.link,
    this.tooltip,
    this.icon,
    this.iconLabel,
  });

  final String id;

  /// Display label. `<br/>` in source is a line break. Defaults to [id]
  /// when the node never declared a label.
  final LabelText label;
  final FlowNodeShape shape;

  /// Whether [label] came from Mermaid's quoted-backtick Markdown syntax.
  final bool markdown;

  /// Iconify reference `"prefix:name"` from `@{ icon: ... }`, if any.
  final String? icon;

  /// The plain [label] with its legacy Font Awesome icons (`fa:fa-car`,
  /// `fab:fa-github`) kept, or null when it has none. Like mermaid.js
  /// `replaceIconSubstring`, layout draws `fa:fa-car` as the registered icon
  /// `fa:car`; an icon without a registered pack is left out of the label.
  final String? iconLabel;

  /// Class names assigned via `class a,b name` or `:::name`.
  final List<String> classes;

  /// Inline styles from `style id k:v,k:v`.
  final Map<String, String> styles;

  /// From `click id "url"` / `click id href ...`.
  final String? link;
  final String? tooltip;

  FlowNode copyWith({
    LabelText? label,
    FlowNodeShape? shape,
    bool? markdown,
    List<String>? classes,
    Map<String, String>? styles,
    String? link,
    String? tooltip,
    String? icon,
    String? iconLabel,
  }) =>
      FlowNode(
        id: id,
        label: label ?? this.label,
        shape: shape ?? this.shape,
        markdown: markdown ?? this.markdown,
        classes: classes ?? this.classes,
        styles: styles ?? this.styles,
        link: link ?? this.link,
        tooltip: tooltip ?? this.tooltip,
        icon: icon ?? this.icon,
        // A new label replaces the icons of the old one.
        iconLabel: label != null ? iconLabel : iconLabel ?? this.iconLabel,
      );
}

enum EdgeStroke { normal, dotted, thick, invisible }

enum ArrowHead { none, point, circle, cross }

class FlowEdge {
  const FlowEdge({
    required this.from,
    required this.to,
    this.label,
    this.stroke = EdgeStroke.normal,
    this.headFrom = ArrowHead.none,
    this.headTo = ArrowHead.point,
    this.minLen = 1,
    this.styles = const {},
    this.interpolate,
  });

  final String from;
  final String to;
  final LabelText? label;
  final EdgeStroke stroke;

  /// Edge curve from `linkStyle … interpolate <curve>` (basis/linear/step/…).
  /// Null ⇒ the diagram default (basis).
  final String? interpolate;

  /// Arrow at the source end (for `<-->`, `x--x`, ...).
  final ArrowHead headFrom;

  /// Arrow at the target end. [ArrowHead.none] for open links (`---`).
  final ArrowHead headTo;

  /// Rank separation: extra dashes in the source lengthen the edge
  /// (`-->` is 1, `--->` is 2, ...).
  final int minLen;

  /// Inline styles from `linkStyle`.
  final Map<String, String> styles;

  FlowEdge copyWith({Map<String, String>? styles, String? interpolate}) =>
      FlowEdge(
        from: from,
        to: to,
        label: label,
        stroke: stroke,
        headFrom: headFrom,
        headTo: headTo,
        minLen: minLen,
        styles: styles ?? this.styles,
        interpolate: interpolate ?? this.interpolate,
      );
}

class FlowSubgraph {
  const FlowSubgraph({
    required this.id,
    required this.title,
    required this.nodeIds,
    this.direction,
    this.parentIndex,
    this.classes = const [],
  });

  final String id;
  final LabelText title;

  /// Class names assigned with `class <subgraphId> <className>`. A
  /// `style <subgraphId> ...` statement lands on the node of the same id
  /// (as in mermaid.js FlowDB), which the layout reads for the cluster.
  final List<String> classes;

  /// Ids of member nodes. Nested subgraphs appear in [parentIndex] links
  /// rather than here.
  final List<String> nodeIds;

  /// Local direction override (`direction LR` inside the subgraph).
  final FlowDirection? direction;

  /// Index into [FlowGraph.subgraphs] of the enclosing subgraph, if nested.
  final int? parentIndex;
}
