// SPDX-License-Identifier: EPL-2.0 OR GPL-3.0-or-later
// Generated from Eclipse Layout Kernel 0.12.2.
part of '../intermediate_selfloops.dart';

class SelfLoopHolder {
  SelfLoopHolder(this.node);
  final LNode node;
  final List<SelfHyperLoop> loops = [];
  final Map<LPort, SelfLoopPort> portMap = {};
  final slotCounts = List.filled(PortSide.values.length, 0);
  bool portsHidden = false;

  static SelfLoopHolder install(LNode lNode) {
    assert(needsSelfLoopProcessing(lNode));
    SelfLoopHolder holder = SelfLoopHolder(lNode);
    lNode.setProperty(selfLoopHolder, holder);
    holder.initialize();
    return holder;
  }

  static bool needsSelfLoopProcessing(LNode lNode) {
    if (lNode.type != NodeType.normal) {
      return false;
    }
    return lNode.outgoingEdges.any((edge) => edge.isSelfLoop);
  }

  void initialize() {
    List<SelfLoopEdge> slEdges = [];
    for (final lEdge in node.outgoingEdges) {
      if (lEdge.isSelfLoop) {
        slEdges.add(
          SelfLoopEdge(
            lEdge,
            selfLoopPortFor(lEdge.source!),
            selfLoopPortFor(lEdge.target!),
          ),
        );
      }
    }
    for (final slPort in portMap.values) {
      slPort.port.id = 0;
    }
    for (final slPort in portMap.values) {
      if (slPort.port.id == 0) {
        loops.add(initializeHyperLoop(slPort));
      }
    }
  }

  SelfLoopPort selfLoopPortFor(LPort lport) {
    if (!portMap.containsKey(lport)) {
      portMap[lport] = SelfLoopPort(lport);
    }
    return portMap[lport]!;
  }

  SelfHyperLoop initializeHyperLoop(SelfLoopPort slPort) {
    SelfHyperLoop slLoop = SelfHyperLoop(this);
    Queue<SelfLoopPort> bfsQueue = Queue();
    bfsQueue.add(slPort);
    while (!bfsQueue.isEmpty) {
      SelfLoopPort currentSLPort = bfsQueue.removeFirst();
      currentSLPort.port.id = 1;
      for (final slEdge in currentSLPort.outgoing) {
        slLoop.addSelfLoopEdge(slEdge);
        SelfLoopPort slTargetPort = slEdge.target;
        if (slTargetPort.port.id == 0) {
          bfsQueue.add(slTargetPort);
        }
      }
      for (final slEdge in currentSLPort.incoming) {
        slLoop.addSelfLoopEdge(slEdge);
        SelfLoopPort slSourcePort = slEdge.source;
        if (slSourcePort.port.id == 0) {
          bfsQueue.add(slSourcePort);
        }
      }
    }
    return slLoop;
  }
}

SelfLoopType _loopType(Set<PortSide> portSides) {
  if (portSides.contains(PortSide.undefined)) {
    throw ArgumentError("Port sides must not contain UNDEFINED");
  }
  switch (portSides.length) {
    case 1:
      return SelfLoopType.oneSide;
    case 2:
      bool eastWest =
          portSides.contains(PortSide.east) &&
          portSides.contains(PortSide.west);
      bool northSouth =
          portSides.contains(PortSide.north) &&
          portSides.contains(PortSide.south);
      if (eastWest || northSouth) {
        return SelfLoopType.twoSidesOpposing;
      } else {
        return SelfLoopType.twoSidesCorner;
      }
    case 3:
      return SelfLoopType.threeSides;
    case 4:
      return SelfLoopType.fourSides;
    default:
      throw StateError("Self-loop has no ports");
  }
}

class SelfHyperLoop {
  SelfHyperLoop(this.holder);
  final SelfLoopHolder holder;
  final List<SelfLoopPort> ports = [];
  final Set<SelfLoopEdge> edges = {};
  SelfHyperLoopLabels? labels;
  late SelfLoopType type;
  final Map<PortSide, List<SelfLoopPort>> portsBySide = {};
  List<SelfLoopPort> onSide(PortSide side) => portsBySide[side] ?? [];
  late SelfLoopPort leftmost, rightmost;
  final occupied = <PortSide>{};
  final routingSlot = List.filled(PortSide.values.length, 0);
  int getRoutingSlot(PortSide side) => routingSlot[side.index];

  void addSelfLoopEdge(SelfLoopEdge slEdge) {
    if (edges.add(slEdge)) {
      slEdge.loop = this;
      SelfLoopPort slSource = slEdge.source;
      if (!ports.contains(slSource)) {
        ports.add(slSource);
      }
      SelfLoopPort slTarget = slEdge.target;
      if (!ports.contains(slTarget)) {
        ports.add(slTarget);
      }
      List<LLabel> lLabels = slEdge.edge.labels;
      if (!lLabels.isEmpty) {
        if (labels == null) {
          labels = SelfHyperLoopLabels(this);
        }
        labels!.addLLabels(lLabels);
      }
    }
  }

  void computePortsPerSide() {
    assert(portsBySide.isEmpty);
    for (final slPort in ports) {
      PortSide portSide = slPort.port.side;
      assert(portSide != PortSide.undefined);
      portsBySide.putIfAbsent(portSide, () => []).add(slPort);
    }
    type = _loopType(portsBySide.keys.toSet());
  }

  void setRoutingSlot(PortSide portSide, int slot) {
    routingSlot[portSide.index] = slot;
    final slotCount = holder.slotCounts;
    slotCount[portSide.index] = math.max(slotCount[portSide.index], slot + 1);
  }
}

class PortSideAssigner {
  void assignPortSides(SelfLoopHolder slHolder) {
    assert(!slHolder.node.getProperty(loopPortConstraints).isSideFixed);
    switch (slHolder.node.getProperty(loopDistribution)) {
      case SelfLoopDistributionStrategy.north:
        assignToNorthSide(slHolder);
        break;
      case SelfLoopDistributionStrategy.northSouth:
        assignToNorthOrSouthSide(slHolder);
        break;
      case SelfLoopDistributionStrategy.equally:
        assignToAllSides(slHolder);
        break;
    }
    assert(
      slHolder.portMap.keys.every((lPort) => lPort.side != PortSide.undefined),
    );
  }

  void assignToNorthSide(SelfLoopHolder slHolder) {
    slHolder.loops
        .expand((slLoop) => hiddenSelfLoopPortStream(slLoop))
        .map((slPort) => slPort.port)
        .forEach((lPort) => lPort.setSide(PortSide.north));
  }

  void assignToNorthOrSouthSide(SelfLoopHolder slHolder) {
    int northPorts = 0;
    int southPorts = 0;
    for (final slLoop in slHolder.loops) {
      List<SelfLoopPort> slHiddenPorts = hiddenSelfLoopPortStream(
        slLoop,
      ).toList();
      late PortSide newPortSide;
      if (northPorts <= southPorts) {
        newPortSide = PortSide.north;
        northPorts += slHiddenPorts.length;
      } else if (southPorts < northPorts) {
        newPortSide = PortSide.south;
        southPorts += slHiddenPorts.length;
      }
      final PortSide finalNewPortSide = newPortSide;
      slHiddenPorts
          .map((slPort) => slPort.port)
          .forEach((lPort) => lPort.setSide(finalNewPortSide));
    }
  }

  void assignToAllSides(SelfLoopHolder slHolder) {
    List<SelfHyperLoop> slSortedLoops = slHolder.loops.toList();
    slSortedLoops.stableSort(
      (slLoop1, slLoop2) =>
          _compare(slLoop2.ports.length, slLoop1.ports.length),
    );
    final assignmentTargets = _distributionTargets;
    int currLoop = 0;
    for (final slLoop in slSortedLoops) {
      final currTarget = assignmentTargets[currLoop % assignmentTargets.length];
      assignToTarget(slLoop, currTarget);
      currLoop++;
    }
  }

  void assignToTarget(SelfHyperLoop slLoop, (PortSide, PortSide) target) {
    List<SelfLoopPort> slPorts = slLoop.ports;
    if (target.$1 != target.$2) {
      slPorts.stableSort(
        (slPort1, slPort2) =>
            _compare(slPort1.port.netFlow, slPort2.port.netFlow),
      );
    }
    int secondHalfStartIndex = slPorts.length ~/ 2;
    for (int i = 0; i < secondHalfStartIndex; i++) {
      SelfLoopPort slPort = slPorts[i];
      if (slPort.hidden) {
        slPort.port.setSide(target.$1);
      }
    }
    for (int i = secondHalfStartIndex; i < slPorts.length; i++) {
      SelfLoopPort slPort = slPorts[i];
      if (slPort.hidden) {
        slPort.port.setSide(target.$2);
      }
    }
  }

  Iterable<SelfLoopPort> hiddenSelfLoopPortStream(SelfHyperLoop slLoop) {
    return slLoop.ports.where((slPort) => slPort.hidden);
  }
}

final _distributionTargets = [
  (PortSide.north, PortSide.north),
  (PortSide.south, PortSide.south),
  (PortSide.east, PortSide.east),
  (PortSide.west, PortSide.west),
  (PortSide.west, PortSide.north),
  (PortSide.north, PortSide.east),
  (PortSide.south, PortSide.west),
  (PortSide.east, PortSide.south),
];

class PortRestorer {
  final targetAreas = <(PortSide, PortSideArea), List<SelfLoopPort>>{};
  late Map<SelfLoopType, List<SelfHyperLoop>> slLoopsByType;
  void restorePorts(SelfLoopHolder slHolder) {
    initTargetAreas();
    slLoopsByType = gatherSelfLoopsByType(slHolder);
    processOneSideLoops(slHolder.node.getProperty(loopOrdering));
    processTwoSideCornerLoops();
    processThreeSideLoops();
    processFourSideLoops();
    processTwoSideOpposingLoops();
    mergePorts(slHolder);
    targetAreas.values
        .expand((slPortList) => slPortList)
        .forEach((slPort) => slPort.hidden = false);
    slHolder.portsHidden = false;
    slLoopsByType.clear();
  }

  void initTargetAreas() {
    targetAreas.clear();
    for (final side in PortSide.values) {
      for (final area in PortSideArea.values) {
        targetAreas[(side, area)] = [];
      }
    }
  }

  Map<SelfLoopType, List<SelfHyperLoop>> gatherSelfLoopsByType(
    SelfLoopHolder slHolder,
  ) {
    Map<SelfLoopType, List<SelfHyperLoop>> loops = {
      for (final type in SelfLoopType.values) type: [],
    };
    slHolder.loops.forEach((slLoop) => loops[slLoop.type]!.add(slLoop));
    return loops;
  }

  void processOneSideLoops(SelfLoopOrderingStrategy ordering) {
    if (ordering == SelfLoopOrderingStrategy.reverseStacked) {
      slLoopsByType[SelfLoopType.oneSide] = slLoopsByType[SelfLoopType.oneSide]!
          .reversed
          .toList();
    }
    for (final slLoop in slLoopsByType[SelfLoopType.oneSide]!) {
      PortSide side = slLoop.ports[0].port.side;
      List<SelfLoopPort> sortedPorts = slLoop.ports.toList();
      sortedPorts.stableSort(
        (slPort1, slPort2) => _compare(slPort1.netFlow, slPort2.netFlow),
      );
      switch (ordering) {
        case SelfLoopOrderingStrategy.sequenced:
          addHiddenPorts(
            sortedPorts,
            side,
            PortSideArea.middle,
            AddMode.append,
          );
          break;
        case SelfLoopOrderingStrategy.reverseStacked:
        case SelfLoopOrderingStrategy.stacked:
          int splitIndex = computePortListSplitIndex(sortedPorts);
          addHiddenPorts(
            sortedPorts.sublist(0, splitIndex),
            side,
            PortSideArea.middle,
            AddMode.prepend,
          );
          addHiddenPorts(
            sortedPorts.sublist(splitIndex, sortedPorts.length),
            side,
            PortSideArea.middle,
            AddMode.append,
          );
          break;
      }
    }
  }

  int computePortListSplitIndex(List<SelfLoopPort> sortedPorts) {
    int positiveNetFlowIndex = 0;
    for (; positiveNetFlowIndex < sortedPorts.length; positiveNetFlowIndex++) {
      if (sortedPorts[positiveNetFlowIndex].netFlow > 0) {
        break;
      }
    }
    if (positiveNetFlowIndex > 0 &&
        positiveNetFlowIndex < sortedPorts.length - 1) {
      return positiveNetFlowIndex;
    }
    int nonNegativeNetFlowIndex = 0;
    for (
      ;
      nonNegativeNetFlowIndex < sortedPorts.length;
      nonNegativeNetFlowIndex++
    ) {
      if (sortedPorts[nonNegativeNetFlowIndex].netFlow >= 0) {
        break;
      }
    }
    if (nonNegativeNetFlowIndex > 0 &&
        nonNegativeNetFlowIndex < sortedPorts.length - 1) {
      return nonNegativeNetFlowIndex;
    }
    return sortedPorts.length ~/ 2;
  }

  void processTwoSideCornerLoops() {
    for (final slLoop in slLoopsByType[SelfLoopType.twoSidesCorner]!) {
      List<PortSide> sides = sortedTwoSideLoopPortSides(slLoop);
      addToTargetArea(slLoop, sides[0], PortSideArea.end, AddMode.prepend);
      addToTargetArea(slLoop, sides[1], PortSideArea.start, AddMode.append);
    }
  }

  void processTwoSideOpposingLoops() {
    for (final slLoop in slLoopsByType[SelfLoopType.twoSidesOpposing]!) {
      List<PortSide> sides = sortedTwoSideLoopPortSides(slLoop);
      addToTargetArea(slLoop, sides[0], PortSideArea.end, AddMode.prepend);
      addToTargetArea(slLoop, sides[1], PortSideArea.start, AddMode.append);
    }
  }

  static List<PortSide> sortedTwoSideLoopPortSides(SelfHyperLoop slLoop) {
    List<PortSide> sides = slLoop.portsBySide.keys.toSet().toList();
    sides.stableSort((a, b) => a.index.compareTo(b.index));
    assert(sides.length == 2);
    if (sides[0] == PortSide.north && sides[1] == PortSide.west) {
      sides[0] = PortSide.west;
      sides[1] = PortSide.north;
    }
    return sides;
  }

  void processThreeSideLoops() {
    for (final slLoop in slLoopsByType[SelfLoopType.threeSides]!) {
      List<PortSide> sides = determineLoopConstellation(slLoop);
      addToTargetArea(slLoop, sides[0], PortSideArea.end, AddMode.prepend);
      addToTargetArea(slLoop, sides[1], PortSideArea.middle, AddMode.append);
      addToTargetArea(slLoop, sides[2], PortSideArea.start, AddMode.append);
    }
  }

  List<PortSide> determineLoopConstellation(SelfHyperLoop slLoop) {
    Set<PortSide> portSides = slLoop.portsBySide.keys.toSet();
    if (!portSides.contains(PortSide.north)) {
      return [PortSide.east, PortSide.south, PortSide.west];
    } else if (!portSides.contains(PortSide.east)) {
      return [PortSide.south, PortSide.west, PortSide.north];
    } else if (!portSides.contains(PortSide.south)) {
      return [PortSide.west, PortSide.north, PortSide.east];
    } else if (!portSides.contains(PortSide.west)) {
      return [PortSide.north, PortSide.east, PortSide.south];
    } else {
      assert(false);
      throw StateError("Expected three occupied sides");
    }
  }

  void processFourSideLoops() {
    for (final slLoop in slLoopsByType[SelfLoopType.fourSides]!) {
      for (final side in slLoop.portsBySide.keys.toSet()) {
        addToTargetArea(slLoop, side, PortSideArea.middle, AddMode.append);
      }
    }
  }

  void addToTargetArea(
    SelfHyperLoop slLoop,
    PortSide portSide,
    PortSideArea area,
    AddMode addMode,
  ) {
    addHiddenPorts(slLoop.onSide(portSide), portSide, area, addMode);
  }

  void addHiddenPorts(
    Iterable<SelfLoopPort> slPorts,
    PortSide portSide,
    PortSideArea area,
    AddMode addMode,
  ) {
    List<SelfLoopPort> hiddenPorts = slPorts
        .where((slPort) => slPort.hidden)
        .toList();
    hiddenPorts = hiddenPorts.reversed.toList();
    List<SelfLoopPort> targetArea = targetAreas[(portSide, area)]!;
    if (addMode == AddMode.prepend) {
      targetArea.insertAll(0, hiddenPorts);
    } else {
      targetArea.addAll(hiddenPorts);
    }
  }

  void mergePorts(SelfLoopHolder slHolder) {
    LNode lNode = slHolder.node;
    List<LPort> oldPortList = lNode.ports.toList();
    int nextOldPortIndex = 0;
    List<LPort> newPortList = lNode.ports;
    newPortList.clear();
    addAll(targetAreas[(PortSide.north, PortSideArea.start)]!, lNode);
    nextOldPortIndex = addAllThat(
      oldPortList,
      nextOldPortIndex,
      (lPort) =>
          lPort.side == PortSide.north &&
          isNorthSouthPortWithWestOrWestEastConnections(lPort),
      newPortList,
    );
    addAll(targetAreas[(PortSide.north, PortSideArea.middle)]!, lNode);
    nextOldPortIndex = addAllThat(
      oldPortList,
      nextOldPortIndex,
      (lPort) => lPort.side == PortSide.north,
      newPortList,
    );
    addAll(targetAreas[(PortSide.north, PortSideArea.end)]!, lNode);
    addAll(targetAreas[(PortSide.east, PortSideArea.start)]!, lNode);
    addAll(targetAreas[(PortSide.east, PortSideArea.middle)]!, lNode);
    nextOldPortIndex = addAllThat(
      oldPortList,
      nextOldPortIndex,
      (lPort) => lPort.side == PortSide.east,
      newPortList,
    );
    addAll(targetAreas[(PortSide.east, PortSideArea.end)]!, lNode);
    addAll(targetAreas[(PortSide.south, PortSideArea.start)]!, lNode);
    nextOldPortIndex = addAllThat(
      oldPortList,
      nextOldPortIndex,
      (lPort) =>
          lPort.side == PortSide.south &&
          isNorthSouthPortWithEastConnections(lPort),
      newPortList,
    );
    addAll(targetAreas[(PortSide.south, PortSideArea.middle)]!, lNode);
    nextOldPortIndex = addAllThat(
      oldPortList,
      nextOldPortIndex,
      (lPort) => lPort.side == PortSide.south,
      newPortList,
    );
    addAll(targetAreas[(PortSide.south, PortSideArea.end)]!, lNode);
    addAll(targetAreas[(PortSide.west, PortSideArea.start)]!, lNode);
    nextOldPortIndex = addAllThat(
      oldPortList,
      nextOldPortIndex,
      (lPort) => lPort.side == PortSide.west,
      newPortList,
    );
    addAll(targetAreas[(PortSide.west, PortSideArea.middle)]!, lNode);
    addAll(targetAreas[(PortSide.west, PortSideArea.end)]!, lNode);
    assert(
      newPortList.length >= oldPortList.length &&
          newPortList.length >= slHolder.portMap.length,
    );
    assert(!slHolder.portsHidden || newPortList.length > oldPortList.length);
  }

  void addAll(List<SelfLoopPort> slPorts, LNode lNode) {
    slPorts
        .map((slPort) => slPort.port)
        .forEach((lPort) => lNode.ports.add(lPort));
  }

  int addAllThat(
    List<LPort> lPorts,
    int fromIndex,
    bool Function(LPort) condition,
    List<LPort> target,
  ) {
    for (int i = fromIndex; i < lPorts.length; i++) {
      LPort lPort = lPorts[i];
      if (condition(lPort)) {
        target.add(lPort);
      } else {
        return i;
      }
    }
    return lPorts.length;
  }

  bool isNorthSouthPortWithWestOrWestEastConnections(LPort lPort) {
    Set<PortSide> connections = northSouthPortConnectionSides(lPort);
    bool eastConnections = connections.contains(PortSide.east);
    bool westConnections = connections.contains(PortSide.west);
    return westConnections || (westConnections && eastConnections);
  }

  bool isNorthSouthPortWithEastConnections(LPort lPort) {
    Set<PortSide> connections = northSouthPortConnectionSides(lPort);
    return connections.contains(PortSide.east);
  }

  Set<PortSide> northSouthPortConnectionSides(LPort lPort) {
    Set<PortSide> connectionSides = <PortSide>{};
    final dummy = lPort.getProperty(portDummy);
    if (dummy != null) {
      for (final dummyLPort in dummy.ports) {
        if (dummyLPort.getProperty(northSouthOriginPort) == lPort) {
          if (dummyLPort.connectedEdges.isNotEmpty) {
            connectionSides.add(dummyLPort.side);
          }
        }
      }
    }
    return connectionSides;
  }
}

class RoutingDirector {
  List<int>? portPenalties;
  void determineLoopRoutes(SelfLoopHolder slHolder) {
    assignPortIds(slHolder.node.ports);
    sortHyperLoopPortLists(slHolder);
    for (final slLoop in slHolder.loops) {
      switch (slLoop.type) {
        case SelfLoopType.oneSide:
          determineOneSideLoopRoutes(slLoop);
          break;
        case SelfLoopType.twoSidesCorner:
          determineTwoSideCornerLoopRoutes(slLoop);
          break;
        case SelfLoopType.twoSidesOpposing:
          determineTwoSideOpposingLoopRoutes(slLoop);
          break;
        case SelfLoopType.threeSides:
          determineThreeSideLoopRoutes(slLoop);
          break;
        case SelfLoopType.fourSides:
          determineFourSideLoopRoutes(slLoop);
          break;
      }
      computeOccupiedPortSides(slLoop);
    }
    portPenalties = null;
  }

  void assignPortIds(List<LPort> lPorts) {
    for (int i = 0; i < lPorts.length; i++) {
      lPorts[i].id = i;
    }
  }

  void sortHyperLoopPortLists(SelfLoopHolder slHolder) {
    slHolder.loops
        .map((slLoop) => slLoop.ports)
        .forEach(
          (slPorts) =>
              slPorts.stableSort((a, b) => a.port.id.compareTo(b.port.id)),
        );
  }

  void computeOccupiedPortSides(SelfHyperLoop slLoop) {
    PortSide currPortSide = slLoop.leftmost.port.side;
    PortSide targetSide = slLoop.rightmost.port.side;
    while (currPortSide != targetSide) {
      slLoop.occupied.add(currPortSide);
      currPortSide = currPortSide.clockwise;
    }
    slLoop.occupied.add(currPortSide);
  }

  void determineOneSideLoopRoutes(SelfHyperLoop slLoop) {
    PortSide side = slLoop.ports[0].port.side;
    assignLeftmostRightmostPorts(slLoop, side, side);
  }

  void determineTwoSideCornerLoopRoutes(SelfHyperLoop slLoop) {
    List<PortSide> sides = PortRestorer.sortedTwoSideLoopPortSides(slLoop);
    assignLeftmostRightmostPorts(slLoop, sides[0], sides[1]);
  }

  void determineTwoSideOpposingLoopRoutes(SelfHyperLoop slLoop) {
    List<PortSide> sides = PortRestorer.sortedTwoSideLoopPortSides(slLoop);
    assert(sides.length == 2);
    SelfLoopHolder slHolder = slLoop.holder;
    SelfLoopPort option1LeftmostPort = lowestPortOnSide(slLoop, sides[0]);
    SelfLoopPort option1RightmostPort = highestPortOnSide(slLoop, sides[1]);
    int option1Penalty = computeEdgePenalty(
      slHolder,
      option1LeftmostPort,
      option1RightmostPort,
    );
    SelfLoopPort option2LeftmostPort = lowestPortOnSide(slLoop, sides[1]);
    SelfLoopPort option2RightmostPort = highestPortOnSide(slLoop, sides[0]);
    int option2Penalty = computeEdgePenalty(
      slHolder,
      option2LeftmostPort,
      option2RightmostPort,
    );
    if (option1Penalty <= option2Penalty) {
      slLoop.leftmost = option1LeftmostPort;
      slLoop.rightmost = option1RightmostPort;
    } else {
      slLoop.leftmost = option2LeftmostPort;
      slLoop.rightmost = option2RightmostPort;
    }
  }

  void determineThreeSideLoopRoutes(SelfHyperLoop slLoop) {
    late PortSide leftmostSide;
    late PortSide rightmostSide;
    switch (computeMissingPortSide(slLoop)) {
      case PortSide.north:
        leftmostSide = PortSide.east;
        rightmostSide = PortSide.west;
        break;
      case PortSide.east:
        leftmostSide = PortSide.south;
        rightmostSide = PortSide.north;
        break;
      case PortSide.south:
        leftmostSide = PortSide.west;
        rightmostSide = PortSide.east;
        break;
      case PortSide.west:
        leftmostSide = PortSide.north;
        rightmostSide = PortSide.south;
        break;
      default:
        assert(false);
    }
    assignLeftmostRightmostPorts(slLoop, leftmostSide, rightmostSide);
  }

  PortSide computeMissingPortSide(SelfHyperLoop slLoop) {
    Set<PortSide> sides = slLoop.portsBySide.keys.toSet();
    assert(sides.length == 3);
    assert(!sides.contains(PortSide.undefined));
    for (final side in PortSide.values) {
      if (side != PortSide.undefined && !sides.contains(side)) {
        return side;
      }
    }
    assert(false);
    throw StateError("All four sides occupied");
  }

  void determineFourSideLoopRoutes(SelfHyperLoop slLoop) {
    List<SelfLoopPort> sortedSLPorts = slLoop.ports;
    SelfLoopHolder slHolder = slLoop.holder;
    SelfLoopPort worstLeftPort = sortedSLPorts[sortedSLPorts.length - 1];
    SelfLoopPort worstRightPort = sortedSLPorts[0];
    int worstPenalty = computeEdgePenalty(
      slHolder,
      worstLeftPort,
      worstRightPort,
    );
    for (
      int rightPortIndex = 1;
      rightPortIndex < sortedSLPorts.length;
      rightPortIndex++
    ) {
      SelfLoopPort currLeftPort = sortedSLPorts[rightPortIndex - 1];
      SelfLoopPort currRightPort = sortedSLPorts[rightPortIndex];
      int currPenalty = computeEdgePenalty(
        slHolder,
        currLeftPort,
        currRightPort,
      );
      if (currPenalty > worstPenalty) {
        worstLeftPort = currLeftPort;
        worstRightPort = currRightPort;
        worstPenalty = currPenalty;
      }
    }
    slLoop.leftmost = worstRightPort;
    slLoop.rightmost = worstLeftPort;
  }

  void assignLeftmostRightmostPorts(
    SelfHyperLoop slLoop,
    PortSide leftmostSide,
    PortSide rightmostSide,
  ) {
    slLoop.leftmost = lowestPortOnSide(slLoop, leftmostSide);
    slLoop.rightmost = highestPortOnSide(slLoop, rightmostSide);
  }

  SelfLoopPort lowestPortOnSide(SelfHyperLoop slLoop, PortSide side) {
    return slLoop.onSide(side).reduce((a, b) => a.port.id < b.port.id ? a : b);
  }

  SelfLoopPort highestPortOnSide(SelfHyperLoop slLoop, PortSide side) {
    return slLoop.onSide(side).reduce((a, b) => a.port.id > b.port.id ? a : b);
  }

  int computeEdgePenalty(
    SelfLoopHolder slHolder,
    SelfLoopPort leftmostPort,
    SelfLoopPort rightmostPort,
  ) {
    if (portPenalties == null) {
      computePenalties(slHolder);
    }
    int portCount = slHolder.node.ports.length;
    int leftmostPortId = leftmostPort.port.id;
    int rightmostPortId = rightmostPort.port.id;
    int leftOfRightmostPortId = rightmostPortId - 1;
    if (leftOfRightmostPortId < 0) {
      leftOfRightmostPortId = portCount - 1;
    }
    if (leftmostPortId <= leftOfRightmostPortId) {
      return portPenalties![leftOfRightmostPortId] -
          portPenalties![leftmostPortId];
    } else {
      return portPenalties![portCount - 1] -
          portPenalties![leftmostPortId] +
          portPenalties![leftOfRightmostPortId];
    }
  }

  void computePenalties(SelfLoopHolder slHolder) {
    List<LPort> ports = slHolder.node.ports;
    portPenalties = List.filled(ports.length, 0);
    int penaltySum = 0;
    for (int i = 0; i < ports.length; i++) {
      LPort currPort = ports[i];
      if (currPort.incomingEdges.isEmpty && currPort.outgoingEdges.isEmpty) {
        penaltySum += 1;
      } else {
        penaltySum += 3;
      }
      portPenalties![i] = penaltySum;
    }
  }
}

class SelfHyperLoopLabels {
  SelfHyperLoopLabels(SelfHyperLoop loop)
    : horizontal = !loop.holder.node.graph.getProperty(labelTranspose),
      labelLabelSpacing = _spacing(loop.holder.node, labelStackSpacing);
  bool horizontal;
  double labelLabelSpacing;
  final labels = <LLabel>[];
  int id = 0;
  final size = KVector(), position = KVector();
  late PortSide side;
  late Alignment alignment;
  SelfLoopPort? reference;

  void addLLabels(Iterable<LLabel> newLLabels) {
    for (final newLLabel in newLLabels) {
      labels.add(newLLabel);
      updateSize(newLLabel);
    }
  }

  void updateSize(LLabel newLLabel) {
    assert(labels[labels.length - 1] == newLLabel);
    KVector newLLabelSize = newLLabel.size;
    if (horizontal) {
      size.x = math.max(size.x, newLLabelSize.x);
      size.y += newLLabelSize.y;
      if (labels.length > 1) {
        size.y += labelLabelSpacing;
      }
    } else {
      size.x += newLLabelSize.x;
      size.y = math.max(size.y, newLLabelSize.y);
      if (labels.length > 1) {
        size.x += labelLabelSpacing;
      }
    }
  }

  void applyPlacement(KVector offset) {
    if (horizontal) {
      applyPlacementForHorizontalLayout(offset);
    } else {
      applyPlacementVerticalForVerticalLayout(offset);
    }
  }

  void applyPlacementForHorizontalLayout(KVector offset) {
    double x = position.x;
    double y = position.y;
    for (final lLabel in labels) {
      KVector labelPos = lLabel.position;
      if (alignment == Alignment.left || side == PortSide.east) {
        labelPos.x = x;
      } else if (alignment == Alignment.right || side == PortSide.west) {
        labelPos.x = x + size.x - lLabel.size.x;
      } else {
        labelPos.x = x + (size.x - lLabel.size.x) / 2;
      }
      labelPos.y = y;
      labelPos.add(offset);
      y += lLabel.size.y + labelLabelSpacing;
    }
  }

  void applyPlacementVerticalForVerticalLayout(KVector offset) {
    double x = position.x;
    double y = position.y;
    for (final lLabel in labels) {
      KVector labelPos = lLabel.position;
      labelPos.x = x;
      if (side == PortSide.north) {
        labelPos.y = y + size.y - lLabel.size.y;
      } else {
        labelPos.y = y;
      }
      labelPos.add(offset);
      x += lLabel.size.x + labelLabelSpacing;
    }
  }
}

class LabelPlacer {
  void placeLabels(SelfLoopHolder slHolder) {
    assignSideAndAlignment(slHolder);
    for (final slLoop in slHolder.loops) {
      if (slLoop.labels != null) {
        computeCoordinates(slLoop);
      }
    }
  }

  void assignSideAndAlignment(SelfLoopHolder slHolder) {
    List<SelfHyperLoop>? northernOneSidedSLLoops;
    List<SelfHyperLoop>? southernOneSidedSLLoops;
    SelfLoopOrderingStrategy orderingStrategy = slHolder.node.getProperty(
      loopOrdering,
    );
    if (orderingStrategy == SelfLoopOrderingStrategy.sequenced) {
      northernOneSidedSLLoops = [];
      southernOneSidedSLLoops = [];
    }
    for (final slLoop in slHolder.loops) {
      final slLabels = slLoop.labels;
      if (slLabels == null) {
        continue;
      }
      assert(!slLabels.labels.isEmpty);
      switch (slLoop.type) {
        case SelfLoopType.oneSide:
          PortSide loopSide = slLoop.occupied.first;
          if (orderingStrategy == SelfLoopOrderingStrategy.sequenced &&
              (loopSide == PortSide.north)) {
            northernOneSidedSLLoops!.add(slLoop);
          } else if (orderingStrategy == SelfLoopOrderingStrategy.sequenced &&
              (loopSide == PortSide.south)) {
            southernOneSidedSLLoops!.add(slLoop);
          } else {
            assignOneSidedSimpleSideAndAlignment(slLoop, loopSide);
          }
          break;
        case SelfLoopType.twoSidesCorner:
          assignTwoSidesCornerSideAndAlignment(slLoop);
          break;
        case SelfLoopType.twoSidesOpposing:
        case SelfLoopType.threeSides:
          assignTwoSidesOpposingAndThreeSidesSideAndAlignment(slLoop);
          break;
        case SelfLoopType.fourSides:
          assignFourSidesSideAndAlignment(slLoop);
          break;
      }
    }
    if (northernOneSidedSLLoops != null) {
      if (!northernOneSidedSLLoops.isEmpty) {
        assignOneSidedSequencedSideAndAlignment(
          northernOneSidedSLLoops,
          PortSide.north,
        );
      }
      if (!southernOneSidedSLLoops!.isEmpty) {
        assignOneSidedSequencedSideAndAlignment(
          southernOneSidedSLLoops,
          PortSide.south,
        );
      }
    }
  }

  void assignOneSidedSimpleSideAndAlignment(
    SelfHyperLoop slLoop,
    PortSide loopSide,
  ) {
    for (final label in slLoop.labels!.labels) {
      label.setProperty(loopInlineLabel, false);
    }
    switch (loopSide) {
      case PortSide.east:
      case PortSide.west:
        SelfLoopPort topmostPort = slLoop.leftmost;
        if (slLoop.rightmost.port.position.y < topmostPort.port.position.y) {
          topmostPort = slLoop.rightmost;
        }
        setSideAndAlignment(slLoop, loopSide, Alignment.top, topmostPort);
        break;
      case PortSide.north:
      case PortSide.south:
        setSideAndAlignment(slLoop, loopSide, Alignment.center, null);
        break;
      default:
        assert(false);
    }
  }

  void assignOneSidedSequencedSideAndAlignment(
    List<SelfHyperLoop> slLoops,
    PortSide portSide,
  ) {
    assert(!slLoops.isEmpty);
    int id = 0;
    for (final lPort in slLoops[0].holder.node.ports) {
      lPort.id = id++;
    }
    if (portSide == PortSide.north) {
      slLoops.stableSort(
        (slLoop1, slLoop2) =>
            _compare(slLoop1.leftmost.port.id, slLoop2.leftmost.port.id),
      );
    } else {
      slLoops.stableSort(
        (slLoop1, slLoop2) =>
            _compare(slLoop2.leftmost.port.id, slLoop1.leftmost.port.id),
      );
    }
    int leftSlLoopIdx = 0;
    int rightSlLoopIdx = slLoops.length - 1;
    while (leftSlLoopIdx < rightSlLoopIdx) {
      SelfHyperLoop leftSlLoop = slLoops[leftSlLoopIdx];
      SelfHyperLoop rightSlLoop = slLoops[rightSlLoopIdx];
      SelfLoopPort leftLoopAlignmentReference = portSide == PortSide.north
          ? leftSlLoop.rightmost
          : leftSlLoop.leftmost;
      SelfLoopPort rightLoopAlignmentReference = portSide == PortSide.north
          ? rightSlLoop.leftmost
          : rightSlLoop.rightmost;
      setSideAndAlignment(
        leftSlLoop,
        portSide,
        Alignment.right,
        leftLoopAlignmentReference,
      );
      setSideAndAlignment(
        rightSlLoop,
        portSide,
        Alignment.left,
        rightLoopAlignmentReference,
      );
      leftSlLoopIdx++;
      rightSlLoopIdx--;
    }
    if (leftSlLoopIdx == rightSlLoopIdx) {
      setSideAndAlignment(
        slLoops[leftSlLoopIdx],
        portSide,
        Alignment.center,
        null,
      );
    }
  }

  void assignTwoSidesCornerSideAndAlignment(SelfHyperLoop slLoop) {
    PortSide leftmostPortSide = slLoop.leftmost.port.side;
    PortSide rightmostPortSide = slLoop.rightmost.port.side;
    for (final label in slLoop.labels!.labels) {
      label.setProperty(loopInlineLabel, false);
    }
    if (leftmostPortSide == PortSide.north) {
      setSideAndAlignment(
        slLoop,
        PortSide.north,
        Alignment.left,
        slLoop.leftmost,
      );
    } else if (rightmostPortSide == PortSide.north) {
      setSideAndAlignment(
        slLoop,
        PortSide.north,
        Alignment.right,
        slLoop.rightmost,
      );
    } else if (leftmostPortSide == PortSide.south) {
      setSideAndAlignment(
        slLoop,
        PortSide.south,
        Alignment.right,
        slLoop.leftmost,
      );
    } else if (rightmostPortSide == PortSide.south) {
      setSideAndAlignment(
        slLoop,
        PortSide.south,
        Alignment.left,
        slLoop.rightmost,
      );
    } else {
      assert(false);
    }
  }

  void assignTwoSidesOpposingAndThreeSidesSideAndAlignment(
    SelfHyperLoop slLoop,
  ) {
    Set<PortSide> occupiedSides = slLoop.occupied;
    bool hasInlineLabels = false;
    for (final label in slLoop.labels!.labels) {
      if (label.getProperty(loopInlineLabel)) {
        hasInlineLabels = true;
        break;
      }
    }
    if (!occupiedSides.contains(PortSide.north)) {
      setSideAndAlignment(slLoop, PortSide.south, Alignment.center, null);
    } else if (!occupiedSides.contains(PortSide.south)) {
      setSideAndAlignment(slLoop, PortSide.north, Alignment.center, null);
    } else if (!occupiedSides.contains(PortSide.west)) {
      setSideAndAlignment(
        slLoop,
        hasInlineLabels ? PortSide.east : PortSide.north,
        hasInlineLabels ? Alignment.center : Alignment.left,
        hasInlineLabels ? null : slLoop.leftmost,
      );
    } else if (!occupiedSides.contains(PortSide.east)) {
      setSideAndAlignment(
        slLoop,
        hasInlineLabels ? PortSide.west : PortSide.north,
        hasInlineLabels ? Alignment.center : Alignment.right,
        hasInlineLabels ? null : slLoop.rightmost,
      );
    } else {
      assert(false);
    }
  }

  void assignFourSidesSideAndAlignment(SelfHyperLoop slLoop) {
    PortSide leftmostPortSide = slLoop.leftmost.port.side;
    PortSide rightmostPortSide = slLoop.rightmost.port.side;
    for (final label in slLoop.labels!.labels) {
      label.setProperty(loopInlineLabel, false);
    }
    if (leftmostPortSide == PortSide.north ||
        rightmostPortSide == PortSide.north) {
      setSideAndAlignment(slLoop, PortSide.south, Alignment.center, null);
    } else {
      setSideAndAlignment(slLoop, PortSide.north, Alignment.center, null);
    }
  }

  void computeCoordinates(SelfHyperLoop slLoop) {
    final slLabels = slLoop.labels!;
    final alignRef = slLabels.reference;
    KVector size = slLabels.size;
    KVector pos = slLabels.position;
    switch (slLabels.alignment) {
      case Alignment.center:
        pos.x = (slLoop.holder.node.size.x - size.x) / 2;
        break;
      case Alignment.left:
        pos.x = alignRef!.port.position.x + alignRef.port.anchor.x;
        break;
      case Alignment.right:
        pos.x = alignRef!.port.position.x + alignRef.port.anchor.x - size.x;
        break;
      case Alignment.top:
        pos.y = alignRef!.port.position.y + alignRef.port.anchor.y;
        break;
    }
  }

  void setSideAndAlignment(
    SelfHyperLoop slLoop,
    PortSide side,
    Alignment alignment,
    SelfLoopPort? alignmentReference,
  ) {
    SelfHyperLoopLabels slLabels = slLoop.labels!;
    slLabels.side = side;
    slLabels.alignment = alignment;
    slLabels.reference = alignmentReference;
  }
}

class RoutingSlotAssigner {
  late List<LoopRoutingSegment> hyperEdgeSegments;
  late Map<SelfHyperLoop, LoopRoutingSegment> slLoopToSegmentMap;
  late Map<SelfHyperLoop, List<bool>> slLoopActivityOverPorts;
  void assignRoutingSlots(SelfLoopHolder slHolder) {
    List<List<bool>> labelCrossingMatrix = computeLabelCrossingMatrix(slHolder);
    createCrossingGraph(slHolder, labelCrossingMatrix);
    breakLoopRoutingCycles(hyperEdgeSegments, slHolder.node.graph);
    doAssignRoutingSlots(slHolder, labelCrossingMatrix);
  }

  List<List<bool>> computeLabelCrossingMatrix(SelfLoopHolder slHolder) {
    int labelID = 0;
    for (final slLoop in slHolder.loops) {
      if (slLoop.labels != null) {
        slLoop.labels!.id = labelID++;
      }
    }
    List<List<bool>> crossingMatrix = List.generate(
      labelID,
      (_) => List.filled(labelID, false),
    );
    List<SelfHyperLoop> slLoops = slHolder.loops;
    for (int sl1Idx = 0; sl1Idx < slLoops.length; sl1Idx++) {
      SelfHyperLoop slLoop1 = slLoops[sl1Idx];
      if (slLoop1.labels != null) {
        for (int sl2Idx = sl1Idx + 1; sl2Idx < slLoops.length; sl2Idx++) {
          SelfHyperLoop slLoop2 = slLoops[sl2Idx];
          if (slLoop2.labels != null) {
            bool overlap = labelsOverlap(slLoop1, slLoop2);
            crossingMatrix[slLoop1.labels!.id][slLoop2.labels!.id] = overlap;
            crossingMatrix[slLoop2.labels!.id][slLoop1.labels!.id] = overlap;
          }
        }
      }
    }
    return crossingMatrix;
  }

  bool labelsOverlap(SelfHyperLoop slLoop1, SelfHyperLoop slLoop2) {
    assert(slLoop1 != slLoop2);
    final slLabels1 = slLoop1.labels;
    final slLabels2 = slLoop2.labels;
    if (slLabels1 == null || slLabels2 == null) {
      return false;
    }
    if (slLabels1.side != slLabels2.side ||
        slLabels1.side == PortSide.east ||
        slLabels1.side == PortSide.west) {
      return false;
    }
    double start1 = slLabels1.position.x;
    double end1 = start1 + slLabels1.size.x;
    double start2 = slLabels2.position.x;
    double end2 = start2 + slLabels2.size.x;
    return start1 <= end2 && end1 >= start2;
  }

  void createCrossingGraph(
    SelfLoopHolder slHolder,
    List<List<bool>> labelCrossingMatrix,
  ) {
    List<SelfHyperLoop> slLoops = slHolder.loops;
    hyperEdgeSegments = [];
    slLoopToSegmentMap = {};
    for (final slLoop in slLoops) {
      LoopRoutingSegment segment = LoopRoutingSegment();
      hyperEdgeSegments.add(segment);
      slLoopToSegmentMap[slLoop] = segment;
    }
    slLoopActivityOverPorts = {};
    computeLoopActivity(slHolder);
    for (int firstIdx = 0; firstIdx < slLoops.length - 1; firstIdx++) {
      SelfHyperLoop slLoop1 = slHolder.loops[firstIdx];
      for (
        int secondIdx = firstIdx + 1;
        secondIdx < slLoops.length;
        secondIdx++
      ) {
        createDependencies(
          slLoop1,
          slHolder.loops[secondIdx],
          labelCrossingMatrix,
        );
      }
    }
  }

  void computeLoopActivity(SelfLoopHolder slHolder) {
    List<SelfHyperLoop> slLoops = slHolder.loops;
    List<LPort> lPorts = slHolder.node.ports;
    for (final slLoop in slLoops) {
      List<bool> loopActivity = List.filled(lPorts.length, false);
      slLoopActivityOverPorts[slLoop] = loopActivity;
      int lPortIdx = slLoop.leftmost.port.id - 1;
      int lPortTargetIdx = slLoop.rightmost.port.id;
      while (lPortIdx != lPortTargetIdx) {
        lPortIdx = (lPortIdx + 1) % lPorts.length;
        loopActivity[lPortIdx] = true;
      }
    }
  }

  void createDependencies(
    SelfHyperLoop slLoop1,
    SelfHyperLoop slLoop2,
    List<List<bool>> labelCrossingMatrix,
  ) {
    int firstAboveSecondCrossings = countCrossings(slLoop1, slLoop2);
    int secondAboveFirstCrossings = countCrossings(slLoop2, slLoop1);
    LoopRoutingSegment segment1 = slLoopToSegmentMap[slLoop1]!;
    LoopRoutingSegment segment2 = slLoopToSegmentMap[slLoop2]!;
    if (firstAboveSecondCrossings < secondAboveFirstCrossings) {
      LoopRoutingSegment.link(
        segment1,
        segment2,
        secondAboveFirstCrossings - firstAboveSecondCrossings,
      );
    } else if (secondAboveFirstCrossings < firstAboveSecondCrossings) {
      LoopRoutingSegment.link(
        segment2,
        segment1,
        firstAboveSecondCrossings - secondAboveFirstCrossings,
      );
    } else if (firstAboveSecondCrossings != 0 ||
        matrixOverlap(slLoop1, slLoop2, labelCrossingMatrix)) {
      LoopRoutingSegment.link(segment1, segment2, 0);
      LoopRoutingSegment.link(segment2, segment1, 0);
    }
  }

  int countCrossings(SelfHyperLoop slUpperLoop, SelfHyperLoop slLowerLoop) {
    List<bool> lowerLoopActivity = slLoopActivityOverPorts[slLowerLoop]!;
    int crossings = 0;
    for (final slPort in slUpperLoop.ports) {
      if (lowerLoopActivity[slPort.port.id]) {
        crossings++;
      }
    }
    return crossings;
  }

  void doAssignRoutingSlots(
    SelfLoopHolder slHolder,
    List<List<bool>> labelCrossingMatrix,
  ) {
    assignRawRoutingSlotsToSegments();
    assignRawRoutingSlotsToLoops(slHolder);
    shiftTowardsNode(slHolder, labelCrossingMatrix);
  }

  void assignRawRoutingSlotsToSegments() {
    Queue<LoopRoutingSegment> sinks = Queue();
    for (final segment in hyperEdgeSegments) {
      segment.setInWeight(segment.incoming.length);
      segment.setOutWeight(segment.outgoing.length);
      if (segment.getOutWeight() == 0) {
        segment.setRoutingSlot(0);
        sinks.add(segment);
      }
    }
    while (!sinks.isEmpty) {
      LoopRoutingSegment segment = sinks.removeFirst();
      int nextRoutingSlot = segment.getRoutingSlot() + 1;
      for (final inDependency in segment.incoming) {
        LoopRoutingSegment sourceSegment = inDependency;
        sourceSegment.setRoutingSlot(
          math.max(sourceSegment.getRoutingSlot(), nextRoutingSlot),
        );
        sourceSegment.setOutWeight(sourceSegment.getOutWeight() - 1);
        if (sourceSegment.getOutWeight() == 0) {
          sinks.add(sourceSegment);
        }
      }
    }
  }

  void assignRawRoutingSlotsToLoops(SelfLoopHolder slHolder) {
    for (final slLoop in slHolder.loops) {
      int slot = slLoopToSegmentMap[slLoop]!.getRoutingSlot();
      for (final portSide in slLoop.occupied) {
        slLoop.setRoutingSlot(portSide, slot);
      }
    }
  }

  void shiftTowardsNode(
    SelfLoopHolder slHolder,
    List<List<bool>> labelCrossingMatrix,
  ) {
    List<int> nextFreeRoutingSlotAtPort = List.filled(
      slHolder.node.ports.length,
      0,
    );
    shiftTowardsNodeOnSide(
      slHolder,
      PortSide.north,
      nextFreeRoutingSlotAtPort,
      labelCrossingMatrix,
    );
    shiftTowardsNodeOnSide(
      slHolder,
      PortSide.east,
      nextFreeRoutingSlotAtPort,
      labelCrossingMatrix,
    );
    shiftTowardsNodeOnSide(
      slHolder,
      PortSide.south,
      nextFreeRoutingSlotAtPort,
      labelCrossingMatrix,
    );
    shiftTowardsNodeOnSide(
      slHolder,
      PortSide.west,
      nextFreeRoutingSlotAtPort,
      labelCrossingMatrix,
    );
  }

  void shiftTowardsNodeOnSide(
    SelfLoopHolder slHolder,
    PortSide side,
    List<int> nextFreeRoutingSlotAtPort,
    List<List<bool>> labelCrossingMatrix,
  ) {
    List<SelfHyperLoop> slLoops =
        slHolder.loops
            .where((slLoop) => slLoop.occupied.contains(side))
            .toList()
          ..stableSort(
            (sl1, sl2) =>
                sl1.getRoutingSlot(side).compareTo(sl2.getRoutingSlot(side)),
          );
    int minLPortIndex = 2147483647;
    int maxLPortIndex = -2147483648;
    for (final lPort in slHolder.node.ports) {
      if (lPort.side == side) {
        minLPortIndex = math.min(minLPortIndex, lPort.id);
        maxLPortIndex = math.max(maxLPortIndex, lPort.id);
      }
    }
    if (minLPortIndex == 2147483647) {
      for (int i = 0; i < slLoops.length; i++) {
        slLoops[i].setRoutingSlot(side, i);
      }
    } else {
      List<int> slotAssignedToLabel = List.filled(
        labelCrossingMatrix.length,
        -1,
      );
      for (final slLoop in slLoops) {
        List<bool> activeAtPort = slLoopActivityOverPorts[slLoop]!;
        int lowestAvailableSlot = 0;
        for (
          int portIndex = minLPortIndex;
          portIndex <= maxLPortIndex;
          portIndex++
        ) {
          if (activeAtPort[portIndex]) {
            lowestAvailableSlot = math.max(
              lowestAvailableSlot,
              nextFreeRoutingSlotAtPort[portIndex],
            );
          }
        }
        if (slLoop.labels != null) {
          int ourLabelIdx = slLoop.labels!.id;
          Set<int> slotsWithLabelConflicts = {};
          for (
            int otherLabelIdx = 0;
            otherLabelIdx < labelCrossingMatrix.length;
            otherLabelIdx++
          ) {
            if (labelCrossingMatrix[ourLabelIdx][otherLabelIdx]) {
              slotsWithLabelConflicts.add(slotAssignedToLabel[otherLabelIdx]);
            }
          }
          while (slotsWithLabelConflicts.contains(lowestAvailableSlot)) {
            lowestAvailableSlot++;
          }
        }
        slLoop.setRoutingSlot(side, lowestAvailableSlot);
        for (
          int portIndex = minLPortIndex;
          portIndex <= maxLPortIndex;
          portIndex++
        ) {
          if (activeAtPort[portIndex]) {
            nextFreeRoutingSlotAtPort[portIndex] = lowestAvailableSlot + 1;
          }
        }
        if (slLoop.labels != null) {
          slotAssignedToLabel[slLoop.labels!.id] = lowestAvailableSlot;
        }
      }
    }
  }

  bool matrixOverlap(
    SelfHyperLoop slLoop1,
    SelfHyperLoop slLoop2,
    List<List<bool>> labelCrossingMatrix,
  ) {
    if (slLoop1.labels == null || slLoop2.labels == null) {
      return false;
    } else {
      return labelCrossingMatrix[slLoop1.labels!.id][slLoop2.labels!.id];
    }
  }
}

class OrthogonalSelfLoopRouter {
  void routeSelfLoops(SelfLoopHolder slHolder) {
    LNode lNode = slHolder.node;
    KVector nodeSize = lNode.size;
    LInsets nodeMargins = lNode.margin;
    double edgeEdgeDistance = _spacing(lNode, selfLoopEdgeSpacing);
    double edgeLabelDistance = _spacing(lNode, edgeLabelSpacing);
    double nodeSLDistance = _spacing(lNode, selfLoopNodeSpacing);
    LInsets newNodeMargins = LInsets();
    newNodeMargins.set(nodeMargins);
    List<List<double>> routingSlotPositions = computeRoutingSlotPositions(
      slHolder,
      edgeEdgeDistance,
      edgeLabelDistance,
      nodeSLDistance,
    );
    for (final slLoop in slHolder.loops) {
      for (final slEdge in slLoop.edges) {
        LEdge lEdge = slEdge.edge;
        EdgeRoutingDirection routingDirection = computeEdgeRoutingDirection(
          slEdge,
        );
        List<KVector> bendPoints = computeOrthogonalBendPoints(
          slEdge,
          routingDirection,
          routingSlotPositions,
        );
        bendPoints = modifyBendPoints(slEdge, routingDirection, bendPoints);
        lEdge.bendPoints.points.clear();
        lEdge.bendPoints.points.addAll(bendPoints);
        bendPoints.forEach(
          (bp) => updateNewNodeMargins(nodeSize, newNodeMargins, bp),
        );
      }
      final slLabels = slLoop.labels;
      if (slLabels != null) {
        placeLabels(slLoop, slLabels, routingSlotPositions, edgeLabelDistance);
        updateLabelMargins(nodeSize, newNodeMargins, slLabels);
      }
    }
    nodeMargins.set(newNodeMargins);
  }

  EdgeRoutingDirection computeEdgeRoutingDirection(SelfLoopEdge slEdge) {
    LPort sourceLPort = slEdge.source.port;
    PortSide sourcePortSide = sourceLPort.side;
    LPort targetLPort = slEdge.target.port;
    PortSide targetPortSide = targetLPort.side;
    if (sourcePortSide == targetPortSide) {
      return sourceLPort.id < targetLPort.id
          ? EdgeRoutingDirection.clockwise
          : EdgeRoutingDirection.counterClockwise;
    } else if (sourcePortSide.clockwise == targetPortSide) {
      return EdgeRoutingDirection.clockwise;
    } else if (sourcePortSide.counterClockwise == targetPortSide) {
      return EdgeRoutingDirection.counterClockwise;
    } else {
      assert(sourcePortSide.opposite == targetPortSide);
      SelfHyperLoop slLoop = slEdge.loop;
      if (slLoop.occupied.contains(sourcePortSide.clockwise)) {
        return EdgeRoutingDirection.clockwise;
      } else {
        assert(slLoop.occupied.contains(sourcePortSide.counterClockwise));
        return EdgeRoutingDirection.counterClockwise;
      }
    }
  }

  void placeLabels(
    SelfHyperLoop slLoop,
    SelfHyperLoopLabels slLabels,
    List<List<double>> routingSlotPositions,
    double edgeLabelDistance,
  ) {
    PortSide labelSide = slLabels.side;
    double labelPosition =
        routingSlotPositions[labelSide.index][slLoop.getRoutingSlot(labelSide)];
    bool inline = false;
    for (final label in slLabels.labels) {
      if (label.getProperty(loopInlineLabel)) {
        inline = true;
        break;
      }
    }
    if (inline) {
      edgeLabelDistance = 0;
    }
    switch (labelSide) {
      case PortSide.north:
        labelPosition -= edgeLabelDistance + slLabels.size.y;
        slLabels.position.y = labelPosition;
        break;
      case PortSide.south:
        labelPosition += edgeLabelDistance;
        slLabels.position.y = labelPosition;
        break;
      case PortSide.west:
        labelPosition -= edgeLabelDistance + slLabels.size.x;
        slLabels.position.x = labelPosition;
        break;
      case PortSide.east:
        labelPosition += edgeLabelDistance;
        slLabels.position.x = labelPosition;
        break;
      default:
        assert(false);
    }
  }

  void updateNewNodeMargins(
    KVector nodeSize,
    LInsets newNodeMargins,
    KVector bendPoint,
  ) {
    newNodeMargins.left = math.max(newNodeMargins.left, -bendPoint.x);
    newNodeMargins.right = math.max(
      newNodeMargins.right,
      bendPoint.x - nodeSize.x,
    );
    newNodeMargins.top = math.max(newNodeMargins.top, -bendPoint.y);
    newNodeMargins.bottom = math.max(
      newNodeMargins.bottom,
      bendPoint.y - nodeSize.y,
    );
  }

  List<List<double>> computeRoutingSlotPositions(
    SelfLoopHolder slHolder,
    double edgeEdgeDistance,
    double edgeLabelDistance,
    double nodeSLDistance,
  ) {
    List<List<double>> positions = List.generate(
      PortSide.values.length,
      (_) => <double>[],
    );
    for (final portSide in PortSide.values) {
      positions[portSide.index] = List.filled(
        slHolder.slotCounts[portSide.index],
        0,
      );
    }
    initializeWithMaxLabelHeight(positions, slHolder, PortSide.north);
    initializeWithMaxLabelHeight(positions, slHolder, PortSide.south);
    computePositions(
      positions,
      slHolder,
      PortSide.north,
      edgeEdgeDistance,
      edgeLabelDistance,
      nodeSLDistance,
    );
    computePositions(
      positions,
      slHolder,
      PortSide.east,
      edgeEdgeDistance,
      edgeLabelDistance,
      nodeSLDistance,
    );
    computePositions(
      positions,
      slHolder,
      PortSide.south,
      edgeEdgeDistance,
      edgeLabelDistance,
      nodeSLDistance,
    );
    computePositions(
      positions,
      slHolder,
      PortSide.west,
      edgeEdgeDistance,
      edgeLabelDistance,
      nodeSLDistance,
    );
    return positions;
  }

  void initializeWithMaxLabelHeight(
    List<List<double>> positions,
    SelfLoopHolder slHolder,
    PortSide portSide,
  ) {
    assert(portSide == PortSide.north || portSide == PortSide.south);
    List<double> sidePositions = positions[portSide.index];
    for (final slLoop in slHolder.loops) {
      final slLabels = slLoop.labels;
      if (slLabels != null && slLabels.side == portSide) {
        int routingSlot = slLoop.getRoutingSlot(portSide);
        sidePositions[routingSlot] = math.max(
          sidePositions[routingSlot],
          slLabels.size.y,
        );
      }
    }
  }

  void computePositions(
    List<List<double>> positions,
    SelfLoopHolder slHolder,
    PortSide portSide,
    double edgeEdgeDistance,
    double edgeLabelDistance,
    double nodeSelfLoopDistance,
  ) {
    double currPos = computeBaselinePosition(
      slHolder,
      portSide,
      nodeSelfLoopDistance,
    );
    double factor = portSide == PortSide.north || portSide == PortSide.west
        ? -1
        : 1;
    List<double> sidePositions = positions[portSide.index];
    for (int slot = 0; slot < sidePositions.length; slot++) {
      double largestLabelSize = sidePositions[slot];
      if (largestLabelSize > 0) {
        largestLabelSize += edgeLabelDistance;
      }
      sidePositions[slot] = currPos;
      currPos += factor * (largestLabelSize + edgeEdgeDistance);
    }
  }

  double computeBaselinePosition(
    SelfLoopHolder slHolder,
    PortSide portSide,
    double nodeSelfLoopDistance,
  ) {
    LNode lNode = slHolder.node;
    LInsets lMargins = lNode.margin;
    switch (portSide) {
      case PortSide.north:
        return -lMargins.top - nodeSelfLoopDistance;
      case PortSide.east:
        return lNode.size.x + lMargins.right + nodeSelfLoopDistance;
      case PortSide.south:
        return lNode.size.y + lMargins.bottom + nodeSelfLoopDistance;
      case PortSide.west:
        return -lMargins.left - nodeSelfLoopDistance;
      default:
        assert(false);
        return -1;
    }
  }

  List<KVector> computeOrthogonalBendPoints(
    SelfLoopEdge slEdge,
    EdgeRoutingDirection routingDirection,
    List<List<double>> routingSlotPositions,
  ) {
    List<KVector> bendPoints = <KVector>[];
    addOuterBendPoint(slEdge, slEdge.source, routingSlotPositions, bendPoints);
    addCornerBendPoints(
      slEdge,
      routingDirection,
      routingSlotPositions,
      bendPoints,
    );
    addOuterBendPoint(slEdge, slEdge.target, routingSlotPositions, bendPoints);
    return bendPoints;
  }

  List<KVector> modifyBendPoints(
    SelfLoopEdge slEdge,
    EdgeRoutingDirection routingDirection,
    List<KVector> bendPoints,
  ) {
    return bendPoints;
  }

  void addOuterBendPoint(
    SelfLoopEdge slEdge,
    SelfLoopPort slPort,
    List<List<double>> routingSlotPositions,
    List<KVector> bendPoints,
  ) {
    SelfHyperLoop slLoop = slEdge.loop;
    LPort lPort = slPort.port;
    PortSide portSide = lPort.side;
    KVector result = getBaseVector(
      portSide,
      slLoop.getRoutingSlot(portSide),
      routingSlotPositions,
    );
    KVector anchor = lPort.position.clone().add(lPort.anchor);
    switch (lPort.side) {
      case PortSide.north:
        result.x += anchor.x;
        break;
      case PortSide.south:
        result.x += anchor.x;
        break;
      case PortSide.east:
        result.y += anchor.y;
        break;
      case PortSide.west:
        result.y += anchor.y;
        break;
      default:
        assert(false);
    }
    bendPoints.add(result);
  }

  void addCornerBendPoints(
    SelfLoopEdge slEdge,
    EdgeRoutingDirection routingDirection,
    List<List<double>> routingSlotPositions,
    List<KVector> bendPoints,
  ) {
    LPort lSourcePort = slEdge.source.port;
    LPort lTargetPort = slEdge.target.port;
    if (lSourcePort.side == lTargetPort.side) {
      return;
    }
    SelfHyperLoop slLoop = slEdge.loop;
    PortSide? labelSide;
    KVector? lSize;
    bool inline = slEdge.isInline;
    if (inline && slLoop.labels != null) {
      labelSide = slEdge.labelSide;
      lSize = slLoop.labels!.size;
    }
    PortSide currPortSide = lSourcePort.side;
    late PortSide nextPortSide;
    while (currPortSide != lTargetPort.side) {
      nextPortSide = routingDirection == EdgeRoutingDirection.clockwise
          ? currPortSide.clockwise
          : currPortSide.counterClockwise;
      KVector currPortSideComponent = getBaseVector(
        currPortSide,
        slLoop.getRoutingSlot(currPortSide),
        routingSlotPositions,
      );
      KVector nextPortSideComponent = getBaseVector(
        nextPortSide,
        slLoop.getRoutingSlot(nextPortSide),
        routingSlotPositions,
      );
      if (inline && labelSide != null && lSize != null) {
        if (currPortSide == labelSide) {
          adjustVectorForLabelSide(currPortSideComponent, labelSide, lSize);
        } else if (nextPortSide == labelSide) {
          adjustVectorForLabelSide(nextPortSideComponent, labelSide, lSize);
        }
      }
      bendPoints.add(currPortSideComponent.add(nextPortSideComponent));
      currPortSide = nextPortSide;
    }
  }

  KVector getBaseVector(
    PortSide portSide,
    int routingSlot,
    List<List<double>> routingSlotPositions,
  ) {
    double position = routingSlotPositions[portSide.index][routingSlot];
    switch (portSide) {
      case PortSide.north:
      case PortSide.south:
        return KVector(0, position);
      case PortSide.east:
      case PortSide.west:
        return KVector(position, 0);
      default:
        assert(false);
        throw StateError("Unknown self-loop port side");
    }
  }

  void adjustVectorForLabelSide(
    KVector portSideComponent,
    PortSide labelSide,
    KVector labelSize,
  ) {
    switch (labelSide) {
      case PortSide.north:
        portSideComponent.y -= labelSize.y / 2;
        break;
      case PortSide.south:
        portSideComponent.y += labelSize.y / 2;
        break;
      case PortSide.west:
        portSideComponent.x -= labelSize.x / 2;
        break;
      case PortSide.east:
        portSideComponent.x += labelSize.x / 2;
        break;
      case PortSide.undefined:
        break;
    }
  }

  void updateLabelMargins(
    KVector nodeSize,
    LInsets newNodeMargins,
    SelfHyperLoopLabels slLabels,
  ) {
    KVector pos = slLabels.position.clone();
    updateNewNodeMargins(nodeSize, newNodeMargins, pos);
    pos.add(slLabels.size);
    updateNewNodeMargins(nodeSize, newNodeMargins, pos);
  }
}

class SelfLoopPreProcessor implements ILayoutProcessor {
  void process(LGraph graph) {
    for (final lnode in graph.layerlessNodes) {
      if (SelfLoopHolder.needsSelfLoopProcessing(lnode)) {
        SelfLoopHolder slHolder = SelfLoopHolder.install(lnode);
        hideSelfLoops(slHolder);
        hidePorts(slHolder);
      }
    }
  }

  void hideSelfLoops(SelfLoopHolder slHolder) {
    slHolder.loops
        .expand((slLoop) => slLoop.edges)
        .map((slEdge) => slEdge.edge)
        .forEach((lEdge) => hideSelfLoop(lEdge));
  }

  void hideSelfLoop(LEdge lEdge) {
    lEdge.source = null;
    lEdge.target = null;
  }

  void hidePorts(SelfLoopHolder slHolder) {
    LNode lNode = slHolder.node;
    final nestedGraph = lNode.nestedGraph;
    bool orderFixed = lNode.getProperty(loopPortConstraints).isOrderFixed;
    bool hierarchyMode =
        nestedGraph != null &&
        nestedGraph.layerlessNodes.any(
          (node) => node.type == NodeType.externalPort,
        );
    if (orderFixed || hierarchyMode) {
      return;
    }
    for (final slPort in slHolder.portMap.values) {
      if (slPort.hadOnlySelfLoops) {
        LPort lPort = slPort.port;
        lNode.ports.remove(lPort);
        slPort.hidden = true;
        slHolder.portsHidden = true;
        assert(lPort.getProperty(portDummy) == null);
      }
    }
  }
}

class SelfLoopPortRestorer implements ILayoutProcessor {
  final portSideAssigner = PortSideAssigner();
  final portRestorer = PortRestorer();
  void process(LGraph graph) {
    graph.layers
        .expand((layer) => layer.nodes)
        .where((lNode) => lNode.type == NodeType.normal)
        .where((lNode) => lNode.hasProperty(selfLoopHolder))
        .map((lNode) => lNode.getProperty(selfLoopHolder))
        .forEach((slHolder) => processNode(slHolder!));
  }

  void processNode(SelfLoopHolder slHolder) {
    if (slHolder.portsHidden) {
      switch (slHolder.node.getProperty(loopPortConstraints)) {
        case PortConstraints.undefined:
        case PortConstraints.free:
          portSideAssigner.assignPortSides(slHolder);
          continue restore;
        restore:
        case PortConstraints.fixedSide:
          computeSelfLoopTypes(slHolder);
          portRestorer.restorePorts(slHolder);
          break;
        default:
          assert(false);
      }
    } else {
      computeSelfLoopTypes(slHolder);
    }
  }

  void computeSelfLoopTypes(SelfLoopHolder slHolder) {
    slHolder.loops.forEach((slLoop) => slLoop.computePortsPerSide());
  }
}

class SelfLoopRouter implements ILayoutProcessor {
  SelfLoopRouter([OrthogonalSelfLoopRouter? router])
    : router = router ?? OrthogonalSelfLoopRouter();
  final OrthogonalSelfLoopRouter router;
  final routingDirector = RoutingDirector();
  final labelPlacer = LabelPlacer();
  final routingSlotAssigner = RoutingSlotAssigner();
  void process(LGraph graph) {
    graph.layers
        .expand((layer) => layer.nodes)
        .where((lNode) => lNode.type == NodeType.normal)
        .where((lNode) => lNode.hasProperty(selfLoopHolder))
        .map((lNode) => lNode.getProperty(selfLoopHolder))
        .forEach((slHolder) => processNode(slHolder!, router));
  }

  void processNode(SelfLoopHolder slHolder, OrthogonalSelfLoopRouter slRouter) {
    routingDirector.determineLoopRoutes(slHolder);
    labelPlacer.placeLabels(slHolder);
    routingSlotAssigner.assignRoutingSlots(slHolder);
    slRouter.routeSelfLoops(slHolder);
  }
}

class SelfLoopPostProcessor implements ILayoutProcessor {
  void process(LGraph graph) {
    graph.layers
        .expand((layer) => layer.nodes)
        .where((lNode) => lNode.type == NodeType.normal)
        .where((lNode) => lNode.hasProperty(selfLoopHolder))
        .forEach((lNode) => processNode(lNode));
  }

  void processNode(LNode lNode) {
    SelfLoopHolder slHolder = lNode.getProperty(selfLoopHolder)!;
    slHolder.loops
        .expand((slLoop) => slLoop.edges)
        .forEach((slEdge) => restoreEdge(lNode, slEdge));
    slHolder.loops
        .where((slLoop) => slLoop.labels != null)
        .forEach((slLoop) => slLoop.labels!.applyPlacement(lNode.position));
  }

  void restoreEdge(LNode lNode, SelfLoopEdge slEdge) {
    LEdge lEdge = slEdge.edge;
    lEdge.source = slEdge.source.port;
    lEdge.target = slEdge.target.port;
    lEdge.bendPoints.points.forEach((point) => point.add(lNode.position));
  }
}
