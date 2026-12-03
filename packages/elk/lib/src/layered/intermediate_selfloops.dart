/// Self-loop preprocessing, port restoration, routing, and postprocessing.
library;

import 'dart:collection';
import 'dart:math' as math;
import 'attached_labels.dart' show labelTranspose;
import 'intermediate_labels.dart' show edgeLabelSpacing, labelStackSpacing;
import 'intermediate_ports.dart' show PortConstraints, portDummy;
import 'port_distribution.dart' show northSouthOriginPort;
import 'p5_orthogonal_routing.dart'
    show LoopRoutingSegment, breakLoopRoutingCycles, splineBezierControls;
import 'lgraph.dart';
import 'phase.dart';
import 'property.dart';
part 'generated/self_loops.dart';
part 'polyline_self_loop_router.dart';
part 'spline_self_loop_router.dart';

const selfLoopHolder = Property<SelfLoopHolder?>('selfLoopHolder');
const selfLoopNodeSpacing = Property<double>('selfLoopNodeSpacing', 10.0);
const selfLoopEdgeSpacing = Property<double>('selfLoopEdgeSpacing', 10.0);
const loopPortConstraints = Property<PortConstraints>(
  'loop.originalPortConstraints',
  PortConstraints.undefined,
);
const loopOrdering = Property<SelfLoopOrderingStrategy>(
  'loop.ordering',
  SelfLoopOrderingStrategy.stacked,
);
const loopDistribution = Property<SelfLoopDistributionStrategy>(
  'loop.distribution',
  SelfLoopDistributionStrategy.north,
);
const loopInlineLabel = Property<bool>('loop.inlineLabel', false);

enum SelfLoopType {
  oneSide,
  twoSidesCorner,
  twoSidesOpposing,
  threeSides,
  fourSides,
}

enum SelfLoopOrderingStrategy { stacked, reverseStacked, sequenced }

enum SelfLoopDistributionStrategy { north, northSouth, equally }

enum PortSideArea { start, middle, end }

enum AddMode { prepend, append }

enum Alignment { center, left, right, top }

enum EdgeRoutingDirection { clockwise, counterClockwise }

extension _Side on PortSide {
  PortSide get clockwise => PortSide.values[index % 4 + 1];
  PortSide get counterClockwise => PortSide.values[(index + 2) % 4 + 1];
  PortSide get opposite => clockwise.clockwise;
}

extension _CopyMargins on LInsets {
  void set(LInsets other) {
    top = other.top;
    right = other.right;
    bottom = other.bottom;
    left = other.left;
  }
}

int _compare(int a, int b) => a.compareTo(b);
double _spacing(LNode n, Property<double> key) =>
    n.hasProperty(key) ? n.getProperty(key) : n.graph.getProperty(key);

class SelfLoopPort {
  SelfLoopPort(this.port)
    : hadOnlySelfLoops = port.connectedEdges.every((edge) => edge.isSelfLoop);
  final LPort port;
  final bool hadOnlySelfLoops;
  bool hidden = false;
  final incoming = <SelfLoopEdge>[], outgoing = <SelfLoopEdge>[];
  int get netFlow => incoming.length - outgoing.length;
}

class SelfLoopEdge {
  SelfLoopEdge(this.edge, this.source, this.target) {
    source.outgoing.add(this);
    target.incoming.add(this);
  }
  final LEdge edge;
  final SelfLoopPort source, target;
  late SelfHyperLoop loop;
  bool get isInline =>
      edge.labels.any((label) => label.getProperty(loopInlineLabel));
  PortSide get labelSide => loop.labels!.side;
}

// Java List.sort preserves input order among elements with equal keys.
extension _StableSort<T> on List<T> {
  void stableSort(int Function(T, T) compare) {
    final ordered = indexed.toList()
      ..sort((a, b) {
        final c = compare(a.$2, b.$2);
        return c == 0 ? a.$1.compareTo(b.$1) : c;
      });
    for (var i = 0; i < length; i++) {
      this[i] = ordered[i].$2;
    }
  }
}
