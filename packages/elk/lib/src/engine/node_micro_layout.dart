// Copyright (c) Kiel University and others. SPDX-License-Identifier: EPL-2.0
import 'dart:math' as math;

import '../api/graph.dart';
import '../api/input_geometry.dart';
import '../api/options.dart';
import 'sized_leaf.dart';

const _clockwise = [
  ElkPortSide.north,
  ElkPortSide.east,
  ElkPortSide.south,
  ElkPortSide.west,
];

bool _horizontal(ElkPortSide s) =>
    s == ElkPortSide.north || s == ElkPortSide.south;

ElkLabel movedShapeLabel(ElkLabel l, double x, double y) => ElkLabel(
  text: l.text,
  width: l.width,
  height: l.height,
  x: x,
  y: y,
  nodeLabelPlacement: l.nodeLabelPlacement,
  inline: l.inline,
  placement: l.placement,
  centerPlacement: l.centerPlacement,
  preservedPosition: l.preservedPosition,
  fixedPosition: l.fixedPosition,
);

double _blockHeight(List<ElkLabel> labels, double gap) =>
    labels.fold(0.0, (v, l) => v + l.height) +
    math.max(0, labels.length - 1) * gap;

String _placement(ElkNode n) =>
    n.layoutOptions?.option('nodeLabels.placement')?.toString() ??
    switch (n.labelPlacement) {
      ElkNodeLabelPlacement.topLeft => 'INSIDE H_LEFT V_TOP',
      ElkNodeLabelPlacement.topCenter => 'INSIDE H_CENTER V_TOP',
      ElkNodeLabelPlacement.center => 'INSIDE H_CENTER V_CENTER',
      ElkNodeLabelPlacement.bottomCenter => 'INSIDE H_CENTER V_BOTTOM',
      ElkNodeLabelPlacement.outsideTopLeft => 'OUTSIDE H_LEFT V_TOP',
      null => '',
    };

/// Space along the border needed by each port and its labels.
Map<ElkPort, (double, double)> _portMargins(
  List<ElkPort> ports,
  bool horizontal,
  String placement,
  bool uniform,
  bool group,
  double labelGap,
  double portLabelGap,
) {
  final before = List.filled(ports.length, 0.0),
      after = List.filled(ports.length, 0.0);
  final outside = placement.contains('OUTSIDE');
  final inside = placement.contains('INSIDE');
  for (final (i, p) in ports.indexed) {
    final length = horizontal ? p.width : p.height;
    if (p.labels.isEmpty) continue;
    if (!inside && !outside) {
      for (final l in p.labels) {
        final x = horizontal ? l.x : l.y;
        before[i] = math.max(before[i], -x);
        after[i] = math.max(
          after[i],
          x + (horizontal ? l.width : l.height) - length,
        );
      }
    } else {
      final labelSize = horizontal
          ? p.labels.map((l) => l.width).reduce(math.max)
          : _blockHeight(p.labels, labelGap);
      if (inside || placement.contains('NEXT_TO_PORT_IF_POSSIBLE')) {
        if (labelSize > length) {
          final first = horizontal || group ? labelSize : p.labels.first.height;
          final overhang = (first - length) / 2;
          before[i] = math.max(0, overhang);
          after[i] = labelSize - overhang - length;
        }
      } else {
        after[i] = portLabelGap + labelSize;
      }
    }
  }
  if (outside && ports.isNotEmpty) {
    before.first = after.last = 0;
    if (!placement.contains('ALWAYS_SAME_SIDE') &&
        !placement.contains('ALWAYS_OTHER_SAME_SIDE') &&
        !placement.contains('NEXT_TO_PORT_IF_POSSIBLE') &&
        (placement.contains('SPACE_EFFICIENT') || ports.length == 2)) {
      after.first = 0;
    }
  }
  if (uniform && ports.isNotEmpty) {
    final maxBefore = before.reduce(math.max),
        maxAfter = after.reduce(math.max);
    before.fillRange(0, ports.length, maxBefore);
    after.fillRange(0, ports.length, maxAfter);
    if (outside) before.first = after.last = 0;
  }
  return {for (final (i, p) in ports.indexed) p: (before[i], after[i])};
}

/// The shape calculation shared by providers that invoke ELK's NodeMicroLayout.
ElkNode layoutNodeShapes(
  ElkNode node,
  ElkLayoutOptions parentOptions, {
  bool useInputPortRatios = false,
}) {
  Object? option(String k) => node.layoutOptions?.option(k);
  final individual = option('spacing.individual');
  Object? localSpacing(String key) {
    if (individual is Map) {
      final value =
          individual['org.eclipse.elk.$key'] ??
          individual['elk.$key'] ??
          individual[key];
      if (value != null) return value;
    }
    return parentOptions.option(key);
  }

  double spacing(String key, double fallback) {
    final value = localSpacing(key);
    return value is num
        ? value.toDouble()
        : value == null
        ? fallback
        : double.tryParse('$value') ?? fallback;
  }

  late final portLabelX = spacing('spacing.labelPortHorizontal', 1);
  late final portLabelY = spacing('spacing.labelPortVertical', 1);
  late final nodeLabelGap = spacing('spacing.labelNode', 5);
  final labelGap = spacing('spacing.labelLabel', 0);
  final portGap = spacing('spacing.portPort', 10);
  final paddingOption = localSpacing('nodeLabels.padding');
  final padding = paddingOption == null
      ? const ElkPadding(top: 5, left: 5, right: 5, bottom: 5)
      : ElkLayoutOptions.fromElkJson({
          'padding': paddingOption,
        }).resolvedPadding;
  final labels = node.labels;
  final groups = <String, List<ElkLabel>>{};
  final defaultPlacement = _placement(node);
  for (final l in labels) {
    final placement = l.nodeLabelPlacement ?? defaultPlacement;
    if ((placement.contains('INSIDE') || placement.contains('OUTSIDE')) &&
        placement.contains('V_') &&
        (placement.contains('H_LEFT') ||
            placement.contains('H_CENTER') ||
            placement.contains('H_RIGHT'))) {
      (groups[placement] ??= []).add(l);
    }
  }
  final ports = node.ports.toList();
  for (final port in ports) {
    if (port.side == null) {
      throw ArgumentError(
        'Port ${port.id} requires a side for node micro-layout',
      );
    }
  }
  final fixedOrder = {
    ElkPortConstraints.fixedOrder,
    ElkPortConstraints.fixedPos,
    ElkPortConstraints.fixedRatio,
  }.contains(node.portConstraints);
  if (fixedOrder) {
    final original = {for (final (i, p) in ports.indexed) p: i};
    ports.sort((a, b) {
      final side = _clockwise
          .indexOf(a.side!)
          .compareTo(_clockwise.indexOf(b.side!));
      if (side != 0) return side;
      if (a.index != null && b.index != null && a.index != b.index) {
        return a.index!.compareTo(b.index!);
      }
      final pos = switch (a.side!) {
        ElkPortSide.north => a.x.compareTo(b.x),
        ElkPortSide.east => a.y.compareTo(b.y),
        ElkPortSide.south => b.x.compareTo(a.x),
        ElkPortSide.west => b.y.compareTo(a.y),
      };
      return pos == 0 ? original[a]!.compareTo(original[b]!) : pos;
    });
  }
  final sides = {
    for (final s in _clockwise) s: ports.where((p) => p.side == s).toList(),
  };
  final constraints = option('nodeSize.constraints')?.toString() ?? '';
  var portPlacement = (option('portLabels.placement') ?? 'OUTSIDE').toString();
  final sizeOptions =
      option('nodeSize.options')?.toString() ?? 'DEFAULT_MINIMUM_SIZE';
  if (option('portLabels.nextToPortIfPossible') != null) {
    portPlacement += ' NEXT_TO_PORT_IF_POSSIBLE';
  }
  if (sizeOptions.contains('SPACE_EFFICIENT_PORT_LABELS')) {
    portPlacement += ' SPACE_EFFICIENT';
  }
  final symmetric = !sizeOptions.contains('ASYMMETRICAL');
  final groupLabels = option('portLabels.treatAsGroup').toString() == 'true';
  final reserve = node.sizeForPortLabels || constraints.contains('PORT_LABELS');
  final surrounds = localSpacing('spacing.portsSurrounding');
  final surrounding = surrounds == null
      ? const ElkPadding()
      : ElkLayoutOptions.fromElkJson({'padding': surrounds}).resolvedPadding;
  final margins = <ElkPort, (double, double)>{};
  final insideDepth = <ElkPortSide, double>{};
  for (final s in _clockwise) {
    if (s == ElkPortSide.south || s == ElkPortSide.west) {
      sides[s] = sides[s]!.reversed.toList();
    }
    final ps = sides[s]!;
    final horizontal = _horizontal(s);
    if (reserve && ps.isNotEmpty) {
      margins.addAll(
        _portMargins(
          ps,
          horizontal,
          portPlacement,
          sizeOptions.contains('UNIFORM_PORT_SPACING'),
          groupLabels,
          labelGap,
          horizontal ? portLabelX : portLabelY,
        ),
      );
    }
    double depth = 0;
    if (portPlacement.contains('INSIDE')) {
      for (final p in ps.where((p) => p.labels.isNotEmpty)) {
        depth = math.max(
          depth,
          horizontal
              ? _blockHeight(p.labels, labelGap) + portLabelY
              : p.labels.map((l) => l.width).reduce(math.max) + portLabelX,
        );
      }
    }
    insideDepth[s] = depth;
  }
  if (symmetric) {
    for (final (a, b) in [
      (ElkPortSide.north, ElkPortSide.south),
      (ElkPortSide.east, ElkPortSide.west),
    ]) {
      insideDepth[a] = insideDepth[b] = math.max(
        insideDepth[a]!,
        insideDepth[b]!,
      );
    }
  }
  final minimum =
      constraints.contains('MINIMUM_SIZE') ||
      (!node.fixedSize && node.preserveMinimumSize);
  final sizePorts = node.sizeForPorts || constraints.contains('PORTS');
  final sizeLabels = node.sizeForLabels || constraints.contains('NODE_LABELS');
  double width = node.width, height = node.height;
  if (minimum || sizePorts || sizeLabels) {
    final min = inputPoints(option('nodeSize.minimum')).firstOrNull;
    final defaultMin = sizeOptions.contains('DEFAULT_MINIMUM_SIZE');
    double minimumDimension(double? value) =>
        (value ?? 0) <= 0 && defaultMin ? 20 : value ?? 0;
    width = minimum ? minimumDimension(min?.x) : 0;
    height = minimum ? minimumDimension(min?.y) : 0;
    if (sizeLabels) {
      final rows = List.generate(3, (_) => List.filled(3, 0.0));
      final rowHeights = List.filled(3, 0.0);

      double stripSize(List<double> cells) {
        if (symmetric) {
          cells[0] = cells[2] = math.max(cells[0], cells[2]);
        }
        final active = cells.where((size) => size > 0).toList();
        return active.fold(0.0, (a, b) => a + b) +
            math.max(0, active.length - 1) * 2 * labelGap;
      }

      for (final e in groups.entries.where((e) => e.key.contains('INSIDE'))) {
        final row = e.key.contains('V_TOP')
            ? 0
            : e.key.contains('V_BOTTOM')
            ? 2
            : 1;
        final col = e.key.contains('H_LEFT')
            ? 0
            : e.key.contains('H_RIGHT')
            ? 2
            : 1;
        rows[row][col] = e.value.map((l) => l.width).reduce(math.max);
        rowHeights[row] = math.max(
          rowHeights[row],
          _blockHeight(e.value, labelGap),
        );
      }
      final requiredWidth = sizeOptions.contains('FORCE_TABULAR_NODE_LABELS')
          ? stripSize(
              List.generate(3, (i) => rows.map((r) => r[i]).reduce(math.max)),
            )
          : rows.map(stripSize).reduce(math.max);
      final requiredHeight = stripSize(rowHeights);
      if (requiredWidth > 0) {
        width = math.max(width, requiredWidth + padding.left + padding.right);
      }
      if (requiredHeight > 0) {
        height = math.max(
          height,
          requiredHeight + padding.top + padding.bottom,
        );
      }
    }
  }
  String alignment(ElkPortSide side) =>
      (option('portAlignment.${side.name}') ??
              option('portAlignment.default') ??
              'DISTRIBUTED')
          .toString();
  var portWidth = 0.0, portHeight = 0.0;
  for (final entry in sides.entries) {
    final s = entry.key, horizontal = _horizontal(s), ps = entry.value;
    if (!sizePorts || ps.isEmpty) continue;
    final start = horizontal ? surrounding.left : surrounding.top,
        end = horizontal ? surrounding.right : surrounding.bottom;
    final gaps = ps.length - 1 + (alignment(s) == 'DISTRIBUTED' ? 2 : 0);
    final needed = switch (node.portConstraints) {
      ElkPortConstraints.fixedPos =>
        ps
                .map((p) => horizontal ? p.x + p.width : p.y + p.height)
                .reduce(math.max) +
            end,
      ElkPortConstraints.fixedRatio =>
        end > 0 ? (horizontal ? ps.last.width : ps.last.height) + end : 0.0,
      _ =>
        ps.fold(
              0.0,
              (a, p) =>
                  a +
                  (margins[p]?.$1 ?? 0) +
                  (horizontal ? p.width : p.height) +
                  (margins[p]?.$2 ?? 0),
            ) +
            portGap * gaps +
            start +
            end,
    };
    if (horizontal) {
      portWidth = math.max(portWidth, needed);
    } else {
      portHeight = math.max(portHeight, needed);
    }
  }
  if (sizePorts || sizeLabels || minimum) {
    final innerX = reserve
        ? insideDepth[ElkPortSide.west]! + insideDepth[ElkPortSide.east]!
        : 0;
    final innerY = reserve
        ? insideDepth[ElkPortSide.north]! + insideDepth[ElkPortSide.south]!
        : 0;
    // The central row also contains the side ports, while the top and bottom
    // rows span the whole width.
    final min = inputPoints(option('nodeSize.minimum')).firstOrNull;
    final centerWidth =
        sizeLabels && groups.keys.any((key) => key.contains('INSIDE'))
        ? width
        : 0.0;
    final centerHeight =
        sizeLabels && groups.keys.any((key) => key.contains('INSIDE'))
        ? height
        : 0.0;
    width = math.max(width, math.max(portWidth, centerWidth + innerX));
    height = math.max(height, math.max(portHeight, centerHeight) + innerY);
    if (minimum && sizeOptions.contains('MINIMUM_SIZE_ACCOUNTS_FOR_PADDING')) {
      width = math.max(width, (min?.x ?? 0) + innerX);
      height = math.max(height, (min?.y ?? 0) + innerY);
    }
  }
  final labelPadding = ElkPadding(
    left: padding.left + insideDepth[ElkPortSide.west]!,
    right: padding.right + insideDepth[ElkPortSide.east]!,
    top: padding.top + insideDepth[ElkPortSide.north]!,
    bottom: padding.bottom + insideDepth[ElkPortSide.south]!,
  );
  final movedLabels = <ElkLabel, ElkLabel>{};
  for (final e in groups.entries) {
    final place = e.key;
    final inside = place.contains('INSIDE');
    final left = place.contains('H_LEFT'), right = place.contains('H_RIGHT');
    final top = place.contains('V_TOP'), bottom = place.contains('V_BOTTOM');
    if (!inside && !left && !right && !top && !bottom) continue;
    final onSide =
        !inside &&
        (left || right) &&
        (place.contains('H_PRIORITY') || (!top && !bottom));
    final blockHeight = _blockHeight(e.value, labelGap);
    final gap = nodeLabelGap;
    double y;
    if (!inside && !onSide) {
      y = top ? -gap - blockHeight : height + gap;
    } else {
      final t = inside ? labelPadding.top : 0.0,
          b = inside ? labelPadding.bottom : 0.0;
      y = top
          ? t
          : bottom
          ? height - b - blockHeight
          : t + (height - t - b - blockHeight) / 2;
    }
    for (final l in e.value) {
      final x = onSide
          ? (left ? -gap - l.width : width + gap)
          : left
          ? (inside ? labelPadding.left : 0.0)
          : right
          ? width - l.width - (inside ? labelPadding.right : 0.0)
          : (width -
                    l.width +
                    (inside ? labelPadding.left - labelPadding.right : 0)) /
                2;
      movedLabels[l] = movedShapeLabel(l, x, y);
      y += l.height + labelGap;
    }
  }
  final movedPorts = <ElkPort, ElkPort>{};
  for (final entry in sides.entries) {
    final side = entry.key, horizontal = _horizontal(side);
    final ps = entry.value;
    if (ps.isEmpty) continue;
    final start = horizontal
        ? surrounding.left
        : surrounding.top + insideDepth[ElkPortSide.north]!;
    final end = horizontal
        ? surrounding.right
        : surrounding.bottom + insideDepth[ElkPortSide.south]!;
    final available = (horizontal ? width : height) - start - end;
    final total = ps.fold(
      0.0,
      (a, p) =>
          a +
          (margins[p]?.$1 ?? 0) +
          (horizontal ? p.width : p.height) +
          (margins[p]?.$2 ?? 0),
    );
    var align = alignment(side);
    if (ps.length == 1 && {'JUSTIFIED', 'DISTRIBUTED'}.contains(align)) {
      align = 'CENTER';
    }
    final free = available - total;
    final overhang =
        sizeOptions.contains('PORTS_OVERHANG') &&
        free < portGap * (ps.length + (align == 'DISTRIBUTED' ? 1 : -1));
    if (overhang) align = 'CENTER';
    // Follow PortPlacementCalculator's operation order. A mathematically
    // equivalent division can change which equal-height BK layout wins.
    final intervals = ps.length + (align == 'DISTRIBUTED' ? 1 : -1);
    final required = total + portGap * intervals;
    final slack = available - required;
    final distribute = align == 'DISTRIBUTED' || align == 'JUSTIFIED';
    final gap = !overhang && intervals > 0 && (slack < 0 || distribute)
        ? portGap + slack / intervals
        : portGap;
    var offset =
        start +
        switch (align) {
          'BEGIN' || 'JUSTIFIED' => 0.0,
          'END' => overhang ? slack : math.max(0.0, slack),
          'DISTRIBUTED' => gap,
          _ => (overhang ? slack : math.max(0.0, slack)) / 2,
        };
    final firstLabeled = ps.where((p) => p.labels.isNotEmpty).firstOrNull;
    for (final p in ps) {
      final along = switch (node.portConstraints) {
        ElkPortConstraints.fixedPos => horizontal ? p.x : p.y,
        ElkPortConstraints.fixedRatio when useInputPortRatios =>
          horizontal
              ? (node.width == 0 ? 0.0 : p.x / node.width * width)
              : (node.height == 0 ? 0.0 : p.y / node.height * height),
        ElkPortConstraints.fixedRatio => 0.0,
        _ => offset + (margins[p]?.$1 ?? 0),
      };
      final border = p.borderOffset;
      final x = horizontal
          ? along
          : side == ElkPortSide.west
          ? -p.width - border
          : width + border;
      final y = !horizontal
          ? along
          : side == ElkPortSide.north
          ? -p.height - border
          : height + border;
      final inside = portPlacement.contains('INSIDE');
      final nextTo =
          inside || portPlacement.contains('NEXT_TO_PORT_IF_POSSIBLE');
      final other =
          portPlacement.contains('ALWAYS_OTHER_SAME_SIDE') ||
          (p == firstLabeled &&
              ps.length >= 2 &&
              (ps.length == 2 || portPlacement.contains('SPACE_EFFICIENT')) &&
              !portPlacement.contains('ALWAYS_SAME_SIDE'));
      final dx = portLabelX;
      final dy = portLabelY;
      final h = _blockHeight(p.labels, labelGap);
      final above =
          side == ElkPortSide.north && !inside ||
          side == ElkPortSide.south && inside;
      final toLeft =
          side == ElkPortSide.west && !inside ||
          side == ElkPortSide.east && inside;
      var ly = horizontal
          ? (above ? -dy - h : p.height + dy) +
                (inside &&
                        constraints.contains('PORT_LABELS') &&
                        node.portConstraints != ElkPortConstraints.fixedPos
                    ? (above ? -border : border)
                    : 0)
          : nextTo
          ? (p.height -
                    (groupLabels ? h : (p.labels.firstOrNull?.height ?? 0))) /
                2
          : other
          ? -h - dy
          : p.height + dy;
      final output = <ElkLabel>[];
      for (final l in p.labels) {
        final lx = horizontal
            ? (nextTo
                  ? (p.width - l.width) / 2
                  : other
                  ? -l.width - dx
                  : p.width + dx)
            : (toLeft ? -dx - l.width : p.width + dx) +
                  (inside ? (toLeft ? -border : border) : 0);
        output.add(
          inside || portPlacement.contains('OUTSIDE')
              ? movedShapeLabel(l, lx, ly)
              : l,
        );
        ly += l.height + labelGap;
      }
      movedPorts[p] = ElkPort(
        id: p.id,
        x: x,
        y: y,
        width: p.width,
        height: p.height,
        side: side,
        index: p.index,
        anchor: p.anchor,
        crossingGroupId: p.crossingGroupId,
        fixedPosition: p.fixedPosition,
        borderOffset: border,
        labels: output,
      );
      offset +=
          (margins[p]?.$1 ?? 0) +
          (horizontal ? p.width : p.height) +
          (margins[p]?.$2 ?? 0) +
          gap;
    }
    final inside = portPlacement.contains('INSIDE');
    final constrained =
        !constraints.contains('PORT_LABELS') ||
        node.portConstraints == ElkPortConstraints.fixedPos;
    if (horizontal &&
        constrained &&
        (inside || (ps.length > 2 && portPlacement.contains('OUTSIDE')))) {
      _placeLabelStrip(
        ps,
        movedPorts,
        side,
        inside,
        portPlacement.contains('SPACE_EFFICIENT'),
        width,
        nodeLabelGap,
        portLabelX,
        portLabelY,
        labelGap,
      );
    }
  }
  return sizedLeaf(
    node,
    width,
    height,
    labels: [for (final l in labels) movedLabels[l] ?? l],
    ports: [for (final p in ports) movedPorts[p]!],
  );
}

/// Place constrained north and south port-label cells in a strip. Intersecting
/// horizontal intervals occupy the first vertical gap that fits the whole cell.
void _placeLabelStrip(
  List<ElkPort> originals,
  Map<ElkPort, ElkPort> moved,
  ElkPortSide side,
  bool inside,
  bool spaceEfficient,
  double width,
  double borderGap,
  double dx,
  double dy,
  double labelGap,
) {
  final up = (side == ElkPortSide.north) != inside;
  final cells =
      <({ElkPort original, double x, double w, double h, int index})>[];
  var start = up ? double.infinity : double.negativeInfinity;
  for (final original in originals) {
    final p = moved[original]!;
    if (p.labels.isEmpty) continue;
    final w = p.labels.map((l) => l.width).reduce(math.max);
    final h = _blockHeight(p.labels, labelGap);
    double x;
    if (inside) {
      x = p.x + (p.width - w) / 2;
      final minX = math.min(borderGap, p.x);
      final maxX = math.max(width - borderGap, p.x + p.width);
      if (x < minX) {
        x = minX;
      } else if (x + w > maxX) {
        x = maxX - w;
      }
    } else {
      x = spaceEfficient && cells.isEmpty ? p.x - w - dx : p.x + p.width + dx;
    }
    cells.add((original: original, x: x, w: w, h: h, index: cells.length));
    start = up
        ? math.min(start, p.y - dy)
        : math.max(start, p.y + p.height + dy);
  }
  cells.sort((a, b) {
    final order = a.x.compareTo(b.x);
    return order == 0 ? a.index.compareTo(b.index) : order;
  });
  final placed = <({double x, double right, double y, double bottom})>[];
  final verticalGap = inside ? dy : dx;
  for (final c in cells) {
    var y = 0.0;
    for (final r in placed) {
      if (c.x <= r.right &&
          c.x + c.w >= r.x &&
          y < r.bottom + verticalGap &&
          y + c.h + verticalGap > r.y) {
        y = r.bottom + verticalGap;
      }
    }
    placed.add((x: c.x, right: c.x + c.w, y: y, bottom: y + c.h));
    placed.sort((a, b) => a.y.compareTo(b.y));
    final p = moved[c.original]!;
    var ly = (up ? start - y - c.h : start + y) - p.y;
    final labels = <ElkLabel>[];
    for (final l in p.labels) {
      labels.add(movedShapeLabel(l, c.x + c.w - l.width - p.x, ly));
      ly += l.height + labelGap;
    }
    moved[c.original] = ElkPort(
      id: p.id,
      x: p.x,
      y: p.y,
      width: p.width,
      height: p.height,
      anchor: p.anchor,
      crossingGroupId: p.crossingGroupId,
      fixedPosition: p.fixedPosition,
      side: p.side,
      index: p.index,
      borderOffset: p.borderOffset,
      labels: labels,
    );
  }
}

/// Index the head and tail labels that influence each endpoint's margins.
Map<String, List<ElkLabel>> edgeEndLabels(Iterable<ElkEdge> edges) {
  final labels = <String, List<ElkLabel>>{};
  for (final edge in edges) {
    for (final l in edge.labels) {
      final endpoints = switch (l.placement) {
        ElkEdgeLabelPlacement.tail => edge.sources,
        ElkEdgeLabelPlacement.head => edge.targets,
        ElkEdgeLabelPlacement.center => const <String>[],
      };
      for (final id in endpoints) {
        (labels[id] ??= []).add(l);
      }
    }
  }
  return labels;
}

/// The extra space occupied by node labels, ports and port labels outside a node.
ElkPadding nodeShapeMargins(
  ElkNode n, {
  Map<String, List<ElkLabel>> endLabels = const {},
  double labelSpacing = 5,
}) {
  double left = 0, top = 0, right = n.width, bottom = n.height;
  void include(double x, double y, double w, double h) {
    left = math.min(left, x);
    top = math.min(top, y);
    right = math.max(right, x + w);
    bottom = math.max(bottom, y + h);
  }

  for (final l in n.labels) {
    include(l.x, l.y, l.width, l.height);
  }
  for (final p in n.ports) {
    include(p.x, p.y, p.width, p.height);
    for (final l in p.labels) {
      include(p.x + l.x, p.y + l.y, l.width, l.height);
    }
  }
  for (final l in endLabels[n.id] ?? const <ElkLabel>[]) {
    final x = l.placement == ElkEdgeLabelPlacement.head
        ? -labelSpacing - l.width
        : n.width + labelSpacing;
    include(x, 0, l.width, l.height);
  }
  for (final p in n.ports) {
    final labels = endLabels[p.id];
    if (labels == null) continue;
    final outside =
        (n.layoutOptions?.option('portLabels.placement') ?? 'OUTSIDE')
            .toString()
            .contains('OUTSIDE');
    double occupiedWidth = 0, occupiedHeight = 0;
    if (outside && p.labels.isNotEmpty) {
      occupiedWidth =
          p.labels.fold(0.0, (a, l) => a + l.width) +
          (p.labels.length - 1) * labelSpacing;
      occupiedHeight = _blockHeight(p.labels, labelSpacing);
    }
    for (final l in labels) {
      final (dx, dy) = switch (p.side) {
        ElkPortSide.north => (
          p.width + labelSpacing,
          -2 * labelSpacing - occupiedHeight - l.height,
        ),
        ElkPortSide.south => (
          p.width + labelSpacing,
          p.height + 2 * labelSpacing + occupiedHeight,
        ),
        ElkPortSide.west => (-2 * labelSpacing - occupiedWidth - l.width, 0.0),
        _ => (p.width + 2 * labelSpacing + occupiedWidth, 0.0),
      };
      include(p.x + dx, p.y + dy, l.width, l.height);
    }
  }
  return ElkPadding(
    left: -left,
    top: -top,
    right: right - n.width,
    bottom: bottom - n.height,
  );
}
