import 'dart:math' as math;

import '../api/graph.dart';
import 'intermediate_labels.dart';
import 'direction_congruency.dart';
import 'lgraph.dart';
import 'property.dart';

const freeNodeLabelPosition = Property<(double, double)?>(
  'freeNodeLabelPosition',
);
const nodeLabelPlacement = Property<ElkNodeLabelPlacement>(
  'label.nodePlacement',
  ElkNodeLabelPlacement.topLeft,
);
const labelTranspose = Property<bool>('label.transpose', false);
const labelMirror = Property<bool>('label.mirror', false);
const nodeLabelSpacing = Property<double>('label.nodeSpacing', 5);

const portLabelSpacing = Property<double>('label.portSpacing', 1);

/// Position port labels outside their owning border before margins and BK
/// placement. Coordinates remain port-relative throughout the pipeline.
void placePortLabels(LNode node) {
  final transpose = node.graph.getProperty(labelTranspose);
  final mirror = node.graph.getProperty(labelMirror);
  final width = transpose ? node.size.y : node.size.x;
  final height = transpose ? node.size.x : node.size.y;
  final total =
      node.labels.fold(0.0, (v, l) => v + (transpose ? l.size.x : l.size.y)) +
      math.max(0, node.labels.length - 1) *
          node.graph.getProperty(labelStackSpacing);
  final placement = node.getProperty(nodeLabelPlacement);
  final nodeGap = node.graph.getProperty(nodeLabelSpacing);
  var labelY = switch (placement) {
    ElkNodeLabelPlacement.outsideTopLeft => -nodeGap - total,
    ElkNodeLabelPlacement.topLeft => 0.0,
    ElkNodeLabelPlacement.topCenter => nodeGap,
    ElkNodeLabelPlacement.center => (height - total) / 2,
    ElkNodeLabelPlacement.bottomCenter => height - total - nodeGap,
  };
  for (final label in node.labels) {
    final w = transpose ? label.size.y : label.size.x;
    final h = transpose ? label.size.x : label.size.y;
    var x =
        (placement == ElkNodeLabelPlacement.topLeft ||
            placement == ElkNodeLabelPlacement.outsideTopLeft)
        ? 0.0
        : (width - w) / 2;
    var y = labelY;
    if (label.getProperty(freeNodeLabelPosition) case final position?) {
      x = position.$1;
      y = position.$2;
    }
    if (mirror) {
      if (transpose) {
        y = height - y - h;
      } else {
        x = width - x - w;
      }
    }
    label.position.x = transpose ? y : x;
    label.position.y = transpose ? x : y;
    if (node.graph.getProperty(mirrorCrossAxis)) {
      label.position.y = node.size.y - label.size.y - label.position.y;
    }
    labelY += h + node.graph.getProperty(labelStackSpacing);
  }
  final gap = node.graph.getProperty(portLabelSpacing);
  final stackGap = node.graph.getProperty(labelStackSpacing);
  final horizontalLabels = <PortSide, List<(LPort, double, double, double)>>{};
  for (final port in node.ports) {
    final pw = transpose ? port.size.y : port.size.x;
    final ph = transpose ? port.size.x : port.size.y;
    final height =
        port.labels.fold(0.0, (v, l) => v + (transpose ? l.size.x : l.size.y)) +
        math.max(0, port.labels.length - 1) * stackGap;
    final outputSide = transpose
        ? switch (port.side) {
            PortSide.east => PortSide.south,
            PortSide.west => PortSide.north,
            PortSide.north => PortSide.west,
            PortSide.south => PortSide.east,
            _ => PortSide.undefined,
          }
        : port.side;
    final siblings = node.ports.where((p) => p.side == port.side).toList();
    // NodeContext iterates west/south in reverse clockwise order. With two
    // ports the first label is placed on its other side by upstream ELK.
    final ordered = switch (port.side) {
      PortSide.west || PortSide.south => siblings.reversed,
      _ => siblings,
    };
    final firstLabel = ordered.where((p) => p.labels.isNotEmpty).firstOrNull;
    final firstOfTwo = siblings.length == 2 && firstLabel == port;
    if (outputSide == PortSide.north || outputSide == PortSide.south) {
      final left = transpose ? port.position.y : port.position.x;
      final outputX = left;
      final labelWidth = port.labels.fold(
        0.0,
        (maxWidth, l) => math.max(maxWidth, transpose ? l.size.y : l.size.x),
      );
      (horizontalLabels[outputSide] ??= []).add((
        port,
        outputX + pw + gap,
        labelWidth,
        height,
      ));
    }
    var cursor = 0.0;
    for (final label in port.labels) {
      final w = transpose ? label.size.y : label.size.x;
      final h = transpose ? label.size.x : label.size.y;
      final horizontalSide =
          outputSide == PortSide.north || outputSide == PortSide.south;
      var x = (outputSide == PortSide.west || (horizontalSide && firstOfTwo))
          ? -gap - w
          : pw + gap;
      var y =
          ((outputSide == PortSide.north || (!horizontalSide && firstOfTwo))
              ? -gap - height
              : ph + gap) +
          cursor;
      label.position.x = transpose ? y : x;
      label.position.y = transpose ? x : y;
      cursor += h + stackGap;
    }
  }
  // Java's constrained outside placement stacks overlapping labels on north
  // and south borders when more than two ports share a side.
  for (final entry in horizontalLabels.entries) {
    if (entry.value.length <= 2) continue;
    final ordered = entry.value.where((v) => v.$1.labels.isNotEmpty).toList()
      ..sort((a, b) => a.$2.compareTo(b.$2));
    final placed = <(double, double, double)>[];
    for (final item in ordered) {
      final (port, x, w, h) = item;
      final overlaps = placed.where((v) => v.$1 >= x).toList()
        ..sort((a, b) => a.$2.compareTo(b.$2));
      var y = 0.0;
      for (final (_, top, bottom) in overlaps) {
        if (y < bottom + gap && y + h + gap > top) y = bottom + gap;
      }
      placed.add((x + w, y, y + h));
      final delta = entry.key == PortSide.north ? -y : y;
      for (final label in port.labels) {
        if (transpose) {
          label.position.x += delta;
        } else {
          label.position.y += delta;
        }
      }
    }
  }
}
