// Copyright (c) Kiel University and others. SPDX-License-Identifier: EPL-2.0
// Generated from ELK SplineEdgeRouter 0.12.2.
part of '../p5_orthogonal_routing.dart';

void _createDependency(_SplineSegment edge0, _SplineSegment edge1) {
  if (edge0.hyperEdgeTopYPos > edge1.hyperEdgeBottomYPos ||
      edge1.hyperEdgeTopYPos > edge0.hyperEdgeBottomYPos) {
    return;
  }
  int edge0Counter = 0;
  int edge1Counter = 0;

  for (final port in edge0.rightPorts) {
    if (_between(
      port.absoluteAnchor.y,
      edge1.hyperEdgeTopYPos,
      edge1.hyperEdgeBottomYPos,
    )) {
      edge0Counter++;
    }
  }
  for (final port in edge0.leftPorts) {
    if (_between(
      port.absoluteAnchor.y,
      edge1.hyperEdgeTopYPos,
      edge1.hyperEdgeBottomYPos,
    )) {
      edge0Counter--;
    }
  }
  for (final port in edge1.rightPorts) {
    if (_between(
      port.absoluteAnchor.y,
      edge0.hyperEdgeTopYPos,
      edge0.hyperEdgeBottomYPos,
    )) {
      edge1Counter++;
    }
  }
  for (final port in edge1.leftPorts) {
    if (_between(
      port.absoluteAnchor.y,
      edge0.hyperEdgeTopYPos,
      edge0.hyperEdgeBottomYPos,
    )) {
      edge1Counter--;
    }
  }

  if (edge0Counter < edge1Counter) {
    _SplineDependency(edge0, edge1, edge1Counter - edge0Counter);
  } else if (edge1Counter < edge0Counter) {
    _SplineDependency(edge1, edge0, edge0Counter - edge1Counter);
  } else {
    _SplineDependency(edge1, edge0, 0);
    _SplineDependency(edge0, edge1, 0);
  }
}

void _breakCycles(List<_SplineSegment> edges, JavaRandom random) {
  List<_SplineSegment> sources = [];
  List<_SplineSegment> sinks = [];

  int nextMark = -1;
  for (final edge in edges) {
    edge.mark = nextMark--;
    int inweight = 0;
    int outweight = 0;

    for (final dependency in edge.outgoing) {
      outweight += dependency.weight;
    }

    for (final dependency in edge.incoming) {
      inweight += dependency.weight;
    }

    edge.inweight = inweight;
    edge.outweight = outweight;

    if (outweight == 0) {
      sinks.add(edge);
    } else if (inweight == 0) {
      sources.add(edge);
    }
  }

  Set<_SplineSegment> unprocessed = edges.toSet();
  int markBase = edges.length;
  int nextLeft = markBase + 1;
  int nextRight = markBase - 1;
  List<_SplineSegment> maxEdges = [];

  while (unprocessed.isNotEmpty) {
    while (sinks.isNotEmpty) {
      _SplineSegment sink = sinks.removeAt(0);
      unprocessed.remove(sink);
      sink.mark = nextRight--;
      _updateNeighbors(sink, sources, sinks);
    }

    while (sources.isNotEmpty) {
      _SplineSegment source = sources.removeAt(0);
      unprocessed.remove(source);
      source.mark = nextLeft++;
      _updateNeighbors(source, sources, sinks);
    }

    int maxOutflow = -0x80000000;
    for (final edge in unprocessed) {
      int outflow = edge.outweight - edge.inweight;
      if (outflow >= maxOutflow) {
        if (outflow > maxOutflow) {
          maxEdges.clear();
          maxOutflow = outflow;
        }
        maxEdges.add(edge);
      }
    }

    if (maxEdges.isNotEmpty) {
      _SplineSegment maxEdge = maxEdges[random.nextInt(maxEdges.length)];
      unprocessed.remove(maxEdge);
      maxEdge.mark = nextLeft++;
      _updateNeighbors(maxEdge, sources, sinks);
      maxEdges.clear();
    }
  }

  int shiftBase = edges.length + 1;
  for (final edge in edges) {
    if (edge.mark < markBase) {
      edge.mark += shiftBase;
    }
  }

  for (final source in edges) {
    for (final dependency in List.of(source.outgoing)) {
      _SplineSegment target = dependency.target;

      if (source.mark > target.mark) {
        source.outgoing.remove(dependency);
        target.incoming.remove(dependency);

        if (dependency.weight > 0) {
          dependency.source = target;
          target.outgoing.add(dependency);
          dependency.target = source;
          source.incoming.add(dependency);
        }
      }
    }
  }
}

void _updateNeighbors(
  _SplineSegment edge,
  List<_SplineSegment> sources,
  List<_SplineSegment> sinks,
) {
  for (final dep in edge.outgoing) {
    if (dep.target.mark < 0 && dep.weight > 0) {
      dep.target.inweight -= dep.weight;
      if (dep.target.inweight <= 0 && dep.target.outweight > 0) {
        sources.add(dep.target);
      }
    }
  }

  for (final dep in edge.incoming) {
    if (dep.source.mark < 0 && dep.weight > 0) {
      dep.source.outweight -= dep.weight;
      if (dep.source.outweight <= 0 && dep.source.inweight > 0) {
        sinks.add(dep.source);
      }
    }
  }
}

void _topologicalNumbering(List<_SplineSegment> edges) {
  List<_SplineSegment> sources = [];
  List<_SplineSegment> rightwardTargets = [];
  for (final edge in edges) {
    edge.rank = 0;
    edge.inweight = edge.incoming.length;
    edge.outweight = edge.outgoing.length;

    if (edge.inweight == 0) {
      sources.add(edge);
    }

    if (edge.outweight == 0 && edge.leftPorts.isEmpty) {
      rightwardTargets.add(edge);
    }
  }

  int maxRank = -1;

  while (sources.isNotEmpty) {
    _SplineSegment edge = sources.removeAt(0);
    for (final dep in edge.outgoing) {
      _SplineSegment target = dep.target;
      target.rank = math.max(target.rank, edge.rank + 1);
      maxRank = math.max(maxRank, target.rank);

      target.inweight--;
      if (target.inweight == 0) {
        sources.add(target);
      }
    }
  }

  if (maxRank > -1) {
    for (final edge in rightwardTargets) {
      edge.rank = maxRank;
    }

    while (rightwardTargets.isNotEmpty) {
      _SplineSegment edge = rightwardTargets.removeAt(0);

      for (final dep in edge.incoming) {
        _SplineSegment source = dep.source;
        if (source.leftPorts.isNotEmpty) {
          continue;
        }

        source.rank = math.min(source.rank, edge.rank - 1);

        source.outweight--;
        if (source.outweight == 0) {
          rightwardTargets.add(source);
        }
      }
    }
  }
}
