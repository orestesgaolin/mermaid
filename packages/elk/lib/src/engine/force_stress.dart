// Copyright (c) Kiel University and others.
// SPDX-License-Identifier: EPL-2.0 OR GPL-3.0-or-later
//
// Native translation of the ELK force component processor, force models,
// and stress majorization loop in org.eclipse.elk.alg.force (0.12.2).
import 'dart:math' as math;

import '../api/graph.dart';
import '../api/options.dart';
import '../api/result.dart';
import '../layered/java_random.dart';
import 'flat_layout.dart';
import 'node_micro_layout.dart';

part 'force_stress.g.dart';

ElkResult layoutForce(ElkGraph graph) => _layout(graph, stress: false);
ElkResult layoutStress(ElkGraph graph) => _layout(graph, stress: true);

class _Particle {
  _Particle(this.node, this.index)
    : x = (node.x ?? 0) + node.width / 2,
      y = (node.y ?? 0) + node.height / 2,
      radius =
          math.sqrt(
            math.pow(math.max(1, node.width), 2) +
                math.pow(math.max(1, node.height), 2),
          ) /
          2;
  final ElkNode node;
  final int index;
  int localIndex = 0;
  final double radius;
  final incident = <ElkEdge>[];
  final connections = <_Particle, int>{};
  final edgeLengths = <_Particle, double>{};
  double x, y, dx = 0, dy = 0;
  int get priority =>
      node.priority == 0 && node.layoutOptions?.option('priority') == null
      ? 1
      : node.priority;
}

class _ForceLabel extends _Particle {
  _ForceLabel(this.label, this.source, this.target, this.spacing)
    : super(ElkNode(id: '', width: label.width, height: label.height), -1);

  final ElkLabel label;
  final double spacing;
  final _Particle source, target;
  double relativeX = 0, relativeY = 0;

  void refresh() {
    final midX = (source.x + target.x) / 2;
    final midY = (source.y + target.y) / 2;
    if (label.inline) {
      x = midX - math.max(1, label.width) / 2;
      y = midY - math.max(1, label.height) / 2;
    } else {
      x = midX + spacing;
      final descending = (source.x >= target.x) == (source.y >= target.y);
      y = descending
          ? midY - spacing - math.max(1, label.height)
          : midY + spacing;
    }
  }
}

class _Bend extends _Particle {
  _Bend(this.source, this.target, this.step, this.count)
    : super(const ElkNode(id: ''), -1);
  final _Particle source, target;
  final int step, count;
  double relativeX = 0, relativeY = 0;
  @override
  double get radius => 0;

  void refresh() {
    final dx = (target.x - source.x) / (count + 1);
    final dy = (target.y - source.y) / (count + 1);
    x = source.x + step * dx;
    y = source.y + step * dy;
  }
}

double _number(ElkLayoutOptions options, String key, double fallback) {
  final parsed = double.tryParse('${options.option(key)}');
  if (parsed == null) return fallback;
  if (!parsed.isFinite) throw ArgumentError.value(parsed, key);
  return parsed;
}

ElkResult _layout(
  ElkGraph input, {
  required bool stress,
  bool processShapes = true,
}) {
  final options = input.layoutOptions;
  final graph =
      !processShapes || '${options.option('omitNodeMicroLayout')}' == 'true'
      ? input
      : ElkGraph(
          id: input.id,
          width: input.width,
          height: input.height,
          layoutOptions: options,
          edges: input.edges,
          children: [
            for (final node in input.children) layoutNodeShapes(node, options),
          ],
        );
  final interactive = '${options.option('interactive')}' == 'true';
  final initial = stress && !interactive
      ? _layout(graph, stress: false, processShapes: false)
      : null;
  final nodes = [
    for (var i = 0; i < graph.children.length; i++)
      _Particle(graph.children[i], i),
  ];
  if (initial != null) {
    for (final (i, p) in nodes.indexed) {
      final n = initial.children[i];
      p.x = n.x + n.width / 2;
      p.y = n.y + n.height / 2;
    }
  }
  final byId = {
    for (final p in nodes) p.node.id: p,
    for (final p in nodes)
      for (final port in p.node.ports) port.id: p,
  };
  final defaultLength = _number(options, 'stress.desiredEdgeLength', 100);
  final labels = <ElkEdge, List<_ForceLabel>>{};
  final bends = <ElkEdge, List<_Bend>>{};
  final outgoing = <_Particle, List<ElkEdge>>{};
  for (final edge in graph.edges) {
    if (edge.sources.length != 1 || edge.targets.length != 1) {
      throw UnsupportedError('Force and stress require binary edges.');
    }
    final u = byId[edge.source], v = byId[edge.target];
    if (u == null || v == null) {
      throw UnsupportedError('Force and stress require node endpoints.');
    }
    if (u != v) {
      (outgoing[u] ??= []).add(edge);
      if (edge.labels.isNotEmpty) {
        labels[edge] = [
          for (final l in edge.labels)
            _ForceLabel(l, u, v, edge.labelSpacing)..refresh(),
        ];
      }
      final length = edge.desiredEdgeLength ?? defaultLength;
      if (stress && (!length.isFinite || length <= 0)) {
        throw ArgumentError.value(length, 'stress.desiredEdgeLength');
      }
      u.edgeLengths[v] = math.min(u.edgeLengths[v] ?? double.infinity, length);
      v.edgeLengths[u] = u.edgeLengths[v]!;
    }
  }
  final orderedEdges = [
    for (final u in nodes)
      for (final edge in outgoing[u] ?? const <ElkEdge>[]) edge,
  ];
  for (final edge in orderedEdges) {
    byId[edge.source]!.incident.add(edge);
    byId[edge.target]!.incident.add(edge);
  }
  final components = <List<_Particle>>[];
  final componentEdges = <List<_Particle>, List<ElkEdge>>{};
  final seen = <_Particle>{};
  void visit(_Particle u, _Particle? previous, List<_Particle> component) {
    if (!seen.add(u)) return;
    component.add(u);
    for (final edge in u.incident) {
      final source = byId[edge.source]!, target = byId[edge.target]!;
      final v = source == u ? target : source;
      if (v == previous) continue;
      visit(v, u, component);
      componentEdges[component]!.add(edge);
    }
  }

  if (!options.separateConnectedComponents) {
    components.add(nodes);
    componentEdges[nodes] = orderedEdges;
  } else {
    for (final node in nodes) {
      if (seen.contains(node)) continue;
      final component = <_Particle>[];
      componentEdges[component] = [];
      visit(node, null, component);
      components.add(component);
    }
  }
  final seed = _number(options, 'randomSeed', 1).toInt();
  final random = JavaRandom(
    seed == 0 ? math.Random().nextInt(0x7fffffff) : seed,
  );
  final spacing = options.spacingNodeNode ?? 80;
  for (final component in components) {
    final edges = componentEdges[component]!;
    final particles = [for (final edge in edges) ...?labels[edge]];
    final componentBends = <_Bend>[];
    final counts = <ElkEdge, int>{};
    for (final edge in edges) {
      final u = byId[edge.source]!, v = byId[edge.target]!;
      u.connections[v] = (u.connections[v] ?? 0) + edge.forcePriority;
      v.connections[u] = (v.connections[u] ?? 0) + edge.forcePriority;
      counts[edge] = (counts[edge] ?? 0) + edge.repulsivePower;
    }
    for (final edge in edges) {
      final points = bends.putIfAbsent(edge, () => []);
      for (var i = 0; !stress && i < edge.repulsivePower; i++) {
        final bend = _Bend(
          byId[edge.source]!,
          byId[edge.target]!,
          points.length + 1,
          counts[edge]!,
        );
        for (final other in points) {
          bend.connections[other] = edge.forcePriority;
          other.connections[bend] = edge.forcePriority;
        }
        points.add(bend);
        componentBends.add(bend);
      }
    }
    if (!stress) {
      _force(
        component,
        options,
        random,
        spacing,
        interactive,
        particles,
        componentBends,
        edges.length,
      );
    }
    for (final point in componentBends) {
      point.relativeX = point.x - point.source.x;
      point.relativeY = point.y - point.source.y;
    }
    if (stress && component.length > 1) _stress(component, options);
    for (final l in particles) {
      if (stress) {
        l.refresh();
      }
      l.relativeX = l.x - l.source.x;
      l.relativeY = l.y - l.source.y;
    }
  }
  _pack(components, spacing, options.aspectRatio, (component, dx, dy) {
    // ELK moves each edge and label in the component traversal. An edge
    // encountered twice in a cycle receives both translations.
    final seen = <ElkEdge>{};
    for (final e in componentEdges[component]!) {
      if (seen.add(e)) continue;
      for (final point in bends[e] ?? const <_Bend>[]) {
        point.relativeX += dx;
        point.relativeY += dy;
      }
      for (final label in labels[e] ?? const <_ForceLabel>[]) {
        label.relativeX += dx;
        label.relativeY += dy;
      }
    }
  });
  final padding = options.resolvedPadding;
  final extent = [
    for (final p in nodes)
      (
        x: p.x,
        y: p.y,
        w: math.max(1.0, p.node.width),
        h: math.max(1.0, p.node.height),
      ),
    if (!stress && components.length == 1)
      for (final points in bends.values)
        for (final b in points) (x: b.x, y: b.y, w: 0.0, h: 0.0),
  ];
  final left = extent.isEmpty
      ? 0.0
      : extent.map((p) => p.x - p.w / 2).reduce(math.min);
  final right = extent.isEmpty
      ? 0.0
      : extent.map((p) => p.x + p.w / 2).reduce(math.max);
  final top = extent.isEmpty
      ? 0.0
      : extent.map((p) => p.y - p.h / 2).reduce(math.min);
  final bottom = extent.isEmpty
      ? 0.0
      : extent.map((p) => p.y + p.h / 2).reduce(math.max);
  final fixed = '${options.option('nodeSize.fixedGraphSize')}' == 'true';
  final placed = finishFlatLayout(
    graph,
    [
      for (final p in nodes)
        ElkPoint(
          p.x - p.node.width / 2 + padding.left - left,
          p.y - p.node.height / 2 + padding.top - top,
        ),
    ],
    normalize: false,
    route: false,
    width: fixed ? graph.width : right - left + padding.left + padding.right,
    height: fixed ? graph.height : bottom - top + padding.top + padding.bottom,
  );
  ElkPoint translate(ElkPoint p) =>
      ElkPoint(p.x + padding.left - left, p.y + padding.top - top);
  final edges = <ElkPositionedEdge>[];
  for (final e in graph.edges) {
    final source = byId[e.source]!, target = byId[e.target]!;
    final x = source.x + padding.left - left, y = source.y + padding.top - top;
    final route = source == target
        ? e.sections
        : [
            ElkEdgeSection(
              startPoint: translate(_border(source, target)),
              endPoint: translate(_border(target, source)),
              bendPoints: [
                if (!stress)
                  for (final point in bends[e] ?? const <_Bend>[])
                    ElkPoint(x + point.relativeX, y + point.relativeY),
              ],
            ),
          ];
    edges.add(
      ElkPositionedEdge(
        id: e.id,
        sections: route,
        labels: [
          if (source == target)
            for (final l in e.labels) positionedLabel(l),
          for (final l in labels[e] ?? const <_ForceLabel>[])
            ElkPositionedLabel(
              text: l.label.text,
              width: l.label.width,
              height: l.label.height,
              x: x + l.relativeX,
              y: y + l.relativeY,
            ),
        ],
      ),
    );
  }
  return ElkResult(
    children: placed.children,
    width: placed.width,
    height: placed.height,
    edges: edges,
  );
}

ElkPoint _border(_Particle source, _Particle target) {
  final dx = target.x - source.x, dy = target.y - source.y;
  final w = math.max(1.0, source.node.width) / 2;
  final h = math.max(1.0, source.node.height) / 2;
  final scale = math.min(
    dx.abs() > w ? w / dx.abs() : 1.0,
    dy.abs() > h ? h / dy.abs() : 1.0,
  );
  return ElkPoint(source.x + dx * scale, source.y + dy * scale);
}

void _separateBends(_Bend first, _Bend second) {
  // AbstractForceModel adds both edge-based displacements to the first bend.
  for (final bend in [first, second]) {
    final start = _border(bend.source, bend.target);
    final end = _border(bend.target, bend.source);
    final dx = end.x - start.x, dy = end.y - start.y;
    final length = math.sqrt(dx * dx + dy * dy);
    if (length > 0) {
      first.x += 2 * dx / length;
      first.y -= 2 * dy / length;
    }
  }
}

void _force(
  List<_Particle> nodes,
  ElkLayoutOptions options,
  JavaRandom random,
  double spacing,
  bool interactive,
  List<_ForceLabel> labels,
  List<_Bend> bends,
  int edgeCount,
) {
  var width = 0.0, height = 0.0;
  for (final p in nodes) {
    width += math.max(1, p.node.width);
    height += math.max(1, p.node.height);
    if (!interactive) {
      p.x = random.nextDouble() * nodes.length;
      p.y = random.nextDouble() * nodes.length;
    }
  }
  for (final bend in bends) {
    bend.refresh();
  }
  if (nodes.length <= 1) return;
  final k = math.sqrt(width * height / (2 * nodes.length)) * (spacing * 0.01);
  final bound = math.max(256, nodes.length * 16 + edgeCount);
  final eades = '${options.option('force.model')}'.toUpperCase() == 'EADES';
  final iterations = _number(options, 'force.iterations', 300).toInt();
  var temperature = _number(options, 'force.temperature', 0.001);
  final repulsion = _number(options, 'force.repulsion', 5);
  if (spacing <= 0 || iterations <= 0) {
    throw ArgumentError('Force requires positive spacing and iterations.');
  }
  final particles = [...nodes, ...labels, ...bends];
  final cooling = temperature / iterations;
  for (var i = 0; eades ? i < iterations : temperature > 0; i++) {
    temperature -= cooling;
    for (final l in labels) {
      l.refresh();
    }
    for (final bend in bends) {
      bend.refresh();
    }
    for (final v in particles) {
      for (final u in particles) {
        if (u == v) continue;
        if (u is _Bend && v is _Bend && u.x == v.x && u.y == v.y) {
          _separateBends(u, v);
        }
        while (u.x == v.x && u.y == v.y) {
          u.x += random.nextDouble() - 0.5;
          u.y += random.nextDouble() - 0.5;
          v.x += random.nextDouble() - 0.5;
          v.y += random.nextDouble() - 0.5;
        }
        final dx = v.x - u.x, dy = v.y - u.y;
        final length = math.sqrt(dx * dx + dy * dy);
        final gap = math.max(0.0, length - u.radius - v.radius);
        final connection = v.connections[u] ?? 0;
        double force;
        if (eades) {
          force = connection > 0
              ? -_eadesAttractive(gap, spacing) * connection
              : _eadesRepulsive(gap, repulsion) * u.priority;
        } else {
          force = _frRepulsive(gap, k) * u.priority;
          if (connection > 0) force -= _frAttractive(gap, k) * connection;
          force *= temperature;
        }
        final scale = force / length;
        v.dx += dx * scale;
        v.dy += dy * scale;
      }
    }
    for (final p in particles) {
      p.x += p.dx.clamp(-bound, bound);
      p.y += p.dy.clamp(-bound, bound);
      p.dx = p.dy = 0;
    }
  }
}

void _stress(List<_Particle> nodes, ElkLayoutOptions options) {
  final n = nodes.length;
  final index = {for (var i = 0; i < n; i++) nodes[i]: i};
  // Dijkstra on positive, undirected lengths. Parallel edges use the shorter target.
  final distances = List.generate(n, (source) {
    final dist = List.filled(n, 0x7fffffff.toDouble());
    final settled = List.filled(n, false);
    dist[source] = 0;
    for (var step = 0; step < n; step++) {
      var current = -1;
      for (var i = 0; i < n; i++) {
        if (!settled[i] && (current < 0 || dist[i] < dist[current])) {
          current = i;
        }
      }
      settled[current] = true;
      for (final entry in nodes[current].edgeLengths.entries) {
        final next = index[entry.key]!;
        dist[next] = math.min(dist[next], dist[current] + entry.value);
      }
    }
    return dist;
  });
  double objective() {
    var total = 0.0;
    for (var i = 0; i < n; i++) {
      for (var j = i + 1; j < n; j++) {
        final dx = nodes[i].x - nodes[j].x, dy = nodes[i].y - nodes[j].y;
        final target = distances[i][j];
        final delta = math.sqrt(dx * dx + dy * dy) - target;
        total += (1 / (target * target)) * delta * delta;
      }
    }
    return total;
  }

  final dim = '${options.option('stress.dimension')}'.toUpperCase();
  final limit = _number(
    options,
    'stress.iterationLimit',
    0x7fffffff.toDouble(),
  ).toInt();
  final epsilon = _number(options, 'stress.epsilon', 0.001);
  for (var i = 0; i < n; i++) {
    nodes[i].localIndex = i;
  }
  var previous = objective();
  for (var step = 0; ; step++) {
    for (final u in nodes) {
      if (u.node.stressFixed) continue;
      final (x, y) = _stressPosition(u, nodes, distances, dim);
      u.x = x;
      u.y = y;
    }
    final current = objective();
    if (_stressDone(step, previous, current, epsilon, limit)) break;
    previous = current;
  }
}

void _pack(
  List<List<_Particle>> components,
  double spacing,
  double aspectRatio,
  void Function(List<_Particle>, double, double) translateEdges,
) {
  if (components.length <= 1) return;
  final boxes = [
    for (final nodes in components)
      (
        nodes: nodes,
        left: nodes
            .map((p) => p.x - math.max(1.0, p.node.width) / 2)
            .reduce(math.min),
        right: nodes
            .map((p) => p.x + math.max(1.0, p.node.width) / 2)
            .reduce(math.max),
        top: nodes
            .map((p) => p.y - math.max(1.0, p.node.height) / 2)
            .reduce(math.min),
        bottom: nodes
            .map((p) => p.y + math.max(1.0, p.node.height) / 2)
            .reduce(math.max),
        priority: nodes.fold(0, (sum, p) => sum + p.priority),
      ),
  ];
  boxes.sort((a, b) {
    final byPriority = b.priority.compareTo(a.priority);
    if (byPriority != 0) return byPriority;
    final area = ((a.right - a.left) * (a.bottom - a.top)).compareTo(
      (b.right - b.left) * (b.bottom - b.top),
    );
    return area != 0
        ? area
        : a.nodes.first.index.compareTo(b.nodes.first.index);
  });
  var area = 0.0, maxWidth = 0.0;
  for (final b in boxes) {
    area += (b.right - b.left) * (b.bottom - b.top);
    maxWidth = math.max(maxWidth, b.right - b.left);
  }
  maxWidth = math.max(maxWidth, math.sqrt(area) * aspectRatio);
  var x = 0.0, y = 0.0, rowHeight = 0.0;
  for (final b in boxes) {
    final width = b.right - b.left;
    if (x + width > maxWidth) {
      x = 0;
      y += rowHeight + spacing;
      rowHeight = 0;
    }
    translateEdges(b.nodes, x - b.left, y - b.top);
    for (final p in b.nodes) {
      p.x += x - b.left;
      p.y += y - b.top;
    }
    x += width + spacing;
    rowHeight = math.max(rowHeight, b.bottom - b.top);
  }
}
