// Copyright (c) Kiel University and others. SPDX-License-Identifier: EPL-2.0
part of 'graph_wrapping.dart';

List<int> _improveCuts(_Cuts stats, List<int> desired) {
  final cuts = List.of(desired), assigned = <int>{}, improved = <int>[];
  final open = <LEdge>{}, spans = <int>[];
  for (final layer in stats.graph.layers) {
    spans.add(open.length);
    for (final n in layer.nodes) {
      open.addAll(n.outgoingEdges);
    }
    for (final n in layer.nodes) {
      for (final e in n.incomingEdges) {
        open.remove(e);
      }
    }
  }
  for (var count = 0; count < cuts.length; count++) {
    final active = [
      for (var j = 0; j < cuts.length; j++)
        if (!assigned.contains(j)) j,
    ];
    var left = -1,
        next = 0,
        bestScore = double.infinity,
        best = -1,
        newIndex = 0;
    for (var i = 1; i < spans.length; i++) {
      if (!stats.allowed(i, multiple: true)) continue;
      final right = next < active.length ? active[next] : -1;
      final rDist = right < 0
          ? (i - cuts[left]).abs() + 1
          : (cuts[right] - i).abs();
      final lDist = left < 0 ? rDist + 1 : (i - cuts[left]).abs();
      final score =
          spans[i] +
          math.pow(
            math.min(lDist, rDist),
            stats.number('multiEdge.distancePenalty', 2),
          );
      if (score < bestScore) {
        bestScore = score.toDouble();
        best = lDist < rDist ? left : right;
        newIndex = i;
      }
      if (right >= 0 && i == cuts[right]) {
        left = right;
        next++;
      }
    }
    if (best < 0) continue;
    final delta = newIndex - cuts[best];
    improved.add(newIndex);
    assigned.add(best);
    cuts[best] = newIndex;
    for (var i = best - 1; i >= 0 && !assigned.contains(i); i--) {
      cuts[i] += delta;
    }
    for (var i = best + 1; i < cuts.length && !assigned.contains(i); i++) {
      cuts[i] += delta;
    }
  }
  improved.sort();
  return improved;
}

class _Break {
  _Break(this.start, this.end, this.startEdge, this.bridge, this.original);
  final LNode start, end;
  final LEdge startEdge, bridge, original;
  late LNode startDummy, endDummy;
  late LEdge startInLayer, endInLayer;
  _Break? previous, next;
}

const _breakInfo = Property<_Break?>('wrapping.breakInfo');
_Break? _info(LNode n) => n.getProperty(_breakInfo);

class BreakingPointInserter implements ILayoutProcessor {
  BreakingPointInserter(this.options);
  final ElkLayoutOptions options;
  @override
  void process(LGraph graph) {
    final cuts = _Cuts(graph, options, true).find();
    if (cuts.isEmpty) return;
    final open = <LEdge>{};
    final originalLayers = List.of(graph.layers);
    for (final (i, layer) in originalLayers.indexed) {
      for (final n in layer.nodes) {
        open.addAll(n.outgoingEdges);
        for (final e in n.incomingEdges) {
          open.remove(e);
        }
      }
      if (!cuts.contains(i + 1)) continue;
      final first = Layer(graph), second = Layer(graph);
      graph.layers.insertAll(layer.index + 1, [first, second]);
      LNode marker(Layer l) {
        final n = LNode(graph)..type = NodeType.breakingPoint;
        n.setProperty(portConstraints, PortConstraints.fixedSide);
        _moveTo(n, l);
        _port(n, PortSide.west);
        _port(n, PortSide.east);
        return n;
      }

      for (final original in open) {
        final a = marker(first), b = marker(second);
        final prefix = LEdge()
          ..source = original.source!
          ..target = a.ports.first;
        final bridge = LEdge()
          ..source = a.ports.last
          ..target = b.ports.first;
        if (original.hasProperty(edgeModelOrder)) {
          prefix.setProperty(
            edgeModelOrder,
            original.getProperty(edgeModelOrder),
          );
          bridge.setProperty(
            edgeModelOrder,
            original.getProperty(edgeModelOrder),
          );
        }
        original.source = b.ports.last;
        final info = _Break(a, b, prefix, bridge, original);
        a.setProperty(_breakInfo, info);
        b.setProperty(_breakInfo, info);
        final previous = _info(prefix.source!.node);
        if (previous != null) {
          previous.next = info;
          info.previous = previous;
        }
      }
      if (i + 1 == cuts.last) break;
    }
  }
}

class BreakingPointProcessor implements ILayoutProcessor {
  BreakingPointProcessor(this.options);
  final ElkLayoutOptions options;
  @override
  void process(LGraph graph) {
    final old = List.of(graph.layers);
    graph.layers.insert(0, Layer(graph));
    var reverse = false, idx = 1;
    for (final layer in old) {
      final destination = graph.layers[idx], nodes = List.of(layer.nodes);
      for (final n in nodes) {
        _moveTo(n, destination);
      }
      if (reverse) {
        for (final n in nodes.reversed) {
          for (final edge in n.incomingEdges.toList()) {
            reverseCycleEdge(graph, edge);
            final chain = _wrapDummies(graph, edge, nodes.length, options);
            final b = _info(n)!;
            b.startInLayer = chain.last;
            b.startDummy = chain.last.source!.node;
            b.endDummy = edge.target!.node;
            b.endInLayer = edge;
          }
        }
        reverse = false;
      } else if (nodes.firstOrNull?.type == NodeType.breakingPoint) {
        reverse = true;
        idx = -1;
      }
      idx++;
    }
    graph.layers.removeWhere((l) => l.nodes.isEmpty);
    if (options
            .option('layered.wrapping.multiEdge.improveWrappedEdges')
            .toString() ==
        'false') {
      return;
    }
    for (final l in graph.layers) {
      for (final (i, n) in l.nodes.indexed) {
        n.id = i;
      }
    }
    for (final l in graph.layers) {
      for (final n in List.of(l.nodes)) {
        var current = _info(n);
        if (current == null || current.start != n || current.previous != null) {
          continue;
        }
        var next = current.next;
        while (next != null) {
          _drop(next.start, next.startDummy, false, true);
          for (final removed in [
            current!.end,
            next.start,
            next.startDummy,
            next.endDummy,
          ]) {
            _updateIndexes(removed);
          }
          next.endInLayer.target = current.endInLayer.target;
          current.endInLayer.target = null;
          for (final removed in [
            current.end,
            next.start,
            next.startDummy,
            next.endDummy,
          ]) {
            _moveTo(removed, null);
          }
          final joined =
              _Break(
                  current.start,
                  next.end,
                  current.startEdge,
                  next.bridge,
                  next.original,
                )
                ..startDummy = current.startDummy
                ..startInLayer = current.startInLayer
                ..endDummy = current.endDummy
                ..endInLayer = next.endInLayer
                ..previous = current.previous
                ..next = next.next;
          current.start.setProperty(_breakInfo, joined);
          next.end.setProperty(_breakInfo, joined);
          current = joined;
          next = joined.next;
        }
      }
    }
    for (final forwards in [true, false]) {
      var changed = false;
      do {
        changed = false;
        for (final layer in forwards ? graph.layers.reversed : graph.layers) {
          for (final n in List.of(layer.nodes)) {
            final info = _info(n);
            if (info != null && (forwards ? info.end : info.start) == n) {
              changed = _drop(
                n,
                forwards ? info.endDummy : info.startDummy,
                forwards,
                false,
              );
            }
          }
        }
      } while (changed);
    }
  }

  void _updateIndexes(LNode n) {
    for (var i = n.id + 1; i < n.layer!.nodes.length; i++) {
      n.layer!.nodes[i].id--;
    }
  }

  LNode? _nextDummy(LNode n, bool forwards) {
    for (final e in forwards ? n.outgoingEdges : n.incomingEdges) {
      final other = (forwards ? e.target : e.source)!.node;
      if (other.type == NodeType.longEdge && other.layer != n.layer) {
        return other;
      }
    }
    return null;
  }

  bool _drop(LNode bp, LNode dummy, bool forwards, bool force) {
    var a = _nextDummy(bp, forwards),
        b = _nextDummy(dummy, forwards),
        changed = false;
    while (a != null && b != null) {
      final layer = a.layer!;
      final start = forwards ? b : a, end = forwards ? a : b;
      bool inLayerDummy(LNode n) =>
          n.type == NodeType.longEdge &&
          n.connectedEdges.any(
            (e) =>
                !e.isSelfLoop && e.source?.node.layer == e.target?.node.layer,
          );
      if (!force &&
          [
            for (var i = start.id + 1; i < end.id; i++) layer.nodes[i],
          ].any((n) => n.type != NodeType.breakingPoint && !inLayerDummy(n))) {
        break;
      }
      final na = _nextDummy(a, forwards), nb = _nextDummy(b, forwards);
      _updateIndexes(dummy);
      _updateIndexes(bp);
      LongEdgeJoiner.joinAt(a, false);
      LongEdgeJoiner.joinAt(b, false);
      if (forwards) {
        _moveTo(dummy, layer, b.id);
        _moveTo(bp, layer, a.id + 1);
      } else {
        _moveTo(bp, layer, a.id);
        _moveTo(dummy, layer, b.id + 1);
      }
      bp.id = a.id;
      dummy.id = b.id;
      _moveTo(a, null);
      _moveTo(b, null);
      a = na;
      b = nb;
      changed = true;
    }
    return changed;
  }
}

class BreakingPointRemover implements ILayoutProcessor {
  BreakingPointRemover(this.options);
  final ElkLayoutOptions options;
  @override
  void process(LGraph graph) {
    final polylines = options.option('edgeRouting') == 'POLYLINE';
    for (final layer in graph.layers) {
      for (final n in List.of(layer.nodes)) {
        var info = _info(n);
        if (info == null || info.end != n || info.next != null) continue;
        while (info != null) {
          final first = info.startEdge,
              bridge = info.bridge,
              last = info.original;
          if (options.option('edgeRouting') == 'SPLINES') {
            joinWrappedSpline(
              first,
              bridge,
              last,
              options.option('layered.edgeRouting.splines.mode')?.toString() ??
                  'SLOPPY',
            );
          } else {
            final points = [
              ...first.bendPoints.points,
              if (polylines) info.start.position,
              ...bridge.bendPoints.points.reversed,
              if (polylines) info.end.position,
              ...last.bendPoints.points,
            ];
            last.bendPoints
              ..clear()
              ..addAll(points);
          }
          last.source = first.source;
          final junctions = KVectorChain();
          for (final e in [last, bridge, first]) {
            junctions.addAll(e.getProperty(junctionPoints)?.points ?? []);
          }
          if (!junctions.isEmpty) last.setProperty(junctionPoints, junctions);
          first.source = null;
          first.target = null;
          bridge.source = null;
          bridge.target = null;
          _moveTo(info.start, null);
          _moveTo(info.end, null);
          info = info.previous;
        }
      }
    }
  }
}
