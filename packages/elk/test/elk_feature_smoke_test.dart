import 'package:elk/elk.dart';
import 'package:test/test.dart';

/// Smoke tests for graph features that the layered engine once lacked:
/// each one lays out without throwing.
void main() {
  group('graph features lay out', () {
    test('hierarchy (compound nodes)', () {
      final res = const ElkLayered().layout(
        const ElkGraph(
          children: [
            ElkNode(
              id: 'g',
              children: [ElkNode(id: 'c', width: 40, height: 20)],
            ),
          ],
        ),
      );
      final g = res.children.single;
      expect(g.id, 'g');
      expect(g.children.single.id, 'c');
    });

    test('explicit ports', () {
      const graph = ElkGraph(
        children: [
          ElkNode(
            id: 'n',
            width: 40,
            height: 20,
            ports: [ElkPort(id: 'p')],
          ),
        ],
      );
      final res = const ElkLayered().layout(graph);
      final n = res.nodesById['n']!;
      expect(n.ports, hasLength(1));
      expect(n.ports.single.id, 'p');
    });

    test('self-loops route as an orthogonal loop', () {
      final res = const ElkLayered().layout(
        const ElkGraph(
          children: [ElkNode(id: 'a', width: 40, height: 20)],
          edges: [
            ElkEdge(id: 'e', sources: ['a'], targets: ['a']),
          ],
        ),
      );
      final loop = res.edges.singleWhere((e) => e.id == 'e');
      expect(loop.sections.first.points.length, greaterThanOrEqualTo(2));
    });

    test('model order', () {
      final res = const ElkLayered().layout(
        const ElkGraph(
          layoutOptions: ElkLayoutOptions(forceNodeModelOrder: true),
          children: [ElkNode(id: 'a', width: 40, height: 20)],
        ),
      );
      expect(res.children.single.id, 'a');
    });
  });
}
