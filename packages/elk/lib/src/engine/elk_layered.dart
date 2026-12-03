/// The public layered-layout entry point: a thin wrapper over the ELK layered
/// port in `../layered/`.
library;

import '../api/graph.dart';
import '../api/result.dart';
import '../layered/elk_layered_engine.dart' as layered;

/// Lays out [ElkGraph]s using the ELK layered algorithm.
class ElkLayered {
  const ElkLayered();

  /// Computes positions for [graph].
  ElkResult layout(ElkGraph graph) => layered.layeredLayout(graph);
}
