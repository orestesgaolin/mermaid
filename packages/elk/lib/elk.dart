/// Synchronous graph layout in Dart, with an elkjs-style graph model.
/// Select a provider with [ElkLayoutOptions.algorithm] and [Elk.layout].
///
/// ```dart
/// final result = const ElkLayered().layout(ElkGraph(
///   layoutOptions: ElkLayoutOptions(direction: ElkDirection.down),
///   children: [ElkNode(id: 'a', width: 80, height: 40), ElkNode(id: 'b', width: 80, height: 40)],
///   edges: [ElkEdge(id: 'e1', sources: ['a'], targets: ['b'])],
/// ));
/// for (final node in result.children) {
///   print('${node.id}: ${node.x}, ${node.y}');
/// }
/// ```
library;

export 'src/api/graph.dart';
export 'src/api/options.dart';
export 'src/api/result.dart';
export 'src/engine/elk_layered.dart';
export 'src/engine/elk_engine.dart';
