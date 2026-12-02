import 'dart:math' as math;
import 'dart:typed_data';

import 'java_random.dart';
import 'lgraph.dart';
import 'property.dart';

part 'barycenter_calculation.g.dart';

/// Per-node values shared by the barycenter calculation and the layer sorter.
class BarycenterState {
  BarycenterState(this.node);
  final LNode node;
  double summedWeight = 0;
  int degree = 0;
  double? barycenter;
  bool visited = false;
  int priorIndex = 0;
}

/// Adapter for the generated ELK methods operating on one free layer.
/// Node IDs index the same state array used by sorting and constraint resolution.
class BarycenterCalculation {
  BarycenterCalculation(
    this.states,
    this.portRanks,
    this.random,
    this.associates,
  );

  final List<BarycenterState> states;
  final List<double> portRanks;
  final JavaRandom random;
  final Property<List<LNode>?> associates;

  BarycenterState _stateOf(LNode node) => states[node.id];

  // ELK stores port ranks and computes its random perturbation in binary32.
  static final _scratch = Float32List(1);
  double _float32(double value) {
    _scratch[0] = value;
    return _scratch[0];
  }
}
