/*******************************************************************************
 * Copyright (c) 2016 Kiel University and others.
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
// Generated from ELK 0.12.2 HyperedgeCrossingsCounter.java.
import 'dart:math' as math;
import '../lgraph.dart';

class _Hyperedge implements Comparable<_Hyperedge> {
  final edges = <LEdge>[];
  final ports = <LPort>[];
  int upperLeft = 0, upperRight = 0, lowerLeft = 0, lowerRight = 0;
  @override
  int compareTo(_Hyperedge other) {
    if (this.upperLeft < other.upperLeft) {
      return -1;
    } else if (this.upperLeft > other.upperLeft) {
      return 1;
    } else if (this.upperRight < other.upperRight) {
      return -1;
    } else if (this.upperRight > other.upperRight) {
      return 1;
    }
    return hashCode - other.hashCode;
  }
}

enum _CornerType { upper, lower }

class _Corner implements Comparable<_Corner> {
  _Corner(this.hyperedge, this.position, this.oppositePosition, this.type);
  final _Hyperedge hyperedge;
  final int position, oppositePosition;
  final _CornerType type;
  @override
  int compareTo(_Corner other) {
    if (this.position < other.position) {
      return -1;
    } else if (this.position > other.position) {
      return 1;
    } else if (this.oppositePosition < other.oppositePosition) {
      return -1;
    } else if (this.oppositePosition > other.oppositePosition) {
      return 1;
    } else if (this.hyperedge != other.hyperedge) {
      return this.hyperedge.hashCode - other.hyperedge.hashCode;
    } else if (this.type == _CornerType.upper &&
        other.type == _CornerType.lower) {
      return -1;
    } else if (this.type == _CornerType.lower &&
        other.type == _CornerType.upper) {
      return 1;
    }
    return 0;
  }
}

int countHyperedgeCrossings(
  List<LNode> leftLayer,
  List<LNode> rightLayer,
  List<int> portPos,
) {
  int sourceCount = 0;
  for (final node in leftLayer) {
    for (final port in node.ports) {
      int portEdges = 0;
      for (final edge in port.outgoingEdges) {
        if (node.layer != edge.target!.node.layer) {
          portEdges++;
        }
      }
      if (portEdges > 0) {
        portPos[port.id] = sourceCount++;
      }
    }
  }
  int targetCount = 0;
  for (final node in rightLayer) {
    int northInputPorts = 0;
    for (final port in node.ports) {
      if (port.side == PortSide.north) {
        for (final edge in port.incomingEdges) {
          if (node.layer != edge.source!.node.layer) {
            northInputPorts++;
            break;
          }
        }
      } else {
        break;
      }
    }
    int otherInputPorts = 0;
    for (final port in node.ports.reversed) {
      int portEdges = 0;
      for (final edge in port.incomingEdges) {
        if (node.layer != edge.source!.node.layer) {
          portEdges++;
        }
      }
      if (portEdges > 0) {
        if (port.side == PortSide.north) {
          portPos[port.id] = targetCount;
          targetCount++;
        } else {
          portPos[port.id] = targetCount + northInputPorts + otherInputPorts;
          otherInputPorts++;
        }
      }
    }
    targetCount += otherInputPorts;
  }
  final port2HyperedgeMap = <LPort, _Hyperedge>{};
  final hyperedgeSet = <_Hyperedge>{};
  for (final node in leftLayer) {
    for (final sourcePort in node.ports) {
      for (final edge in sourcePort.outgoingEdges) {
        LPort targetPort = edge.target!;
        if (node.layer != targetPort.node.layer) {
          final sourceHE = port2HyperedgeMap[sourcePort];
          final targetHE = port2HyperedgeMap[targetPort];
          if (sourceHE == null && targetHE == null) {
            final hyperedge = _Hyperedge();
            hyperedgeSet.add(hyperedge);
            hyperedge.edges.add(edge);
            hyperedge.ports.add(sourcePort);
            port2HyperedgeMap[sourcePort] = hyperedge;
            hyperedge.ports.add(targetPort);
            port2HyperedgeMap[targetPort] = hyperedge;
          } else if (sourceHE == null) {
            targetHE!.edges.add(edge);
            targetHE.ports.add(sourcePort);
            port2HyperedgeMap[sourcePort] = targetHE;
          } else if (targetHE == null) {
            sourceHE.edges.add(edge);
            sourceHE.ports.add(targetPort);
            port2HyperedgeMap[targetPort] = sourceHE;
          } else if (sourceHE == targetHE) {
            sourceHE.edges.add(edge);
          } else {
            sourceHE.edges.add(edge);
            for (final p in targetHE.ports) {
              port2HyperedgeMap[p] = sourceHE;
            }
            sourceHE.edges.addAll(targetHE.edges);
            sourceHE.ports.addAll(targetHE.ports);
            hyperedgeSet.remove(targetHE);
          }
        }
      }
    }
  }
  final hyperedges = hyperedgeSet.toList();
  final leftLayerRef = leftLayer[0].layer;
  final rightLayerRef = rightLayer[0].layer;
  for (final he in hyperedges) {
    he.upperLeft = sourceCount;
    he.upperRight = targetCount;
    for (final port in he.ports) {
      int pos = portPos[port.id];
      if (port.node.layer == leftLayerRef) {
        if (pos < he.upperLeft) {
          he.upperLeft = pos;
        }
        if (pos > he.lowerLeft) {
          he.lowerLeft = pos;
        }
      } else if (port.node.layer == rightLayerRef) {
        if (pos < he.upperRight) {
          he.upperRight = pos;
        }
        if (pos > he.lowerRight) {
          he.lowerRight = pos;
        }
      }
    }
  }
  hyperedges.sort();
  final southSequence = List<int>.filled(hyperedges.length, 0);
  final compressDeltas = List<int>.filled(targetCount + 1, 0);
  for (int i = 0; i < hyperedges.length; i++) {
    southSequence[i] = hyperedges[i].upperRight;
    compressDeltas[southSequence[i]] = 1;
  }
  int delta = 0;
  for (int i = 0; i < compressDeltas.length; i++) {
    if (compressDeltas[i] == 1) {
      compressDeltas[i] = delta;
    } else {
      delta--;
    }
  }
  int q = 0;
  for (int i = 0; i < southSequence.length; i++) {
    southSequence[i] += compressDeltas[southSequence[i]];
    q = math.max(q, southSequence[i] + 1);
  }
  int firstIndex = 1;
  while (firstIndex < q) {
    firstIndex *= 2;
  }
  int treeSize = 2 * firstIndex - 1;
  firstIndex -= 1;
  final tree = List<int>.filled(treeSize, 0);
  int crossings = 0;
  for (int k = 0; k < southSequence.length; k++) {
    int index = southSequence[k] + firstIndex;
    tree[index]++;
    while (index > 0) {
      if (index % 2 > 0) {
        crossings += tree[index + 1];
      }
      index = (index - 1) ~/ 2;
      tree[index]++;
    }
  }
  final leftCorners = <_Corner>[];
  for (int i = 0; i < hyperedges.length; i++) {
    leftCorners.add(
      _Corner(
        hyperedges[i],
        hyperedges[i].upperLeft,
        hyperedges[i].lowerLeft,
        _CornerType.upper,
      ),
    );
    leftCorners.add(
      _Corner(
        hyperedges[i],
        hyperedges[i].lowerLeft,
        hyperedges[i].upperLeft,
        _CornerType.lower,
      ),
    );
  }
  leftCorners.sort();
  int openHyperedges = 0;
  for (int i = 0; i < leftCorners.length; i++) {
    switch (leftCorners[i].type) {
      case _CornerType.upper:
        openHyperedges++;
        break;
      case _CornerType.lower:
        openHyperedges--;
        crossings += openHyperedges;
        break;
    }
  }
  final rightCorners = <_Corner>[];
  for (int i = 0; i < hyperedges.length; i++) {
    rightCorners.add(
      _Corner(
        hyperedges[i],
        hyperedges[i].upperRight,
        hyperedges[i].lowerRight,
        _CornerType.upper,
      ),
    );
    rightCorners.add(
      _Corner(
        hyperedges[i],
        hyperedges[i].lowerRight,
        hyperedges[i].upperRight,
        _CornerType.lower,
      ),
    );
  }
  rightCorners.sort();
  openHyperedges = 0;
  for (int i = 0; i < rightCorners.length; i++) {
    switch (rightCorners[i].type) {
      case _CornerType.upper:
        openHyperedges++;
        break;
      case _CornerType.lower:
        openHyperedges--;
        crossings += openHyperedges;
        break;
    }
  }
  return crossings.toSigned(32);
}
