import 'package:elk/elk.dart';

List<double> rect(dynamic e) => [e.x, e.y, e.width, e.height];
List<double> point(ElkPoint p) => [p.x, p.y];

Map<String, Object> publicGeometry(
  ElkResult result, {
  ElkGraph? withOptionsFrom,
  bool sectionMetadata = false,
}) {
  final nodes = result.nodesById;
  final properties = <String, Map<String, Object>>{};
  void collect(ElkNode input) {
    final positioned = nodes[input.id];
    if (positioned != null) {
      final values = <String, Object>{
        for (final key in [
          'rectpacking.currentPosition',
          'radial.orderId',
          'radial.rotation.targetAngle',
          'layered.layering.layerId',
          'layered.crossingMinimization.positionId',
        ])
          if (num.tryParse('${input.layoutOptions?.option(key)}')
              case final num value)
            key: value,
        ...positioned.computedLayoutOptions,
      };
      if (values.isNotEmpty) properties[input.id] = values;
    }
    input.children.forEach(collect);
  }

  withOptionsFrom?.children.forEach(collect);
  return {
    if (properties.isNotEmpty) 'computedNodeOptions': properties,
    'bounds': [result.width, result.height],
    'nodes': {for (final n in nodes.values) n.id: rect(n)},
    if (result.labels.isNotEmpty)
      'rootLabels': result.labels.map(rect).toList(),
    'ports': {
      for (final p in result.ports) p.id: rect(p),
      for (final n in nodes.values)
        for (final p in n.ports) p.id: rect(p),
    },
    if (sectionMetadata)
      'sectionMetadata': {
        for (final e in result.edges)
          if (e.sections.isNotEmpty)
            e.id: [
              for (final s in e.sections)
                {
                  if (s.id != null) 'id': s.id,
                  if (s.incomingShape != null) 'incomingShape': s.incomingShape,
                  if (s.outgoingShape != null) 'outgoingShape': s.outgoingShape,
                },
            ],
      },
    'edges': {
      for (final e in result.edges)
        e.id: [for (final s in e.sections) s.points.map(point).toList()],
    },
    'junctions': {
      for (final e in result.edges)
        if (e.junctionPoints.isNotEmpty)
          e.id: e.junctionPoints.map(point).toList(),
    },
    'nodeLabels': {
      for (final n in nodes.values)
        if (n.labels.isNotEmpty) n.id: n.labels.map(rect).toList(),
    },
    'portLabels': {
      for (final p in result.ports)
        if (p.labels.isNotEmpty) p.id: p.labels.map(rect).toList(),
      for (final n in nodes.values)
        for (final p in n.ports)
          if (p.labels.isNotEmpty) p.id: p.labels.map(rect).toList(),
    },
    'edgeLabels': {
      for (final e in result.edges)
        if (e.labels.isNotEmpty) e.id: e.labels.map(rect).toList(),
    },
  };
}
