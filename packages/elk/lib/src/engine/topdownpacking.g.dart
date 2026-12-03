// Generated from Eclipse ELK 0.12.2 by force_disco/generate.py.
// Copyright (c) Kiel University and others.
// SPDX-License-Identifier: EPL-2.0 OR GPL-3.0-or-later

part of 'topdownpacking.dart';

(int, int, double, double) _predictGrid(
  int numberOfChildren,
  double nodeNodeSpacing,
  double hierarchicalNodeWidth,
  double hierarchicalNodeAspectRatio,
  ElkPadding padding,
) {
  int cols = math.sqrt(numberOfChildren).ceil();
  double requiredWidth =
      cols * hierarchicalNodeWidth +
      padding.left +
      padding.right +
      (cols - 1) * nodeNodeSpacing;
  int rows;
  if (numberOfChildren > cols * cols - cols || cols == 0) {
    rows = cols;
  } else {
    rows = cols - 1;
  }
  double requiredHeight =
      rows * hierarchicalNodeWidth / hierarchicalNodeAspectRatio +
      padding.top +
      padding.bottom +
      (rows - 1) * nodeNodeSpacing;
  return (cols, rows, requiredWidth, requiredHeight);
}
