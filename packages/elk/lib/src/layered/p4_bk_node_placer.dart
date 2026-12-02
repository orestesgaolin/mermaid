/// Brandes–Köpf cross-axis placement generated from ELK 0.12.2.
library;

import 'dart:collection';
import 'dart:math' as math;

import 'attached_labels.dart' show nodeLabelSpacing, portLabelSpacing;
import 'intermediate_sizing.dart' show spacingPortPort;
import 'lgraph.dart';
import 'phase.dart';
import 'property.dart';

part 'generated/bk_node_placer.dart';

const bkPriorityStraightness = Property<int>('bk.priority.straightness', 0);
const bkFavorStraightEdges = Property<bool>('bk.favorStraightEdges', true);
const bkPortPortSpacing = spacingPortPort;
const bkLabelNodeSpacing = nodeLabelSpacing;
const bkLabelPortSpacing = portLabelSpacing;

/// Spacing between two adjacent regular nodes inside a layer (y-axis).
/// Mirrors ELK's `LayeredOptions.SPACING_NODE_NODE` default of 20.
const bkNodeNodeSpacing = Property<double>('bk.spacing.nodeNode', 20.0);

/// Spacing between a regular node and a dummy node inside a layer.
/// Mirrors ELK's dummy-spacing which is usually half of node-node.
const bkNodeEdgeSpacing = Property<double>('bk.spacing.nodeEdge', 10.0);

/// Spacing between a dummy and a dummy node inside a layer.
const bkEdgeEdgeSpacing = Property<double>('bk.spacing.edgeEdge', 10.0);

/// Spacing between layers (x-axis — along the flow direction).
/// Mirrors ELK's `LayeredOptions.SPACING_NODE_NODE_BETWEEN_LAYERS` default of 20.
const bkLayerSpacing = Property<double>('bk.spacing.layer', 20.0);

/// With orthogonal routing, NONE picks the smallest feasible layout.
const bkFixedAlignment = Property<BkFixedAlignment>(
  'bk.fixedAlignment',
  BkFixedAlignment.none,
);
const bkImproveStraightness = Property<bool>('bk.improveStraightness', false);

/// Fixed orientations, explicit balancing, or automatic alignment selection.
enum BkFixedAlignment { none, leftDown, leftUp, rightDown, rightUp, balanced }

/// Assigns the cross-axis position of each node in the ordered layers.
class BKNodePlacer implements ILayoutProcessor {
  @override
  void process(LGraph graph) => _BKPlacement().process(graph);
}

/// ELK's node-type spacing, including individual node overrides.
double placementVerticalSpacing(LNode a, LNode b) => _verticalSpacing(a, b);
