// Generated from Eclipse ELK cd287dc28. Do not edit.
// SPDX-License-Identifier: EPL-2.0
part of 'tree_layouts.dart';

void _firstWalk(
  _Vertex cN,
  double spacing,
  double Function(_Vertex, _Vertex) meanNodeWidth,
  void Function(_Vertex) apportion,
) {
  cN.modifier = 0;
  final lS = cN.leftSibling;
  if (cN.children.isEmpty) {
    if (lS != null) {
      double p = lS.prelim + spacing + meanNodeWidth(lS, cN);
      cN.prelim = p;
    } else {
      cN.prelim = 0;
    }
  } else {
    for (final child in cN.children) {
      _firstWalk(child, spacing, meanNodeWidth, apportion);
    }
    final lM = cN.children.first;
    final rM = cN.children.last;
    double midPoint = (rM.prelim + lM.prelim) / 2;
    if (lS != null) {
      double p = lS.prelim + spacing + meanNodeWidth(lS, cN);
      cN.prelim = p;
      cN.modifier = cN.prelim - midPoint;
      apportion(cN);
    } else {
      cN.prelim = midPoint;
    }
  }
}

void _positionNodes(
  _Vertex node,
  _RadialOrder ordering,
  double radius,
  double currentRadius,
  double minAlpha,
  double maxAlpha,
  double optimalOffset,
) {
  double radOffest = optimalOffset;
  double alphaPoint = (minAlpha + maxAlpha) / 2 + radOffest;
  double xPos = currentRadius * math.cos(alphaPoint);
  double yPos = currentRadius * math.sin(alphaPoint);
  node.origin = ElkPoint(
    xPos - node.node.width / 2,
    yPos - node.node.height / 2,
  );
  double numberOfLeafs = node.wedge;
  double tau = 2 * math.acos(currentRadius / currentRadius + radius);
  double s;
  double alpha;
  if (tau < maxAlpha - minAlpha) {
    s = tau / numberOfLeafs;
    alpha = (minAlpha + maxAlpha - tau) / 2;
  } else {
    s = (maxAlpha - minAlpha) / numberOfLeafs;
    alpha = minAlpha;
  }
  final successors = ordering.successors(node, initialize: true);
  for (final child in successors) {
    double numberOfChildLeafs = child.wedge;
    final step = numberOfLeafs == 0
        ? (maxAlpha - minAlpha) / successors.length
        : s * numberOfChildLeafs;
    _positionNodes(
      child,
      ordering,
      radius,
      currentRadius + radius,
      alpha,
      alpha + step,
      optimalOffset,
    );
    alpha += step;
  }
}
