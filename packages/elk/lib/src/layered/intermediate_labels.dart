/// The intermediate phases that reserve, choose and restore edge label positions.
library;

import 'dart:collection';
import 'dart:math' as math;
import '../api/graph.dart';
import '../api/options.dart';
import 'intermediate_edges.dart';
import 'intermediate_ports.dart'
    show PortConstraints, portConstraints, portDummy;
import 'intermediate_sizing.dart' show longEdgeBeforeLabelDummy;
import 'intermediate_selfloops.dart' show loopInlineLabel;
import 'p5_orthogonal_routing.dart' show nodeNodeBetweenLayersSpacing;
import 'port_distribution.dart' show northSouthOriginPort;
import 'lgraph.dart';
import 'phase.dart';
import 'property.dart';
part 'generated/edge_labels.dart';

// The generated part and the Java-comparison workers use the ELK names.
typedef CenterEdgeLabelPlacementStrategy = ElkCenterEdgeLabelPlacement;
typedef EdgeLabelSideSelection = ElkEdgeLabelSideSelection;

/// Engine helpers on the public center-label enum (ELK's
/// `CenterEdgeLabelPlacementStrategy.usesLabelSizeInformation`).
extension CenterEdgeLabelPlacementInternals on ElkCenterEdgeLabelPlacement {
  bool usesLabelSizeInformation() =>
      this == ElkCenterEdgeLabelPlacement.widestLayer ||
      this == ElkCenterEdgeLabelPlacement.centerLayer ||
      this == ElkCenterEdgeLabelPlacement.spaceEfficientLayer;
}

/// Engine helpers on the public label side enum.
extension EdgeLabelSideSelectionInternals on ElkEdgeLabelSideSelection {
  /// The selection with UP and DOWN swapped, for transposed layouts.
  ElkEdgeLabelSideSelection get transposed =>
      ElkEdgeLabelSideSelection.values[index ^ 1];
}

const representedLabels = Property<List<LLabel>?>(
  'labelDummy.representedLabels',
);
const _representedLabels = representedLabels;
const labelDummyOriginEdge = Property<LEdge?>('labelDummy.originEdge');
const labelPlacement = Property<ElkEdgeLabelPlacement>(
  'label.placement',
  ElkEdgeLabelPlacement.center,
);
const labelEdgeThickness = Property<double>('label.edgeThickness', 1);
const labelStackSpacing = Property<double>('label.stackSpacing', 0);
const edgeLabelSpacing = Property<double>('label.edgeSpacing', 2);
const labelLayoutDirection = Property<ElkDirection>(
  'label.direction',
  ElkDirection.right,
);
const labelEdgeNodeBetween = Property<double>('p5.spacing.edgeNode', 10);
const labelNodeNodeBetween = nodeNodeBetweenLayersSpacing;
const labelAlignment = Property<int>('p5.alignment', 0);
const includeLabel = Property<bool>('label.include', false);
const centerLabelStrategy = Property<CenterEdgeLabelPlacementStrategy>(
  'label.centerStrategy',
  CenterEdgeLabelPlacementStrategy.medianLayer,
);
const labelSideSelection = Property<EdgeLabelSideSelection>(
  'label.sideSelection',
  EdgeLabelSideSelection.smartDown,
);
const selectedLabelSide = Property<LabelSide>(
  'label.selectedSide',
  LabelSide.unknown,
);

enum LabelSide {
  unknown,
  above,
  below,
  inline;

  LabelSide get opposite => switch (this) {
    above => below,
    below => above,
    _ => this,
  };
}

extension on ElkDirection {
  bool get vertical => this == ElkDirection.down || this == ElkDirection.up;
}

extension on LNode {
  bool get isInlineEdgeLabel =>
      type == NodeType.label &&
      getProperty(
        representedLabels,
      )!.every((l) => l.getProperty(loopInlineLabel));
}

double _floor(double value) => value.floorToDouble();
double _ceil(double value) => value.ceilToDouble();
int _compare(double a, double b) => a.compareTo(b);
void _stableSort<T>(List<T> items, int Function(T, T) compare) {
  final indexed = items.indexed.toList()
    ..sort((a, b) {
      final c = compare(a.$2, b.$2);
      return c == 0 ? a.$1.compareTo(b.$1) : c;
    });
  for (var i = 0; i < items.length; i++) {
    items[i] = indexed[i].$2;
  }
}

void _moveTo(LNode n, int index, Layer layer) {
  n.layer!.nodes.remove(n);
  n.layer = layer;
  layer.nodes.insert(index, n);
}

double _maxNormalWidth(Layer l) =>
    l.owner.getProperty(labelLayoutDirection).vertical
    ? 0
    : l.nodes
          .where((n) => n.type == NodeType.normal)
          .fold(0.0, (w, n) => math.max(w, n.size.x));

/// Collect labels at this edge endpoint and its north/south dummy proxy.
List<LLabel>? gatherEndLabels(LPort port) =>
    EndLabelPreprocessor.gatherLabels(port);

const maxEndLabelThickness = Property<double>('label.maxIncidentThickness', -1);

const endLabelCells = Property<Map<LPort, LabelCell>?>('label.endCells');
