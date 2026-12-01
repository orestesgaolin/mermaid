/// Faithful port of three ELK layered intermediate processors:
///   • `LongEdgeSplitter`  — splits edges that span >1 layer into dummy chains
///   • `LongEdgeJoiner`    — merges dummy chains back and collects bend points
///   • `ReversedEdgeRestorer` — re-reverses edges that cycle-breaking flipped
///
/// Java originals live in
///   `org.eclipse.elk.alg.layered.intermediate/LongEdgeSplitter.java`
///   `org.eclipse.elk.alg.layered.intermediate/LongEdgeJoiner.java`
///   `org.eclipse.elk.alg.layered.intermediate/ReversedEdgeRestorer.java`
library;

import '../api/graph.dart' show ElkEdgeLabelPlacement;
import 'cycle_edge_reversal.dart';
import 'intermediate_ports.dart' show PortConstraints, portConstraints;
import 'intermediate_labels.dart' show labelEdgeThickness, labelPlacement;
import 'intermediate_sizing.dart' show longEdgeHasLabelDummies;
import 'lgraph.dart';
import 'phase.dart';
import 'property.dart';

part 'generated/long_edges.dart';

// ---------------------------------------------------------------------------
// Shared Property constants (splitter writes, joiner reads)
// Mirrors InternalProperties.LONG_EDGE_SOURCE / LONG_EDGE_TARGET.
// ---------------------------------------------------------------------------

/// The original source port of the long-edge chain.
const longEdgeSource = Property<LPort?>('longEdgeSource');

/// The original target port of the long-edge chain.
const longEdgeTarget = Property<LPort?>('longEdgeTarget');

/// Orthogonal hyperedge junctions attached to an edge, matching ELK's
/// output-only `CoreOptions.JUNCTION_POINTS` property.
const junctionPoints = Property<KVectorChain?>('junctionPoints');

KVectorChain _readJunctionPoints(LEdge edge) {
  final existing = edge.getProperty(junctionPoints);
  if (existing != null) return existing;
  final points = KVectorChain();
  edge.setProperty(junctionPoints, points);
  return points;
}

const unnecessaryBendpoints = Property<bool>('unnecessaryBendpoints', false);
const longEdgeOrigin = Property<LEdge?>('longEdgeOrigin');
const endLabelEdge = Property<LEdge?>('endLabelEdge');

// ---------------------------------------------------------------------------

/// Restores the direction of every edge that cycle-breaking reversed (i.e.
/// [LEdge.reversed] == true), also reversing their accumulated bend points.
///
/// Port of `ReversedEdgeRestorer.java`. Runs after phase 5.
class ReversedEdgeRestorer implements ILayoutProcessor {
  ReversedEdgeRestorer({this.useElkReversal = false});

  final bool useElkReversal;

  @override
  void process(LGraph graph) {
    for (final layer in graph.layers) {
      for (final node in layer.nodes) {
        // Iterate over a snapshot to avoid concurrent-modification issues.
        for (final port in node.ports.toList()) {
          for (final edge in port.outgoingEdges.toList()) {
            if (edge.reversed) {
              if (useElkReversal) {
                reverseCycleEdge(graph, edge, adaptPorts: false);
              } else {
                edge.reverse();
                _reverseBendPoints(edge);
                _reverseJunctionPoints(edge);
              }
            }
          }
        }
      }
    }
  }

  void _reverseBendPoints(LEdge edge) {
    final pts = edge.bendPoints.points;
    for (var lo = 0, hi = pts.length - 1; lo < hi; lo++, hi--) {
      final tmp = pts[lo];
      pts[lo] = pts[hi];
      pts[hi] = tmp;
    }
  }

  void _reverseJunctionPoints(LEdge edge) {
    final points = edge.getProperty(junctionPoints)?.points;
    if (points == null) return;
    for (var lo = 0, hi = points.length - 1; lo < hi; lo++, hi--) {
      final tmp = points[lo];
      points[lo] = points[hi];
      points[hi] = tmp;
    }
  }
}
