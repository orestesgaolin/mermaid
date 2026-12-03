// Generated from Eclipse ELK 0.12.2 by force_disco/generate.py.
// Copyright (c) Kiel University and others.
// SPDX-License-Identifier: EPL-2.0 OR GPL-3.0-or-later

part of 'disco.dart';

_Cell _successor(int x, int y) {
  if (x >= 0) {
    if (x == y) {
      return (-x - 1, -x - 1);
    }
    if (x == -y) {
      return (-x, y + 1);
    }
  }
  if (x.abs() > y.abs()) {
    if (x < 0) {
      return (-x, y);
    }
    return (-x, y + 1);
  }
  return (x + 1, y);
}

double _computeCellSize(double sumTerm, double prodTerm, int numOfComps) {
  const double four = 4.0;
  double numerator =
      math.sqrt(
        four * 100.0 * numOfComps * prodTerm -
            four * prodTerm +
            sumTerm * sumTerm,
      ) +
      sumTerm;
  double denominator = 2 * (100.0 * numOfComps - 1.0);

  if (denominator == 0.0) {
    return numerator;
  }
  return numerator / denominator;
}
