import 'dart:math' as math;
import 'dart:typed_data';

import 'generated/port_ranks.dart';
import 'intermediate_ports.dart' show portConstraints, portDummy;
import 'lgraph.dart';
import 'property.dart';

part 'port_distribution.g.dart';

const portDistributionOrderFixed = Property<bool>('p3.portOrderFixed', false);
const northSouthOriginPort = Property<LPort?>('northSouthOriginPort', null);
const _dummyKey = portDummy;

/// Graph storage for ELK's generated barycenter port distribution methods.
class PortDistributor {
  PortDistributor(this._ranker, List<List<LNode>> order)
    : _portBarycenter = Float32List(_ranker.ranks.length),
      _priorPortIndex = Uint32List(_ranker.ranks.length),
      _layerIndices = {
        for (var i = 0; i < order.length; i++)
          if (order[i].isNotEmpty) order[i].first.layer!: i,
      },
      _nodePositions = [
        for (final layer in order) List.generate(layer.length, (i) => i),
      ];

  final PortRanker _ranker;
  final Map<Layer, int> _layerIndices;
  final List<List<int>> _nodePositions;
  final Float32List _portBarycenter;
  final Uint32List _priorPortIndex;
  final _inLayerPorts = <LPort>[];
  double _minBarycenter = 0;
  double _maxBarycenter = 0;

  // Public ElkPort endpoints arrive directly on their original port. The Dart
  // importer currently does not construct ELK's north/south intermediate dummies.
  void _prepareDirectNorthSouthPorts(LNode node) {
    for (final port in node.ports) {
      if (port.identifier == null ||
          (port.side != PortSide.north && port.side != PortSide.south) ||
          port.degree == 0 ||
          port.getProperty(_dummyKey) != null) {
        continue;
      }
      var sum = 0;
      for (final other in _connectedPorts(port)) {
        sum += _nodePositions[_layerIndices[other.node.layer]!][other.node.id];
      }
      _portBarycenter[port.id] = sum / port.degree;
    }
  }

  // Collections.sort in Java preserves the original order when keys compare equal.
  void _stableSort(List<LPort> ports, Comparator<LPort> compare) {
    if (ports.length < 2) return;
    for (var i = 0; i < ports.length; i++) {
      _priorPortIndex[ports[i].id] = i;
    }
    ports.sort((a, b) {
      final result = compare(a, b);
      return result == 0
          ? _priorPortIndex[a.id] - _priorPortIndex[b.id]
          : result;
    });
  }
}

final _floatStorage = Float32List(1);
double _float32(double value) => (_floatStorage..[0] = value)[0];

// Node ports sort by side before barycenter. A single port or an already
// ordered pair on different sides keeps its order for the entire sweep.
bool _portOrderIsUnambiguous(LNode node) {
  final ports = node.ports;
  return ports.length < 2 ||
      (ports.length == 2 && ports[0].side.index < ports[1].side.index);
}

bool _orderIsFixed(LNode node) =>
    node.getProperty(portDistributionOrderFixed) ||
    node.getProperty(portConstraints).isOrderFixed;

PortSide _opposed(PortSide side) => switch (side) {
  PortSide.east => PortSide.west,
  PortSide.west => PortSide.east,
  PortSide.north => PortSide.south,
  PortSide.south => PortSide.north,
  PortSide.undefined => PortSide.undefined,
};

Iterable<LPort> _portsOnSide(LNode node, PortSide side) =>
    node.ports.where((port) => port.side == side);

Iterable<LPort> _connectedPorts(LPort port) sync* {
  for (final edge in port.incomingEdges) {
    yield edge.source!;
  }
  for (final edge in port.outgoingEdges) {
    yield edge.target!;
  }
}
