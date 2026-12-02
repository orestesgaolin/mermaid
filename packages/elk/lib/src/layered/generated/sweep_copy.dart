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
// Generated from ELK 0.12.2 SweepCopy.java.
import '../lgraph.dart';
import '../port_distribution.dart' show northSouthOriginPort;
import 'forster_constraint_resolver.dart' show inLayerLayoutUnit;

LNode correctPortSides(LNode dummy) {
  assert(dummy.type == NodeType.northSouthPort);
  LNode origin = dummy.getProperty(inLayerLayoutUnit)!;
  List<LPort> dummyPorts = dummy.ports;
  LPort dummyPort = dummyPorts.first;
  for (final port in origin.ports) {
    if (port == dummyPort.getProperty(northSouthOriginPort)) {
      if ((port.side == PortSide.north) && (dummy.id > origin.id)) {
        port.side = PortSide.south;
        if (port.explicitlySuppliedPortAnchor) {
          double portHeight = port.size.y;
          double anchorY = port.anchor.y;
          port.anchor.y = portHeight - anchorY;
        }
      } else if ((port.side == PortSide.south) && (origin.id > dummy.id)) {
        port.side = PortSide.north;
        if (port.explicitlySuppliedPortAnchor) {
          double portHeight = port.size.y;
          double anchorY = port.anchor.y;
          port.anchor.y = -(portHeight - anchorY);
        }
      }
      break;
    }
  }
  return origin;
}
