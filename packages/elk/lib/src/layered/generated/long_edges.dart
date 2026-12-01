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
part of '../intermediate_edges.dart';

class LongEdgeSplitter implements ILayoutProcessor {
  @override
  void process(LGraph layeredGraph) {
    if (layeredGraph.layers.length <= 2) {
      return;
    }

    int nextIndex = 0;
    Layer nextLayer = layeredGraph.layers[nextIndex++];
    while (nextIndex < layeredGraph.layers.length) {
      Layer layer = nextLayer;
      nextLayer = layeredGraph.layers[nextIndex++];

      for (final node in layer.nodes) {
        for (final port in node.ports) {
          for (final edge in port.outgoingEdges) {
            LPort targetPort = edge.target!;
            Layer? targetLayer = targetPort.node.layer;

            if (targetLayer != layer && targetLayer != nextLayer) {
              assert(nextIndex < layeredGraph.layers.length);

              splitEdge(edge, createDummyNode(layeredGraph, nextLayer, edge));
            }
          }
        }
      }
    }
  }

  LNode createDummyNode(
    LGraph layeredGraph,
    Layer targetLayer,
    LEdge edgeToSplit,
  ) {
    LNode dummyNode = LNode(layeredGraph);

    dummyNode.type = NodeType.longEdge;
    dummyNode.setProperty(longEdgeOrigin, edgeToSplit);
    dummyNode.setProperty(portConstraints, PortConstraints.fixedPos);
    dummyNode.layer = targetLayer;
    targetLayer.nodes.add(dummyNode);

    return dummyNode;
  }

  static LEdge splitEdge(LEdge edge, LNode dummyNode) {
    LPort oldEdgeTarget = edge.target!;

    double thickness = edge.getProperty(labelEdgeThickness);
    if (thickness < 0) {
      thickness = 0;
      edge.setProperty(labelEdgeThickness, thickness);
    }
    dummyNode.size.y = thickness;
    double portPos = (thickness / 2).floorToDouble();

    LPort dummyInput = LPort(dummyNode);
    dummyInput.side = PortSide.west;
    dummyNode.ports.add(dummyInput);
    dummyInput.position.y = portPos;

    LPort dummyOutput = LPort(dummyNode);
    dummyOutput.side = PortSide.east;
    dummyNode.ports.add(dummyOutput);
    dummyOutput.position.y = portPos;

    edge.target = dummyInput;

    LEdge dummyEdge = LEdge();
    dummyEdge.copyPropertiesFrom(edge);
    dummyEdge.setProperty(junctionPoints, null);
    dummyEdge.source = dummyOutput;
    dummyEdge.target = oldEdgeTarget;

    setDummyNodeProperties(dummyNode, edge, dummyEdge);
    moveHeadLabels(edge, dummyEdge);

    return dummyEdge;
  }

  static void setDummyNodeProperties(
    LNode dummyNode,
    LEdge inEdge,
    LEdge outEdge,
  ) {
    LNode inEdgeSourceNode = inEdge.source!.node;
    LNode outEdgeTargetNode = outEdge.target!.node;

    if (inEdgeSourceNode.type == NodeType.longEdge) {
      dummyNode.setProperty(
        longEdgeSource,
        inEdgeSourceNode.getProperty(longEdgeSource),
      );
      dummyNode.setProperty(
        longEdgeTarget,
        inEdgeSourceNode.getProperty(longEdgeTarget),
      );
      dummyNode.setProperty(
        longEdgeHasLabelDummies,
        inEdgeSourceNode.getProperty(longEdgeHasLabelDummies),
      );
    } else if (inEdgeSourceNode.type == NodeType.label) {
      dummyNode.setProperty(
        longEdgeSource,
        inEdgeSourceNode.getProperty(longEdgeSource),
      );
      dummyNode.setProperty(
        longEdgeTarget,
        inEdgeSourceNode.getProperty(longEdgeTarget),
      );
      dummyNode.setProperty(longEdgeHasLabelDummies, true);
    } else if (outEdgeTargetNode.type == NodeType.label) {
      dummyNode.setProperty(
        longEdgeSource,
        outEdgeTargetNode.getProperty(longEdgeSource),
      );
      dummyNode.setProperty(
        longEdgeTarget,
        outEdgeTargetNode.getProperty(longEdgeTarget),
      );
      dummyNode.setProperty(longEdgeHasLabelDummies, true);
    } else {
      dummyNode.setProperty(longEdgeSource, inEdge.source!);
      dummyNode.setProperty(longEdgeTarget, outEdge.target!);
    }
  }

  static void moveHeadLabels(LEdge oldEdge, LEdge newEdge) {
    for (final label in oldEdge.labels.toList()) {
      final placement = label.getProperty(labelPlacement);

      if (placement == ElkEdgeLabelPlacement.head) {
        oldEdge.labels.remove(label);
        newEdge.labels.add(label);

        if (!label.hasProperty(endLabelEdge)) {
          label.setProperty(endLabelEdge, oldEdge);
        }
      }
    }
  }
}

class LongEdgeJoiner implements ILayoutProcessor {
  @override
  void process(LGraph layeredGraph) {
    final bool addUnnecessaryBendpoints = layeredGraph.getProperty(
      unnecessaryBendpoints,
    );

    for (final layer in layeredGraph.layers) {
      for (final node in layer.nodes.toList()) {
        if (node.type == NodeType.longEdge) {
          joinAt(node, addUnnecessaryBendpoints);

          layer.nodes.remove(node);
        }
      }
    }
  }

  static void joinAt(LNode longEdgeDummy, bool addUnnecessaryBendpoints) {
    List<LEdge> inputPortEdges = longEdgeDummy.ports
        .firstWhere((p) => p.side == PortSide.west)
        .incomingEdges;
    List<LEdge> outputPortEdges = longEdgeDummy.ports
        .firstWhere((p) => p.side == PortSide.east)
        .outgoingEdges;
    int edgeCount = inputPortEdges.length;

    KVector unnecessaryBendpoint = longEdgeDummy.ports.first.absoluteAnchor;

    while (edgeCount-- > 0) {
      LEdge survivingEdge = inputPortEdges.first;
      LEdge droppedEdge = outputPortEdges.first;

      List<LEdge> targetIncomingEdges = droppedEdge.target!.incomingEdges;
      int droppedEdgeListIndex = targetIncomingEdges.indexOf(droppedEdge);
      survivingEdge.target = droppedEdge.target!;
      targetIncomingEdges.remove(survivingEdge);
      targetIncomingEdges.insert(droppedEdgeListIndex, survivingEdge);

      droppedEdge.source = null;
      droppedEdge.target = null;

      KVectorChain survivingBendPoints = survivingEdge.bendPoints;

      if (addUnnecessaryBendpoints) {
        survivingBendPoints.add(unnecessaryBendpoint.clone());
      }

      for (final bendPoint in droppedEdge.bendPoints.points) {
        survivingBendPoints.add(bendPoint.clone());
      }

      List<LLabel> survivingLabels = survivingEdge.labels;
      for (final label in droppedEdge.labels) {
        survivingLabels.add(label);
      }

      KVectorChain? survivingJunctionPoints = _readJunctionPoints(
        survivingEdge,
      );
      KVectorChain? droppedJunctionsPoints = _readJunctionPoints(droppedEdge);
      if (droppedJunctionsPoints != null) {
        if (survivingJunctionPoints == null) {
          survivingJunctionPoints = KVectorChain();
          survivingEdge.setProperty(junctionPoints, survivingJunctionPoints);
        }
        for (final jp in droppedJunctionsPoints.points) {
          survivingJunctionPoints.add(jp.clone());
        }
      }
    }
  }
}
