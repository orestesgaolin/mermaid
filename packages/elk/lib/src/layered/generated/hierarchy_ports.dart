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
// Generated from ELK Layered 0.12.2.

import '../intermediate_ports.dart'
    show PortConstraints, portConstraints, extPortSide;
import '../intermediate_sizing.dart' show portRatioOrPosition;
import '../lgraph.dart';
import '../phase.dart';
import '../property.dart';

const hierarchyPortAnchor = Property<KVector?>('hierarchy.portAnchor');
const _betweenEdges = Property<double>('p5.spacing.edgeEdge', 10.0);
const _alignment = Property<int>('p5.alignment', 0);

const portConstraintsKey = portConstraints;
const _externalSide = extPortSide;

class HierarchicalPortDummySizeProcessor implements ILayoutProcessor {
  @override
  void process(LGraph layeredGraph) {
    List<LNode> northernDummies = <LNode>[];
    List<LNode> southernDummies = <LNode>[];

    double edgeSpacing = layeredGraph.getProperty(_betweenEdges);
    double delta = edgeSpacing * 2;

    for (Layer layer in layeredGraph.layers) {
      northernDummies.clear();
      southernDummies.clear();

      for (LNode node in layer.nodes) {
        if (node.type == NodeType.externalPort) {
          PortSide side = node.getProperty(_externalSide);

          if (side == PortSide.north) {
            northernDummies.add(node);
          } else if (side == PortSide.south) {
            southernDummies.add(node);
          }
        }
      }

      setWidths(northernDummies, true, delta);
      setWidths(southernDummies, false, delta);
    }
  }

  void setWidths(List<LNode> nodes, bool topDown, double delta) {
    double currentWidth = 0.0;
    double step = delta;

    if (!topDown) {
      currentWidth = delta * (nodes.length - 1);
      step *= -1.0;
    }

    for (LNode node in nodes) {
      node.setProperty(_alignment, 3);
      node.size.x = currentWidth;

      for (LPort port in node.ports.where((p) => p.side == PortSide.east)) {
        port.position.x = currentWidth;
      }

      currentWidth += step;
    }
  }
}

class HierarchicalPortPositionProcessor implements ILayoutProcessor {
  @override
  void process(LGraph layeredGraph) {
    List<Layer> layers = layeredGraph.layers;

    if (layers.length > 0) {
      fixCoordinates(layers.first, layeredGraph);
    }

    if (layers.length > 1) {
      fixCoordinates(layers.last, layeredGraph);
    }
  }

  void fixCoordinates(Layer layer, LGraph layeredGraph) {
    PortConstraints portConstraints = layeredGraph.getProperty(
      portConstraintsKey,
    );
    if (!(portConstraints.isRatioFixed || portConstraints.isPosFixed)) {
      return;
    }

    double graphHeight =
        (layeredGraph.size.y +
        layeredGraph.padding.top +
        layeredGraph.padding.bottom);

    for (LNode node in layer.nodes) {
      if (node.type != NodeType.externalPort) {
        continue;
      }

      PortSide extPortSide = node.getProperty(_externalSide);
      if (extPortSide != PortSide.east && extPortSide != PortSide.west) {
        continue;
      }

      double finalYCoordinate = node.getProperty(portRatioOrPosition);

      if (portConstraints == PortConstraints.fixedRatio) {
        finalYCoordinate *= graphHeight;
      }

      node.position.y =
          finalYCoordinate - (node.getProperty(hierarchyPortAnchor)?.y ?? 0.0);
      node.position.y =
          node.position.y - layeredGraph.padding.top - layeredGraph.offset.y;
    }
  }
}
