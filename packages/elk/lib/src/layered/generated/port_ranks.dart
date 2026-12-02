/*******************************************************************************
 * Copyright (c) 2010, 2015 Kiel University and others.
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
/*******************************************************************************
 * Copyright (c) 2012, 2015 Kiel University and others.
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
// Generated from Eclipse ELK 0.12.2 by port_ranks/generate.py.
import 'dart:typed_data';

import '../lgraph.dart';

class PortRanker {
  PortRanker(this.ranks, {required this.nodeRelative});
  final List<double> ranks;
  final bool nodeRelative;
  static final _scratch = Float32List(1);
  static double _f32(double value) {
    _scratch[0] = value;
    return _scratch[0];
  }

  void calculate(List<LNode> layer, bool outputs) {
    double consumedRank = 0;
    for (int nodeIx = 0; nodeIx < layer.length; nodeIx++) {
      final node = layer[nodeIx];
      final step = nodeRelative
          ? _nodeRelative(node, consumedRank, outputs)
          : _layerTotal(node, consumedRank, outputs);
      consumedRank = _f32(consumedRank + step);
    }
  }

  double _layerTotal(LNode node, double rankSum, bool outputs) {
    switch (outputs) {
      case false:
        {
          int inputCount = 0, northInputCount = 0;
          for (final port in node.ports) {
            if (port.incomingEdges.isNotEmpty) {
              inputCount++;
              if (port.side == PortSide.north) {
                northInputCount++;
              }
            }
          }

          double northPos = _f32(rankSum + northInputCount);
          double restPos = _f32(rankSum + inputCount);
          for (final port in node.ports) {
            if (port.incomingEdges.isEmpty) continue;
            if (port.side == PortSide.north) {
              ranks[port.id] = northPos;
              northPos = _f32(northPos - 1);
            } else {
              ranks[port.id] = restPos;
              restPos = _f32(restPos - 1);
            }
          }

          return inputCount.toDouble();
        }

      case true:
        {
          int pos = 0;
          for (final port in node.ports) {
            if (port.outgoingEdges.isEmpty) continue;
            pos++;
            ranks[port.id] = _f32(rankSum + pos);
          }
          return pos.toDouble();
        }
    }
  }

  double _nodeRelative(LNode node, double rankSum, bool outputs) {
    switch (outputs) {
      case false:
        {
          int inputCount = 0, northInputCount = 0;
          for (final port in node.ports) {
            if (port.incomingEdges.isNotEmpty) {
              inputCount++;
              if (port.side == PortSide.north) {
                northInputCount++;
              }
            }
          }

          double incr = _f32(1.0 / (inputCount + 1));
          double northPos = _f32(rankSum + _f32(northInputCount * incr));
          double restPos = _f32(_f32(rankSum + 1) - incr);
          for (final port in node.ports) {
            if (port.incomingEdges.isEmpty) continue;
            if (port.side == PortSide.north) {
              ranks[port.id] = northPos;
              northPos = _f32(northPos - incr);
            } else {
              ranks[port.id] = restPos;
              restPos = _f32(restPos - incr);
            }
          }
          break;
        }

      case true:
        {
          int outputCount = 0;
          for (final port in node.ports) {
            if (port.outgoingEdges.isNotEmpty) {
              outputCount++;
            }
          }

          double incr = _f32(1.0 / (outputCount + 1));
          double pos = _f32(rankSum + incr);
          for (final port in node.ports) {
            if (port.outgoingEdges.isEmpty) continue;
            ranks[port.id] = pos;
            pos = _f32(pos + incr);
          }
          break;
        }
    }

    return 1;
  }
}
