// Copyright (c) Kiel University and others. SPDX-License-Identifier: EPL-2.0
part of 'intermediate_selfloops.dart';

/// ELK offsets the middle of each orthogonal loop segment away from the node,
/// then converts the resulting cubic B-spline into Bezier control points.
class SplineSelfLoopRouter extends OrthogonalSelfLoopRouter {
  @override
  List<KVector> modifyBendPoints(
    SelfLoopEdge slEdge,
    EdgeRoutingDirection routingDirection,
    List<KVector> bendPoints,
  ) {
    final src = slEdge.source.port, tgt = slEdge.target.port;
    final gap = _spacing(src.node, edgeLabelSpacing);
    final points = [src.position.clone().add(src.anchor)];
    var side = src.side;
    for (var i = 1; i < bendPoints.length; i++) {
      final a = bendPoints[i - 1], b = bendPoints[i];
      final angle = switch (side) {
        PortSide.north => 1.5 * math.pi,
        PortSide.south => 0.5 * math.pi,
        PortSide.west => math.pi,
        _ => 0.0,
      };
      points.add(a);
      points.add(
        KVector(
          (a.x + b.x) / 2 + math.cos(angle) * gap,
          (a.y + b.y) / 2 + math.sin(angle) * gap,
        ),
      );
      side = routingDirection == EdgeRoutingDirection.clockwise
          ? side.clockwise
          : side.counterClockwise;
    }
    points.add(bendPoints.last);
    points.add(tgt.position.clone().add(tgt.anchor));
    return splineBezierControls(points);
  }
}
