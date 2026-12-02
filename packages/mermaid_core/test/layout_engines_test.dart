/// Tests for the layout-engine selection and the tidy-tree / elk engines.
library;

import 'support/scene.dart';

import 'package:mermaid_core/mermaid_core.dart' show Mermaid, renderSceneToSvg;

import 'package:mermaid_core/src/diagrams/flowchart/flow_layout.dart';
import 'package:mermaid_core/src/diagrams/flowchart/flow_parser.dart';
import 'package:mermaid_core/src/diagrams/flowchart/layout_engines.dart';
import 'package:mermaid_core/src/directives.dart';
import 'package:mermaid_core/src/geometry.dart';
import 'package:mermaid_core/src/ir/scene_utils.dart' show sceneNodeBounds;
import 'package:mermaid_core/src/ir/scene.dart';
import 'package:mermaid_core/src/text/approximate_text_measurer.dart';
import 'package:mermaid_core/src/theme/theme.dart';
import 'package:test/test.dart';

const measurer = ApproximateTextMeasurer();
const theme = MermaidTheme.defaultTheme;

Map<String, List<Point>> elkEdgeRoutes(RenderScene scene) => {
  for (final group in groupsOf(scene.nodes))
    if ((group.id ?? '').startsWith('edge_'))
      group.id!: [
        for (final shape in group.children.whereType<SceneShape>())
          if (shape.paintRole == ScenePaintRole.edgeStroke)
            ...edgeRoute((shape.geometry as PathGeometry).commands),
      ],
};

void main() {
  group('resolveLayout', () {
    test('defaults to elk', () {
      expect(resolveLayout('flowchart TD\nA-->B'), 'elk');
    });
    test('reads layout from frontmatter config', () {
      expect(
        resolveLayout('---\nconfig:\n  layout: elk\n---\nflowchart TD\nA-->B'),
        'elk',
      );
    });
    test('reads layout from init directive', () {
      expect(
        resolveLayout("%%{init: {'layout': 'tidy-tree'}}%%\ngraph TD\nA-->B"),
        'tidy-tree',
      );
    });
    test('flowchart-elk keyword selects elk', () {
      expect(resolveLayout('flowchart-elk TD\nA-->B'), 'elk');
    });
    test('flowchart.defaultRenderer in init directive selects elk', () {
      expect(
        resolveLayout(
          "%%{init: {'flowchart': {'defaultRenderer': 'elk'}}}%%\n"
          'flowchart TD\nA-->B',
        ),
        'elk',
      );
    });
    test('flowchart.defaultRenderer in frontmatter selects elk', () {
      expect(
        resolveLayout(
          '---\nconfig:\n  flowchart:\n'
          '    defaultRenderer: elk\n---\nflowchart TD\nA-->B',
        ),
        'elk',
      );
    });
    test('another diagram defaultRenderer does not select flowchart elk', () {
      expect(
        resolveLayout(
          '---\nconfig:\n  layout: dagre\n  state:\n'
          '    defaultRenderer: elk\n---\nstateDiagram-v2\n[*] --> A',
        ),
        'dagre',
      );
    });
    test('reads layout from a separate init directive alongside look', () {
      // The website emits layout and look as two separate %%{init}%% lines;
      // all init directives must be merged, not just the first.
      const src =
          "%%{init: {'look': 'handDrawn'}}%%\n"
          "%%{init: {'layout': 'elk'}}%%\ngraph TD\nA-->B";
      expect(resolveLayout(src), 'elk');
      expect(resolveLook(src).isHandDrawn, isTrue);
    });
  });

  group('tidyTreeLayout', () {
    test('parent is centered over its children', () {
      final centers = tidyTreeLayout(
        ['r', 'a', 'b'],
        {
          'r': const Size(40, 30),
          'a': const Size(40, 30),
          'b': const Size(40, 30),
        },
        [('r', 'a'), ('r', 'b')],
        flow: TreeFlow.topBottom,
      );
      // Root sits between its two children on the x axis, above them on y.
      expect(
        centers['r']!.x,
        closeTo((centers['a']!.x + centers['b']!.x) / 2, 1),
      );
      expect(centers['r']!.y, lessThan(centers['a']!.y));
    });
  });

  group('engine end-to-end', () {
    final g = parseFlowchart('flowchart TD\nRoot-->A\nRoot-->B\nA-->A1');

    test('flowcharts and states use ELK by default and honor explicit Dagre', () {
      const renderer = Mermaid(measurer: measurer);
      for (final source in [
        'flowchart TD\nA-->B\nA-->C\nB-->D\nC-->D',
        'stateDiagram-v2\nA-->B\nA-->C\nB-->D\nC-->D',
      ]) {
        String svg(String diagram) =>
            renderSceneToSvg(renderer.render(diagram));
        final defaultSvg = svg(source);
        final dagre = svg('---\nconfig:\n  layout: dagre\n---\n$source');
        expect(defaultSvg, svg("%%{init: {'layout':'elk'}}%%\n$source"));
        expect(defaultSvg, isNot(dagre));
        if (source.startsWith('flowchart')) {
          expect(
            svg(
              "%%{init: {'flowchart':{'defaultRenderer':'dagre-wrapper'}}}%%\n$source",
            ),
            dagre,
          );
        }
      }
    });

    test('every engine produces a valid scene', () {
      for (final engine in ['dagre', 'tidy-tree', 'elk']) {
        final scene = layoutFlowchart(
          g,
          measurer: measurer,
          theme: theme,
          engine: engine,
        );
        expect(scene.nodes, isNotEmpty, reason: engine);
        final texts = flattenScene(
          scene.nodes,
        ).whereType<SceneText>().map((t) => t.text).toSet();
        expect(
          texts.containsAll({'Root', 'A', 'B', 'A1'}),
          isTrue,
          reason: engine,
        );
      }
    });

    test('elk routes edges orthogonally (linear), unlike dagre curves', () {
      final g2 = parseFlowchart('graph TD\n  A-->B\n  A-->C\n  B-->D\n  C-->D');
      bool anyCubic(String engine) {
        final scene = layoutFlowchart(
          g2,
          measurer: measurer,
          theme: theme,
          engine: engine,
        );
        return flattenScene(scene.nodes)
            .whereType<SceneGroup>()
            .where((g) => (g.id ?? '').startsWith('edge_'))
            .expand((g) => g.children.whereType<SceneShape>())
            .whereType<SceneShape>()
            .map((s) => s.geometry)
            .whereType<PathGeometry>()
            .expand((p) => p.commands)
            .any((c) => c is CubicTo);
      }

      // dagre uses smooth basis curves (CubicTo); elk uses sharp orthogonal
      // segments (no CubicTo on the edge lines).
      expect(anyCubic('dagre'), isTrue);
      expect(anyCubic('elk'), isFalse);
    });

    test('tidy-tree fans antiparallel edges to opposite sides (P15)', () {
      final scene = layoutFlowchart(
        parseFlowchart('graph TD\n  A-->B{Q}\n  B-->D[Debug]\n  D-->B'),
        measurer: measurer,
        theme: theme,
        engine: 'tidy-tree',
      );
      // Centroid of an edge group's path (its bow direction).
      Point centroid(String idPrefix) {
        final group = flattenScene(scene.nodes)
            .whereType<SceneGroup>()
            .firstWhere((g) => (g.id ?? '').startsWith(idPrefix));
        final geo =
            group.children.whereType<SceneShape>().first.geometry
                as PathGeometry;
        final pts = <Point>[];
        for (final c in geo.commands) {
          switch (c) {
            case MoveTo():
              pts.add(c.p);
            case LineTo():
              pts.add(c.p);
            case CubicTo():
              pts
                ..add(c.c1)
                ..add(c.c2)
                ..add(c.p);
            case QuadTo():
              pts
                ..add(c.c)
                ..add(c.p);
            case ClosePath():
              break;
          }
        }
        var sx = 0.0, sy = 0.0;
        for (final p in pts) {
          sx += p.x;
          sy += p.y;
        }
        return Point(sx / pts.length, sy / pts.length);
      }

      final bd = centroid('edge_B_D');
      final db = centroid('edge_D_B');
      // The two curves bow to opposite sides — their centroids are well apart
      // (the bug routed both on the same line → near-identical centroids).
      final dx = bd.x - db.x, dy = bd.y - db.y;
      expect(dx * dx + dy * dy, greaterThan(15 * 15));
    });

    test('feedback across groups keeps its arrow on the original target', () {
      // Mermaid 12.4.1 lays Frontend above Backend when orientFeedbackEdges
      // is on and below it when off. Renderer → Preview keeps its direction.
      const source = '''
flowchart TD
  subgraph Frontend
    Editor --> Preview
  end
  subgraph Backend
    Parser --> Layout --> Renderer
  end
  Editor --> Parser
  Renderer --> Preview''';
      for (final orient in [true, false]) {
        final scene = const Mermaid(measurer: measurer).render(
          '%%{init: {"elk": {"orientFeedbackEdges": $orient}}}%%\n$source',
        );
        final route = elkEdgeRoutes(scene)['edge_Renderer_Preview_4']!;
        final nodes = {
          for (final g in groupsOf(scene.nodes))
            if (g.id == 'Renderer' || g.id == 'Preview')
              g.id!: sceneNodeBounds(g)!.center,
        };
        expect(route.first.y > route.last.y, orient);
        for (final (point, near, far) in [
          (route.first, 'Renderer', 'Preview'),
          (route.last, 'Preview', 'Renderer'),
        ]) {
          expect(
            point.distanceTo(nodes[near]!),
            lessThan(point.distanceTo(nodes[far]!)),
          );
        }
      }
    });

    test(
      'elk lays out subgraphs via the faithful port (recursive hierarchy)',
      () {
        // The faithful ELK port now supports hierarchy (recursive
        // SEPARATE_CHILDREN), so an elk flowchart with a cluster lays out — the
        // cluster group is present and edges are orthogonal (no curves).
        final src = '''
flowchart TB
  A-->B
  subgraph S1[Cluster]
    B-->C
    B-->D
  end
  C-->E
  D-->E''';
        final scene = layoutFlowchart(
          parseFlowchart(src),
          measurer: measurer,
          theme: theme,
          engine: 'elk',
        );
        final groups = flattenScene(scene.nodes).whereType<SceneGroup>();
        expect(
          groups.any((g) => g.id == 'S1'),
          isTrue,
          reason: 'cluster S1 should be laid out under elk',
        );
        final anyCubic = flattenScene(scene.nodes)
            .whereType<SceneGroup>()
            .where((g) => (g.id ?? '').startsWith('edge_'))
            .expand((g) => g.children.whereType<SceneShape>())
            .map((s) => s.geometry)
            .whereType<PathGeometry>()
            .expand((p) => p.commands)
            .any((c) => c is CubicTo);
        expect(anyCubic, isFalse, reason: 'elk edges are orthogonal');
      },
    );

    test('elk edges between two ranks bend at most twice (#93)', () {
      final scene = layoutFlowchart(
        parseFlowchart(
          'flowchart TD\n  A --> C\n  A --> D\n  B --> C\n'
          '  B --> D\n  A --> E\n  B --> E',
        ),
        measurer: measurer,
        theme: theme,
        engine: 'elk',
      );
      final routes = elkEdgeRoutes(scene);
      expect(routes, hasLength(6));
      routes.forEach((id, points) {
        expect(points.length, lessThanOrEqualTo(4), reason: '$id: $points');
      });
    });

    test('elk placement differs from dagre', () {
      final g3 = parseFlowchart('graph TD\n  A-->B\n  A-->C\n  B-->D\n  C-->D');
      Map<String, Point> centers(String engine) {
        final scene = layoutFlowchart(
          g3,
          measurer: measurer,
          theme: theme,
          engine: engine,
        );
        final out = <String, Point>{};
        for (final t in flattenScene(scene.nodes).whereType<SceneText>()) {
          out[t.text] = Point(t.bounds.center.x, t.bounds.center.y);
        }
        return out;
      }

      final dagreC = centers('dagre');
      final elkC = centers('elk');
      // At least one node lands in a measurably different place.
      final moved = ['A', 'B', 'C', 'D'].any((id) {
        final a = dagreC[id]!, b = elkC[id]!;
        final dx = a.x - b.x, dy = a.y - b.y;
        return dx * dx + dy * dy > 1.0;
      });
      expect(moved, isTrue, reason: 'elk should not reproduce dagre placement');
    });
  });
}
