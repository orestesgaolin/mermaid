// Generated from Eclipse ELK 0.12.2 by force_disco/generate.py.
// Copyright (c) Kiel University and others.
// SPDX-License-Identifier: EPL-2.0 OR GPL-3.0-or-later

part of 'force_stress.dart';

double _eadesAttractive(double d, double s) {
  if (d > 0) {
    return math.log(d / s);
  } else {
    return -100;
  }
}

double _eadesRepulsive(double d, double r) {
  if (d > 0) {
    return r / (d * d);
  } else {
    return r * 100;
  }
}

double _frAttractive(double d, double k) {
  return d * d / k;
}

double _frRepulsive(double d, double k) {
  if (d > 0) {
    return k * k / d;
  } else {
    return k * k * 100;
  }
}

bool _stressDone(
  int count,
  double prevStress,
  double curStress,
  double epsilon,
  int iterationLimit,
) {
  return prevStress == 0 ||
      (((prevStress - curStress) / prevStress) < epsilon) ||
      (count >= iterationLimit);
}

(double, double) _stressPosition(
  _Particle u,
  List<_Particle> nodes,
  List<List<double>> apsp,
  String dim,
) {
  double weightSum = 0;
  double xDisp = 0;
  double yDisp = 0;

  assert(nodes.length > 1);

  for (final v in nodes) {
    if (u == v) {
      continue;
    }

    double wij =
        1 /
        (apsp[u.localIndex][v.localIndex] * apsp[u.localIndex][v.localIndex]);
    weightSum += wij;

    double eucDist = math.sqrt(
      (u.x - v.x) * (u.x - v.x) + (u.y - v.y) * (u.y - v.y),
    );

    if (eucDist > 0 && dim != 'Y') {
      xDisp +=
          wij *
          (v.x + apsp[u.localIndex][v.localIndex] * (u.x - v.x) / eucDist);
    }

    if (eucDist > 0 && dim != 'X') {
      yDisp +=
          wij *
          (v.y + apsp[u.localIndex][v.localIndex] * (u.y - v.y) / eucDist);
    }
  }

  switch (dim) {
    case 'X':
      return (xDisp / weightSum, u.y);
    case 'Y':
      return (u.x, yDisp / weightSum);
    default:
      return (xDisp / weightSum, yDisp / weightSum);
  }
}
