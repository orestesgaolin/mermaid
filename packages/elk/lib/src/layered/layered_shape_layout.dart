// Adapt the ordered layered ports to ELK's node micro-layout in output space.
import '../api/graph.dart';
import '../api/options.dart';
import '../engine/node_micro_layout.dart' show layoutNodeShapes;
import '../engine/sized_leaf.dart';
import 'attached_labels.dart'
    show freeNodeLabelPosition, labelMirror, labelTranspose;
import 'lgraph.dart';
import 'direction_congruency.dart';
import 'property.dart';

ElkPortSide? inferredPortSide(
  ElkPort port,
  ElkNode node,
  ElkDirection direction,
) {
  if (node.width <= 0 && node.height <= 0) return null;
  final horizontal =
      direction == ElkDirection.left || direction == ElkDirection.right;
  if (horizontal) {
    if (port.x < 0) return ElkPortSide.west;
    if (port.x + port.width > node.width) return ElkPortSide.east;
  } else {
    if (port.y < 0) return ElkPortSide.north;
    if (port.y + port.height > node.height) return ElkPortSide.south;
  }
  final x = (port.x + port.width / 2) / node.width,
      y = (port.y + port.height / 2) / node.height;
  if (x + y <= 1 && x <= y) return ElkPortSide.west;
  if (x + y >= 1 && x >= y) return ElkPortSide.east;
  return y < 0.5 ? ElkPortSide.north : ElkPortSide.south;
}

double _borderOffset(ElkPort? p, ElkPortSide side, ElkNode node) {
  if (p == null) return 0;
  if (p.explicitBorderOffset case final offset?) return offset;
  if (p.side != null ||
      (p.x == 0 && p.y == 0) ||
      node.portConstraints == null ||
      node.portConstraints == ElkPortConstraints.free) {
    return 0;
  }
  return switch (side) {
    ElkPortSide.west => -p.x - p.width,
    ElkPortSide.east => p.x - node.width,
    ElkPortSide.north => -p.y - p.height,
    ElkPortSide.south => p.y - node.height,
  };
}

const shapeInput = Property<ElkNode?>('shapeInput');
const shapeOptions = Property<ElkLayoutOptions?>('shapeOptions');

bool needsShapeLayout(ElkNode n) {
  if (n.isCompound) return false;
  final options = n.layoutOptions?.rawOptions.keys ?? const <String>[];
  return options.any(
        (key) =>
            key.endsWith('spacing.individual') ||
            key.contains('portAlignment.') ||
            key.contains('portLabels.') ||
            key.contains('nodeSize.') ||
            key.contains('nodeLabels.placement'),
      ) ||
      n.ports.any(
        (p) =>
            p.borderOffset != 0 ||
            (p.side == null &&
                n.portConstraints != null &&
                n.portConstraints != ElkPortConstraints.free),
      ) ||
      n.labels.any((l) => l.nodeLabelPlacement != null) ||
      n.portConstraints == ElkPortConstraints.fixedPos ||
      n.portConstraints == ElkPortConstraints.fixedRatio;
}

void layoutLayeredShapes(LNode node, ElkNode input, ElkLayoutOptions options) {
  final transpose = node.graph.getProperty(labelTranspose);
  final mirror = node.graph.getProperty(labelMirror);
  final original = {for (final port in input.ports) port.id: port};
  final mirrorAcross = node.graph.getProperty(mirrorCrossAxis);
  ElkPortSide outputSide(PortSide internal) {
    if (mirrorAcross) internal = reflectedSide(internal);
    final side = mirror
        ? switch (internal) {
            PortSide.east => PortSide.west,
            PortSide.west => PortSide.east,
            _ => internal,
          }
        : internal;
    return switch (side) {
      PortSide.east => transpose ? ElkPortSide.south : ElkPortSide.east,
      PortSide.west => transpose ? ElkPortSide.north : ElkPortSide.west,
      PortSide.north => transpose ? ElkPortSide.west : ElkPortSide.north,
      PortSide.south => transpose ? ElkPortSide.east : ElkPortSide.south,
      PortSide.undefined => throw StateError('Expected an assigned port side'),
    };
  }

  final ports = <ElkPort>[];
  final internalPorts = <String, LPort>{};
  for (final (index, port) in node.ports.indexed) {
    final id = index.toString();
    final declared = original[port.identifier];
    internalPorts[id] = port;
    final outputWidth = transpose ? port.size.y : port.size.x;
    final outputHeight = transpose ? port.size.x : port.size.y;
    var x = declared?.x ?? 0.0, y = declared?.y ?? 0.0;
    // The layer importer stores ratios before it mirrors the graph. Mirror
    // the local coordinate here to retain the original ratio in internal space.
    if (input.portConstraints == ElkPortConstraints.fixedRatio) {
      if (transpose ? mirrorAcross : mirror) x = input.width - outputWidth - x;
      if (transpose ? mirror : mirrorAcross) {
        y = input.height - outputHeight - y;
      }
    }
    ports.add(
      ElkPort(
        id: id,
        side: outputSide(port.side),
        index: index,
        width: outputWidth,
        height: outputHeight,
        x: x,
        y: y,
        borderOffset: _borderOffset(declared, outputSide(port.side), input),
        labels: declared?.labels ?? const [],
      ),
    );
  }
  final shapes = layoutNodeShapes(
    sizedLeaf(input, input.width, input.height, ports: ports),
    options,
    useInputPortRatios: true,
  );
  node.size.x = transpose ? shapes.height : shapes.width;
  node.size.y = transpose ? shapes.width : shapes.height;

  void position(
    LShape element,
    double x,
    double y,
    double ownerWidth,
    double ownerHeight,
  ) {
    element.position.x = transpose ? y : x;
    element.position.y = transpose ? x : y;
    if (mirrorAcross) {
      element.position.y =
          (transpose ? ownerWidth : ownerHeight) -
          element.size.y -
          element.position.y;
    }
    if (mirror) {
      element.position.x =
          (transpose ? ownerHeight : ownerWidth) -
          element.position.x -
          element.size.x;
    }
  }

  final labelPlacement =
      (input.layoutOptions?.option('portLabels.placement') ?? 'OUTSIDE')
          .toString();
  final placeLabels =
      labelPlacement.contains('INSIDE') || labelPlacement.contains('OUTSIDE');
  for (final port in shapes.ports) {
    final internal = internalPorts[port.id]!;
    position(internal, port.x, port.y, shapes.width, shapes.height);
    internal.setSide(internal.side);
    for (final (i, label) in port.labels.indexed) {
      final target = internal.labels[i];
      position(target, label.x, label.y, port.width, port.height);
      // SPACING port labels are chosen in the internal rightward frame. A
      // rotation also turns the preferred side along the port border.
      if (node.graph.getProperty(rotateDirection) && placeLabels) {
        final horizontalFlow =
            internal.side == PortSide.east || internal.side == PortSide.west;
        if (horizontalFlow && mirrorAcross) {
          target.position.y =
              internal.size.y - target.size.y - target.position.y;
        }
        if (!horizontalFlow && mirror) {
          target.position.x =
              internal.size.x - target.size.x - target.position.x;
        }
      }
    }
  }
  for (final (i, label) in shapes.labels.indexed) {
    final internal = node.labels[i];
    position(internal, label.x, label.y, shapes.width, shapes.height);
    internal.setProperty(freeNodeLabelPosition, (label.x, label.y));
  }
}
