/*******************************************************************************
 * Copyright (c) 2016, 2020 Kiel University and others.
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
// Generated from ELK Layered 0.12.2 ForsterConstraintResolver.java.

import 'dart:typed_data';

import '../barycenter_calculation.dart';
import '../lgraph.dart';
import '../property.dart';

const inLayerSuccessors = Property<List<LNode>?>('inLayerSuccessors');
const inLayerLayoutUnit = Property<LNode?>('inLayerLayoutUnit');
const betweenNonDummyNodes = Property<bool>(
  'inLayerSuccessorConstraintBetweenNonDummies',
  false,
);

class ForsterConstraintResolver {
  ForsterConstraintResolver(
    List<List<LNode>> order,
    this._states, {
    required this.constraintsBetweenNonDummies,
  }) {
    for (final layer in order) {
      for (final node in layer) {
        final unit = node.getProperty(inLayerLayoutUnit);
        if (unit != null) {
          (_layoutUnits[unit] ??= <LNode>[]).add(node);
          _constrainedLayers.add(node.layer);
        }
        if (node.getProperty(inLayerSuccessors)?.isNotEmpty ?? false) {
          _constrainedLayers.add(node.layer);
        }
      }
    }
  }

  final List<List<BarycenterState>> _states;
  final bool constraintsBetweenNonDummies;
  final _layoutUnits = <LNode, List<LNode>>{};
  final _constrainedLayers = <Layer?>{};
  final _groups = <LNode, _ConstraintGroup>{};
  final _binary32 = Float32List(1);
  double _float32(double value) {
    _binary32[0] = value;
    return _binary32[0];
  }

  BarycenterState _stateOf(LNode node) => _states[node.layer!.index][node.id];
  _ConstraintGroup _groupOf(LNode node) => _groups[node]!;
  // Dart's public node-ID references can name nodes outside the current layer.
  Iterable<LNode> _successors(LNode node) =>
      (node.getProperty(inLayerSuccessors) ?? const <LNode>[]).where(
        (other) => other.layer == node.layer,
      );

  void processConstraints(List<LNode> nodes) {
    if (nodes.isEmpty || !_constrainedLayers.contains(nodes.first.layer)) {
      return;
    }
    for (final node in nodes) {
      _groups[node] = _ConstraintGroup.single(this, node);
    }

    if (constraintsBetweenNonDummies) {
      _process(nodes, true);
      for (final node in nodes) {
        _groups[node] = _ConstraintGroup.single(this, node);
      }
    }

    _process(nodes, false);
  }

  void _process(List<LNode> nodes, bool onlyBetweenNormalNodes) {
    List<_ConstraintGroup> groups = [];
    for (final node in nodes) {
      groups.add(_groupOf(node));
    }

    _buildConstraintsGraph(groups, onlyBetweenNormalNodes);

    (_ConstraintGroup, _ConstraintGroup)? violatedConstraint;
    while ((violatedConstraint = _findViolatedConstraint(groups)) != null) {
      _handleViolatedConstraint(
        violatedConstraint!.$1,
        violatedConstraint.$2,
        groups,
      );
    }

    nodes.clear();
    for (final group in groups) {
      for (final node in group.nodes) {
        nodes.add(node);
        _stateOf(node).barycenter = group.getBarycenter();
      }
    }
  }

  void _buildConstraintsGraph(
    List<_ConstraintGroup> groups,
    bool onlyBetweenNormalNodes,
  ) {
    for (final group in groups) {
      group.outgoingConstraints = null;
      group.incomingConstraintsCount = 0;
    }

    LNode? lastNonDummyNode;
    for (final group in groups) {
      LNode node = group.nodes.single;

      if (onlyBetweenNormalNodes && node.type != NodeType.normal) {
        continue;
      }

      for (final successor in _successors(node)) {
        if (!onlyBetweenNormalNodes || successor.type == NodeType.normal) {
          group.getOutgoingConstraints().add(_groupOf(successor));
          _groupOf(successor).incomingConstraintsCount++;
        }
      }

      if (!onlyBetweenNormalNodes && node.type == NodeType.normal) {
        if (lastNonDummyNode != null) {
          for (final lastUnitNode
              in (_layoutUnits[lastNonDummyNode] ?? const <LNode>[])) {
            for (final currentUnitNode
                in (_layoutUnits[node] ?? const <LNode>[])) {
              _groupOf(
                lastUnitNode,
              ).getOutgoingConstraints().add(_groupOf(currentUnitNode));
              _groupOf(currentUnitNode).incomingConstraintsCount++;
            }
          }
        }

        lastNonDummyNode = node;
      }
    }
  }

  (_ConstraintGroup, _ConstraintGroup)? _findViolatedConstraint(
    List<_ConstraintGroup> groups,
  ) {
    List<_ConstraintGroup>? activeGroups;

    for (final group in groups) {
      group.incomingConstraints = null;

      if (group.hasOutgoingConstraints() &&
          group.incomingConstraintsCount == 0) {
        if (activeGroups == null) {
          activeGroups = [];
        }
        activeGroups.add(group);
      }
    }

    if (activeGroups != null) {
      while (activeGroups.isNotEmpty) {
        _ConstraintGroup group = activeGroups.removeAt(0);

        if (group.hasIncomingConstraints()) {
          for (final predecessor in group.getIncomingConstraints()) {
            if (_float32(predecessor.getBarycenter()!) ==
                _float32(group.getBarycenter()!)) {
              if (groups.indexOf(predecessor) > groups.indexOf(group)) {
                return (predecessor, group);
              }
            } else if (predecessor.getBarycenter()! > group.getBarycenter()!) {
              return (predecessor, group);
            }
          }
        }

        for (final successor in group.getOutgoingConstraints()) {
          List<_ConstraintGroup> successorIncomingList = successor
              .getIncomingConstraints();
          successorIncomingList.insert(0, group);

          if (successor.incomingConstraintsCount ==
              successorIncomingList.length) {
            activeGroups.add(successor);
          }
        }
      }
    }

    return null;
  }

  void _handleViolatedConstraint(
    _ConstraintGroup firstNodeGroup,
    _ConstraintGroup secondNodeGroup,
    List<_ConstraintGroup> nodeGroups,
  ) {
    _ConstraintGroup newNodeGroup = _ConstraintGroup.merge(
      this,
      firstNodeGroup,
      secondNodeGroup,
    );

    int position = 0;
    bool alreadyInserted = false;
    while (position < nodeGroups.length) {
      _ConstraintGroup nodeGroup = nodeGroups[position++];

      if (nodeGroup == firstNodeGroup || nodeGroup == secondNodeGroup) {
        nodeGroups.removeAt(--position);
      } else if (!alreadyInserted &&
          nodeGroup.getBarycenter()! > newNodeGroup.getBarycenter()!) {
        nodeGroups.insert(position - 1, newNodeGroup);

        alreadyInserted = true;
      } else if (nodeGroup.hasOutgoingConstraints()) {
        bool firstNodeGroupConstraint = nodeGroup
            .getOutgoingConstraints()
            .remove(firstNodeGroup);
        bool secondNodeGroupConstraint = nodeGroup
            .getOutgoingConstraints()
            .remove(secondNodeGroup);

        if (firstNodeGroupConstraint || secondNodeGroupConstraint) {
          nodeGroup.getOutgoingConstraints().add(newNodeGroup);
          newNodeGroup.incomingConstraintsCount++;
        }
      }
    }

    if (!alreadyInserted) {
      nodeGroups.add(newNodeGroup);
    }
  }
}

class _ConstraintGroup {
  _ConstraintGroup.single(this.resolver, LNode node) : nodes = [node];
  final ForsterConstraintResolver resolver;
  final List<LNode> nodes;
  // Java initializes singleton groups with zero weight and degree, separately
  // from the node’s edge-weight state. Merged groups inherit the group values.
  double summedWeight = 0;
  int degree = 0;
  int incomingConstraintsCount = 0;
  List<_ConstraintGroup>? outgoingConstraints;
  List<_ConstraintGroup>? incomingConstraints;
  List<_ConstraintGroup> getOutgoingConstraints() => outgoingConstraints ??= [];
  List<_ConstraintGroup> getIncomingConstraints() => incomingConstraints ??= [];
  bool hasOutgoingConstraints() => outgoingConstraints?.isNotEmpty ?? false;
  bool hasIncomingConstraints() => incomingConstraints?.isNotEmpty ?? false;
  double? getBarycenter() => resolver._stateOf(nodes.first).barycenter;

  _ConstraintGroup.merge(
    this.resolver,
    _ConstraintGroup nodeGroup1,
    _ConstraintGroup nodeGroup2,
  ) : nodes = [...nodeGroup1.nodes, ...nodeGroup2.nodes] {
    if (nodeGroup1.outgoingConstraints != null) {
      outgoingConstraints = List.of(nodeGroup1.outgoingConstraints!);
      outgoingConstraints!.remove(nodeGroup2);
      if (nodeGroup2.outgoingConstraints != null) {
        for (final candidate in nodeGroup2.outgoingConstraints!) {
          if (candidate == nodeGroup1) {
            continue;
          } else if (outgoingConstraints!.contains(candidate)) {
            candidate.incomingConstraintsCount--;
          } else {
            outgoingConstraints!.add(candidate);
          }
        }
      }
    } else if (nodeGroup2.outgoingConstraints != null) {
      outgoingConstraints = List.of(nodeGroup2.outgoingConstraints!);
      outgoingConstraints!.remove(nodeGroup1);
    }

    summedWeight = nodeGroup1.summedWeight + nodeGroup2.summedWeight;
    degree = nodeGroup1.degree + nodeGroup2.degree;

    if (degree > 0) {
      setBarycenter(summedWeight / degree);
    } else if (nodeGroup1.getBarycenter() != null &&
        nodeGroup2.getBarycenter() != null) {
      setBarycenter(
        (nodeGroup1.getBarycenter()! + nodeGroup2.getBarycenter()!) / 2,
      );
    } else if (nodeGroup1.getBarycenter() != null) {
      setBarycenter(nodeGroup1.getBarycenter());
    } else if (nodeGroup2.getBarycenter() != null) {
      setBarycenter(nodeGroup2.getBarycenter());
    }
  }
  void setBarycenter(double? barycenter) {
    for (final node in nodes) {
      resolver._stateOf(node).barycenter = barycenter;
    }
  }
}
