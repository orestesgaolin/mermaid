/// Paint-only flowchart updates over an existing render scene.
library;

import '../../color.dart';
import '../../ir/scene.dart';

/// Paint-only replacement values for one flowchart node.
///
/// Every field is optional; a null field keeps whatever the base scene already
/// paints. These overrides deliberately cannot change geometry — text, shape,
/// size, and position come from the laid-out scene they are applied to. Pass
/// them to [applyFlowchartPaintOverrides].
class FlowNodePaintOverride {
  /// Creates a node override. Each null argument keeps the base scene value.
  const FlowNodePaintOverride({
    this.fill,
    this.stroke,
    this.strokeWidth,
    this.strokeDash,
    this.textColor,
  }) : assert(strokeWidth == null || strokeWidth >= 0);

  /// Replacement fill color of the node body.
  final Color? fill;

  /// Replacement outline color of the node body.
  final Color? stroke;

  /// Replacement outline width in logical pixels. Must not be negative.
  final double? strokeWidth;

  /// Replacement dash pattern. An empty list makes the stroke solid; null
  /// keeps the base scene pattern.
  final List<double>? strokeDash;

  /// Replacement color of the node label text.
  final Color? textColor;

  @override
  bool operator ==(Object other) =>
      other is FlowNodePaintOverride &&
      other.fill == fill &&
      other.stroke == stroke &&
      other.strokeWidth == strokeWidth &&
      _listEquals(other.strokeDash, strokeDash) &&
      other.textColor == textColor;

  @override
  int get hashCode => Object.hash(
    fill,
    stroke,
    strokeWidth,
    Object.hashAll(strokeDash ?? const []),
    textColor,
  );
}

/// Paint-only replacement values for one flowchart link, addressed by its
/// zero-based source order (the same index `linkStyle` uses).
///
/// Every field is optional; a null field keeps whatever the base scene already
/// paints. The stroke color applies to the routed line and its arrowheads.
/// Pass them to [applyFlowchartPaintOverrides].
class FlowLinkPaintOverride {
  /// Creates a link override. Each null argument keeps the base scene value.
  const FlowLinkPaintOverride({this.stroke, this.strokeWidth, this.strokeDash})
    : assert(strokeWidth == null || strokeWidth >= 0);

  /// Replacement color of the link line and its arrowheads.
  final Color? stroke;

  /// Replacement line width in logical pixels. Must not be negative.
  final double? strokeWidth;

  /// Replacement dash pattern. An empty list makes the stroke solid; null
  /// keeps the base scene pattern.
  final List<double>? strokeDash;

  @override
  bool operator ==(Object other) =>
      other is FlowLinkPaintOverride &&
      other.stroke == stroke &&
      other.strokeWidth == strokeWidth &&
      _listEquals(other.strokeDash, strokeDash);

  @override
  int get hashCode =>
      Object.hash(stroke, strokeWidth, Object.hashAll(strokeDash ?? const []));
}

bool _listEquals(List<double>? a, List<double>? b) {
  if (identical(a, b)) return true;
  if (a == null || b == null || a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Returns a paint-restyled copy of [base] without parsing or laying out.
///
/// Geometry, text metrics, group identity, links, tooltips, and scene size are
/// retained exactly. Unknown node ids and link indices are ignored. These
/// resolved overrides intentionally cannot express layout-affecting changes;
/// source, theme, text, topology, engine, interpolation, and spacing changes
/// must produce a new base scene through the normal renderer.
RenderScene applyFlowchartPaintOverrides(
  RenderScene base, {
  Map<String, FlowNodePaintOverride> nodes = const {},
  Map<int, FlowLinkPaintOverride> links = const {},
}) {
  if (nodes.isEmpty && links.isEmpty) return base;

  SceneNode restyle(
    SceneNode node,
    FlowNodePaintOverride? nodeOverride,
    FlowLinkPaintOverride? linkOverride,
  ) => switch (node) {
    SceneGroup(
      :final id,
      :final role,
      :final semanticLabel,
      :final link,
      :final tooltip,
      :final edge,
      :final children,
    ) =>
      SceneGroup(
        id: id,
        role: role,
        semanticLabel: semanticLabel,
        link: link,
        tooltip: tooltip,
        edge: edge,
        children: [
          for (final child in children)
            restyle(
              child,
              role == SceneGroupRole.node && id != null
                  ? nodes[id]
                  : nodeOverride,
              edge == null ? linkOverride : links[edge.linkIndex],
            ),
        ],
      ),
    SceneShape(
      :final geometry,
      :final fill,
      :final stroke,
      :final blendMode,
      :final paintRole,
      :final shadow,
    ) =>
      SceneShape(
        geometry: geometry,
        fill: _shapeFill(fill, paintRole, nodeOverride, linkOverride),
        stroke: _shapeStroke(stroke, paintRole, nodeOverride, linkOverride),
        blendMode: blendMode,
        paintRole: paintRole,
        shadow: shadow,
      ),
    SceneText(
      :final text,
      :final bounds,
      :final style,
      :final color,
      :final align,
      :final rotation,
      :final underline,
      :final paintRole,
      :final run,
    ) =>
      SceneText(
        text: text,
        bounds: bounds,
        style: style,
        color: paintRole == ScenePaintRole.nodeLabel
            ? nodeOverride?.textColor ?? color
            : color,
        align: align,
        rotation: rotation,
        underline: underline,
        paintRole: paintRole,
        run: run,
      ),
  };

  return RenderScene(
    size: base.size,
    background: base.background,
    nodes: [for (final node in base.nodes) restyle(node, null, null)],
  );
}

SceneFill? _shapeFill(
  SceneFill? fill,
  ScenePaintRole role,
  FlowNodePaintOverride? node,
  FlowLinkPaintOverride? link,
) {
  if (fill == null) return null;
  final color = switch (role) {
    ScenePaintRole.nodeBody => node?.fill,
    ScenePaintRole.nodeLabel => node?.textColor,
    ScenePaintRole.edgeMarker => link?.stroke,
    _ => null,
  };
  if (color == null) return fill;
  return SceneFill(color);
}

SceneStroke? _shapeStroke(
  SceneStroke? stroke,
  ScenePaintRole role,
  FlowNodePaintOverride? node,
  FlowLinkPaintOverride? link,
) {
  if (stroke == null) return null;
  return switch (role) {
    ScenePaintRole.nodeBody => _copyStroke(
      stroke,
      color: node?.stroke,
      width: node?.strokeWidth ?? stroke.width,
      dash: node?.strokeDash ?? stroke.dash,
    ),
    ScenePaintRole.nodeFill => _copyStroke(stroke, color: node?.fill),
    ScenePaintRole.nodeStroke => _copyStroke(
      stroke,
      color: node?.stroke,
      width: node?.strokeWidth ?? stroke.width,
      dash: node?.strokeDash ?? stroke.dash,
    ),
    ScenePaintRole.nodeLabel ||
    ScenePaintRole.nodeLabelFill ||
    ScenePaintRole.nodeLabelStroke => _copyStroke(
      stroke,
      color: node?.textColor,
    ),
    ScenePaintRole.edgeStroke => _copyStroke(
      stroke,
      color: link?.stroke,
      width: link?.strokeWidth ?? stroke.width,
      dash: link?.strokeDash ?? stroke.dash,
    ),
    ScenePaintRole.edgeMarker => _copyStroke(stroke, color: link?.stroke),
    ScenePaintRole.none => stroke,
  };
}

SceneStroke _copyStroke(
  SceneStroke stroke, {
  Color? color,
  double? width,
  List<double>? dash,
}) => SceneStroke(
  color: color ?? stroke.color,
  width: width ?? stroke.width,
  dash: dash ?? stroke.dash,
  gradient: color == null ? stroke.gradient : null,
);
