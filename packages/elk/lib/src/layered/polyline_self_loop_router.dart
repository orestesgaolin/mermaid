// Copyright (c) Kiel University and others.
// SPDX-License-Identifier: EPL-2.0 OR GPL-3.0-or-later
//
// Translated from ELK 0.12.2 PolylineSelfLoopRouter.
part of 'intermediate_selfloops.dart';

class PolylineSelfLoopRouter extends OrthogonalSelfLoopRouter {
  @override
  List<KVector> modifyBendPoints(
    SelfLoopEdge slEdge,
    EdgeRoutingDirection routingDirection,
    List<KVector> bendPoints,
  ) {
    final source = slEdge.source.port, target = slEdge.target.port;
    final points = [
      source.position.clone().add(source.anchor),
      ...bendPoints,
      target.position.clone().add(target.anchor),
    ];
    final result = <KVector>[];
    double clean(double d) => d.abs() <= 0.01 ? 0 : d;
    for (var i = 1; i < points.length - 1; i++) {
      final corner = points[i];
      final dx1 = clean(points[i - 1].x - corner.x),
          dy1 = clean(points[i - 1].y - corner.y);
      final dx2 = clean(points[i + 1].x - corner.x),
          dy2 = clean(points[i + 1].y - corner.y);
      final cut = math.min(
        10.0,
        math.min((dx1 + dy1).abs(), (dx2 + dy2).abs()) / 2,
      );
      result.add(KVector(corner.x + dx1.sign * cut, corner.y + dy1.sign * cut));
      result.add(KVector(corner.x + dx2.sign * cut, corner.y + dy2.sign * cut));
    }
    return result;
  }
}
