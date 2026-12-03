// SPDX-License-Identifier: EPL-2.0 OR GPL-3.0-or-later
// Adapted from ELK 0.12.2 DFSTreeifyer, RootProcessor and ComponentsProcessor.
part of 'tree_layouts.dart';

ElkResult layoutMrTree(ElkGraph input) {
  final opts = input.layoutOptions;
  final omit = opts.option('omitNodeMicroLayout').toString() == 'true';
  final shapes = [
    for (final n in input.children) omit ? n : layoutNodeShapes(n, opts),
  ];
  final owners = {
    for (final n in shapes)
      for (final p in n.ports) p.id: n.id,
  };
  // The importer routes on the owning TNode even when an endpoint names a port.
  final bySource = <String, List<ElkEdge>>{};
  final originalIds = <String, String>{};
  final usedIds = {for (final e in input.edges) e.id};
  var syntheticId = 0;
  for (final e in input.edges) {
    if (e.sources.isEmpty || e.targets.isEmpty) {
      throw ArgumentError('MrTree requires an edge source and target');
    }
    // MrTree imports one TEdge for each incident source to the first target.
    for (final source in e.sources) {
      var id = e.id;
      if (e.sources.length > 1) {
        do {
          id = 'mrtree.${syntheticId++}';
        } while (!usedIds.add(id));
      }
      originalIds[id] = e.id;
      (bySource[source] ??= []).add(
        ElkEdge(
          id: id,
          sources: [owners[source] ?? source],
          targets: [owners[e.target] ?? e.target],
        ),
      );
    }
  }
  final traversalEdgesByOwner = [
    for (final n in shapes)
      for (final id in [n.id, ...n.ports.map((p) => p.id)])
        ...?bySource.remove(id),
  ];
  if (bySource.isNotEmpty) throw ArgumentError('Unknown MrTree edge source');
  final graph = ElkGraph(
    id: input.id,
    layoutOptions: opts,
    edges: traversalEdgesByOwner,
    children: [
      for (final n in shapes)
        n.width >= 1 && n.height >= 1
            ? n
            : sizedLeaf(n, math.max(1, n.width), math.max(1, n.height)),
    ],
  );
  final nodes = {for (final node in graph.children) node.id: node};
  if (nodes.length != graph.children.length) {
    throw ArgumentError('Duplicate node ID');
  }
  final incidence = {for (final id in nodes.keys) id: <ElkEdge>[]};
  final outgoing = {for (final id in nodes.keys) id: <ElkEdge>[]};
  for (final edge in graph.edges) {
    if (edge.sources.length != 1 || edge.targets.length != 1) {
      throw UnsupportedError('MrTree requires binary edges');
    }
    if (!nodes.containsKey(edge.source) || !nodes.containsKey(edge.target)) {
      throw UnsupportedError('MrTree requires node endpoints');
    }
    outgoing[edge.source]!.add(edge);
  }
  // ElkGraphImporter visits outgoing edges in node model order.
  for (final group in outgoing.values) {
    for (final edge in group) {
      incidence[edge.source]!.add(edge);
      incidence[edge.target]!.add(edge);
    }
  }
  final parts = <List<ElkNode>>[];
  final traversalEdges = <ElkEdge>{};
  if (!graph.layoutOptions.separateConnectedComponents) {
    parts.add(graph.children);
    traversalEdges.addAll(outgoing.values.expand((group) => group));
  } else {
    final visited = <String>{};
    void visit(ElkNode node, List<ElkNode> part) {
      if (!visited.add(node.id)) return;
      part.add(node);
      for (final edge in incidence[node.id]!) {
        visit(nodes[node.id == edge.source ? edge.target : edge.source]!, part);
        traversalEdges.add(edge);
      }
    }

    for (final node in graph.children) {
      if (visited.contains(node.id)) continue;
      parts.add([]);
      visit(node, parts.last);
    }
  }
  final component = {
    for (final (index, part) in parts.indexed)
      for (final node in part) node.id: index,
  };
  final componentEdges = [for (final _ in parts) <ElkEdge>[]];
  for (final edge in traversalEdges) {
    componentEdges[component[edge.source]!].add(edge);
  }
  var dummyId = '_mrtree_root';
  while (nodes.containsKey(dummyId)) {
    dummyId = '${dummyId}_';
  }
  final drawings = [
    for (final (i, part) in parts.indexed)
      _placeComponent(
        part,
        componentEdges[i],
        graph.layoutOptions,
        dummyId,
        outgoing,
      ),
  ];
  final drawing = drawings.length == 1
      ? drawings.single
      : _packMrComponents(drawings, nodes, opts);
  final placed = {for (final n in drawing.children) n.id: n};
  final routes = {for (final e in drawing.edges) originalIds[e.id]!: e};
  final results = finishFlatLayout(
    ElkGraph(children: shapes, layoutOptions: opts),
    [for (final n in shapes) ElkPoint(placed[n.id]!.x, placed[n.id]!.y)],
    route: false,
    normalize: false,
  );
  final fixed = opts.option('nodeSize.fixedGraphSize').toString() == 'true';
  return ElkResult(
    width: fixed ? input.width : drawing.width,
    height: fixed ? input.height : drawing.height,
    children: results.children,
    edges: [
      for (final e in input.edges)
        ElkPositionedEdge(
          id: e.id,
          sections: routes[e.id]!.sections,
          labels: [for (final l in e.labels) positionedLabel(l)],
        ),
    ],
  );
}

ElkResult _placeComponent(
  List<ElkNode> nodes,
  List<ElkEdge> edges,
  ElkLayoutOptions options,
  String dummyId,
  Map<String, List<ElkEdge>> originalOutgoing,
) {
  final outgoing = {for (final n in nodes) n.id: <ElkEdge>[]};
  final pairs = <(String, String)>{};
  final unique = <ElkEdge>[];
  for (final e in edges) {
    if (e.source == e.target || !pairs.add((e.source, e.target))) continue;
    unique.add(e);
    outgoing[e.source]!.add(e);
  }
  for (final entry in outgoing.entries) {
    final positions = {
      for (final (i, e) in originalOutgoing[entry.key]!.indexed) e: i,
    };
    entry.value.sort((a, b) => positions[a]!.compareTo(positions[b]!));
  }
  final visited = <String, int>{};
  final retained = <ElkEdge>{};
  bool follow(ElkEdge e) {
    final status = visited[e.target];
    if (status == 1) return false;
    retained.add(e);
    visited[e.target] = 1;
    return status != 2;
  }

  void dfs(String id) {
    for (final e in outgoing[id]!) {
      if (follow(e)) dfs(e.target);
    }
  }

  for (final n in nodes) {
    if (visited.containsKey(n.id)) continue;
    visited[n.id] = 1;
    if (options.option('mrtree.searchOrder') == 'BFS') {
      final queue = [n.id];
      for (var i = 0; i < queue.length; i++) {
        for (final e in outgoing[queue[i]]!) {
          if (follow(e)) queue.add(e.target);
        }
      }
    } else {
      dfs(n.id);
    }
    visited[n.id] = 2;
  }
  final children = [...nodes];
  final treeEdges = [
    for (final list in outgoing.values) ...list.where(retained.contains),
  ];
  final assigned = treeEdges.map((e) => e.target).toSet();
  final roots = nodes.where((n) => !assigned.contains(n.id)).toList();
  String? dummy;
  if (roots.length > 1) {
    dummy = dummyId;
    children.add(ElkNode(id: dummy, width: 0, height: 0));
    for (final root in roots) {
      treeEdges.add(
        ElkEdge(id: '$dummy/${root.id}', sources: [dummy], targets: [root.id]),
      );
    }
  }
  final tree = ElkGraph(
    children: children,
    edges: treeEdges,
    layoutOptions: options,
  );
  final drawing = _placeMrTree(tree);
  final real = drawing.children.where((n) => n.id != dummy).toList();
  final level = <String, int>{};
  final parents = {for (final e in treeEdges) e.target: e.source};
  int depth(String id) =>
      level[id] ??= parents[id] == null ? 0 : depth(parents[id]!) + 1;
  for (final n in real) {
    depth(n.id);
  }
  // Upstream LevelProcessor indexes by TNode.id; the synthetic root and
  // the first component node both use id 0.
  if (dummy != null) level[dummy] = level[nodes.first.id]!;
  return ElkResult(
    width: drawing.width,
    height: drawing.height,
    children: drawing.children,
    edges: _routeMrGraph(drawing.children, edges, unique, level, options),
  );
}

ElkResult _packMrComponents(
  List<ElkResult> drawings,
  Map<String, ElkNode> inputs,
  ElkLayoutOptions options,
) {
  final boxes = [
    for (final (index, d) in drawings.indexed)
      (
        drawing: d,
        index: index,
        x: d.children.map((n) => n.x).reduce(math.min),
        y: d.children.map((n) => n.y).reduce(math.min),
        right: d.children.map((n) => n.x + n.width).reduce(math.max),
        bottom: d.children.map((n) => n.y + n.height).reduce(math.max),
        priority: d.children.fold<int>(0, (total, n) {
          final input = inputs[n.id];
          final explicit = input?.layoutOptions?.option('priority');
          return total +
              (explicit != null
                  ? input!.priority
                  : (input?.priority ?? 0) == 0
                  ? 1
                  : input!.priority);
        }),
      ),
  ];
  boxes.sort((a, b) {
    final priority = b.priority.compareTo(a.priority);
    if (priority != 0) return priority;
    final area = ((a.right - a.x) * (a.bottom - a.y)).compareTo(
      (b.right - b.x) * (b.bottom - b.y),
    );
    return area != 0 ? area : a.index.compareTo(b.index);
  });
  final area = boxes.fold(
    0.0,
    (s, b) => s + (b.right - b.x) * (b.bottom - b.y),
  );
  final width = math.max(
    boxes.map((b) => b.right - b.x).reduce(math.max),
    math.sqrt(area) * options.aspectRatio,
  );
  final spacing = options.spacingNodeNode ?? 20;
  final pad = options.resolvedPadding;
  double x = 0, y = 0, tallest = 0;
  final nodes = <ElkPositionedNode>[], edges = <ElkPositionedEdge>[];
  for (final box in boxes) {
    final w = box.right - box.x, h = box.bottom - box.y;
    if (x + w > width) {
      x = 0;
      y += tallest + spacing;
      tallest = 0;
    }
    final dx = x - box.x + pad.left, dy = y - box.y + pad.top;
    ElkPoint move(ElkPoint p) => ElkPoint(p.x + dx, p.y + dy);
    for (final n in box.drawing.children) {
      nodes.add(
        ElkPositionedNode(
          id: n.id,
          x: n.x + dx,
          y: n.y + dy,
          width: n.width,
          height: n.height,
          ports: n.ports,
          labels: n.labels,
        ),
      );
    }
    for (final e in box.drawing.edges) {
      edges.add(
        ElkPositionedEdge(
          id: e.id,
          sections: [
            for (final s in e.sections)
              ElkEdgeSection(
                startPoint: move(s.startPoint),
                endPoint: move(s.endPoint),
                bendPoints: s.bendPoints.map(move).toList(),
              ),
          ],
        ),
      );
    }
    x += w + spacing;
    tallest = math.max(tallest, h);
  }
  return ElkResult(
    width:
        nodes.map((n) => n.x + n.width / 2).reduce(math.max) -
        nodes.map((n) => n.x - n.width / 2).reduce(math.min) +
        pad.left +
        pad.right,
    height:
        nodes.map((n) => n.y + n.height / 2).reduce(math.max) -
        nodes.map((n) => n.y - n.height / 2).reduce(math.min) +
        pad.top +
        pad.bottom,
    children: nodes,
    edges: edges,
  );
}

// The routing frame uses the flow axis as y and its perpendicular as x.
List<ElkPositionedEdge> _routeMrGraph(
  List<ElkPositionedNode> nodes,
  List<ElkEdge> edges,
  List<ElkEdge> unique,
  Map<String, int> levels,
  ElkLayoutOptions options,
) {
  final dir = options.resolvedDirection;
  final horizontal = dir == ElkDirection.right || dir == ElkDirection.left;
  final reverse = dir == ElkDirection.left || dir == ElkDirection.up;
  ElkPoint toPage(ElkPoint p) {
    final along = reverse ? -p.y : p.y;
    return horizontal ? ElkPoint(along, p.x) : ElkPoint(p.x, along);
  }

  final boxes = {
    for (final n in nodes)
      n.id: (
        x: horizontal ? n.y : n.x,
        y: reverse
            ? -(horizontal ? n.x + n.width : n.y + n.height)
            : (horizontal ? n.x : n.y),
        w: horizontal ? n.height : n.width,
        h: horizontal ? n.width : n.height,
      ),
  };
  final gap = options.spacingEdgeNode ?? 3;
  final texture =
      double.tryParse('${options.option('mrtree.edgeEndTextureLength')}') ?? 7;
  final layers = <int, List<String>>{};
  for (final id in boxes.keys) {
    (layers[levels[id]!] ??= []).add(id);
  }
  for (final row in layers.values) {
    row.sort((a, b) => boxes[a]!.x.compareTo(boxes[b]!.x));
  }
  final levelTop = {
    for (final e in layers.entries)
      e.key: e.value.map((id) => boxes[id]!.y).reduce(math.min),
  };
  final levelBottom = {
    for (final e in layers.entries)
      e.key: e.value.map((id) => boxes[id]!.y + boxes[id]!.h).reduce(math.max),
  };
  final chains = {
    for (final e in edges)
      if (levels[e.source] != levels[e.target]) e: <ElkPoint>[],
  };
  final outgoing = <String, List<ElkEdge>>{},
      incoming = <String, List<ElkEdge>>{};
  for (final e in unique) {
    if (!chains.containsKey(e)) continue;
    (outgoing[e.source] ??= []).add(e);
    (incoming[e.target] ??= []).add(e);
  }
  for (final entry in outgoing.entries) {
    final box = boxes[entry.key]!, list = entry.value;
    list.sort((a, b) => boxes[a.target]!.x.compareTo(boxes[b.target]!.x));
    for (final (i, e) in list.indexed) {
      final x = box.x + box.w * ((i + 1) / (list.length + 1));
      chains[e]!.addAll([
        ElkPoint(x, box.y + box.h),
        ElkPoint(
          x,
          dir == ElkDirection.up || dir == ElkDirection.left
              ? math.max(levelBottom[levels[e.source]]!, box.y + box.h + gap)
              : levelBottom[levels[e.source]]! + gap,
        ),
      ]);
    }
  }
  final mid =
      boxes.values.fold(0.0, (s, b) => s + b.x + b.w / 2) / boxes.length;
  final left = boxes.values.map((b) => b.x).reduce(math.min);
  final right = boxes.values.map((b) => b.x + b.w).reduce(math.max);
  int leftCount = 0, rightCount = 0;
  final backIn = <int, int>{}, backOut = <int, int>{};
  final gapEdges = <(int, int), List<(ElkEdge, int)>>{};
  for (final e in chains.keys) {
    final l = levels[e.source]!,
        t = levels[e.target]!,
        src = boxes[e.source]!,
        dst = boxes[e.target]!;
    final chain = chains[e]!;
    if (l > t) {
      final side = src.x + src.w / 2 > mid
          ? right + gap * ++rightCount
          : left - gap * ++leftCount;
      final startY =
          levelBottom[l]! +
          gap * backOut.update(l, (v) => v + 1, ifAbsent: () => 1);
      final endY =
          dst.y -
          gap * backIn.update(t, (v) => v + 1, ifAbsent: () => 1) -
          texture;
      if (chain.isNotEmpty) chain[1] = ElkPoint(chain[1].x, startY);
      if (dir == ElkDirection.right) {
        chain.add(ElkPoint(src.x + src.w / 2, startY));
      }
      chain.addAll([ElkPoint(side, startY), ElkPoint(side, endY)]);
    } else {
      for (int k = l + 1; k < t; k++) {
        final f = (k - l) / (t - l), row = layers[k]!;
        final cross = src.x * (1 - f) + dst.x * f;
        final i = row.indexWhere((id) => boxes[id]!.x > cross);
        final first = boxes[row.first]!, last = boxes[row.last]!;
        final startX = chain.isEmpty ? src.x : chain.last.x;
        if (i < 0 && startX > last.x + last.w && dst.x > last.x + last.w) {
          continue;
        }
        if (i == 0 && startX < first.x + first.w && dst.x < first.x + first.w) {
          continue;
        }
        final group = gapEdges.putIfAbsent((k, i), () => []);
        group.add((e, chain.length));
        chain.addAll([const ElkPoint(0, 0), const ElkPoint(0, 0)]);
        group.sort(
          (a, b) => boxes[a.$1.target]!.x.compareTo(boxes[b.$1.target]!.x),
        );
        for (final (index, (edge, offset)) in group.indexed) {
          final mix = (index + 1) / (group.length + 1);
          final x = i < 0
              ? last.x + last.w + gap * (index + 1)
              : i == 0
              ? first.x - gap * (index + 1)
              : boxes[row[i]]!.x * mix +
                    (boxes[row[i - 1]]!.x + boxes[row[i - 1]]!.w) * (1 - mix);
          chains[edge]![offset] = ElkPoint(x, levelTop[k]! - gap);
          chains[edge]![offset + 1] = ElkPoint(x, levelBottom[k]! + gap);
        }
        if (i < 0 && last.x + last.w >= right) rightCount++;
        if (i == 0 && first.x <= left) leftCount++;
      }
    }
  }
  for (final entry in incoming.entries) {
    final box = boxes[entry.key]!, list = entry.value;
    list.sort((a, b) => chains[a]!.last.x.compareTo(chains[b]!.last.x));
    for (final (i, e) in list.indexed) {
      final chain = chains[e]!, last = chain.last;
      final x = box.x + box.w * ((i + 1) / (list.length + 1));
      if (levels[e.source]! > levels[e.target]!) {
        if (dir == ElkDirection.down) {
          chain.add(ElkPoint(x, last.y));
        } else {
          chain.add(ElkPoint(box.x + box.w / 2, last.y));
          chain.add(
            ElkPoint(
              box.x + box.w / 2,
              box.y - (dir == ElkDirection.up ? gap : 0),
            ),
          );
        }
      } else if (box.y - texture > levelTop[levels[e.target]]!) {
        chain.add(ElkPoint(x, levelTop[levels[e.target]]! - gap));
      } else {
        final vx = box.x + box.w / 2 - last.x, vy = box.y + box.h / 2 - last.y;
        if (texture > 0 && vx.abs() * 40 > vy.abs() * 50) {
          chain.add(ElkPoint(x - vx.sign * texture / 2, box.y - texture / 5.3));
        }
      }
      chain.add(ElkPoint(x, box.y));
    }
  }
  ElkPoint border(String id, String other) {
    final b = boxes[id]!, c = boxes[other]!;
    final cx = b.x + b.w / 2,
        cy = b.y + b.h / 2,
        dx = c.x + c.w / 2 - cx,
        dy = c.y + c.h / 2 - cy;
    if (dx == 0 && dy == 0) return ElkPoint(cx, cy);
    final f = math.min(
      dx == 0 ? double.infinity : b.w / 2 / dx.abs(),
      dy == 0 ? double.infinity : b.h / 2 / dy.abs(),
    );
    return ElkPoint(cx + dx * f, cy + dy * f);
  }

  final mode = options.option('mrtree.edgeRoutingMode');
  List<ElkPoint> route(ElkEdge edge) {
    if (mode == 'NONE') {
      throw ArgumentError(
        'MrTree needs a source and target point for ${edge.id}.',
      );
    }
    final start = border(edge.source, edge.target);
    final end = border(edge.target, edge.source);
    if (mode == 'MIDDLE_TO_MIDDLE') return [start, start, end, end];
    final chain = chains[edge];
    return chain == null || chain.length < 2 ? [start, end] : chain;
  }

  return [
    for (final e in edges)
      if (e.source == e.target)
        ElkPositionedEdge(id: e.id, sections: [])
      else
        _mrRouteResult(e.id, route(e).map(toPage).toList()),
  ];
}

ElkPositionedEdge _mrRouteResult(String id, List<ElkPoint> points) =>
    ElkPositionedEdge(
      id: id,
      sections: [
        ElkEdgeSection(
          startPoint: points.first,
          endPoint: points.last,
          bendPoints: points.sublist(1, points.length - 1),
        ),
      ],
    );
