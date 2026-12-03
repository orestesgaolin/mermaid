// GENERATED from Eclipse ELK 0.12.2 by providers/generate.py.
// Copyright Kiel University and others. SPDX-License-Identifier: EPL-2.0
import 'dart:math' as math;
import '../api/options.dart';

(double, double) randomDrawingSize(
  double nodesArea,
  double maxWidth,
  double maxHeight,
  double aspectRatio,
  double spacing,
  int m,
  int n,
) {
  double drawArea = nodesArea + 2 * spacing * spacing * m * n;
  double areaSqrt = math.sqrt(drawArea);
  double drawWidth = math.max(areaSqrt * aspectRatio, maxWidth);
  double drawHeight = math.max(areaSqrt / aspectRatio, maxHeight);
  return (drawWidth, drawHeight);
}

double boxRowLimit(
  double totalArea,
  int count,
  double stddev,
  double maxRowWidth,
  ElkPadding padding,
  double aspectRatio,
) {
  totalArea += (count * 1 * stddev);

  totalArea += math.sqrt(totalArea) * (padding.bottom + padding.top);

  totalArea += math.sqrt(totalArea) * (padding.right);

  maxRowWidth =
      math.max(maxRowWidth, math.sqrt(totalArea * aspectRatio)) + padding.left;
  return maxRowWidth - padding.left;
}

math.Point<double> circumcenter(
  math.Point<double> a,
  math.Point<double> b,
  math.Point<double> c,
) {
  final ab = (b - a);
  final ac = (c - a);
  final bc = (c - b);
  double e = ab.x * (a.x + b.x) + ab.y * (a.y + b.y);
  double f = ac.x * (a.x + c.x) + ac.y * (a.y + c.y);
  double g = 2 * (ab.x * bc.y - ab.y * bc.x);

  double px = (ac.y * e - ab.y * f) / g;
  double py = (ab.x * f - ac.x * e) / g;
  return math.Point(px, py);
}
