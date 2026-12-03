// SPDX-License-Identifier: EPL-2.0 OR GPL-3.0-or-later
// Adapted from ELK MrTree's NodeOrderer and CompactionProcessor.
part of 'tree_layouts.dart';

void _orderMrTree(_Vertex root, String mode) {
  if (!{'DESCENDANTS', 'FAN', 'CONSTRAINT'}.contains(mode)) return;
  List<int> visit(_Vertex n) {
    final counts = <int>[1];
    final weights = <_Vertex, int>{};
    for (final child in n.children) {
      final levels = visit(child);
      weights[child] = mode == 'DESCENDANTS'
          ? levels.fold(0, (a, b) => a + b)
          : levels.skip(1).fold(0, math.max);
      while (counts.length <= levels.length) {
        counts.add(0);
      }
      for (final (i, count) in levels.indexed) {
        counts[i + 1] += count;
      }
    }
    if (mode == 'CONSTRAINT') {
      _applyMrConstraints(n.children);
    } else {
      // NodeOrderer sorts by ascending weight and then reverses assigned
      // positions. This reverses model order among children of equal weight.
      final original = {for (final (i, c) in n.children.indexed) c: i};
      n.children.sort((a, b) {
        final weight = weights[b]!.compareTo(weights[a]!);
        return weight == 0 ? original[b]!.compareTo(original[a]!) : weight;
      });
    }
    for (final (i, c) in n.children.indexed) {
      c.leftSibling = i == 0 ? null : n.children[i - 1];
    }
    return counts;
  }

  visit(root);
}

void _applyMrConstraints(List<_Vertex> children) {
  int position(_Vertex n) =>
      int.tryParse(
        '${n.node.layoutOptions?.option("mrtree.positionConstraint")}',
      ) ??
      -1;
  final slots = List<_Vertex?>.filled(children.length, null);
  final valid = children
      .where((n) => position(n) >= 0 && position(n) < slots.length)
      .toList();
  for (var i = 0; i < valid.length;) {
    final target = position(valid[i]);
    if (target < valid.length && slots[target] == null) {
      slots[target] = valid.removeAt(i);
    } else {
      i++;
    }
  }
  for (final n in valid) {
    final target = position(n);
    for (var distance = 0; ; distance++) {
      final after = target + distance, before = target - distance;
      if (after < slots.length && slots[after] == null) {
        slots[after] = n;
        break;
      }
      if (before >= 0 && slots[before] == null) {
        slots[before] = n;
        break;
      }
    }
  }
  final original = {for (final (i, c) in children.indexed) c: i};
  final beyond = children.where((n) => position(n) >= slots.length).toList()
    ..sort((a, b) {
      final order = position(b).compareTo(position(a));
      return order == 0 ? original[a]!.compareTo(original[b]!) : order;
    });
  var next = 0;
  for (var i = slots.length - 1; i >= 0 && next < beyond.length; i--) {
    if (slots[i] == null) slots[i] = beyond[next++];
  }
  final free = children.where((n) => position(n) < 0).iterator;
  for (var i = 0; i < slots.length; i++) {
    if (slots[i] == null && free.moveNext()) slots[i] = free.current;
  }
  children.setAll(0, slots.cast<_Vertex>());
}

void _compactMrTree(
  _Tree tree,
  ElkDirection dir,
  double spacing,
  bool preserveLevels,
) {
  final horizontal = dir == ElkDirection.left || dir == ElkDirection.right;
  final reversed = dir == ElkDirection.left || dir == ElkDirection.up;
  double along(_Vertex v) => horizontal ? v.origin.x : v.origin.y;
  double project(_Vertex v) => reversed ? -along(v) : along(v);
  double across(_Vertex v) => horizontal ? v.origin.y : v.origin.x;
  double length(_Vertex v) => horizontal ? v.node.width : v.node.height;
  double breadth(_Vertex v) => horizontal ? v.node.height : v.node.width;
  final nodes = tree.byId.values.toList();
  final levels = <int, (double, double)>{};
  for (final n in nodes) {
    final current =
        levels[n.level] ?? (double.infinity, double.negativeInfinity);
    levels[n.level] = (
      math.min(current.$1, along(n)),
      math.max(current.$2, along(n) + length(n)),
    );
  }
  final events =
      [
        for (final start in [true, false])
          for (final (i, n) in nodes.indexed)
            (
              n: n,
              start: start,
              x: across(n) + (start ? -spacing / 4 : breadth(n) + spacing / 4),
              index: start ? i : i + nodes.length,
            ),
      ]..sort((a, b) {
        final cmp = a.x.compareTo(b.x);
        return cmp == 0 ? a.index.compareTo(b.index) : cmp;
      });
  final active = SplayTreeMap<double, _Vertex>();
  final candidate = <_Vertex, _Vertex>{},
      dependencies = <_Vertex, List<_Vertex>>{};
  for (final e in events) {
    final n = e.n, key = project(n);
    if (e.start) active.putIfAbsent(key, () => n);
    final before = active[active.lastKeyBefore(key)],
        after = active[active.firstKeyAfter(key)];
    if (e.start) {
      if (before != null) candidate[n] = before;
      if (after != null) candidate[after] = n;
    } else {
      if (before != null && candidate[n] == before) {
        (dependencies[n] ??= []).add(before);
      }
      if (after != null && candidate[after] == n) {
        (dependencies[after] ??= []).add(n);
      }
      active.remove(key);
    }
  }
  nodes.sort((a, b) => project(a).compareTo(project(b)));
  for (final n in nodes) {
    final parent = n.parent;
    if (parent == null) continue;
    double proposal;
    if (reversed) {
      final min = (dependencies[n] ?? []).fold(
        along(parent),
        (min, v) => math.min(min, along(v)),
      );
      proposal = min - spacing - length(n);
    } else {
      final dependenciesOfNode = dependencies[n] ?? [];
      proposal = dependenciesOfNode.isEmpty
          ? along(parent) + length(parent) + spacing
          : dependenciesOfNode
                .map((v) => along(v) + length(v) + spacing)
                .reduce(math.max);
      if (along(parent) + spacing > proposal) {
        proposal = along(parent) + length(parent) + spacing;
      }
    }
    if (preserveLevels) {
      final fits = levels.entries
          .where(
            (l) => l.value.$1 <= proposal && l.value.$2 >= proposal + length(n),
          )
          .firstOrNull;
      if (fits != null) {
        n.level = fits.key;
      } else {
        final next = levels.entries.toList()
          ..sort((a, b) => a.key.compareTo(b.key));
        final target = next
            .skip(1)
            .where(
              (l) => reversed ? l.value.$1 <= proposal : l.value.$1 >= proposal,
            )
            .firstOrNull;
        if (target == null) continue;
        proposal = target.value.$1;
        n.level = target.key;
      }
    }
    n.origin = horizontal
        ? ElkPoint(proposal, n.origin.y)
        : ElkPoint(n.origin.x, proposal);
  }
}
