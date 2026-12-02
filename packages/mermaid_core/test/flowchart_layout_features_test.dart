/// Tests for self-loop edges and per-subgraph direction layout.
library;

import 'support/fixtures.dart';

import 'package:mermaid_core/src/diagrams/flowchart/flow_layout.dart';
import 'package:mermaid_core/src/diagrams/flowchart/flow_model.dart';
import 'package:mermaid_core/src/diagrams/flowchart/flow_parser.dart';
import 'package:mermaid_core/src/color.dart';
import 'package:mermaid_core/src/geometry.dart';
import 'package:mermaid_core/src/ir/scene.dart';
import 'package:mermaid_core/src/text/approximate_text_measurer.dart';
import 'package:mermaid_core/src/theme/theme.dart';
import 'package:mermaid_core/src/text/label_text.dart';
import 'package:test/test.dart';

RenderScene layout(FlowGraph g, {String engine = 'elk'}) => layoutFlowchart(
  g,
  engine: engine,
  measurer: const ApproximateTextMeasurer(),
  theme: MermaidTheme.defaultTheme,
);

FlowNode node(String id) => FlowNode(id: id, label: LabelText(id));

/// Flattens the scene tree, returning every node with its group path.
List<(List<String?>, SceneNode)> flatten(
  List<SceneNode> nodes, [
  List<String?> path = const [],
]) {
  final out = <(List<String?>, SceneNode)>[];
  for (final n in nodes) {
    out.add((path, n));
    if (n is SceneGroup) {
      out.addAll(flatten(n.children, [...path, n.id]));
    }
  }
  return out;
}

/// The point a path command draws to.
Point endPointOf(PathCommand command) => switch (command) {
  MoveTo(:final p) => p,
  LineTo(:final p) => p,
  QuadTo(:final p) => p,
  CubicTo(:final p) => p,
  ClosePath() => fail('a path must not end with a close command'),
};

SceneGroup groupById(RenderScene scene, String id) => flatten(
  scene.nodes,
).map((e) => e.$2).whereType<SceneGroup>().firstWhere((g) => g.id == id);

Rect groupBounds(SceneGroup g) {
  Rect? acc;
  for (final (_, n) in flatten(g.children)) {
    final b = switch (n) {
      SceneShape(geometry: RectGeometry(:final rect)) => rect,
      SceneText(:final bounds) => bounds,
      _ => null,
    };
    if (b != null) acc = acc == null ? b : acc.union(b);
  }
  return acc!;
}

void main() {
  test('fixture 07 basis edges meet their arrowheads', () {
    final source = readFixture('upstream_flowcharts/07.mmd');
    final scene = layout(parseFlowchart(source));

    for (final id in [
      'edge_c0102290_1ec3_e711_8c5a_005056ad0002_71082290_1ec3_e711_8c5a_005056ad0002_37',
      'edge_9a072290_1ec3_e711_8c5a_005056ad0002_d6072290_1ec3_e711_8c5a_005056ad0002_38',
    ]) {
      final shapes = groupById(scene, id).children.whereType<SceneShape>();
      final path = shapes
          .map((node) => node.geometry)
          .whereType<PathGeometry>()
          .single;
      final head = shapes
          .map((node) => node.geometry)
          .whereType<PolygonGeometry>()
          .single;

      // The arrowhead is `[tip, base + perp * 4, base - perp * 4]`, so the
      // midpoint of its trailing edge is where the line has to stop: any gap
      // there shows as a break between the route and its arrow, any overlap
      // as a line poking through the head.
      final base = Point(
        (head.points[1].x + head.points[2].x) / 2,
        (head.points[1].y + head.points[2].y) / 2,
      );
      final end = endPointOf(path.commands.last);
      expect(
        end.distanceTo(base),
        lessThan(0.01),
        reason: '$id must end exactly where its arrowhead begins',
      );

      // ...and approach it, rather than passing the tip and folding back.
      final beforeEnd = endPointOf(path.commands[path.commands.length - 2]);
      final tip = head.points.first;
      expect(
        end.distanceTo(tip),
        lessThan(beforeEnd.distanceTo(tip)),
        reason: '$id must close on its arrow tip, not overshoot it',
      );
    }

    final sqlAgentPath =
        groupById(
              scene,
              'edge_c0102290_1ec3_e711_8c5a_005056ad0002_71082290_1ec3_e711_8c5a_005056ad0002_37',
            ).children
            .whereType<SceneShape>()
            .map((shape) => shape.geometry)
            .whereType<PathGeometry>()
            .single;
    final start = (sqlAgentPath.commands.first as MoveTo).p;
    final firstSegmentEnd = (sqlAgentPath.commands[1] as LineTo).p;
    final end = endPointOf(sqlAgentPath.commands.last);
    final firstStep = firstSegmentEnd - start;
    final sourceToTarget = end - start;
    final forwardProgress =
        firstStep.x * sourceToTarget.x + firstStep.y * sourceToTarget.y;
    final approachAlignment =
        forwardProgress /
        (start.distanceTo(firstSegmentEnd) * start.distanceTo(end));
    expect(
      approachAlignment,
      greaterThan(0.25),
      reason:
          'SQLAgent -> MSSQLSERVER must not start by moving away from '
          'its target and fold back into a near-hairpin',
    );
  });

  group('self-loops', () {
    test('loop stays right of node center with arrowhead, inside scene', () {
      final g = FlowGraph(
        direction: FlowDirection.tb,
        nodes: {'A': node('A')},
        edges: const [FlowEdge(from: 'A', to: 'A', label: LabelText('again'))],
      );
      final scene = layout(g);
      final edgeGroup = groupById(scene, 'edge_A_A_0');
      final path = edgeGroup.children.whereType<SceneShape>().firstWhere(
        (s) => s.geometry is PathGeometry,
        orElse: () => fail('no loop path emitted'),
      );
      final nodeGroup = groupById(scene, 'A');
      final nodeRect = groupBounds(nodeGroup);
      for (final cmd in (path.geometry as PathGeometry).commands) {
        final pts = switch (cmd) {
          MoveTo(:final p) => [p],
          LineTo(:final p) => [p],
          CubicTo(:final c1, :final c2, :final p) => [c1, c2, p],
          QuadTo(:final c, :final p) => [c, p],
          ClosePath() => const <Point>[],
        };
        for (final p in pts) {
          expect(
            p.x,
            greaterThanOrEqualTo(nodeRect.center.x),
            reason: 'loop should bulge to the right of the node',
          );
          expect(
            scene.size.width,
            greaterThanOrEqualTo(p.x),
            reason: 'loop must stay inside the scene',
          );
        }
      }
      // Arrowhead present (point head = filled triangle polygon).
      expect(
        edgeGroup.children.whereType<SceneShape>().any(
          (s) => s.geometry is PolygonGeometry && s.fill != null,
        ),
        isTrue,
      );
      // Label emitted.
      expect(
        flatten(
          scene.nodes,
        ).map((e) => e.$2).whereType<SceneText>().any((t) => t.text == 'again'),
        isTrue,
      );
    });

    test('two self-loops on one node are offset from each other', () {
      final g = FlowGraph(
        direction: FlowDirection.tb,
        nodes: {'A': node('A')},
        edges: const [
          FlowEdge(from: 'A', to: 'A'),
          FlowEdge(from: 'A', to: 'A'),
        ],
      );
      final scene = layout(g);
      double maxX(SceneGroup grp) {
        var x = double.negativeInfinity;
        for (final (_, n) in flatten(grp.children)) {
          if (n is SceneShape && n.geometry is PathGeometry) {
            for (final cmd in (n.geometry as PathGeometry).commands) {
              if (cmd is CubicTo) {
                x = [x, cmd.c1.x, cmd.c2.x].reduce((a, b) => a > b ? a : b);
              }
            }
          }
        }
        return x;
      }

      final x0 = maxX(groupById(scene, 'edge_A_A_0'));
      final x1 = maxX(groupById(scene, 'edge_A_A_1'));
      expect((x1 - x0).abs(), greaterThan(8));
    });
  });

  group('edges targeting subgraph ids', () {
    FlowGraph clusterTarget({FlowDirection? sgDirection}) => FlowGraph(
      direction: FlowDirection.tb,
      nodes: {
        for (final id in ['x', 'm1', 'm2', 's']) id: node(id),
      },
      edges: const [
        FlowEdge(from: 'x', to: 's'),
        FlowEdge(from: 'm1', to: 'm2'),
      ],
      subgraphs: [
        FlowSubgraph(
          id: 's',
          title: LabelText('Cluster'),
          nodeIds: const ['m1', 'm2'],
          direction: sgDirection,
        ),
      ],
    );

    void expectStopsAtBorder(RenderScene scene) {
      final edge = groupById(scene, 'edge_x_s_0');
      final path = edge.children.whereType<SceneShape>().firstWhere(
        (s) => s.geometry is PathGeometry,
      );
      final endPoint = switch ((path.geometry as PathGeometry).commands.last) {
        LineTo(:final p) => p,
        CubicTo(:final p) => p,
        MoveTo(:final p) => p,
        _ => fail('unexpected trailing command'),
      };
      final cluster = groupBounds(groupById(scene, 's'));
      expect(
        (endPoint.y - cluster.top).abs(),
        lessThan(12),
        reason:
            'arrow should stop at the cluster border, got $endPoint '
            'vs top ${cluster.top}',
      );
      final m1 = groupBounds(groupById(scene, 'm1'));
      expect(endPoint.y, lessThan(m1.top));
      // The phantom node `s` must not be rendered as a standalone node:
      // every group named `s` is the cluster (contains the title text).
      final sGroups = flatten(
        scene.nodes,
      ).map((e) => e.$2).whereType<SceneGroup>().where((g) => g.id == 's');
      for (final g in sGroups) {
        expect(
          flatten(g.children)
              .map((e) => e.$2)
              .whereType<SceneText>()
              .any((t) => t.text == 'Cluster'),
          isTrue,
          reason: 'group "s" should be the cluster, not a phantom node',
        );
      }
    }

    test('compound cluster endpoint clips at border', () {
      expectStopsAtBorder(layout(clusterTarget()));
    });

    test('isolated-direction cluster endpoint clips at border', () {
      expectStopsAtBorder(layout(clusterTarget(sgDirection: FlowDirection.lr)));
    });
  });

  group('Dagre edges entering sibling subgraphs', () {
    const source = '''
flowchart TB
  A0["Tela A"] --> A1["dialog de opcoes<br/>settings.name = null"] --> A2["dialog de loading<br/>settings.name = null"]
  A2 --> B1
  A2 --> C1
  subgraph SEM["SEM await — quebrado"]
    direction TB
    B1["push Tela B no topo"] --> B2["cb1 pop → remove Tela B"] --> B3["cb2 pop → remove loading"] --> B4["sobra o dialog de opcoes<br/>Tela B nunca aparece"]
  end
  subgraph COM["COM await — funciona por acidente"]
    direction TB
    C1["cb1 pop → remove loading"] --> C2["cb2 pop → remove dialog de opcoes"] --> C3["push Tela B sobre Tela A"] --> C4["Tela B visivel"]
  end
  B2 -.->|"rota com name null<br/>Logger de rotas grava<br/>'Rota nao encontrada'"| LOG["log: Rota nao encontrada"]
''';

    test('matches Mermaid sibling order', () {
      final scene = layout(parseFlowchart(source), engine: 'dagre');
      final com = groupBounds(groupById(scene, 'COM'));
      final sem = groupBounds(groupById(scene, 'SEM'));
      expect(com.center.x, lessThan(sem.center.x));
      expect(com.top, closeTo(sem.top, 0.001));

      final firstMember = groupBounds(groupById(scene, 'C1'));
      expect(
        firstMember.top - com.top,
        lessThan(30),
        reason: 'the visible cluster top should contain only its title band',
      );
      final comTitle = groupById(
        scene,
        'COM',
      ).children.whereType<SceneText>().single;
      expect(
        comTitle.bounds.height,
        lessThan(25),
        reason: 'the cluster title should remain on one line',
      );
    });

    test('enters each visible cluster after a rounded bend', () {
      final scene = layout(parseFlowchart(source), engine: 'dagre');

      void expectRoundedVerticalEntry(String edgeId, String clusterId) {
        final edge = groupById(scene, edgeId);
        final path = edge.children
            .whereType<SceneShape>()
            .map((shape) => shape.geometry)
            .whereType<PathGeometry>()
            .single;
        final cluster = groupBounds(groupById(scene, clusterId));

        Point? cursor;
        var hasRoundedBendAbove = false;
        var crossesVertically = false;
        for (final command in path.commands) {
          switch (command) {
            case MoveTo(:final p):
              cursor = p;
            case LineTo(:final p):
              final start = cursor!;
              if (start.y <= cluster.top && p.y >= cluster.top) {
                crossesVertically = (start.x - p.x).abs() < 0.001;
              }
              cursor = p;
            case CubicTo(:final c1, :final c2, :final p):
              final start = cursor!;
              final allVertical = [
                c1.x,
                c2.x,
                p.x,
              ].every((x) => (start.x - x).abs() < 0.001);
              if (p.y < cluster.top &&
                  !allVertical &&
                  (p.x - c2.x).abs() < 0.001) {
                hasRoundedBendAbove = true;
              }
              if (start.y <= cluster.top && p.y >= cluster.top) {
                crossesVertically = allVertical;
              }
              cursor = p;
            case QuadTo(:final p):
              cursor = p;
            case ClosePath():
              break;
          }
        }

        expect(
          hasRoundedBendAbove,
          isTrue,
          reason: '$edgeId should keep a rounded bend above $clusterId',
        );
        expect(
          crossesVertically,
          isTrue,
          reason: '$edgeId should be vertical at the $clusterId border',
        );
      }

      expectRoundedVerticalEntry('edge_A2_B1_2', 'SEM');
      expectRoundedVerticalEntry('edge_A2_C1_3', 'COM');
    });
  });

  test('edges into a subgraph member never turn back upward', () {
    final scene = layout(
      parseFlowchart('''
flowchart TD
    a --> x
    b --> x
    subgraph G["Group"]
        x
    end
'''),
    );
    final clusterTop = groupBounds(groupById(scene, 'G')).top;

    for (final edgeId in ['edge_a_x_0', 'edge_b_x_1']) {
      final path = groupById(scene, edgeId).children
          .whereType<SceneShape>()
          .map((shape) => shape.geometry)
          .whereType<PathGeometry>()
          .single;
      final ys = [
        for (final command in path.commands)
          ...switch (command) {
            CubicTo(:final c1, :final c2, :final p) => [c1.y, c2.y, p.y],
            _ => [endPointOf(command).y],
          },
      ];
      for (var i = 1; i < ys.length; i++) {
        expect(
          ys[i],
          greaterThanOrEqualTo(ys[i - 1] - 0.001),
          reason: '$edgeId moves upward at control point $i: $ys',
        );
      }
      expect(ys.first, lessThan(clusterTop));
      expect(ys.last, greaterThan(clusterTop));
    }
  });

  test('Dagre LR titled subgraphs center on their member row', () {
    final graph = parseFlowchart('''
graph LR
    subgraph Stage One
        a1[Fetch] --> a2[Validate]
    end
    subgraph Stage Two
        b1[Transform] --> b2[Store]
    end
    a2 --> b1
    Start([Start]) --> a1
    b2 --> Done([Done])
''');
    final scene = layout(graph, engine: 'dagre');

    for (final (clusterTitle, memberId) in [
      ('Stage One', 'a1'),
      ('Stage Two', 'b1'),
    ]) {
      final clusterId = graph.subgraphs
          .singleWhere((subgraph) => subgraph.title.text == clusterTitle)
          .id;
      final cluster = groupById(scene, clusterId);
      final clusterRect = cluster.children
          .whereType<SceneShape>()
          .map((shape) => shape.geometry)
          .whereType<RectGeometry>()
          .single
          .rect;
      final memberRect = groupBounds(groupById(scene, memberId));
      expect(clusterRect.center.y, closeTo(memberRect.center.y, 1e-6));
    }
  });

  test('a multi-line subgraph title stays inside its cluster', () {
    // `<br/>` becomes a hard break, so the title block is two lines tall. The
    // cluster has to reserve that whole band: centring a one-line box inside
    // 1.5x the font size pushed a two-line title above its own border.
    final graph = parseFlowchart('''
flowchart TD
  subgraph S["First line<br/>Second line"]
    A[Alpha]
    B[Beta]
  end
  A --> B
''');
    final scene = layout(graph);
    final cluster = groupById(scene, 'S');
    final rect = cluster.children
        .whereType<SceneShape>()
        .map((shape) => shape.geometry)
        .whereType<RectGeometry>()
        .single
        .rect;
    final title = cluster.children.whereType<SceneText>().single;

    expect(title.text, contains('\n'), reason: '<br/> must break the title');
    expect(title.bounds.top, greaterThanOrEqualTo(rect.top - 1e-6));
    expect(title.bounds.bottom, lessThanOrEqualTo(rect.bottom + 1e-6));
    expect(title.bounds.left, greaterThanOrEqualTo(rect.left - 1e-6));
    expect(title.bounds.right, lessThanOrEqualTo(rect.right + 1e-6));

    for (final id in ['A', 'B']) {
      final member = groupBounds(groupById(scene, id));
      expect(
        member.top,
        greaterThanOrEqualTo(title.bounds.bottom),
        reason: '$id must start below the two-line title, not behind it',
      );
      expect(member.bottom, lessThanOrEqualTo(rect.bottom + 1e-6));
    }
  });

  test('a long edge label carries its own line breaks', () {
    // The label size is measured as a wrapped block; the backends only break
    // on explicit newlines, so the emitted text must contain them or the SVG
    // paints one long line straight out of the label background.
    const label =
        'this edge label is far too long to fit on a single rendered line';
    final scene = layout(parseFlowchart('flowchart LR\n  A -->|$label| B'));
    final group = flatten(scene.nodes)
        .map((entry) => entry.$2)
        .whereType<SceneGroup>()
        .singleWhere((g) => g.id?.startsWith('edgelabel_') ?? false);
    final text = group.children.whereType<SceneText>().single;
    final background = group.children
        .whereType<SceneShape>()
        .map((shape) => shape.geometry)
        .whereType<RectGeometry>()
        .single
        .rect;

    expect(text.text.split('\n').length, greaterThan(1));
    expect(text.text.replaceAll('\n', ' '), label);
    // Every wrapped line has to fit the measured block the background sizes.
    const measurer = ApproximateTextMeasurer();
    for (final line in text.text.split('\n')) {
      expect(
        measurer.measure(line, text.style).width,
        lessThanOrEqualTo(background.width),
      );
    }
  });

  group('per-subgraph direction', () {
    FlowGraph mixed() => FlowGraph(
      direction: FlowDirection.tb,
      nodes: {
        for (final id in ['req', 'a1', 'a2', 'a3', 'resp']) id: node(id),
      },
      edges: const [
        FlowEdge(from: 'req', to: 'a1'),
        FlowEdge(from: 'a1', to: 'a2'),
        FlowEdge(from: 'a2', to: 'a3'),
        FlowEdge(from: 'a3', to: 'resp'),
      ],
      subgraphs: const [
        FlowSubgraph(
          id: 'mw',
          title: LabelText('Middleware'),
          nodeIds: ['a1', 'a2', 'a3'],
          direction: FlowDirection.lr,
        ),
      ],
    );

    test('LR subgraph members form a horizontal row inside a TB graph', () {
      final scene = layout(mixed());
      Rect b(String id) => groupBounds(groupById(scene, id));
      final r1 = b('a1'), r2 = b('a2'), r3 = b('a3');
      expect((r1.center.y - r2.center.y).abs(), lessThan(2));
      expect((r2.center.y - r3.center.y).abs(), lessThan(2));
      expect(r2.center.x, greaterThan(r1.center.x));
      expect(r3.center.x, greaterThan(r2.center.x));
      // Outer nodes remain vertically stacked.
      expect(b('resp').center.y, greaterThan(b('req').center.y));
      // Cluster rect contains all members.
      final cluster = groupBounds(groupById(scene, 'mw'));
      for (final r in [r1, r2, r3]) {
        expect(cluster.contains(r.center), isTrue);
      }
    });

    test('cross-boundary edge ends at the cluster border', () {
      final scene = layout(mixed());
      final edge = groupById(scene, 'edge_req_a1_0');
      final path = edge.children.whereType<SceneShape>().firstWhere(
        (s) => s.geometry is PathGeometry,
      );
      final cmds = (path.geometry as PathGeometry).commands;
      final endPoint = switch (cmds.last) {
        LineTo(:final p) => p,
        CubicTo(:final p) => p,
        MoveTo(:final p) => p,
        _ => fail('unexpected trailing command'),
      };
      final cluster = groupBounds(groupById(scene, 'mw'));
      // Arrow tip sits the marker-shorten distance above the cluster top.
      expect(
        (endPoint.y - cluster.top).abs(),
        lessThan(12),
        reason:
            'edge should stop at the cluster boundary, '
            'got $endPoint vs cluster top ${cluster.top}',
      );
      final a1 = groupBounds(groupById(scene, 'a1'));
      expect(
        endPoint.y,
        lessThan(a1.top),
        reason: 'edge must not reach into the member node',
      );
    });

    test('nested isolated directions complete and nest correctly', () {
      final g = FlowGraph(
        direction: FlowDirection.tb,
        nodes: {
          for (final id in ['x', 'i1', 'i2', 'j1', 'j2']) id: node(id),
        },
        edges: const [
          FlowEdge(from: 'x', to: 'i1'),
          FlowEdge(from: 'i1', to: 'i2'),
          FlowEdge(from: 'j1', to: 'j2'),
        ],
        subgraphs: const [
          FlowSubgraph(
            id: 'outer',
            title: LabelText('Outer'),
            nodeIds: ['i1', 'i2'],
            direction: FlowDirection.lr,
          ),
          FlowSubgraph(
            id: 'inner',
            title: LabelText('Inner'),
            nodeIds: ['j1', 'j2'],
            direction: FlowDirection.tb,
            parentIndex: 0,
          ),
        ],
      );
      final scene = layout(g);
      final outer = groupBounds(groupById(scene, 'outer'));
      final inner = groupBounds(groupById(scene, 'inner'));
      for (final id in ['i1', 'i2']) {
        expect(
          outer.contains(groupBounds(groupById(scene, id)).center),
          isTrue,
        );
      }
      for (final id in ['j1', 'j2']) {
        final c = groupBounds(groupById(scene, id)).center;
        expect(inner.contains(c), isTrue);
        expect(outer.contains(c), isTrue);
      }
      // Inner is TB again: j2 below j1.
      expect(
        groupBounds(groupById(scene, 'j2')).center.y,
        greaterThan(groupBounds(groupById(scene, 'j1')).center.y),
      );
      // Outer is LR: i2 right of i1.
      expect(
        groupBounds(groupById(scene, 'i2')).center.x,
        greaterThan(groupBounds(groupById(scene, 'i1')).center.x),
      );
    });
  });
  // Both cases are reduced from a real-world flowchart (lenamonj/jeffy-loop
  // media/flowchart.mmd), where mermaid.js 11.17.2 draws both edges along
  // their dagre route.
  group('edges into subgraphs keep their route', () {
    List<Point> pathOf(RenderScene scene, String idPrefix) {
      final group = flatten(scene.nodes)
          .map((e) => e.$2)
          .whereType<SceneGroup>()
          .firstWhere((g) => (g.id ?? '').startsWith(idPrefix));
      return [
        for (final c
            in group.children
                .whereType<SceneShape>()
                .map((s) => s.geometry)
                .whereType<PathGeometry>()
                .first
                .commands)
          if (c is! ClosePath) endPointOf(c),
      ];
    }

    test('an edge to a subgraph ends where its route meets the border', () {
      // Before, the end point was intersected from the cluster centre, so the
      // curve left its route and bent sideways (or hooked) into the border.
      final scene = layout(
        parseFlowchart('''
flowchart TD
  subgraph WORK
    LOAD --> OPEN
    OPEN --> EXEC --> RECORD
    OPEN --> EVAL --> PROMISE
  end
  subgraph ENGINE
    PROM --> CHECKS
    PROM --> BUDGET
    BUDGET --> STALL --> REFEED
  end
  RECORD --> ENGINE
  PROMISE --> ENGINE
  REFEED --> LOAD
'''),
        engine: 'dagre',
      );
      final points = pathOf(scene, 'edge_RECORD_ENGINE');
      final tail = points.sublist(points.length - 4);
      for (final p in tail) {
        expect(p.x, closeTo(tail.first.x, 0.5));
      }
    });

    test('a long edge into a subgraph member keeps its straight run', () {
      // Before, the bend added in front of the cluster title replaced the
      // whole vertical dummy chain, and the edge became one long diagonal.
      final scene = layout(
        parseFlowchart('''
flowchart TD
  A --> B --> C --> D --> E --> F
  subgraph S
    N
    M
  end
  F --> N
  A -.->|writes| M
'''),
        engine: 'dagre',
      );
      final points = pathOf(scene, 'edge_A_M');
      final end = points.last;
      final run = points.where(
        (p) => p.y > points.first.y + 100 && p.y < end.y - 40,
      );
      expect(run, isNotEmpty);
      for (final p in run) {
        expect(p.x, closeTo(end.x, 0.5));
      }
    });
  });

  group('subgraph styles', () {
    // From real-world diagrams (nf-core, NVIDIA cuda-python CI): `style` and
    // `class` on a subgraph id restyle the cluster box and its title, as in
    // mermaid.js 11.17.2.
    (SceneShape, SceneText) chrome(RenderScene scene, String id) {
      final group = flatten(scene.nodes)
          .map((e) => e.$2)
          .whereType<SceneGroup>()
          .singleWhere((g) => g.id == id && g.role == SceneGroupRole.cluster);
      return (
        group.children.whereType<SceneShape>().first,
        group.children.whereType<SceneText>().first,
      );
    }

    for (final direction in ['', 'direction LR']) {
      test(
        'style and class apply ${direction.isEmpty ? 'in place' : 'to a direction fragment'}',
        () {
          final scene = layout(
            parseFlowchart('''
flowchart TB
  classDef blue fill:#bbdefb,stroke:#1565c0,color:#0d47a1
  subgraph A[Alpha]
    $direction
    a1
  end
  subgraph B[Beta]
    b1
  end
  subgraph C[Gamma]
    c1
  end
  style A fill:#ffcdd2,stroke:#c62828,stroke-width:2px,stroke-dasharray:5 5,color:#b71c1c
  class B blue
  style C fill:#FFFFFF00,stroke:#000000;
'''),
          );
          final (a, aTitle) = chrome(scene, 'A');
          expect(a.fill!.color, Color(0xffffcdd2));
          expect(a.stroke!.color, Color(0xffc62828));
          expect(a.stroke!.width, 2);
          expect(a.stroke!.dash, [5, 5]);
          expect(aTitle.color, Color(0xffb71c1c));
          final (b, bTitle) = chrome(scene, 'B');
          expect(b.fill!.color, Color(0xffbbdefb));
          expect(bTitle.color, Color(0xff0d47a1));
          final (c, _) = chrome(scene, 'C');
          expect(c.fill!.color.alpha, 0);
        },
      );
    }

    test('the default classDef does not restyle clusters', () {
      final scene = layout(
        parseFlowchart('''
flowchart TB
  classDef default fill:#ff0000
  subgraph A
    a1
  end
'''),
      );
      final (a, _) = chrome(scene, 'A');
      expect(a.fill!.color, MermaidTheme.defaultTheme.clusterBkg);
    });
  });

  group('empty subgraphs', () {
    // Mermaid draws a subgraph without members as a zero-height rect, title
    // width + 8 wide, and edges end at it. This crashed with a null check.
    Rect clusterRect(RenderScene scene, String id) => groupById(scene, id)
        .children
        .whereType<SceneShape>()
        .map((s) => s.geometry)
        .whereType<RectGeometry>()
        .single
        .rect;

    List<Point> edgePoints(RenderScene scene, String id) => [
      for (final c
          in groupById(scene, id).children
              .whereType<SceneShape>()
              .map((s) => s.geometry)
              .whereType<PathGeometry>()
              .single
              .commands)
        if (c is! ClosePath) endPointOf(c),
    ];

    for (final engine in ['dagre', 'elk']) {
      test('edges to and from one are drawn ($engine)', () {
        final scene = layout(
          parseFlowchart('''
flowchart TD
  subgraph e[Empty]
  end
  A --> e
  e --> B'''),
          engine: engine,
        );
        final rect = clusterRect(scene, 'e');
        final into = edgePoints(scene, 'edge_A_e_0');
        final out = edgePoints(scene, 'edge_e_B_1');
        // The edges come from above and leave below the cluster.
        expect(into.first.y, lessThan(rect.top));
        expect(out.last.y, greaterThan(rect.bottom));
        expect(groupBounds(groupById(scene, 'A')).bottom, lessThan(rect.top));
        expect(
          groupBounds(groupById(scene, 'B')).top,
          greaterThan(rect.bottom),
        );
      });
    }

    test('is a zero-height rect as wide as its title plus 8', () {
      final scene = layout(
        parseFlowchart(
          'flowchart LR\n  subgraph a\n  end\n  subgraph b\n  end\n  a --> b',
        ),
      );
      for (final id in ['a', 'b']) {
        final rect = clusterRect(scene, id);
        final title = groupById(
          scene,
          id,
        ).children.whereType<SceneText>().single;
        expect(rect.height, 0);
        expect(rect.width, closeTo(title.bounds.width + 8, 0.001));
      }
      expect(
        clusterRect(scene, 'a').right,
        lessThan(clusterRect(scene, 'b').left),
      );
    });

    test('is enclosed by its parent cluster', () {
      final scene = layout(
        parseFlowchart('''
flowchart TB
  subgraph outer
    X
    subgraph inner
    end
  end
  inner --> X
  Y --> inner'''),
      );
      final outer = clusterRect(scene, 'outer');
      final inner = clusterRect(scene, 'inner');
      final innerTitle = groupById(
        scene,
        'inner',
      ).children.whereType<SceneText>().single;
      expect(outer.top, lessThan(inner.top));
      expect(outer.bottom, greaterThan(innerTitle.bounds.bottom));
      expect(outer.left, lessThan(inner.left));
      expect(outer.right, greaterThan(inner.right));
    });
  });
}
