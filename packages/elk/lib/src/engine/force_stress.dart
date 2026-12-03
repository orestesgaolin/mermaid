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
  final neighbors = <_Particle>[];
  final connections = <_Particle, int>{};
  final edgeLengths = <_Particle, double>{};
  double x, y, dx = 0, dy = 0;
  int get priority => node.priority == 0 ? 1 : node.priority;
}

class _ForceLabel extends _Particle {
  _ForceLabel(this.label, this.source, this.target)
    : super(ElkNode(id: '', width: label.width, height: label.height), -1);

  final ElkLabel label;
  final _Particle source, target;
  double relativeX = 0, relativeY = 0;

  void refresh(bool inline, double spacing) {
    final midX = (source.x + target.x) / 2;
    final midY = (source.y + target.y) / 2;
    if (inline || label.inline) {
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

ElkResult _layout(ElkGraph graph, {required bool stress}) {
  final options = graph.layoutOptions;
  final nodes = [
    for (var i = 0; i < graph.children.length; i++)
      _Particle(graph.children[i], i),
  ];
  final byId = {
    for (final p in nodes) p.node.id: p,
    for (final p in nodes)
      for (final port in p.node.ports) port.id: p,
  };
  final defaultLength = _number(options, 'stress.desiredEdgeLength', 100);
  final labels = <ElkEdge, List<_ForceLabel>>{};
  final bends = <ElkEdge, List<_Bend>>{};
  final outgoing = <_Particle, List<_Particle>>{};
  for (final edge in graph.edges) {
    if (edge.sources.length != 1 || edge.targets.length != 1) {
      throw UnsupportedError('Force and stress require binary edges.');
    }
    final u = byId[edge.source], v = byId[edge.target];
    if (u == null || v == null) {
      throw UnsupportedError('Force and stress require node endpoints.');
    }
    if (u != v) {
      (outgoing[u] ??= []).add(v);
      if (edge.repulsivePower > 0) {
        final points = [
          for (var i = 1; i <= edge.repulsivePower; i++)
            _Bend(u, v, i, edge.repulsivePower),
        ];
        bends[edge] = points;
        for (final bend in points) {
          for (final other in points) {
            if (other != bend) bend.connections[other] = 1;
          }
        }
      }
      if (edge.labels.isNotEmpty) {
        labels[edge] = [for (final l in edge.labels) _ForceLabel(l, u, v)];
      }
      final length = edge.desiredEdgeLength ?? defaultLength;
      if (stress && (!length.isFinite || length <= 0)) {
        throw ArgumentError.value(length, 'stress.desiredEdgeLength');
      }
      u.edgeLengths[v] = math.min(u.edgeLengths[v] ?? double.infinity, length);
      v.edgeLengths[u] = u.edgeLengths[v]!;
    }
  }
  for (final u in nodes) {
    for (final v in outgoing[u] ?? const <_Particle>[]) {
      u.neighbors.add(v);
      v.neighbors.add(u);
    }
  }
  final components = <List<_Particle>>[];
  final seen = <_Particle>{};
  void visit(_Particle u, _Particle? previous, List<_Particle> component) {
    if (!seen.add(u)) return;
    component.add(u);
    for (final v in u.neighbors) {
      if (v == previous) continue;
      visit(v, u, component);
      u.connections.update(v, (n) => n + 1, ifAbsent: () => 1);
      v.connections.update(u, (n) => n + 1, ifAbsent: () => 1);
    }
  }

  if (!stress && !options.separateConnectedComponents) {
    for (final u in nodes) {
      for (final v in outgoing[u] ?? const <_Particle>[]) {
        u.connections.update(v, (n) => n + 1, ifAbsent: () => 1);
        v.connections.update(u, (n) => n + 1, ifAbsent: () => 1);
      }
    }
    components.add(nodes);
  } else {
    for (final node in nodes) {
      if (seen.contains(node)) continue;
      final component = <_Particle>[];
      visit(node, null, component);
      components.add(component);
    }
  }
  final seed = _number(options, 'randomSeed', 1).toInt();
  final random = JavaRandom(
    seed == 0 ? math.Random().nextInt(0x7fffffff) : seed,
  );
  final spacing = options.spacingNodeNode ?? 80;
  final interactive = '${options.option('interactive')}' == 'true';
  for (final component in components) {
    final members = component.toSet();
    final particles = [
      for (final entry in labels.values)
        for (final label in entry)
          if (members.contains(label.source)) label,
    ];
    final componentBends = [
      for (final points in bends.values)
        for (final point in points)
          if (members.contains(point.source)) point,
    ];
    if (!stress || !interactive) {
      _force(
        component,
        options,
        random,
        spacing,
        interactive,
        particles,
        componentBends,
      );
    }
    for (final point in componentBends) {
      point.relativeX = point.x - point.source.x;
      point.relativeY = point.y - point.source.y;
    }
    if (stress && component.length > 1) _stress(component, options);
    for (final l in particles) {
      if (stress) {
        l.refresh('${options.option('edgeLabels.inline')}' == 'true', 5);
      }
      l.relativeX = l.x - l.source.x;
      l.relativeY = l.y - l.source.y;
    }
  }
  _pack(components, spacing, options.aspectRatio);
  final placed = finishFlatLayout(graph, [
    for (final p in nodes)
      ElkPoint(p.x - p.node.width / 2, p.y - p.node.height / 2),
  ]);
  if (labels.isEmpty &&
      (stress || bends.isEmpty) &&
      graph.edges.every(
        (e) =>
            e.source != e.target &&
            byId[e.source]?.node.id == e.source &&
            byId[e.target]?.node.id == e.target,
      )) {
    return placed;
  }
  final nodeMap = {for (final n in placed.children) n.id: n};
  final edges = <ElkPositionedEdge>[];
  for (final e in graph.edges) {
    final source = byId[e.source]!, target = byId[e.target]!;
    final node = nodeMap[source.node.id]!;
    final x = node.x + node.width / 2, y = node.y + node.height / 2;
    final end = nodeMap[target.node.id]!;
    ElkPoint border(ElkPositionedNode a, ElkPositionedNode b) {
      final x = a.x + a.width / 2,
          y = a.y + a.height / 2,
          dx = b.x + b.width / 2 - x,
          dy = b.y + b.height / 2 - y;
      final factor = math.min(
        dx == 0 ? double.infinity : a.width / (2 * dx.abs()),
        dy == 0 ? double.infinity : a.height / (2 * dy.abs()),
      );
      return factor.isFinite
          ? ElkPoint(x + dx * factor, y + dy * factor)
          : ElkPoint(x, y);
    }

    final route = source == target
        ? e.sections
        : [
            ElkEdgeSection(
              startPoint: border(node, end),
              endPoint: border(end, node),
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

void _force(
  List<_Particle> nodes,
  ElkLayoutOptions options,
  JavaRandom random,
  double spacing,
  bool interactive,
  List<_ForceLabel> labels,
  List<_Bend> bends,
) {
  var width = 0.0, height = 0.0, edgeCount = 0;
  for (final p in nodes) {
    width += math.max(1, p.node.width);
    height += math.max(1, p.node.height);
    edgeCount += p.connections.values.fold(0, (a, b) => a + b);
    if (!interactive) {
      p.x = random.nextDouble() * nodes.length;
      p.y = random.nextDouble() * nodes.length;
    }
  }
  if (nodes.length <= 1) return;
  final k = math.sqrt(width * height / (2 * nodes.length)) * (spacing * 0.01);
  final bound = math.max(256, nodes.length * 16 + edgeCount ~/ 2);
  final eades = '${options.option('force.model')}'.toUpperCase() == 'EADES';
  final iterations = _number(options, 'force.iterations', 300).toInt();
  var temperature = _number(options, 'force.temperature', 0.001);
  final repulsion = _number(options, 'force.repulsion', 5);
  if (spacing <= 0 || iterations <= 0 || temperature <= 0) {
    throw ArgumentError(
      'Force requires positive spacing, temperature and iterations.',
    );
  }
  final particles = [...nodes, ...labels, ...bends];
  final inline = '${options.option('edgeLabels.inline')}' == 'true';
  final labelSpacing = _number(options, 'spacing.edgeLabel', 5);
  final cooling = temperature / iterations;
  for (var i = 0; eades ? i < iterations : temperature > 0; i++) {
    temperature -= cooling;
    for (final l in labels) {
      l.refresh(inline, labelSpacing);
    }
    for (final bend in bends) {
      bend.refresh();
    }
    for (final v in particles) {
      for (final u in particles) {
        if (u == v) continue;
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
    final dist = List.filled(n, double.infinity);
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
) {
  if (components.length <= 1) return;
  final boxes = [
    for (final nodes in components)
      (
        nodes: nodes,
        left: nodes.map((p) => p.x - p.node.width / 2).reduce(math.min),
        right: nodes.map((p) => p.x + p.node.width / 2).reduce(math.max),
        top: nodes.map((p) => p.y - p.node.height / 2).reduce(math.min),
        bottom: nodes.map((p) => p.y + p.node.height / 2).reduce(math.max),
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
    for (final p in b.nodes) {
      p.x += x - b.left;
      p.y += y - b.top;
    }
    x += width + spacing;
    rowHeight = math.max(rowHeight, b.bottom - b.top);
  }
}
