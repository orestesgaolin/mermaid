import '../api/graph.dart';

/// Give the parent provider a sized child without re-running its interior.
ElkNode sizedLeaf(
  ElkNode n,
  double width,
  double height, {
  double? x,
  double? y,
  List<ElkLabel>? labels,
  List<ElkPort>? ports,
  List<ElkNode> children = const [],
  List<ElkEdge> edges = const [],
}) => ElkNode(
  id: n.id,
  x: x ?? n.x,
  y: y ?? n.y,
  width: width,
  height: height,
  labels: labels ?? n.labels,
  ports: ports ?? n.ports,
  children: children,
  edges: edges,
  layoutOptions: n.layoutOptions,
  priority: n.priority,
  stressFixed: n.stressFixed,
  portConstraints: n.portConstraints,
  nodeFlexibility: n.nodeFlexibility,
  selfLoopDistribution: n.selfLoopDistribution,
  selfLoopOrdering: n.selfLoopOrdering,
  labelPlacement: n.labelPlacement,
  barycenterAssociates: n.barycenterAssociates,
  inLayerSuccessors: n.inLayerSuccessors,
  fixedSize: n.fixedSize,
  sizeForLabels: n.sizeForLabels,
  sizeForPorts: n.sizeForPorts,
  sizeForPortLabels: n.sizeForPortLabels,
  preserveMinimumSize: n.preserveMinimumSize,
);
