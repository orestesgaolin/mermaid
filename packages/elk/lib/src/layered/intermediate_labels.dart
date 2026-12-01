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
import 'port_distribution.dart' show northSouthOriginPort;
import 'lgraph.dart';
import 'phase.dart';
import 'property.dart';
part 'generated/edge_labels.dart';

const representedLabels = Property<List<LLabel>?>(
  'labelDummy.representedLabels',
);
const _representedLabels = representedLabels;
const labelDummyOriginEdge = Property<LEdge?>('labelDummy.originEdge');
const labelPlacement = Property<ElkEdgeLabelPlacement>(
  'label.placement',
  ElkEdgeLabelPlacement.center,
);
const labelSide = Property<ElkLabelSide>('label.side', ElkLabelSide.above);
const labelEdgeThickness = Property<double>('label.edgeThickness', 1);
const labelStackSpacing = Property<double>('label.stackSpacing', 0);
const edgeLabelSpacing = Property<double>('label.edgeSpacing', 2);
const labelLayoutDirection = Property<ElkDirection>(
  'label.direction',
  ElkDirection.right,
);
const labelEdgeNodeBetween = Property<double>('p5.spacing.edgeNode', 10);
const labelNodeNodeBetween = Property<double>('bk.spacing.layer', 20);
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
List<LLabel>? gatherEndLabels(LPort port) {
  final labels = <LLabel>[];
  var thickness = -1.0;
  void addPort(LPort p) {
    for (final edge in p.connectedEdges) {
      thickness = math.max(thickness, edge.getProperty(labelEdgeThickness));
      final placement = edge.source == p
          ? ElkEdgeLabelPlacement.tail
          : ElkEdgeLabelPlacement.head;
      for (final l in edge.labels.where(
        (l) => l.getProperty(labelPlacement) == placement,
      )) {
        if (!l.hasProperty(endLabelEdge)) l.setProperty(endLabelEdge, edge);
        labels.add(l);
      }
    }
  }

  addPort(port);
  final dummy = port.getProperty(portDummy);
  if (dummy != null) {
    for (final dp in dummy.ports.where(
      (p) => p.getProperty(northSouthOriginPort) == port,
    )) {
      addPort(dp);
    }
  }
  if (labels.isNotEmpty) port.setProperty(maxEndLabelThickness, thickness);
  return thickness < 0 ? null : labels;
}

const maxEndLabelThickness = Property<double>('label.maxIncidentThickness', -1);
