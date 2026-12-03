/// The render scene IR: a backend-agnostic, fully resolved description of a
/// laid-out diagram. Coordinates are absolute in scene space (y down), colors
/// and fonts are resolved — backends (Flutter CustomPainter, SVG writer) only
/// translate primitives, they make no layout or styling decisions.
library;

import '../color.dart';
import '../geometry.dart';
import '../text/text_style.dart';

/// Sentinel [SceneGroup.id] marking a laid-out math expression. The hand-drawn
/// (rough) pass leaves these groups untouched, so math stays crisp instead of
/// being sketched into illegibility.
const String mathSceneGroupId = '__mermaid_math__';

/// A finished, laid-out diagram: a tree of paint primitives in scene space.
///
/// Coordinates are in logical pixels with the origin at the top left and y
/// increasing downward. Renderers only translate this tree; they make no
/// layout decisions.
class RenderScene {
  /// Creates a scene of [size] holding [nodes], painted over [background].
  const RenderScene({required this.size, required this.nodes, this.background});

  /// Tight bounding size of the diagram including padding.
  final Size size;

  /// Color painted behind all [nodes] over the full [size]. Null leaves the
  /// area transparent.
  final Color? background;

  /// Top-level nodes in paint order: later nodes paint over earlier ones.
  final List<SceneNode> nodes;
}

/// An element of the scene tree: a [SceneGroup], a [SceneShape] or a
/// [SceneText].
sealed class SceneNode {
  /// Creates a scene node.
  const SceneNode();
}

/// Logical grouping (a diagram node, an edge with its label, a cluster).
/// Purely structural: children use absolute scene coordinates.
class SceneGroup extends SceneNode {
  /// Creates a group of [children], with the optional interaction metadata.
  const SceneGroup({
    required this.children,
    this.id,
    this.role = SceneGroupRole.node,
    this.semanticLabel,
    this.link,
    this.tooltip,
    this.edge,
  });

  /// Stable identifier (e.g. flowchart node id) for hit-testing/interactivity.
  final String? id;

  /// Structural role used by bounds lookup and interaction layers.
  ///
  /// The default preserves the historic meaning of an id-carrying group as a
  /// diagram node. Renderers must explicitly tag non-node groups.
  final SceneGroupRole role;

  /// Accessibility label for this group, if any.
  final String? semanticLabel;

  /// Click target URL (from flowchart `click`/`href`); makes the group a link.
  final String? link;

  /// Hover/tap tooltip text.
  final String? tooltip;

  /// Typed flow edge identity used by interaction layers.
  final SceneEdgeMetadata? edge;

  /// Child nodes in paint order, in absolute scene coordinates.
  final List<SceneNode> children;
}

/// Identity of the flow link a [SceneGroup] paints.
///
/// Attached to edge groups (and their labels) so interaction layers can map a
/// hit back to the parsed link without re-parsing the group id.
class SceneEdgeMetadata {
  /// Creates the identity of the link from [fromId] to [toId] at [linkIndex].
  const SceneEdgeMetadata({
    required this.fromId,
    required this.toId,
    required this.linkIndex,
  });

  /// Stable id of the node the link starts at.
  final String fromId;

  /// Stable id of the node the link ends at.
  final String toId;

  /// Zero-based position of the link in source order, matching the index used
  /// by `linkStyle` and by paint-only link overrides.
  final int linkIndex;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SceneEdgeMetadata &&
          other.fromId == fromId &&
          other.toId == toId &&
          other.linkIndex == linkIndex;

  @override
  int get hashCode => Object.hash(fromId, toId, linkIndex);

  @override
  String toString() => 'SceneEdgeMetadata($fromId -> $toId, link $linkIndex)';
}

/// What a [SceneGroup] represents structurally.
enum SceneGroupRole {
  /// A diagram node. Only these groups are reported by
  /// [RenderScene.nodeBounds] and are hit-tested as nodes.
  node,

  /// A container drawn around other groups (flowchart subgraph, class
  /// namespace, C4 boundary, architecture group).
  cluster,

  /// A routed connection between two nodes; carries [SceneGroup.edge].
  edge,

  /// The label block belonging to an edge; carries [SceneGroup.edge].
  edgeLabel,

  /// Decoration that is not part of the diagram graph (titles, legends,
  /// axes, section headers).
  annotation,

  /// A grouping used only to keep the scene tree tidy; it has no meaning for
  /// interaction and no stable identity.
  internal,
}

/// A drop shadow painted beneath a [SceneShape]: the shape's outline
/// filled with [color], moved by ([dx], [dy]) and blurred with a Gaussian of
/// standard deviation [blur] (SVG `feDropShadow`).
class SceneShadow {
  /// Creates a drop shadow of [color], offset by ([dx], [dy]) and blurred by
  /// [blur].
  const SceneShadow({
    required this.color,
    this.dx = 0,
    this.dy = 0,
    this.blur = 0,
  });

  /// Color of the shadow, including its opacity.
  final Color color;

  /// Horizontal shadow offset in logical pixels. Positive moves right.
  final double dx;

  /// Vertical shadow offset in logical pixels. Positive moves down.
  final double dy;

  /// Standard deviation of the Gaussian blur, in logical pixels. 0 gives a
  /// hard shadow.
  final double blur;

  @override
  bool operator ==(Object other) =>
      other is SceneShadow &&
      other.color == color &&
      other.dx == dx &&
      other.dy == dy &&
      other.blur == blur;

  @override
  int get hashCode => Object.hash(color, dx, dy, blur);
}

/// A filled and/or stroked shape.
///
/// A shape with neither [fill] nor [stroke] paints nothing.
class SceneShape extends SceneNode {
  /// Creates a shape of [geometry] with the optional paint settings.
  const SceneShape({
    required this.geometry,
    this.fill,
    this.stroke,
    this.blendMode = SceneBlendMode.normal,
    this.paintRole = ScenePaintRole.none,
    this.shadow,
  });

  /// Drop shadow painted beneath the shape (the `neo` look), if any.
  final SceneShadow? shadow;

  /// Outline of the shape, in absolute scene coordinates.
  final ShapeGeometry geometry;

  /// Interior paint. Null leaves the interior unpainted.
  final SceneFill? fill;

  /// Outline paint. Null leaves the outline unpainted.
  final SceneStroke? stroke;

  /// How this shape composites against what is already painted. Backends that
  /// cannot blend fall back to [SceneBlendMode.normal].
  final SceneBlendMode blendMode;

  /// What this shape paints in its diagram, retained so paint-only passes
  /// (restyling, hand-drawn conversion) can find it again. See
  /// [ScenePaintRole].
  final ScenePaintRole paintRole;

  /// A copy of this shape with the given fields replaced.
  ///
  /// A null argument keeps the current value, so this cannot clear [fill] or
  /// [stroke]; construct a new [SceneShape] for that. Prefer this over
  /// rebuilding the shape by hand in scene-to-scene transforms — it carries
  /// forward every field this class gains later.
  SceneShape copyWith({
    ShapeGeometry? geometry,
    SceneFill? fill,
    SceneStroke? stroke,
    SceneBlendMode? blendMode,
    ScenePaintRole? paintRole,
    SceneShadow? shadow,
  }) => SceneShape(
    geometry: geometry ?? this.geometry,
    fill: fill ?? this.fill,
    stroke: stroke ?? this.stroke,
    blendMode: blendMode ?? this.blendMode,
    paintRole: paintRole ?? this.paintRole,
    shadow: shadow ?? this.shadow,
  );
}

/// How a [SceneShape] composites with the pixels beneath it.
enum SceneBlendMode {
  /// Source-over: the shape replaces what is beneath it.
  normal,

  /// Multiply: overlapping bands darken instead of hiding each other. Used by
  /// sankey link ribbons, matching upstream's `mix-blend-mode: multiply`.
  multiply,
}

/// A block of text painted inside a measured rectangle.
class SceneText extends SceneNode {
  /// Creates a text block of [text] painted in [bounds].
  const SceneText({
    required this.text,
    required this.bounds,
    required this.style,
    required this.color,
    this.align = SceneTextAlign.center,
    this.rotation = 0,
    this.underline = false,
    this.paintRole = ScenePaintRole.none,
    this.run,
  });

  /// May contain `\n`; backends wrap to [bounds].width using the same rules
  /// as the TextMeasurer that produced the layout.
  final String text;

  /// The measured block the text occupies; paint inside it.
  final Rect bounds;

  /// Font settings used to paint the text.
  final SceneTextStyle style;

  /// Color of the glyphs.
  final Color color;

  /// Horizontal alignment of each line inside [bounds].
  final SceneTextAlign align;

  /// Rotation in degrees (clockwise) about the center of [bounds]. Used e.g.
  /// for vertical axis labels. 0 ⇒ horizontal.
  final double rotation;

  /// Underline the text (e.g. static class members in UML).
  final bool underline;

  /// What this text paints in its diagram, retained so paint-only passes can
  /// find it again. See [ScenePaintRole].
  final ScenePaintRole paintRole;

  /// Set when this text is one styled run of a label line (`<b>`/`<i>`
  /// runs). Backends that place glyphs themselves, such as SVG in a
  /// browser, can write the runs of one line as one text element.
  final SceneTextRun? run;

  /// A copy of this text with the given fields replaced.
  ///
  /// A null argument keeps the current value. Prefer this over rebuilding the
  /// text by hand in scene-to-scene transforms — it carries forward every
  /// field this class gains later.
  SceneText copyWith({
    String? text,
    Rect? bounds,
    SceneTextStyle? style,
    Color? color,
    SceneTextAlign? align,
    double? rotation,
    bool? underline,
    ScenePaintRole? paintRole,
    SceneTextRun? run,
  }) => SceneText(
    text: text ?? this.text,
    bounds: bounds ?? this.bounds,
    style: style ?? this.style,
    color: color ?? this.color,
    align: align ?? this.align,
    rotation: rotation ?? this.rotation,
    underline: underline ?? this.underline,
    paintRole: paintRole ?? this.paintRole,
    run: run ?? this.run,
  );
}

/// The place of a [SceneText] in a line of styled runs.
///
/// Each run of a line is its own [SceneText], positioned with the measured
/// advance of the runs before it, so a painter that uses the layout's text
/// measurer places it exactly. A browser uses its own glyph widths, so the
/// SVG backend writes the runs of a line as one `<text>` with a `<tspan>`
/// per run and lets the browser place them.
class SceneTextRun {
  /// Creates the position of one run: [index] of [count] in its line.
  const SceneTextRun({
    required this.index,
    required this.count,
    required this.text,
    required this.lineLeft,
    required this.lineWidth,
    this.lineAlign = SceneTextAlign.center,
  });

  /// Position of this run among the painted runs of its line, from 0.
  final int index;

  /// Number of painted runs in the line.
  final int count;

  /// The run text with the spaces around it, which [SceneText.text] leaves
  /// out. Spaces between runs belong to the run before them.
  final String text;

  /// Start of the line relative to the left edge of [SceneText.bounds].
  final double lineLeft;

  /// Measured advance width of the whole line, spaces included.
  final double lineWidth;

  /// How the line sits on its anchor: start, center or end.
  final SceneTextAlign lineAlign;
}

/// Logical paint target retained after flowchart layout, so a later pass can
/// restyle a primitive without knowing how it was produced.
///
/// The `…Fill` / `…Stroke` variants are what the hand-drawn pass emits when it
/// replaces one filled-and-stroked primitive with separate sketch passes.
enum ScenePaintRole {
  /// Not a restylable flowchart primitive.
  none,

  /// The body of a flowchart node, still carrying both its fill and stroke.
  nodeBody,

  /// The hachure pass that stands in for a node body's fill.
  nodeFill,

  /// The sketch pass that stands in for a node body's outline.
  nodeStroke,

  /// A node's label: its text, its rich-text runs, its math glyphs, or its
  /// `@{ icon: }` glyph paths.
  nodeLabel,

  /// The hachure pass that stands in for a filled node-label glyph.
  nodeLabelFill,

  /// The sketch pass that stands in for a node-label glyph's outline.
  nodeLabelStroke,

  /// The routed centerline of an edge.
  edgeStroke,

  /// An edge arrowhead or endpoint decoration. Arrowheads stay crisp in
  /// hand-drawn mode, so they keep this role there too.
  edgeMarker,
}

/// Horizontal alignment of text lines inside a [SceneText.bounds].
enum SceneTextAlign {
  /// Lines start at the left edge of the bounds.
  left,

  /// Lines are centered between the left and right edges of the bounds.
  center,

  /// Lines end at the right edge of the bounds.
  right,
}

/// Interior paint of a [SceneShape]: a solid color with an optional gradient.
class SceneFill {
  /// Creates a fill of [color], or of [gradient] when a backend supports it.
  const SceneFill(this.color, {this.gradient});

  /// Solid color; also the fallback if a backend ignores [gradient].
  final Color color;

  /// Optional linear gradient (in absolute scene coordinates). When set,
  /// backends fill with the gradient instead of [color].
  final SceneGradient? gradient;
}

/// A linear gradient between two points, with evenly-spaced color stops.
class SceneGradient {
  /// Creates a gradient from [from] to [to] through [colors].
  const SceneGradient(this.from, this.to, this.colors);

  /// Start point of the gradient axis, in absolute scene coordinates.
  final Point from;

  /// End point of the gradient axis, in absolute scene coordinates.
  final Point to;

  /// Two or more stops, distributed evenly from [from] to [to].
  final List<Color> colors;
}

/// Outline paint of a [SceneShape]: color, width and optional dash pattern.
class SceneStroke {
  /// Creates a stroke of [color] and [width], with optional [dash] and
  /// [gradient].
  const SceneStroke({
    required this.color,
    this.width = 1,
    this.dash,
    this.gradient,
  });

  /// Solid color; also the fallback if a backend ignores [gradient].
  final Color color;

  /// Stroke width in logical pixels, centered on the outline.
  final double width;

  /// Optional linear gradient (in absolute scene coordinates). When set,
  /// backends stroke with the gradient instead of [color]. Translating the
  /// shape must translate these coordinates too — see `translateSceneNode`.
  final SceneGradient? gradient;

  /// SVG-style dash array (on, off, on, off, ...), null for solid.
  final List<double>? dash;
}

/// The outline of a [SceneShape]: a rectangle, circle, ellipse, polygon or
/// path.
sealed class ShapeGeometry {
  /// Creates a shape geometry.
  const ShapeGeometry();
}

/// An axis-aligned rectangle, with optional rounded corners.
class RectGeometry extends ShapeGeometry {
  /// Creates a rectangle of [rect] with corner radii [rx] and [ry].
  const RectGeometry(this.rect, {this.rx = 0, this.ry = 0});

  /// Bounds of the rectangle, before corner rounding.
  final Rect rect;

  /// Horizontal corner radius in logical pixels. 0 gives square corners.
  final double rx;

  /// Vertical corner radius in logical pixels. 0 gives square corners.
  final double ry;
}

/// A circle.
class CircleGeometry extends ShapeGeometry {
  /// Creates a circle at [center] with [radius].
  const CircleGeometry(this.center, this.radius);

  /// Center of the circle, in absolute scene coordinates.
  final Point center;

  /// Radius of the circle in logical pixels.
  final double radius;
}

/// An axis-aligned ellipse.
class EllipseGeometry extends ShapeGeometry {
  /// Creates an ellipse at [center] with radii [rx] and [ry].
  const EllipseGeometry(this.center, this.rx, this.ry);

  /// Center of the ellipse, in absolute scene coordinates.
  final Point center;

  /// Horizontal radius in logical pixels.
  final double rx;

  /// Vertical radius in logical pixels.
  final double ry;
}

/// A closed polygon.
class PolygonGeometry extends ShapeGeometry {
  /// Creates a polygon through [points].
  const PolygonGeometry(this.points);

  /// Vertices in drawing order, in absolute scene coordinates. The last
  /// vertex connects back to the first.
  final List<Point> points;
}

/// A path made of [PathCommand]s. It is open unless it has a [ClosePath].
class PathGeometry extends ShapeGeometry {
  /// Creates a path from [commands].
  const PathGeometry(this.commands);

  /// Path commands in drawing order, in absolute scene coordinates.
  final List<PathCommand> commands;
}

/// One drawing command of a [PathGeometry].
sealed class PathCommand {
  /// Creates a path command.
  const PathCommand();
}

/// Starts a new subpath at [p] without drawing.
class MoveTo extends PathCommand {
  /// Creates a move to [p].
  const MoveTo(this.p);

  /// Target point, in absolute scene coordinates.
  final Point p;
}

/// Draws a straight line from the current point to [p].
class LineTo extends PathCommand {
  /// Creates a line to [p].
  const LineTo(this.p);

  /// End point of the line, in absolute scene coordinates.
  final Point p;
}

/// Draws a cubic Bezier curve from the current point to [p].
class CubicTo extends PathCommand {
  /// Creates a cubic curve to [p] with control points [c1] and [c2].
  const CubicTo(this.c1, this.c2, this.p);

  /// Control point that pulls the start of the curve.
  final Point c1;

  /// Control point that pulls the end of the curve.
  final Point c2;

  /// End point of the curve, in absolute scene coordinates.
  final Point p;
}

/// Draws a quadratic Bezier curve from the current point to [p].
class QuadTo extends PathCommand {
  /// Creates a quadratic curve to [p] with control point [c].
  const QuadTo(this.c, this.p);

  /// Control point of the curve, in absolute scene coordinates.
  final Point c;

  /// End point of the curve, in absolute scene coordinates.
  final Point p;
}

/// Closes the current subpath with a straight line to its start point.
class ClosePath extends PathCommand {
  /// Creates a close-path command.
  const ClosePath();
}
