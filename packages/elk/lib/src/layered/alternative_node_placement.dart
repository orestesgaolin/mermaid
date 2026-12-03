import 'dart:collection';
import 'dart:math' as math;

import 'interactive_crossing_minimizer.dart' show originalDummyPosition;

import '../api/graph.dart' show ElkNodeLabelPlacement;
import '../api/options.dart' show ElkNodePlacement;
import 'attached_labels.dart' show nodeLabelPlacement;
import 'generated/network_simplex.dart';
import 'generated/network_simplex_layerer.dart' show layerThoroughness;
import 'intermediate_ports.dart'
    show PortConstraints, portConstraints, portDummy;
import 'lgraph.dart';
import 'intermediate_sizing.dart'
    show
        spacingPortsSurroundingTop,
        spacingPortsSurroundingBottom,
        nodeSizeFixed,
        InnermostNodeMarginCalculator,
        LabelAndNodeSizeProcessor;
import 'p4_bk_node_placer.dart';
import 'phase.dart';
import 'property.dart';

part 'generated/other_node_placers.dart';

const nodePlacementStrategy = Property<ElkNodePlacement>(
  'elk.nodePlacement.strategy',
  ElkNodePlacement.brandesKoepf,
);
const placementDampening = Property<double>(
  'linearSegments.deflectionDampening',
  0.3,
);

class NodePlacementRepeater implements ILayoutProcessor {
  NodePlacementRepeater(this.strategy);
  final ElkNodePlacement strategy;

  @override
  void process(LGraph graph) {
    graph.setProperty(placementFlexibility, NodeFlexibility.none);
    for (final layer in graph.layers) {
      for (final node in layer.nodes) {
        node.setProperty(placementFlexibility, NodeFlexibility.none);
        node.setProperty(nodeSizeFixed, true);
        node.position.y = 0;
      }
    }
    LabelAndNodeSizeProcessor().process(graph);
    InnermostNodeMarginCalculator().process(graph);
    layoutNodePlacement(graph, strategy).process(graph);
  }
}

ILayoutProcessor layoutNodePlacement(
  LGraph graph, [
  ElkNodePlacement? strategy,
]) => switch (strategy ??
    graph.getProperty<ElkNodePlacement>(nodePlacementStrategy)) {
  ElkNodePlacement.interactive => InteractiveNodePlacer(),
  ElkNodePlacement.simple => SimpleNodePlacer(),
  ElkNodePlacement.linearSegments => LinearSegmentsNodePlacer(),
  ElkNodePlacement.networkSimplex => NetworkSimplexPlacer(),
  ElkNodePlacement.brandesKoepf => BKNodePlacer(),
};

/// ELK InteractiveNodePlacer preserves each normal node's input coordinate
/// until it would overlap a preceding node in its layer.
class InteractiveNodePlacer implements ILayoutProcessor {
  @override
  void process(LGraph graph) {
    for (final layer in graph.layers) {
      double bottom = double.negativeInfinity;
      var previous = LNode(graph);
      for (final node in layer.nodes) {
        final spacing = placementVerticalSpacing(node, previous);
        if (node.type != NodeType.normal) {
          final original = node.getProperty(originalDummyPosition);
          if (original == null) {
            bottom = math.max(bottom, 0);
            node.position.y = bottom + spacing;
          } else {
            node.position.y = original;
          }
        }
        node.position.y = math.max(
          node.position.y,
          bottom + spacing + node.margin.top,
        );
        bottom = node.position.y + node.size.y + node.margin.bottom;
        previous = node;
      }
    }
  }
}

const _eastWest = {PortSide.west, PortSide.east};

enum NodeFlexibility {
  none,
  portPosition,
  sizeWherePermitted,
  size;

  bool get flexibleSize => this == size;
  bool get flexiblePorts => this != none;
}

extension _FlexSize on NodeFlexibility {
  bool get sizeWherePermitted =>
      this == NodeFlexibility.sizeWherePermitted || flexibleSize;
}

const placementFlexibility = Property<NodeFlexibility>(
  'networkSimplex.nodeFlexibility',
  NodeFlexibility.none,
);
NodeFlexibility _flexibility(LNode node) =>
    node.hasProperty(placementFlexibility)
    ? node.getProperty(placementFlexibility)
    : node.graph.getProperty(placementFlexibility);
double _portSpacing(LNode n) => n.hasProperty(bkPortPortSpacing)
    ? n.getProperty(bkPortPortSpacing)
    : n.graph.getProperty(bkPortPortSpacing);
LInsets? _nodeSurrounding(LNode n) =>
    n.hasProperty(spacingPortsSurroundingTop) ||
        n.hasProperty(spacingPortsSurroundingBottom)
    ? LInsets(
        n.getProperty(spacingPortsSurroundingTop),
        0,
        n.getProperty(spacingPortsSurroundingBottom),
      )
    : null;
const placementIndividualSurrounding = Property<LInsets?>(
  'networkSimplex.individualSurrounding',
);
LInsets? _surrounding(LNode n) =>
    n.getProperty(placementIndividualSurrounding) ??
    LInsets(
      n.graph.getProperty(spacingPortsSurroundingTop),
      0,
      n.graph.getProperty(spacingPortsSurroundingBottom),
    );
