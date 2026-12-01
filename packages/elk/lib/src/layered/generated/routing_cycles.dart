/*******************************************************************************
 * Copyright (c) 2010, 2020 Kiel University and others.
 *
 * This program and the accompanying materials are made available under the
 * terms of the Eclipse Public License 2.0 which is available at
 * http://www.eclipse.org/legal/epl-2.0.

 * This Source Code may also be made available under the following Secondary
 * Licenses when the conditions for such availability set forth in the Eclipse
 * Public License v. 2.0 are satisfied: GPL-3.0 which is available at
 * https://www.gnu.org/licenses/gpl-3.0-standalone.html.
 *
 * SPDX-License-Identifier: EPL-2.0 OR GPL-3.0-or-later
 *******************************************************************************/
// Generated from ELK 0.12.2 HyperEdgeCycleDetector.java.
part of '../p5_orthogonal_routing.dart';

class _GeneratedRoutingCycles {
  static List<_HyperEdgeSegmentDependency> detectCycles(
    List<_HyperEdgeSegment> segments,
    bool criticalOnly,
    JavaRandom random,
  ) {
    List<_HyperEdgeSegmentDependency> result = [];

    ListQueue<_HyperEdgeSegment> sources = ListQueue();
    ListQueue<_HyperEdgeSegment> sinks = ListQueue();

    initialize(segments, sources, sinks, criticalOnly);

    computeLinearOrderingMarks(segments, sources, sinks, criticalOnly, random);

    for (final source in segments) {
      for (final outDependency in source.outgoingDeps) {
        if (!criticalOnly || outDependency.type == _DependencyType.critical) {
          if (source.mark > outDependency.target!.mark) {
            result.add(outDependency);
          }
        }
      }
    }

    return result;
  }

  static void initialize(
    List<_HyperEdgeSegment> segments,
    ListQueue<_HyperEdgeSegment> sources,
    ListQueue<_HyperEdgeSegment> sinks,
    bool criticalOnly,
  ) {
    int nextMark = -1;
    for (final segment in segments) {
      segment.mark = nextMark--;

      int criticalInWeight = segment.incomingDeps
          .where((dep) => dep.type == _DependencyType.critical)
          .fold<int>(0, (total, dep) => (total + dep.weight).toSigned(32));

      int criticalOutWeight = segment.outgoingDeps
          .where((dep) => dep.type == _DependencyType.critical)
          .fold<int>(0, (total, dep) => (total + dep.weight).toSigned(32));

      int inWeight = criticalInWeight;
      int outWeight = criticalOutWeight;

      if (!criticalOnly) {
        inWeight = segment.incomingDeps.fold<int>(
          0,
          (total, dep) => (total + dep.weight).toSigned(32),
        );

        outWeight = segment.outgoingDeps.fold<int>(
          0,
          (total, dep) => (total + dep.weight).toSigned(32),
        );
      }

      segment.inWeight = (inWeight).toSigned(32);
      segment.criticalInWeight = (criticalInWeight).toSigned(32);
      segment.outWeight = (outWeight).toSigned(32);
      segment.criticalOutWeight = (criticalOutWeight).toSigned(32);

      if (outWeight == 0) {
        sinks.add(segment);
      } else if (inWeight == 0) {
        sources.add(segment);
      }
    }
  }

  static void computeLinearOrderingMarks(
    List<_HyperEdgeSegment> segments,
    ListQueue<_HyperEdgeSegment> sources,
    ListQueue<_HyperEdgeSegment> sinks,
    bool criticalOnly,
    JavaRandom random,
  ) {
    final unprocessed = LinkedHashSet<_HyperEdgeSegment>.of(segments.reversed);
    List<_HyperEdgeSegment> maxSegments = [];

    int markBase = segments.length;
    int nextSinkMark = markBase - 1;
    int nextSourceMark = markBase + 1;

    while (unprocessed.isNotEmpty) {
      while (sinks.isNotEmpty) {
        _HyperEdgeSegment sink = sinks.removeFirst();
        unprocessed.remove(sink);
        sink.mark = nextSinkMark--;
        updateNeighbors(sink, sources, sinks, criticalOnly);
      }

      while (sources.isNotEmpty) {
        _HyperEdgeSegment source = sources.removeFirst();
        unprocessed.remove(source);
        source.mark = nextSourceMark++;
        updateNeighbors(source, sources, sinks, criticalOnly);
      }

      int maxOutflow = -0x80000000;
      for (final segment in unprocessed) {
        if (!criticalOnly &&
            segment.criticalOutWeight > 0 &&
            segment.criticalInWeight <= 0) {
          maxSegments.clear();
          maxSegments.add(segment);
          break;
        }

        int outflow = (segment.outWeight - segment.inWeight).toSigned(32);
        if (outflow >= maxOutflow) {
          if (outflow > maxOutflow) {
            maxSegments.clear();
            maxOutflow = outflow;
          }
          maxSegments.add(segment);
        }
      }

      if (maxSegments.isNotEmpty) {
        _HyperEdgeSegment maxNode =
            maxSegments[random.nextInt(maxSegments.length)];
        unprocessed.remove(maxNode);
        maxNode.mark = nextSourceMark++;
        updateNeighbors(maxNode, sources, sinks, criticalOnly);
        maxSegments.clear();
      }
    }

    int shiftBase = segments.length + 1;
    for (final node in segments) {
      if (node.mark < markBase) {
        node.mark = node.mark + shiftBase;
      }
    }
  }

  static void updateNeighbors(
    _HyperEdgeSegment node,
    ListQueue<_HyperEdgeSegment> sources,
    ListQueue<_HyperEdgeSegment> sinks,
    bool criticalOnly,
  ) {
    for (final dep in node.outgoingDeps) {
      if (!criticalOnly || dep.type == _DependencyType.critical) {
        _HyperEdgeSegment target = dep.target!;
        if (target.mark < 0 && dep.weight > 0) {
          target.inWeight = (target.inWeight - dep.weight).toSigned(32);
          if (dep.type == _DependencyType.critical) {
            target.criticalInWeight = (target.criticalInWeight - dep.weight)
                .toSigned(32);
          }

          if (target.inWeight <= 0 && target.outWeight > 0) {
            sources.add(target);
          }
        }
      }
    }

    for (final dep in node.incomingDeps) {
      if (!criticalOnly || dep.type == _DependencyType.critical) {
        _HyperEdgeSegment source = dep.source!;
        if (source.mark < 0 && dep.weight > 0) {
          source.outWeight = (source.outWeight - dep.weight).toSigned(32);
          if (dep.type == _DependencyType.critical) {
            source.criticalOutWeight = (source.criticalOutWeight - dep.weight)
                .toSigned(32);
          }

          if (source.outWeight <= 0 && source.inWeight > 0) {
            sinks.add(source);
          }
        }
      }
    }
  }
}
