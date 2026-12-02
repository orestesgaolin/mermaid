/// Force-directed placement for mindmaps, modelled on cytoscape
/// `cose-bilkent` (layout-base `FDLayout` + cose-base `CoSELayout`), which
/// mermaid.js runs for mindmaps with `quality: 'proof'` and the library
/// defaults.
///
/// Upstream starts from random positions (`randomize: true`), so mermaid.js
/// itself does not produce the same picture twice. This port starts from the
/// deterministic radial tree instead and keeps the forces of the original:
///
/// * springs act on the distance between node borders (clipping points), not
///   centres, with ideal length 50 and elasticity 0.45;
/// * repulsion between non-overlapping nodes is `4500 / d²` on the border
///   distance `d` (each axis at least 5, `MIN_REPULSION_DIST`);
/// * overlapping nodes are pushed apart by their overlap amount
///   (`calcSeparationAmount`);
/// * gravity 0.25 pulls nodes that leave 3.8 × the estimated graph size back
///   to the centre;
/// * each move is limited to `coolingFactor × 100` and the cooling factor
///   falls over the iterations.
///
/// A final pass removes any overlap left, so labels never cover each other.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import '../../geometry.dart';

/// Node box for [coseLayout]: [center] is the start position and is updated
/// in place.
class CoseNode {
  CoseNode(this.size, this.center);

  final Size size;
  Point center;

  double get halfW => size.width / 2;
  double get halfH => size.height / 2;
}

const _idealEdgeLength = 50.0;
const _springConstant = 0.45;
const _repulsionConstant = 4500.0;
const _gravityConstant = 0.25;
const _gravityRangeFactor = 3.8;
const _minRepulsionDist = _idealEdgeLength / 10;
const _maxNodeDisplacement = 100.0;
const _maxIterations = 2500;
const _convergenceCheckPeriod = 10;
// FDLayout: converged when the total displacement per node falls below
// `DEFAULT_EDGE_LENGTH / 10 * 0.01`-ish; 0.5 px keeps proof-quality results
// without spending the full iteration budget on settled graphs.
const _convergedDisplacement = 0.5;
const _overlapMargin = 6.0;

/// Moves [nodes] to their settled positions. [edges] are index pairs into
/// [nodes]. Deterministic for the same input.
void coseLayout(List<CoseNode> nodes, List<(int, int)> edges) {
  final n = nodes.length;
  if (n < 2) return;
  // Plain arrays: the pair loop runs millions of times on large mindmaps.
  final x = Float64List(n), y = Float64List(n);
  final hw = Float64List(n), hh = Float64List(n);
  var area = 0.0;
  for (var i = 0; i < n; i++) {
    x[i] = nodes[i].center.x;
    y[i] = nodes[i].center.y;
    hw[i] = nodes[i].halfW;
    hh[i] = nodes[i].halfH;
    area += nodes[i].size.width * nodes[i].size.height;
  }
  final range = math.sqrt(area) * _gravityRangeFactor / 2;
  final fx = Float64List(n), fy = Float64List(n);
  final edgeA = Int32List.fromList([for (final e in edges) e.$1]);
  final edgeB = Int32List.fromList([for (final e in edges) e.$2]);

  // Border-to-border vector from i to j along the centre line, written to
  // (clipX, clipY) (layout-base IGeometry.getIntersection clipping points).
  var clipX = 0.0, clipY = 0.0;
  void clip(int i, int j) {
    final dx = x[j] - x[i];
    final dy = y[j] - y[i];
    final adx = dx.abs(), ady = dy.abs();
    if (adx == 0 && ady == 0) {
      clipX = 0;
      clipY = 0;
      return;
    }
    final ri = math.min(
      adx == 0 ? double.infinity : hw[i] / adx,
      ady == 0 ? double.infinity : hh[i] / ady,
    );
    final rj = math.min(
      adx == 0 ? double.infinity : hw[j] / adx,
      ady == 0 ? double.infinity : hh[j] / ady,
    );
    final t = 1 - ri - rj;
    clipX = dx * t;
    clipY = dy * t;
  }

  var cooling = 1.0;
  for (var iter = 0; iter < _maxIterations; iter++) {
    fx.fillRange(0, n, 0);
    fy.fillRange(0, n, 0);

    // Springs between borders.
    for (var e = 0; e < edgeA.length; e++) {
      final a = edgeA[e], b = edgeB[e];
      if ((x[a] - x[b]).abs() < hw[a] + hw[b] &&
          (y[a] - y[b]).abs() < hh[a] + hh[b]) {
        continue;
      }
      clip(a, b);
      final length = math.sqrt(clipX * clipX + clipY * clipY);
      if (length == 0) continue;
      final force = _springConstant * (length - _idealEdgeLength) / length;
      fx[a] += force * clipX;
      fy[a] += force * clipY;
      fx[b] -= force * clipX;
      fy[b] -= force * clipY;
    }

    // Repulsion (all pairs; mindmaps are small).
    for (var i = 0; i < n; i++) {
      for (var j = i + 1; j < n; j++) {
        final dx = x[j] - x[i];
        final dy = y[j] - y[i];
        final ox = hw[i] + hw[j] - dx.abs();
        final oy = hh[i] + hh[j] - dy.abs();
        if (ox > 0 && oy > 0) {
          // Overlap: push apart along the smaller overlap
          // (cose-base calcSeparationAmount).
          if (ox < oy) {
            final s = dx < 0 ? -ox : ox;
            fx[i] -= s;
            fx[j] += s;
          } else {
            final s = dy < 0 ? -oy : oy;
            fy[i] -= s;
            fy[j] += s;
          }
          continue;
        }
        clip(i, j);
        var cdx = clipX, cdy = clipY;
        if (cdx.abs() < _minRepulsionDist) {
          cdx = cdx < 0 ? -_minRepulsionDist : _minRepulsionDist;
        }
        if (cdy.abs() < _minRepulsionDist) {
          cdy = cdy < 0 ? -_minRepulsionDist : _minRepulsionDist;
        }
        final d2 = cdx * cdx + cdy * cdy;
        final force = _repulsionConstant / (d2 * math.sqrt(d2));
        fx[i] -= force * cdx;
        fy[i] -= force * cdy;
        fx[j] += force * cdx;
        fy[j] += force * cdy;
      }
    }

    // Gravity towards the centre of the graph for far-away nodes.
    var cx = 0.0, cy = 0.0;
    for (var i = 0; i < n; i++) {
      cx += x[i];
      cy += y[i];
    }
    cx /= n;
    cy /= n;
    for (var i = 0; i < n; i++) {
      final dx = x[i] - cx;
      final dy = y[i] - cy;
      if (dx.abs() > range || dy.abs() > range) {
        fx[i] -= _gravityConstant * dx;
        fy[i] -= _gravityConstant * dy;
      }
    }

    // Move, limited by the cooling factor.
    final limit = cooling * _maxNodeDisplacement;
    var total = 0.0;
    for (var i = 0; i < n; i++) {
      final dx = (cooling * fx[i]).clamp(-limit, limit);
      final dy = (cooling * fy[i]).clamp(-limit, limit);
      x[i] += dx;
      y[i] += dy;
      total += dx.abs() + dy.abs();
    }

    // FDLayout cooling: falls from 1 towards 0 over the iteration budget.
    cooling = math.max(
      0.02,
      1 - math.pow((iter + 1) / _maxIterations, 0.5).toDouble(),
    );
    if (iter % _convergenceCheckPeriod == 0 &&
        iter > 0 &&
        total / n < _convergedDisplacement) {
      break;
    }
  }

  for (var i = 0; i < n; i++) {
    nodes[i].center = Point(x[i], y[i]);
  }
  _removeOverlaps(nodes);
}

bool _overlaps(CoseNode a, CoseNode b, double margin) =>
    (a.center.x - b.center.x).abs() < a.halfW + b.halfW + margin &&
    (a.center.y - b.center.y).abs() < a.halfH + b.halfH + margin;

/// Pushes overlapping boxes apart along their smaller overlap until no two
/// boxes are closer than [_overlapMargin].
void _removeOverlaps(List<CoseNode> nodes) {
  for (var pass = 0; pass < 200; pass++) {
    var moved = false;
    for (var i = 0; i < nodes.length; i++) {
      for (var j = i + 1; j < nodes.length; j++) {
        final a = nodes[i], b = nodes[j];
        if (!_overlaps(a, b, _overlapMargin)) continue;
        moved = true;
        final dx = b.center.x - a.center.x;
        final dy = b.center.y - a.center.y;
        final ox = a.halfW + b.halfW + _overlapMargin - dx.abs();
        final oy = a.halfH + b.halfH + _overlapMargin - dy.abs();
        if (ox < oy) {
          final s = (dx < 0 ? -1 : 1) * ox / 2;
          a.center = Point(a.center.x - s, a.center.y);
          b.center = Point(b.center.x + s, b.center.y);
        } else {
          final s = (dy < 0 ? -1 : 1) * oy / 2;
          a.center = Point(a.center.x, a.center.y - s);
          b.center = Point(b.center.x, b.center.y + s);
        }
      }
    }
    if (!moved) return;
  }
}
