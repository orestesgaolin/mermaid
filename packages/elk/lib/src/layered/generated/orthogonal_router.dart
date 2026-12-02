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
// Generated from the ELK Layered 0.12.2 orthogonal router.
part of '../p5_orthogonal_routing.dart';

void _routeOrthogonal(LGraph layeredGraph) {
  double nodeNodeSpacing = layeredGraph.getProperty(_nodeNodeBetweenLayers);
  double edgeEdgeSpacing = layeredGraph.getProperty(_edgeEdgeProp);
  double edgeNodeSpacing = layeredGraph.getProperty(_edgeNodeProp);

  final routingGenerator = _Channel(
    edgeEdgeSpacing,
    layeredGraph.getProperty(cycleBreakingRandom) ?? JavaRandom(1),
  );
  double xpos = 0.0;
  int layerIndex = 0;
  Layer? leftLayer = null;
  Layer? rightLayer = null;
  List<LNode>? leftLayerNodes = null;
  List<LNode>? rightLayerNodes = null;

  do {
    int slotsCount;

    rightLayer = layerIndex < layeredGraph.layers.length
        ? layeredGraph.layers[layerIndex++]
        : null;
    rightLayerNodes = rightLayer == null ? null : rightLayer.nodes;

    if (leftLayer != null) {
      _placeNodesHorizontally(leftLayer, xpos);
      xpos = _float32(xpos + leftLayer.size.x);
    }

    double startPos = leftLayer == null ? xpos : xpos + edgeNodeSpacing;
    slotsCount = routingGenerator.routeEdges(
      leftLayerNodes,
      rightLayerNodes,
      startPos,
    );

    bool isLeftLayerExternal =
        leftLayer == null || leftLayerNodes!.every(_externalHorizontal);
    bool isRightLayerExternal =
        rightLayer == null || rightLayerNodes!.every(_externalHorizontal);

    if (slotsCount > 0) {
      double routingWidth = (slotsCount - 1) * edgeEdgeSpacing;

      if (leftLayer != null) {
        routingWidth += edgeNodeSpacing;
      }

      if (rightLayer != null) {
        routingWidth += edgeNodeSpacing;
      }

      if (routingWidth < nodeNodeSpacing &&
          !isLeftLayerExternal &&
          !isRightLayerExternal) {
        routingWidth = nodeNodeSpacing;
      }
      xpos = _float32(xpos + routingWidth);
    } else if (!isLeftLayerExternal && !isRightLayerExternal) {
      xpos = _float32(xpos + nodeNodeSpacing);
    }

    leftLayer = rightLayer;
    leftLayerNodes = rightLayerNodes;
  } while (rightLayer != null);

  layeredGraph.size.x = xpos;
}

bool _externalHorizontal(LNode n) =>
    n.type == NodeType.externalPort &&
    {PortSide.west, PortSide.east}.contains(n.getProperty(extPortSide));
void _placeNodesHorizontally(Layer layer, double xoffset) {
  double maxLeftMargin = 0, maxRightMargin = 0;
  for (final node in layer.nodes) {
    maxLeftMargin = math.max(maxLeftMargin, node.margin.left);
    maxRightMargin = math.max(maxRightMargin, node.margin.right);
  }

  for (final node in layer.nodes) {
    int alignment = node.getProperty(_routingAlignment);
    double ratio;
    switch (alignment) {
      case 1:
        ratio = 0.0;
        break;
      case 2:
        ratio = 1.0;
        break;
      case 3:
        ratio = 0.5;
        break;
      default:
        int inports = 0, outports = 0;
        for (final port in node.ports) {
          if (port.incomingEdges.isNotEmpty) {
            inports++;
          }

          if (port.outgoingEdges.isNotEmpty) {
            outports++;
          }
        }

        if (inports + outports == 0) {
          ratio = 0.5;
        } else {
          ratio = outports / (inports + outports);
        }
    }

    KVector size = layer.size;
    double nodeSize = node.size.x;
    double xpos = (size.x - nodeSize) * ratio;
    if (ratio > 0.5) {
      xpos -= maxRightMargin * 2 * (ratio - 0.5);
    } else if (ratio < 0.5) {
      xpos += maxLeftMargin * 2 * (0.5 - ratio);
    }

    double leftMargin = node.margin.left;
    if (xpos < leftMargin) {
      xpos = leftMargin;
    }
    double rightMargin = node.margin.right;
    if (xpos > size.x - rightMargin - nodeSize) {
      xpos = size.x - rightMargin - nodeSize;
    }

    node.position.x = xoffset + xpos;
  }
}

class _Channel {
  _Channel(this.edgeSpacing, this.random, [_RoutingDirectionStrategy? strategy])
    : routingStrategy = strategy ?? _WestToEastRoutingStrategy();
  final double edgeSpacing;
  final JavaRandom random;
  final _RoutingDirectionStrategy routingStrategy;
  late final double conflictThreshold = 0.5 * edgeSpacing;
  late double criticalConflictThreshold;
  static const tolerance = 1e-3, criticalThresholdFactor = 0.2;
  static const conflictPenalty = 1, crossingPenalty = 16;
  late final segmentSplitter = _Splitter(this);

  int routeEdges(
    Iterable<LNode>? sourceLayerNodes,
    Iterable<LNode>? targetLayerNodes,
    double startPos,
  ) {
    Map<LPort, _HyperEdgeSegment> portToEdgeSegmentMap = {};
    List<_HyperEdgeSegment> edgeSegments = [];

    createHyperEdgeSegments(
      sourceLayerNodes,
      routingStrategy.sourcePortSide,
      edgeSegments,
      portToEdgeSegmentMap,
    );
    createHyperEdgeSegments(
      targetLayerNodes,
      routingStrategy.targetPortSide,
      edgeSegments,
      portToEdgeSegmentMap,
    );

    criticalConflictThreshold =
        criticalThresholdFactor *
        minimumHorizontalSegmentDistance(edgeSegments);

    int criticalDependencyCount = 0;
    for (int firstIdx = 0; firstIdx < edgeSegments.length - 1; firstIdx++) {
      _HyperEdgeSegment firstSegment = edgeSegments[firstIdx];
      for (
        int secondIdx = firstIdx + 1;
        secondIdx < edgeSegments.length;
        secondIdx++
      ) {
        criticalDependencyCount += createDependencyIfNecessary(
          firstSegment,
          edgeSegments[secondIdx],
        );
      }
    }

    if (criticalDependencyCount >= 2) {
      breakCriticalCycles(edgeSegments, random);
    }

    breakNonCriticalCycles(edgeSegments, random);

    topologicalNumbering(edgeSegments);

    int rankCount = -1;
    for (final node in edgeSegments) {
      if ((node.startCoordinate - node.endCoordinate).abs() < tolerance) {
        continue;
      }

      rankCount = math.max(rankCount, node.routingSlot);

      routingStrategy.calculateBendPoints(node, startPos, edgeSpacing);
    }

    routingStrategy.clearCreatedJunctionPoints();
    return rankCount + 1;
  }

  double minimumHorizontalSegmentDistance(
    List<_HyperEdgeSegment> edgeSegments,
  ) {
    double minIncomingDistance = minimumDifference(
      edgeSegments.expand((segment) => segment.incomingCoords),
    );
    double minOutgoingDistance = minimumDifference(
      edgeSegments.expand((segment) => segment.outgoingCoords),
    );

    return math.min(minIncomingDistance, minOutgoingDistance);
  }

  double minimumDifference(Iterable<double> numberStream) {
    List<double> numbers = (numberStream.toSet().toList()..sort());

    double minDifference = double.maxFinite;

    if (numbers.length >= 2) {
      int index = 0;
      double currentNumber = numbers[index++];

      while (index < numbers.length) {
        double previousNumber = currentNumber;
        currentNumber = numbers[index++];

        minDifference = math.min(minDifference, currentNumber - previousNumber);
      }
    }

    return minDifference;
  }

  void createHyperEdgeSegments(
    Iterable<LNode>? nodes,
    PortSide portSide,
    List<_HyperEdgeSegment> hyperEdges,
    Map<LPort, _HyperEdgeSegment> portToHyperEdgeSegmentMap,
  ) {
    if (nodes != null) {
      for (final node in nodes) {
        for (final port in node.ports.where(
          (p) => p.side == portSide && p.outgoingEdges.isNotEmpty,
        )) {
          _HyperEdgeSegment? hyperEdge = portToHyperEdgeSegmentMap[port];
          if (hyperEdge == null) {
            hyperEdge = _HyperEdgeSegment(routingStrategy);
            hyperEdges.add(hyperEdge);
            hyperEdge.addPortPositions(port, portToHyperEdgeSegmentMap);
          }
        }
      }
    }
  }

  int createDependencyIfNecessary(
    _HyperEdgeSegment he1,
    _HyperEdgeSegment he2,
  ) {
    if ((he1.startCoordinate - he1.endCoordinate).abs() < tolerance ||
        (he2.startCoordinate - he2.endCoordinate).abs() < tolerance) {
      return 0;
    }

    int conflicts1 = countConflicts(he1.outgoingCoords, he2.incomingCoords);
    int conflicts2 = countConflicts(he2.outgoingCoords, he1.incomingCoords);

    bool criticalConflictsDetected = conflicts1 == (-1) || conflicts2 == (-1);
    int criticalDependencyCount = 0;

    if (criticalConflictsDetected) {
      if (conflicts1 == (-1)) {
        _HyperEdgeSegmentDependency.createCritical(he2, he1);
        criticalDependencyCount++;
      }

      if (conflicts2 == (-1)) {
        _HyperEdgeSegmentDependency.createCritical(he1, he2);
        criticalDependencyCount++;
      }
    } else {
      int crossings1 = countCrossings(
        he1.outgoingCoords,
        he2.startCoordinate,
        he2.endCoordinate,
      );
      crossings1 += countCrossings(
        he2.incomingCoords,
        he1.startCoordinate,
        he1.endCoordinate,
      );
      int crossings2 = countCrossings(
        he2.outgoingCoords,
        he1.startCoordinate,
        he1.endCoordinate,
      );
      crossings2 += countCrossings(
        he1.incomingCoords,
        he2.startCoordinate,
        he2.endCoordinate,
      );

      int depValue1 =
          conflictPenalty * conflicts1 + crossingPenalty * crossings1;
      int depValue2 =
          conflictPenalty * conflicts2 + crossingPenalty * crossings2;

      if (depValue1 < depValue2) {
        _HyperEdgeSegmentDependency.createRegular(
          he1,
          he2,
          depValue2 - depValue1,
        );
      } else if (depValue1 > depValue2) {
        _HyperEdgeSegmentDependency.createRegular(
          he2,
          he1,
          depValue1 - depValue2,
        );
      } else if (depValue1 > 0 && depValue2 > 0) {
        _HyperEdgeSegmentDependency.createRegular(he1, he2, 0);
        _HyperEdgeSegmentDependency.createRegular(he2, he1, 0);
      }
    }

    return criticalDependencyCount;
  }

  int countConflicts(List<double> posis1, List<double> posis2) {
    int conflicts = 0;

    if (posis1.isNotEmpty && posis2.isNotEmpty) {
      int i1 = 0;
      int i2 = 0;
      double pos1 = posis1[i1++];
      double pos2 = posis2[i2++];
      bool hasMore = true;

      do {
        if (pos1 > pos2 - criticalConflictThreshold &&
            pos1 < pos2 + criticalConflictThreshold) {
          return -1;
        } else if (pos1 > pos2 - conflictThreshold &&
            pos1 < pos2 + conflictThreshold) {
          conflicts++;
        }

        if (pos1 <= pos2 && i1 < posis1.length) {
          pos1 = posis1[i1++];
        } else if (pos2 <= pos1 && i2 < posis2.length) {
          pos2 = posis2[i2++];
        } else {
          hasMore = false;
        }
      } while (hasMore);
    }

    return conflicts;
  }

  static int countCrossings(List<double> posis, double start, double end) {
    int crossings = 0;
    for (final pos in posis) {
      if (pos > end) {
        break;
      } else if (pos >= start) {
        crossings++;
      }
    }
    return crossings;
  }

  void breakCriticalCycles(
    List<_HyperEdgeSegment> edgeSegments,
    JavaRandom random,
  ) {
    List<_HyperEdgeSegmentDependency> cycleDependencies =
        _GeneratedRoutingCycles.detectCycles(edgeSegments, true, random);

    segmentSplitter.splitSegments(
      cycleDependencies,
      edgeSegments,
      criticalConflictThreshold,
    );
  }

  void breakNonCriticalCycles(
    List<_HyperEdgeSegment> edgeSegments,
    JavaRandom random,
  ) {
    List<_HyperEdgeSegmentDependency> cycleDependencies =
        _GeneratedRoutingCycles.detectCycles(edgeSegments, false, random);

    for (final cycleDependency in cycleDependencies) {
      if (cycleDependency.weight == 0) {
        cycleDependency.remove();
      } else {
        cycleDependency.reverse();
      }
    }
  }

  static void topologicalNumbering(List<_HyperEdgeSegment> segments) {
    List<_HyperEdgeSegment> sources = [];
    List<_HyperEdgeSegment> rightwardTargets = [];
    for (final node in segments) {
      node.inWeight = node.incomingDeps.length;
      node.outWeight = node.outgoingDeps.length;

      if (node.inWeight == 0) {
        sources.add(node);
      }

      if (node.outWeight == 0 && node.incomingCoords.length == 0) {
        rightwardTargets.add(node);
      }
    }

    int maxRank = -1;

    while (sources.isNotEmpty) {
      _HyperEdgeSegment node = sources.removeAt(0);
      for (final dep in node.outgoingDeps) {
        _HyperEdgeSegment target = dep.target!;
        target.routingSlot = math.max(target.routingSlot, node.routingSlot + 1);
        maxRank = math.max(maxRank, target.routingSlot);

        target.inWeight = target.inWeight - 1;
        if (target.inWeight == 0) {
          sources.add(target);
        }
      }
    }

    if (maxRank > -1) {
      for (final node in rightwardTargets) {
        node.routingSlot = maxRank;
      }

      while (rightwardTargets.isNotEmpty) {
        _HyperEdgeSegment node = rightwardTargets.removeAt(0);

        for (final dep in node.incomingDeps) {
          _HyperEdgeSegment source = dep.source!;
          if (source.incomingCoords.length > 0) {
            continue;
          }

          source.routingSlot = math.min(
            source.routingSlot,
            node.routingSlot - 1,
          );

          source.outWeight = source.outWeight - 1;
          if (source.outWeight == 0) {
            rightwardTargets.add(source);
          }
        }
      }
    }
  }
}

class _Splitter {
  _Splitter(this.routingGenerator);
  final _Channel routingGenerator;
  void splitSegments(
    List<_HyperEdgeSegmentDependency> dependenciesToResolve,
    List<_HyperEdgeSegment> segments,
    double criticalConflictThreshold,
  ) {
    if (dependenciesToResolve.isEmpty) {
      return;
    }

    List<_FreeArea> freeAreas = findFreeAreas(
      segments,
      criticalConflictThreshold,
    );

    Set<_HyperEdgeSegment> segmentsToSplit = decideWhichSegmentsToSplit(
      dependenciesToResolve,
    );

    final ordered = segmentsToSplit.indexed.toList()
      ..sort((a, b) {
        final byLength = a.$2.length.compareTo(b.$2.length);
        return byLength != 0 ? byLength : a.$1.compareTo(b.$1);
      });
    for (final entry in ordered) {
      split(entry.$2, segments, freeAreas, criticalConflictThreshold);
    }
  }

  List<_FreeArea> findFreeAreas(
    List<_HyperEdgeSegment> segments,
    double criticalConflictThreshold,
  ) {
    List<_FreeArea> freeAreas = [];

    final sortedCoordinates = [
      for (final s in segments) ...s.incomingCoords,
      for (final s in segments) ...s.outgoingCoords,
    ]..sort();
    for (int i = 1; i < sortedCoordinates.length; i++) {
      if (sortedCoordinates[i] - sortedCoordinates[i - 1] >=
          2 * criticalConflictThreshold) {
        freeAreas.add(
          _FreeArea(
            sortedCoordinates[i - 1] + criticalConflictThreshold,
            sortedCoordinates[i] - criticalConflictThreshold,
          ),
        );
      }
    }

    return freeAreas;
  }

  LinkedHashSet<_HyperEdgeSegment> decideWhichSegmentsToSplit(
    List<_HyperEdgeSegmentDependency> dependencies,
  ) {
    LinkedHashSet<_HyperEdgeSegment> segmentsToSplit = LinkedHashSet();

    for (final dependency in dependencies) {
      _HyperEdgeSegment sourceSegment = dependency.source!;
      _HyperEdgeSegment targetSegment = dependency.target!;

      if (segmentsToSplit.contains(sourceSegment) ||
          segmentsToSplit.contains(targetSegment)) {
        continue;
      }

      _HyperEdgeSegment segmentToSplit = sourceSegment;
      _HyperEdgeSegment segmentCausingSplit = targetSegment;

      if (sourceSegment.representsHyperedge &&
          !targetSegment.representsHyperedge) {
        segmentToSplit = targetSegment;
        segmentCausingSplit = sourceSegment;
      }

      segmentsToSplit.add(segmentToSplit);
      segmentToSplit.splitBy = segmentCausingSplit;
    }

    return segmentsToSplit;
  }

  void split(
    _HyperEdgeSegment segment,
    List<_HyperEdgeSegment> segments,
    List<_FreeArea> freeAreas,
    double criticalConflictThreshold,
  ) {
    double splitPosition = computePositionToSplitAndUpdateFreeAreas(
      segment,
      freeAreas,
      criticalConflictThreshold,
    );
    segments.add(segment.splitAt(splitPosition));

    updateDependencies(segment, segments);
  }

  void updateDependencies(
    _HyperEdgeSegment segment,
    List<_HyperEdgeSegment> segments,
  ) {
    _HyperEdgeSegment splitCausingSegment = segment.splitBy!;
    _HyperEdgeSegment splitPartner = segment.splitPartner!;

    _HyperEdgeSegmentDependency.createCritical(segment, splitCausingSegment);
    _HyperEdgeSegmentDependency.createCritical(
      splitCausingSegment,
      splitPartner,
    );

    for (final otherSegment in segments) {
      if (otherSegment != splitCausingSegment &&
          otherSegment != segment &&
          otherSegment != splitPartner) {
        routingGenerator.createDependencyIfNecessary(otherSegment, segment);
        routingGenerator.createDependencyIfNecessary(
          otherSegment,
          splitPartner,
        );
      }
    }
  }

  double computePositionToSplitAndUpdateFreeAreas(
    _HyperEdgeSegment segment,
    List<_FreeArea> freeAreas,
    double criticalConflictThreshold,
  ) {
    int firstPossibleAreaIndex = -1;
    int lastPossibleAreaIndex = -1;

    for (int i = 0; i < freeAreas.length; i++) {
      _FreeArea currArea = freeAreas[i];

      if (currArea.startPosition > segment.endCoordinate) {
        break;
      } else if (currArea.endPosition >= segment.startCoordinate) {
        if (firstPossibleAreaIndex < 0) {
          firstPossibleAreaIndex = i;
        }

        lastPossibleAreaIndex = i;
      }
    }

    double splitPosition = segmentCenter(segment);

    if (firstPossibleAreaIndex >= 0) {
      int bestAreaIndex = chooseBestAreaIndex(
        segment,
        freeAreas,
        firstPossibleAreaIndex,
        lastPossibleAreaIndex,
      );

      splitPosition = areaCenter(freeAreas[bestAreaIndex]);
      useArea(freeAreas, bestAreaIndex, criticalConflictThreshold);
    }

    return splitPosition;
  }

  int chooseBestAreaIndex(
    _HyperEdgeSegment segment,
    List<_FreeArea> freeAreas,
    int fromIndex,
    int toIndex,
  ) {
    int bestAreaIndex = fromIndex;

    if (fromIndex < toIndex) {
      (_HyperEdgeSegment, _HyperEdgeSegment) splitSegments = segment
          .simulateSplit();
      _HyperEdgeSegment splitSegment = splitSegments.$1;
      _HyperEdgeSegment splitPartner = splitSegments.$2;

      _FreeArea bestArea = freeAreas[bestAreaIndex];
      _AreaRating bestRating = rateArea(
        segment,
        splitSegment,
        splitPartner,
        bestArea,
      );

      for (int i = fromIndex + 1; i <= toIndex; i++) {
        _FreeArea currArea = freeAreas[i];
        _AreaRating currRating = rateArea(
          segment,
          splitSegment,
          splitPartner,
          currArea,
        );

        if (isBetter(currArea, currRating, bestArea, bestRating)) {
          bestArea = currArea;
          bestRating = currRating;
          bestAreaIndex = i;
        }
      }
    }

    return bestAreaIndex;
  }

  _AreaRating rateArea(
    _HyperEdgeSegment segment,
    _HyperEdgeSegment splitSegment,
    _HyperEdgeSegment splitPartner,
    _FreeArea area,
  ) {
    double areaCentre = areaCenter(area);

    splitSegment.outgoingCoords.clear();
    splitSegment.outgoingCoords.add(areaCentre);

    splitPartner.incomingCoords.clear();
    splitPartner.incomingCoords.add(areaCentre);

    _AreaRating rating = _AreaRating(0, 0);

    for (final dependency in segment.incomingDeps) {
      _HyperEdgeSegment otherSegment = dependency.source!;

      updateConsideringBothOrderings(rating, splitSegment, otherSegment);
      updateConsideringBothOrderings(rating, splitPartner, otherSegment);
    }

    for (final dependency in segment.outgoingDeps) {
      _HyperEdgeSegment otherSegment = dependency.target!;

      updateConsideringBothOrderings(rating, splitSegment, otherSegment);
      updateConsideringBothOrderings(rating, splitPartner, otherSegment);
    }

    rating.dependencies += 2;

    rating.crossings += countCrossingsForSingleOrdering(
      splitSegment,
      segment.splitBy!,
    );
    rating.crossings += countCrossingsForSingleOrdering(
      segment.splitBy!,
      splitPartner,
    );

    return rating;
  }

  void updateConsideringBothOrderings(
    _AreaRating rating,
    _HyperEdgeSegment s1,
    _HyperEdgeSegment s2,
  ) {
    int crossingsS1LeftOfS2 = countCrossingsForSingleOrdering(s1, s2);
    int crossingsS2LeftOfS1 = countCrossingsForSingleOrdering(s2, s1);

    if (crossingsS1LeftOfS2 == crossingsS2LeftOfS1) {
      if (crossingsS1LeftOfS2 > 0) {
        rating.dependencies += 2;
        rating.crossings += crossingsS1LeftOfS2;
      }
    } else {
      rating.dependencies += 1;
      rating.crossings += math.min(crossingsS1LeftOfS2, crossingsS2LeftOfS1);
    }
  }

  int countCrossingsForSingleOrdering(
    _HyperEdgeSegment left,
    _HyperEdgeSegment right,
  ) {
    return _Channel.countCrossings(
          left.outgoingCoords,
          right.startCoordinate,
          right.endCoordinate,
        ) +
        _Channel.countCrossings(
          right.incomingCoords,
          left.startCoordinate,
          left.endCoordinate,
        );
  }

  bool isBetter(
    _FreeArea currArea,
    _AreaRating currRating,
    _FreeArea bestArea,
    _AreaRating bestRating,
  ) {
    if (currRating.crossings < bestRating.crossings) {
      return true;
    } else if (currRating.crossings == bestRating.crossings) {
      if (currRating.dependencies < bestRating.dependencies) {
        return true;
      } else if (currRating.dependencies == bestRating.dependencies) {
        if (currArea.size > bestArea.size) {
          return true;
        }
      }
    }

    return false;
  }

  void useArea(
    List<_FreeArea> freeAreas,
    int usedAreaIndex,
    double criticalConflictThreshold,
  ) {
    _FreeArea oldArea = freeAreas[usedAreaIndex];
    freeAreas.removeAt(usedAreaIndex);

    if (oldArea.size / 2 >= criticalConflictThreshold) {
      int insertIndex = usedAreaIndex;

      double oldAreaCentre = areaCenter(oldArea);

      double newEnd1 = oldAreaCentre - criticalConflictThreshold;
      if (oldArea.startPosition <= oldAreaCentre - criticalConflictThreshold) {
        _FreeArea newArea1 = _FreeArea(oldArea.startPosition, newEnd1);
        freeAreas.insert(insertIndex++, newArea1);
      }

      double newStart2 = oldAreaCentre + criticalConflictThreshold;
      if (newStart2 <= oldArea.endPosition) {
        _FreeArea newArea2 = _FreeArea(newStart2, oldArea.endPosition);
        freeAreas.insert(insertIndex, newArea2);
      }
    }
  }

  double segmentCenter(_HyperEdgeSegment s) {
    return center(s.startCoordinate, s.endCoordinate);
  }

  double areaCenter(_FreeArea a) {
    return center(a.startPosition, a.endPosition);
  }

  double center(double p1, double p2) {
    return (p1 + p2) / 2;
  }
}

class _FreeArea {
  _FreeArea(this.startPosition, this.endPosition);
  final double startPosition, endPosition;
  double get size => endPosition - startPosition;
}

class _AreaRating {
  _AreaRating(this.dependencies, this.crossings);
  int dependencies, crossings;
}

abstract class _RoutingDirectionStrategy {
  final createdJunctionPoints = <(double, double)>{};
  void clearCreatedJunctionPoints() => createdJunctionPoints.clear();
  PortSide get sourcePortSide;
  PortSide get targetPortSide;
  double getPortPositionOnHyperNode(LPort port);
  void calculateBendPoints(
    _HyperEdgeSegment segment,
    double startPos,
    double edgeSpacing,
  );

  void addJunctionPointIfNecessary(
    LEdge edge,
    _HyperEdgeSegment segment,
    KVector pos,
    bool vertical,
  ) {
    double p = vertical ? pos.y : pos.x;

    if (createdJunctionPoints.contains((pos.x, pos.y))) {
      return;
    }

    bool pointInsideEdgeSegment =
        p > segment.startCoordinate && p < segment.endCoordinate;

    bool pointAtSegmentBoundary = false;
    if (segment.incomingCoords.isNotEmpty &&
        segment.outgoingCoords.isNotEmpty) {
      pointAtSegmentBoundary =
          pointAtSegmentBoundary ||
          (p - segment.incomingCoords.first).abs() < _Channel.tolerance &&
              (p - segment.outgoingCoords.first).abs() < _Channel.tolerance;

      pointAtSegmentBoundary =
          pointAtSegmentBoundary ||
          (p - segment.incomingCoords.last).abs() < _Channel.tolerance &&
              (p - segment.outgoingCoords.last).abs() < _Channel.tolerance;
    }

    if (pointInsideEdgeSegment || pointAtSegmentBoundary) {
      KVectorChain? points = edge.getProperty(junctionPoints);
      if (points == null) {
        points = KVectorChain();
        edge.setProperty(junctionPoints, points);
      }

      KVector jpoint = pos.clone();
      points.add(jpoint);
      createdJunctionPoints.add((jpoint.x, jpoint.y));
    }
  }
}

class _WestToEastRoutingStrategy extends _RoutingDirectionStrategy {
  double getPortPositionOnHyperNode(LPort port) {
    return port.node.position.y + port.position.y + port.anchor.y;
  }

  PortSide get sourcePortSide => PortSide.east;
  PortSide get targetPortSide => PortSide.west;
  void calculateBendPoints(
    _HyperEdgeSegment segment,
    double startPos,
    double edgeSpacing,
  ) {
    if (segment.isDummy) {
      return;
    }

    double segmentX = startPos + segment.routingSlot * edgeSpacing;

    for (final port in segment.ports) {
      double sourceY = port.absoluteAnchor.y;

      for (final edge in port.outgoingEdges) {
        if (!edge.isSelfLoop) {
          LPort target = edge.target!;
          double targetY = target.absoluteAnchor.y;

          if ((sourceY - targetY).abs() > _Channel.tolerance) {
            double currentX = segmentX;
            _HyperEdgeSegment currentSegment = segment;

            KVector bend = KVector(currentX, sourceY);
            edge.bendPoints.add(bend);
            addJunctionPointIfNecessary(edge, currentSegment, bend, true);

            _HyperEdgeSegment? splitPartner = segment.splitPartner;
            if (splitPartner != null) {
              double splitY = splitPartner.incomingCoords[0];

              bend = KVector(currentX, splitY);
              edge.bendPoints.add(bend);
              addJunctionPointIfNecessary(edge, currentSegment, bend, true);

              currentX = startPos + splitPartner.routingSlot * edgeSpacing;
              currentSegment = splitPartner;

              bend = KVector(currentX, splitY);
              edge.bendPoints.add(bend);
              addJunctionPointIfNecessary(edge, currentSegment, bend, true);
            }

            bend = KVector(currentX, targetY);
            edge.bendPoints.add(bend);
            addJunctionPointIfNecessary(edge, currentSegment, bend, true);
          }
        }
      }
    }
  }
}

class _NorthToSouthRoutingStrategy extends _RoutingDirectionStrategy {
  double getPortPositionOnHyperNode(LPort port) {
    return port.node.position.x + port.position.x + port.anchor.x;
  }

  PortSide get sourcePortSide => PortSide.south;
  PortSide get targetPortSide => PortSide.north;
  void calculateBendPoints(
    _HyperEdgeSegment segment,
    double startPos,
    double edgeSpacing,
  ) {
    if (segment.isDummy) {
      return;
    }

    double segmentY = startPos + segment.routingSlot * edgeSpacing;

    for (final port in segment.ports) {
      double sourceX = port.absoluteAnchor.x;

      for (final edge in port.outgoingEdges) {
        if (!edge.isSelfLoop) {
          LPort target = edge.target!;
          double targetX = target.absoluteAnchor.x;

          if ((sourceX - targetX).abs() > _Channel.tolerance) {
            double currentY = segmentY;
            _HyperEdgeSegment currentSegment = segment;

            KVector bend = KVector(sourceX, currentY);
            edge.bendPoints.add(bend);
            addJunctionPointIfNecessary(edge, currentSegment, bend, false);

            _HyperEdgeSegment? splitPartner = segment.splitPartner;
            if (splitPartner != null) {
              double splitX = splitPartner.incomingCoords[0];

              bend = KVector(splitX, currentY);
              edge.bendPoints.add(bend);
              addJunctionPointIfNecessary(edge, currentSegment, bend, false);

              currentY = startPos + splitPartner.routingSlot * edgeSpacing;
              currentSegment = splitPartner;

              bend = KVector(splitX, currentY);
              edge.bendPoints.add(bend);
              addJunctionPointIfNecessary(edge, currentSegment, bend, false);
            }

            bend = KVector(targetX, currentY);
            edge.bendPoints.add(bend);
            addJunctionPointIfNecessary(edge, currentSegment, bend, false);
          }
        }
      }
    }
  }
}

class _SouthToNorthRoutingStrategy extends _RoutingDirectionStrategy {
  double getPortPositionOnHyperNode(LPort port) {
    return port.node.position.x + port.position.x + port.anchor.x;
  }

  PortSide get sourcePortSide => PortSide.north;
  PortSide get targetPortSide => PortSide.south;
  void calculateBendPoints(
    _HyperEdgeSegment segment,
    double startPos,
    double edgeSpacing,
  ) {
    if (segment.isDummy) {
      return;
    }

    double segmentY = startPos - segment.routingSlot * edgeSpacing;

    for (final port in segment.ports) {
      double sourceX = port.absoluteAnchor.x;

      for (final edge in port.outgoingEdges) {
        if (!edge.isSelfLoop) {
          LPort target = edge.target!;
          double targetX = target.absoluteAnchor.x;

          if ((sourceX - targetX).abs() > _Channel.tolerance) {
            double currentY = segmentY;
            _HyperEdgeSegment currentSegment = segment;

            KVector bend = KVector(sourceX, currentY);
            edge.bendPoints.add(bend);
            addJunctionPointIfNecessary(edge, currentSegment, bend, false);

            _HyperEdgeSegment? splitPartner = segment.splitPartner;
            if (splitPartner != null) {
              double splitX = splitPartner.incomingCoords[0];

              bend = KVector(splitX, currentY);
              edge.bendPoints.add(bend);
              addJunctionPointIfNecessary(edge, currentSegment, bend, false);

              currentY = startPos - splitPartner.routingSlot * edgeSpacing;
              currentSegment = splitPartner;

              bend = KVector(splitX, currentY);
              edge.bendPoints.add(bend);
              addJunctionPointIfNecessary(edge, currentSegment, bend, false);
            }

            bend = KVector(targetX, currentY);
            edge.bendPoints.add(bend);
            addJunctionPointIfNecessary(edge, currentSegment, bend, false);
          }
        }
      }
    }
  }
}

class _HyperEdgeSegment {
  _HyperEdgeSegment(this.routingStrategy);
  final _RoutingDirectionStrategy routingStrategy;
  final ports = <LPort>[];
  int mark = 0,
      routingSlot = 0,
      inWeight = 0,
      outWeight = 0,
      criticalInWeight = 0,
      criticalOutWeight = 0;
  double startPosition = double.nan, endPosition = double.nan;
  double get startCoordinate => startPosition;
  double get endCoordinate => endPosition;
  final incomingCoords = <double>[], outgoingCoords = <double>[];
  final incomingDeps = <_HyperEdgeSegmentDependency>[],
      outgoingDeps = <_HyperEdgeSegmentDependency>[];
  _HyperEdgeSegment? splitBy, splitPartner;

  double get length {
    return endCoordinate - startCoordinate;
  }

  bool get representsHyperedge {
    return incomingCoords.length + outgoingCoords.length > 2;
  }

  bool get isDummy {
    return splitPartner != null && splitBy == null;
  }

  void addPortPositions(LPort port, Map<LPort, _HyperEdgeSegment> map) {
    map[port] = this;
    ports.add(port);
    double portPos = routingStrategy.getPortPositionOnHyperNode(port);

    if (port.side == routingStrategy.sourcePortSide) {
      insertSorted(incomingCoords, portPos);
    } else {
      insertSorted(outgoingCoords, portPos);
    }

    recomputeExtent();

    for (final otherPort in [
      for (final edge in port.incomingEdges) edge.source!,
      for (final edge in port.outgoingEdges) edge.target!,
    ]) {
      if (!map.containsKey(otherPort)) {
        addPortPositions(otherPort, map);
      }
    }
  }

  static void insertSorted(List<double> list, double value) {
    int index = 0;
    while (index < list.length) {
      double next = _float32(list[index++]);
      if (next == value) {
        return;
      } else if (next > value) {
        index--;
        break;
      }
    }
    list.insert(index, value);
  }

  void recomputeExtent() {
    startPosition = double.nan;
    endPosition = double.nan;

    _extend(incomingCoords);
    _extend(outgoingCoords);
  }

  void _extend(List<double> positions) {
    if (positions.isNotEmpty) {
      if (startPosition.isNaN) {
        startPosition = positions.first;
      } else {
        startPosition = math.min(startPosition, positions.first);
      }

      if (endPosition.isNaN) {
        endPosition = positions.last;
      } else {
        endPosition = math.max(endPosition, positions.last);
      }
    }
  }

  (_HyperEdgeSegment, _HyperEdgeSegment) simulateSplit() {
    _HyperEdgeSegment newSplit = _HyperEdgeSegment(routingStrategy);
    _HyperEdgeSegment newSplitPartner = _HyperEdgeSegment(routingStrategy);

    newSplit.incomingCoords.addAll(incomingCoords);
    newSplit.splitBy = splitBy;
    newSplit.splitPartner = newSplitPartner;
    newSplit.recomputeExtent();

    newSplitPartner.outgoingCoords.addAll(outgoingCoords);
    newSplitPartner.splitPartner = newSplit;
    newSplitPartner.recomputeExtent();

    return (newSplit, newSplitPartner);
  }

  _HyperEdgeSegment splitAt(double splitPosition) {
    final partner = _HyperEdgeSegment(routingStrategy);
    this.splitPartner = partner;
    partner.splitPartner = this;

    partner.outgoingCoords.addAll(outgoingCoords);
    this.outgoingCoords.clear();

    this.outgoingCoords.add(splitPosition);
    partner.incomingCoords.add(splitPosition);

    this.recomputeExtent();
    partner.recomputeExtent();

    while (incomingDeps.isNotEmpty) {
      incomingDeps[0].remove();
    }

    while (outgoingDeps.isNotEmpty) {
      outgoingDeps[0].remove();
    }

    return partner;
  }
}

enum _DependencyType { regular, critical }

class _HyperEdgeSegmentDependency {
  _HyperEdgeSegmentDependency(
    this.type,
    _HyperEdgeSegment source,
    _HyperEdgeSegment target,
    this.weight,
  ) {
    setSource(source);
    setTarget(target);
  }
  final _DependencyType type;
  final int weight;
  _HyperEdgeSegment? source, target;

  static _HyperEdgeSegmentDependency createRegular(
    _HyperEdgeSegment source,
    _HyperEdgeSegment target,
    int weight,
  ) {
    return _HyperEdgeSegmentDependency(
      _DependencyType.regular,
      source,
      target,
      weight,
    );
  }

  static _HyperEdgeSegmentDependency createCritical(
    _HyperEdgeSegment source,
    _HyperEdgeSegment target,
  ) {
    return _HyperEdgeSegmentDependency(
      _DependencyType.critical,
      source,
      target,
      1,
    );
  }

  void remove() {
    setSource(null);
    setTarget(null);
  }

  void reverse() {
    _HyperEdgeSegment? oldSource = source;
    _HyperEdgeSegment? oldTarget = target;

    setSource(oldTarget);
    setTarget(oldSource);
  }

  void setSource(_HyperEdgeSegment? newSource) {
    if (source != null) {
      source!.outgoingDeps.remove(this);
    }

    source = newSource;

    if (source != null) {
      source!.outgoingDeps.add(this);
    }
  }

  void setTarget(_HyperEdgeSegment? newTarget) {
    if (target != null) {
      target!.incomingDeps.remove(this);
    }

    target = newTarget;

    if (target != null) {
      target!.incomingDeps.add(this);
    }
  }
}
