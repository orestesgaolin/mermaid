// Copyright (c) Kiel University and others.
// SPDX-License-Identifier: EPL-2.0 OR GPL-3.0-or-later
//
// Translated from BoxLayoutProvider (ELK 0.12.2).
import 'dart:math' as math;

import '../api/graph.dart';
import '../api/input_geometry.dart';
import '../api/options.dart';
import '../api/result.dart';
import 'flat_layout.dart';
import 'node_micro_layout.dart' show movedShapeLabel;
import 'sized_leaf.dart';
import 'provider_geometry.g.dart';

class _Group {
  _Group.leaf(this.index, this.width, this.height) : children = const [];
  _Group(this.children) : index = -1, width = 0, height = 0;
  final int index;
  final List<_Group> children;
  final right = <_Group>[], bottom = <_Group>[];
  double x = 0, y = 0, width, height;
  double get area => width * height;

  void move(double dx, double dy) {
    if (index >= 0) {
      x += dx;
      y += dy;
    } else {
      for (final g in children) {
        g.move(dx, dy);
      }
    }
  }

  void growWidth(double w) {
    if (index >= 0) {
      width = w;
    } else {
      for (final g in right) {
        g.growWidth(g.width + w - width);
      }
    }
  }

  void growHeight(double h) {
    if (index >= 0) {
      height = h;
    } else {
      for (final g in bottom) {
        g.growHeight(g.height + h - height);
      }
    }
  }
}

// Mirrors the bulk heap construction and tie handling used by elkjs.
class _Queue {
  final items = <_Group>[];
  void add(_Group g) {
    var i = items.length;
    items.add(g);
    while (i > 0) {
      final parent = (i - 1) ~/ 2;
      if (g.area >= items[parent].area) break;
      items[i] = items[parent];
      i = parent;
    }
    items[i] = g;
  }

  void addAll(Iterable<_Group> groups) {
    final previous = items.length;
    items.addAll(groups);
    if (items.length == previous) return;
    for (var i = items.length ~/ 2 - 1; i >= 0; i--) {
      _siftDown(i);
    }
  }

  void _siftDown(int i) {
    final moving = items[i];
    while (2 * i + 1 < items.length) {
      var child = 2 * i + 1;
      if (child + 1 < items.length &&
          items[child + 1].area < items[child].area) {
        child++;
      }
      if (moving.area < items[child].area) break;
      items[i] = items[child];
      i = child;
    }
    items[i] = moving;
  }

  _Group remove() {
    final first = items.first, last = items.removeLast();
    if (items.isNotEmpty) {
      items[0] = last;
      _siftDown(0);
    }
    return first;
  }
}

class _Packing {
  _Packing(
    this.spacing,
    this.expand,
    this.minWidth,
    this.minHeight,
    this.nodes,
  );
  final List<ElkNode> nodes;
  final double spacing, minWidth, minHeight;
  final bool expand;

  _Group place(
    List<_Group> boxes,
    ElkPadding p,
    double ratio, {
    bool simple = false,
  }) {
    for (final box in boxes.where((b) => b.index >= 0)) {
      final node = nodes[box.index];
      box.width = node.width;
      box.height = node.height;
    }
    final parent = _Group(List.of(boxes));
    final total = boxes.fold(0.0, (s, b) => s + b.area);
    final mean = total / boxes.length;
    final variance = boxes.fold(0.0, (s, b) => s + math.pow(b.area - mean, 2));
    final stddev = boxes.length <= 1
        ? 0.0
        : math.sqrt(variance / (boxes.length - 1));
    final widest = boxes.fold(0.0, (v, b) => math.max(v, b.width));
    final limit = simple
        ? boxRowLimit(total, boxes.length, stddev, widest, p, ratio)
        : math.max(widest, math.sqrt((total + boxes.length * stddev) * ratio));
    final rows = <List<_Group>>[[]];
    final heights = <double>[0];
    var x = 0.0, y = p.top, broadest = p.left + p.right;
    for (final b in boxes) {
      if (x + b.width > limit) {
        x = 0;
        y += heights.last + spacing;
        heights.add(0);
        rows.add([]);
      }
      b.move(p.left + x, y);
      rows.last.add(b);
      broadest = math.max(broadest, p.left + x + b.width + p.right);
      heights.last = math.max(heights.last, b.height);
      x += b.width + spacing;
    }
    parent.width = math.max(broadest, minWidth);
    final h = y + heights.last + p.bottom;
    parent.height = math.max(h, minHeight);
    heights.last += parent.height - h;
    parent.bottom.addAll(rows.last);
    if (expand) {
      for (final (i, row) in rows.indexed) {
        var left = p.left;
        for (final b in row) {
          b.growHeight(heights[i]);
          if (b == row.last) {
            parent.right.add(b);
            b.growWidth(parent.width - left - p.right);
          }
          left += b.width + spacing;
        }
      }
    }
    return parent;
  }

  _Group merge(List<_Group> groups, _Group target) =>
      place(groups, const ElkPadding(), target.width / target.height);

  List<_Group> increasing(List<_Group> boxes) {
    var result = <_Group>[], area = 0.0;
    for (final b in boxes) {
      if (result.isNotEmpty && b.area > 2 * area) {
        final merged = merge(result, b);
        result = [merged];
        area = merged.area;
      }
      result.add(b);
      area += b.area;
    }
    return result;
  }

  List<_Group> decreasing(List<_Group> boxes) {
    final result = <_Group>[], pending = <_Group>[];
    _Group? target;
    var collected = 0.0;
    for (final b in boxes) {
      if (target == null || target.area / 2 < b.area) {
        target = b;
        result.add(b);
      } else {
        collected += b.area;
        pending.add(b);
        if (pending.length > 1 &&
            (collected > target.area / 2 || b == boxes.last)) {
          target = merge(pending, target);
          result.add(target);
          collected = 0;
          pending.clear();
        }
      }
    }
    return [...result, ...pending];
  }

  List<_Group> mixed(List<_Group> boxes) {
    final queue = _Queue();
    queue.addAll(boxes);
    final result = <_Group>[], cumulative = <double>[];
    while (queue.items.isNotEmpty) {
      final target = queue.items.first;
      if (result.length > 1 && target.area / 2 > cumulative.first) {
        var j = 0;
        while (j < result.length - 1 && target.area / 2 > cumulative[j]) {
          j++;
        }
        queue.add(merge(result.sublist(0, j + 1), target));
        queue.addAll(result.skip(j + 1));
        result.clear();
        cumulative.clear();
      } else {
        result.add(queue.remove());
        cumulative.add((cumulative.lastOrNull ?? 0) + target.area);
      }
    }
    return result;
  }
}

ElkResult layoutBox(ElkGraph graph, {bool modelOrderPriority = false}) {
  final opts = graph.layoutOptions, p = opts.resolvedPadding;
  final spacing = opts.spacingNodeNode ?? 15;
  final mode = '${opts.option('box.packingMode') ?? 'SIMPLE'}'.toUpperCase();
  final simple = mode == 'SIMPLE';
  final rawMin = opts.option('nodeSize.minimum');
  final dims = RegExp(
    r'[-+]?(?:\d*\.\d+|\d+)(?:[eE][-+]?\d+)?',
  ).allMatches('$rawMin').map((m) => double.parse(m[0]!)).toList();
  var minWidth = dims.length == 2 ? dims[0] : 0.0,
      minHeight = dims.length == 2 ? dims[1] : 0.0;
  if (simple) {
    if (!'${opts.option('nodeSize.constraints')}'.contains('MINIMUM_SIZE')) {
      minWidth = minHeight = 0;
    } else if ('${opts.option('nodeSize.options')}'.contains(
      'DEFAULT_MINIMUM_SIZE',
    )) {
      if (minWidth <= 0) minWidth = 20;
      if (minHeight <= 0) minHeight = 20;
    }
  } else {
    minWidth = math.max(0, minWidth - p.left - p.right);
    minHeight = math.max(0, minHeight - p.top - p.bottom);
  }
  final nodes = graph.children;
  final resized = [for (final n in nodes) _resizeBox(n, opts.direction)];
  final packing = _Packing(
    spacing,
    '${opts.option('expandNodes')}' == 'true',
    minWidth,
    minHeight,
    resized,
  );
  final leaves = [
    for (final (i, n) in graph.children.indexed)
      _Group.leaf(i, n.width, n.height),
  ];
  final interactive = '${opts.option('interactive')}' == 'true';
  final boxes = List.of(leaves);
  if (mode != 'GROUP_MIXED') {
    boxes.sort((a, b) {
      final u = nodes[a.index], v = nodes[b.index];
      if (simple) {
        if (modelOrderPriority) return a.index.compareTo(b.index);
        final priority = v.priority.compareTo(u.priority);
        if (priority != 0) return priority;
        if (interactive) {
          final y = (u.y ?? 0).compareTo(v.y ?? 0),
              x = (u.x ?? 0).compareTo(v.x ?? 0);
          if (y != 0) return y;
          if (x != 0) return x;
        }
      }
      final cmp = mode == 'GROUP_DEC'
          ? b.area.compareTo(a.area)
          : a.area.compareTo(b.area);
      return cmp == 0 ? a.index.compareTo(b.index) : cmp;
    });
  }
  final groups = switch (mode) {
    'SIMPLE' => boxes,
    'GROUP_INC' => packing.increasing(boxes),
    'GROUP_DEC' => packing.decreasing(boxes),
    'GROUP_MIXED' => packing.mixed(boxes),
    _ => throw ArgumentError('Unknown box packing mode: $mode'),
  };
  final root = packing.place(
    groups,
    p,
    opts.aspectRatio > 0 ? opts.aspectRatio : 1.3,
    simple: simple,
  );
  final result = finishFlatLayout(
    ElkGraph(children: resized, edges: graph.edges, layoutOptions: opts),
    [for (final g in leaves) ElkPoint(g.x, g.y)],
    route: false,
    normalize: false,
    width: root.width,
    height: root.height,
  );
  return ElkResult(
    width: root.width,
    height: root.height,
    edges: [
      for (final e in graph.edges)
        ElkPositionedEdge(
          id: e.id,
          sections: e.sections,
          labels: [for (final l in e.labels) positionedLabel(l)],
        ),
    ],
    children: [
      for (final (i, n) in result.children.indexed)
        ElkPositionedNode(
          id: n.id,
          x: n.x,
          y: n.y,
          width: leaves[i].width,
          height: leaves[i].height,
          children: n.children,
          ports: n.ports,
          labels: n.labels,
        ),
    ],
  );
}

/// Box uses ElkUtil.resizeNode before laying out each row of boxes.
ElkNode _resizeBox(ElkNode n, ElkDirection? direction) {
  final opt = n.layoutOptions;
  final raw = opt?.option('nodeSize.constraints')?.toString();
  final minimum =
      raw?.contains('MINIMUM_SIZE') ?? (!n.fixedSize && n.preserveMinimumSize);
  if (!minimum && !n.sizeForLabels && !n.sizeForPorts && !n.sizeForPortLabels) {
    return n;
  }
  final min = inputPoints(opt?.option('nodeSize.minimum')).firstOrNull;
  final defaults = (opt?.option('nodeSize.options') ?? 'DEFAULT_MINIMUM_SIZE')
      .toString()
      .contains('DEFAULT_MINIMUM_SIZE');
  double bound(double? value) =>
      minimum ? ((value ?? 0) <= 0 && defaults ? 20 : value ?? 0) : 0;
  double w = bound(min?.x), h = bound(min?.y);
  final sizes = {for (final s in ElkPortSide.values) s: 2.0};
  final sides = <ElkPort, ElkPortSide?>{};
  final fixed = n.portConstraints == ElkPortConstraints.fixedPos;
  for (final p in n.ports) {
    final s = p.side ?? _boxPortSide(n, p, direction);
    sides[p] = s;
    if (s == null || !n.sizeForPorts) continue;
    final horizontal = s == ElkPortSide.north || s == ElkPortSide.south;
    final length = horizontal ? p.width : p.height;
    sizes[s] = fixed
        ? math.max(sizes[s]!, length + (horizontal ? p.x : p.y))
        : sizes[s]! + length + 2;
  }
  if (n.sizeForPorts) {
    w = math.max(
      w,
      math.max(sizes[ElkPortSide.north]!, sizes[ElkPortSide.south]!),
    );
    h = math.max(
      h,
      math.max(sizes[ElkPortSide.east]!, sizes[ElkPortSide.west]!),
    );
  }
  final dx = w - n.width, dy = h - n.height;
  final ports = <ElkPort>[];
  for (final p in n.ports) {
    final s = sides[p];
    var x = p.x, y = p.y;
    if (s == ElkPortSide.north || s == ElkPortSide.south) {
      if (!fixed) x *= w / n.width;
      if (s == ElkPortSide.south) y += dy;
    } else if (s != null) {
      if (!fixed) y *= h / n.height;
      if (s == ElkPortSide.east) x += dx;
    }
    ports.add(
      ElkPort(
        id: p.id,
        side: s,
        x: x,
        y: y,
        width: p.width,
        height: p.height,
        anchor: p.anchor,
        crossingGroupId: p.crossingGroupId,
        fixedPosition: p.fixedPosition,
        borderOffset: p.borderOffset,
        index: p.index,
        labels: p.labels,
      ),
    );
  }
  final labels = <ElkLabel>[];
  for (final l in n.labels) {
    final mx = l.x + l.width / 2, my = l.y + l.height / 2;
    final fx = mx / n.width, fy = my / n.height;
    var x = l.x, y = l.y;
    if (fx + fy >= 1) {
      if (fx > fy && my >= 0) {
        x += dx;
        y += dy * fy;
      } else if (fx < fy && mx >= 0) {
        x += dx * fx;
        y += dy;
      }
    }
    labels.add(movedShapeLabel(l, x, y));
  }
  return sizedLeaf(n, w, h, ports: ports, labels: labels);
}

ElkPortSide? _boxPortSide(ElkNode node, ElkPort p, ElkDirection? direction) {
  if (node.width <= 0 && node.height <= 0) return null;
  if (direction == ElkDirection.left || direction == ElkDirection.right) {
    if (p.x < 0) return ElkPortSide.west;
    if (p.x + p.width > node.width) return ElkPortSide.east;
  } else if (direction == ElkDirection.down || direction == ElkDirection.up) {
    if (p.y < 0) return ElkPortSide.north;
    if (p.y + p.height > node.height) return ElkPortSide.south;
  }
  final fx = (p.x + p.width / 2) / node.width,
      fy = (p.y + p.height / 2) / node.height;
  if (fx + fy <= 1 && fx <= fy) return ElkPortSide.west;
  if (fx + fy >= 1 && fx >= fy) return ElkPortSide.east;
  return fy < 0.5 ? ElkPortSide.north : ElkPortSide.south;
}
