/// Tests for xychart, mindmap, requirement and C4 diagrams.
library;

import 'support/scene.dart';

import 'support/fixtures.dart';
import 'dart:math' as math;

import 'package:mermaid_core/src/diagrams/c4/c4.dart';
import 'package:mermaid_core/src/diagrams/mindmap/mindmap.dart';
import 'package:mermaid_core/src/diagrams/requirement/requirement.dart';
import 'package:mermaid_core/src/diagrams/xychart/xychart.dart';
import 'package:mermaid_core/src/text/label_text.dart';
import 'package:mermaid_core/src/geometry.dart';
import 'package:mermaid_core/src/ir/scene.dart';
import 'package:mermaid_core/src/ir/scene_utils.dart';
import 'package:mermaid_core/src/mermaid.dart';
import 'package:mermaid_core/src/parse_error.dart';
import 'package:mermaid_core/src/text/approximate_text_measurer.dart';
import 'package:mermaid_core/src/theme/theme.dart';
import 'package:test/test.dart';

const measurer = ApproximateTextMeasurer();
const theme = MermaidTheme.defaultTheme;

Iterable<String> texts(RenderScene s) =>
    flattenScene(s.nodes).whereType<SceneText>().map((t) => t.text);

void main() {
  group('xychart', () {
    test('parses axes, bar and line series', () {
      final c = parseXyChart('''
xychart-beta
    title "Sales"
    x-axis [jan, feb, mar]
    y-axis "Revenue" 0 --> 100
    bar [10, 20, 30]
    line [15, 25, 35]
''');
      expect(c.title, 'Sales');
      expect(c.categories, ['jan', 'feb', 'mar']);
      expect(c.yRange, (0, 100));
      expect(c.yAxisTitle, 'Revenue');
      expect(c.series.length, 2);
      expect(c.series[0].kind, XySeriesKind.bar);
      expect(c.series[1].values, [15, 25, 35]);
    });
    test('values may carry labels', () {
      final c = parseXyChart('xychart\nline [540 "PaLM", 65 "LLaMA"]');
      expect(c.series.single.values, [540, 65]);
    });
    test('layout renders bars scaled by value', () {
      final s = layoutXyChart(
        parseXyChart('xychart-beta\nx-axis [a, b]\nbar [10, 100]'),
        measurer: measurer,
        theme: theme,
      );
      final bars = flattenScene(s.nodes)
          .whereType<SceneShape>()
          .where((n) => n.geometry is RectGeometry && n.fill != null)
          .map((n) => (n.geometry as RectGeometry).rect)
          .toList();
      expect(bars, hasLength(2));
      expect(bars[1].height, greaterThan(bars[0].height * 5));
      expect(texts(s), containsAll(['a', 'b']));
    });
    test('layout centers titles on the final left-axis range', () {
      void expectCenteredOnEndTicks(
        RenderScene scene,
        String title,
        String firstTick,
        String lastTick,
      ) {
        final allText = flattenScene(scene.nodes).whereType<SceneText>();
        final titleNode = allText.singleWhere((text) => text.text == title);
        final first = allText
            .singleWhere((text) => text.text == firstTick)
            .bounds
            .center;
        final last = allText
            .singleWhere((text) => text.text == lastTick)
            .bounds
            .center;

        expect(titleNode.rotation, 270);
        expect(
          titleNode.bounds.center.y,
          closeTo(first.y + (last.y - first.y) / 2, 0.001),
        );
        expect(titleNode.bounds.center.x, lessThan(math.min(first.x, last.x)));
      }

      final vertical = layoutXyChart(
        parseXyChart('''
xychart-beta
    title "Sales Revenue"
    x-axis [jan, feb, mar, apr, may, jun]
    y-axis "Revenue (thousands)" 4000 --> 11000
    bar [5000, 6000, 7500, 8200, 9500, 10500]
    line [5000, 6000, 7500, 8200, 9500, 10500]
'''),
        measurer: measurer,
        theme: theme,
      );
      expectCenteredOnEndTicks(
        vertical,
        'Revenue (thousands)',
        '4000',
        '11000',
      );

      final horizontal = layoutXyChart(
        parseXyChart('''
xychart-beta horizontal
    x-axis "Quarter" [jan, feb, mar]
    y-axis 0 --> 100
    bar [10, 50, 100]
'''),
        measurer: measurer,
        theme: theme,
      );
      expectCenteredOnEndTicks(horizontal, 'Quarter', 'jan', 'mar');
    });
    test('fixture frontmatter controls theme, size and orientation', () {
      final source = readFixture('upstream_xychart/18.mmd');
      final chart = parseXyChart(source);
      final scene = const Mermaid(
        measurer: ApproximateTextMeasurer(),
      ).render(source);
      expect(chart.horizontal, isTrue);
      expect(scene.size, const Size(1000, 600));
      expect(chart.config.xAxis.labelFontSize, 20);
      final nodes = flattenScene(scene.nodes);
      final bars = nodes
          .whereType<SceneShape>()
          .where(
            (shape) =>
                shape.fill?.color.value == 0xffcde498 &&
                shape.geometry is RectGeometry,
          )
          .toList();
      expect(bars, hasLength(12));
      expect(
        nodes.whereType<SceneShape>().any(
          (shape) => shape.stroke?.color.value == 0xffff6b6b,
        ),
        isTrue,
      );
      SceneText text(String value) => nodes.whereType<SceneText>().singleWhere(
        (node) => node.text == value,
      );
      expect(text('Sales Revenue').style.fontSize, 10);
      expect(text('Months').style.fontSize, 30);
      expect(text('jan').style.fontSize, 20);
    });
  });

  group('mindmap', () {
    test('parses indentation hierarchy and shapes', () {
      final m = parseMindmap('''
mindmap
  root((Center))
    A topic
      Deeper
    [Square topic]
''');
      expect(m.root.label.text, 'Center');
      expect(m.root.shape, MindmapShape.circle);
      expect(m.root.children.length, 2);
      expect(m.root.children[0].label.text, 'A topic');
      expect(m.root.children[0].children.single.label.text, 'Deeper');
      expect(m.root.children[1].shape, MindmapShape.rect);
    });
    // From a real-world mindmap (agi-now/buffett-skills README); labels as
    // mermaid.js 11.17.2 renders them.
    test('an id with spaces before a shape is not part of the label', () {
      final m = parseMindmap('''
mindmap
  root((Root))
    Key Risks (max 3)
    Industry Playbook 08 (as needed)
    Plain words
''');
      expect(m.root.children.map((c) => (c.label.text, c.shape)), [
        ('max 3', MindmapShape.rounded),
        ('as needed', MindmapShape.rounded),
        ('Plain words', MindmapShape.plain),
      ]);
    });
    // A real-world mindmap (agi-now/buffett-skills README) overlapped badly
    // with the fixed radial rings: 6 branches with up to 10 long labels each.
    test('force layout keeps every node box apart', () {
      final buffer = StringBuffer('mindmap\n  root((Investment System))\n');
      for (var b = 0; b < 6; b++) {
        buffer.writeln('    Branch number $b with a long label');
        for (var c = 0; c < 10; c++) {
          buffer.writeln('      Leaf $b.$c - a fairly long description');
        }
      }
      final watch = Stopwatch()..start();
      final s = layoutMindmap(
        parseMindmap(buffer.toString()),
        measurer: measurer,
        theme: theme,
      );
      watch.stop();
      final boxes = [
        for (final g in flattenScene(s.nodes).whereType<SceneGroup>())
          if ((g.id ?? '').startsWith('mind_')) sceneNodeBounds(g)!,
      ];
      expect(boxes, hasLength(67));
      for (var i = 0; i < boxes.length; i++) {
        for (var j = i + 1; j < boxes.length; j++) {
          final a = boxes[i], b = boxes[j];
          final overlap =
              a.left < b.right - 1 &&
              b.left < a.right - 1 &&
              a.top < b.bottom - 1 &&
              b.top < a.bottom - 1;
          expect(overlap, isFalse, reason: '$a overlaps $b');
        }
      }
      // Generous bound: the layout runs on every render.
      expect(watch.elapsedMilliseconds, lessThan(2000));
    });
    test('edge width follows indentation like mermaid.js', () {
      double widthTo(String source, String label) {
        final s = layoutMindmap(
          parseMindmap(source),
          measurer: measurer,
          theme: theme,
        );
        final label0 = flattenScene(s.nodes)
            .whereType<SceneText>()
            .firstWhere((t) => t.text == label)
            .bounds
            .center;
        // The edge whose end is the node centre.
        return flattenScene(s.nodes)
            .whereType<SceneShape>()
            .where((shape) => shape.geometry is PathGeometry)
            .where((shape) {
              final last = (shape.geometry as PathGeometry).commands.last;
              return last is LineTo &&
                  (last.p.x - label0.x).abs() < 30 &&
                  (last.p.y - label0.y).abs() < 30;
            })
            .first
            .stroke!
            .width;
      }

      // Two-space steps: the child edge is edge-depth-1 (11 px) and the
      // grandchild edge edge-depth-3 (5 px).
      const twoSpaces = 'mindmap\n  root\n    A\n      B';
      expect(widthTo(twoSpaces, 'A'), 11);
      expect(widthTo(twoSpaces, 'B'), 5);
      // Four-space steps: edge-depth-5 has a negative width in mermaid's
      // CSS, so the base 3 px applies.
      const fourSpaces = 'mindmap\n    root\n        A\n            B';
      expect(widthTo(fourSpaces, 'B'), 3);
    });
    test('icon decorations are tolerated', () {
      final m = parseMindmap(
        'mindmap\n  root\n    A\n    ::icon(fa fa-book)\n    B',
      );
      expect(m.root.children.map((c) => c.label.text), ['A', 'B']);
    });
    test('layout splits branches around the root', () {
      final s = layoutMindmap(
        parseMindmap('mindmap\n  root((R))\n    A\n    B\n    C\n    D'),
        measurer: measurer,
        theme: theme,
      );
      final groups = flattenScene(s.nodes)
          .whereType<SceneGroup>()
          .where((g) => (g.id ?? '').startsWith('mind_'))
          .toList();
      expect(groups, hasLength(5));
      expect(texts(s), containsAll(['R', 'A', 'B', 'C', 'D']));
    });
    test('layout: elk relayouts as a top-down tree (P10)', () {
      final src = 'mindmap\n  root((R))\n    A\n    B\n    C\n    D';
      double yOf(RenderScene s, String label) => flattenScene(s.nodes)
          .whereType<SceneText>()
          .firstWhere((t) => t.text == label)
          .bounds
          .center
          .y;
      final radial = layoutMindmap(
        parseMindmap(src),
        measurer: measurer,
        theme: theme,
      );
      final elk = layoutMindmap(
        parseMindmap(src),
        measurer: measurer,
        theme: theme,
        engine: 'elk',
      );
      // Under elk the root sits on top and every child is on the row below it
      // (a hierarchical tree), unlike the radial spread.
      final rootY = yOf(elk, 'R');
      for (final c in ['A', 'B', 'C', 'D']) {
        expect(yOf(elk, c), greaterThan(rootY));
      }
      // Radial places at least one child above the root; the tree never does.
      expect(
        ['A', 'B', 'C', 'D'].any((c) => yOf(radial, c) < yOf(radial, 'R')),
        isTrue,
      );
    });
  });

  group('requirement', () {
    test('parses requirements, elements and relations', () {
      final d = parseRequirementDiagram('''
requirementDiagram
    requirement test_req {
      id: 1
      text: the test text.
      risk: high
      verifymethod: test
    }
    element test_entity {
      type: simulation
    }
    test_entity - satisfies -> test_req
''');
      expect(d.nodes['test_req']!.kind, 'requirement');
      expect(
        d.nodes['test_req']!.fields,
        contains(('verifyMethod', const LabelText('test'))),
      );
      expect(d.nodes['test_entity']!.kind, 'element');
      final r = d.relations.single;
      expect(r.from, 'test_entity');
      expect(r.label, 'satisfies');
    });
    test('reversed arrow form and spaced names', () {
      final d = parseRequirementDiagram(
        'requirementDiagram\n'
        'requirement Some Req {\nid: 2\n}\n'
        'Some Req <- copies - other',
      );
      expect(d.relations.single.from, 'other');
      expect(d.relations.single.to, 'Some Req');
    });
    test('layout renders kind line, id and dashed labeled relation', () {
      final s = layoutRequirementDiagram(
        parseRequirementDiagram(
          'requirementDiagram\n'
          'requirement r1 {\nid: 1\n}\nelement e1 {\ntype: sim\n}\n'
          'e1 - satisfies -> r1',
        ),
        measurer: measurer,
        theme: theme,
      );
      // Upstream shows the kind as its display name («Requirement»), not the
      // raw keyword; relation labels stay lowercase («satisfies»).
      expect(
        texts(s),
        containsAll(['«Requirement»', 'r1', '«satisfies»', 'e1']),
      );
      expect(
        flattenScene(s.nodes).whereType<SceneShape>().any(
          (n) => n.geometry is PathGeometry && n.stroke?.dash != null,
        ),
        isTrue,
      );
    });
    test('boxes keep their rank clearance when sources are re-columned', () {
      // The re-column pass drags a moved source's targets toward its column.
      // Whatever it picks, no box may end up on top of a rank neighbour, and
      // the gap dagre was asked for has to survive.
      const spacing = 50.0;
      const rankTolerance = 25.0;
      const crowded = '''
requirementDiagram
  requirement Root {
  id: 0
  text: root
  }
  requirement L1 {
  id: 1
  text: left one with a fairly long text so it is wide
  }
  requirement L2 {
  id: 2
  text: mid
  }
  requirement L3 {
  id: 3
  text: right three with an even longer text so it is much wider still
  }
  element e1 {
  type: sim
  }
  element e2 {
  type: sim
  }
  Root - contains -> L1
  Root - contains -> L2
  Root - contains -> L3
  e1 - satisfies -> L2
  e2 - satisfies -> L3
  L1 - derives -> L3
''';

      for (final source in [
        readFixture('upstream_requirement/01.mmd'),
        readFixture('upstream_requirement/02.mmd'),
        crowded,
      ]) {
        final scene = layoutRequirementDiagram(
          parseRequirementDiagram(source),
          measurer: measurer,
          theme: theme,
        );
        final boxes = <String, Rect>{};
        for (final node in flattenScene(scene.nodes).whereType<SceneGroup>()) {
          if (node.role != SceneGroupRole.node) continue;
          final rect = node.children
              .whereType<SceneShape>()
              .map((shape) => shape.geometry)
              .whereType<RectGeometry>()
              .firstOrNull;
          if (rect != null) boxes[node.id!] = rect.rect;
        }
        expect(boxes, isNotEmpty);

        final ids = boxes.keys.toList();
        for (var i = 0; i < ids.length; i++) {
          for (var j = i + 1; j < ids.length; j++) {
            final a = boxes[ids[i]]!;
            final b = boxes[ids[j]]!;
            expect(
              a.left < b.right &&
                  a.right > b.left &&
                  a.top < b.bottom &&
                  a.bottom > b.top,
              isFalse,
              reason: '${ids[i]} $a overlaps ${ids[j]} $b',
            );
            if ((a.center.y - b.center.y).abs() > rankTolerance) continue;
            final gap = a.center.x < b.center.x
                ? b.left - a.right
                : a.left - b.right;
            expect(
              gap,
              greaterThanOrEqualTo(spacing - 0.001),
              reason: '${ids[i]} and ${ids[j]} share a rank but sit $gap apart',
            );
          }
        }
      }
    });
    test('fixture 02 orders relation sources and clears contains markers', () {
      final source = readFixture('upstream_requirement/02.mmd');
      final scene = layoutRequirementDiagram(
        parseRequirementDiagram(source),
        measurer: measurer,
        theme: theme,
      );
      SceneGroup group(String id) => flattenScene(
        scene.nodes,
      ).whereType<SceneGroup>().singleWhere((node) => node.id == id);
      Rect nodeRect(String id) =>
          (group(id).children.whereType<SceneShape>().first.geometry
                  as RectGeometry)
              .rect;

      final entity = nodeRect('test_entity');
      final example = nodeRect('An Example');
      final random = nodeRect('Random Name');
      expect(entity.center.x, lessThan(example.center.x));
      expect(
        (entity.center.x - random.center.x).abs(),
        lessThan((example.center.x - random.center.x).abs()),
      );

      final marker = group('rel_2').children
          .whereType<SceneShape>()
          .map((shape) => shape.geometry)
          .whereType<CircleGeometry>()
          .single;
      final horizontallyClear =
          marker.center.x + marker.radius <= example.left ||
          marker.center.x - marker.radius >= example.right;
      final verticallyClear =
          marker.center.y + marker.radius <= example.top ||
          marker.center.y - marker.radius >= example.bottom;
      expect(horizontallyClear || verticallyClear, isTrue);

      final relationPath = group('rel_0').children
          .whereType<SceneShape>()
          .map((shape) => shape.geometry)
          .whereType<PathGeometry>()
          .first;
      final route = relationPath.commands
          .map(
            (command) => switch (command) {
              MoveTo(:final p) => p,
              LineTo(:final p) => p,
              _ => null,
            },
          )
          .whereType<Point>()
          .toList();
      expect(route.length, greaterThan(2));
      var length = 0.0;
      for (var i = 1; i < route.length; i++) {
        length += route[i].distanceTo(route[i - 1]);
      }
      var remaining = length / 2;
      var routeMidpoint = route.last;
      for (var i = 1; i < route.length; i++) {
        final segment = route[i].distanceTo(route[i - 1]);
        if (segment >= remaining) {
          final fraction = segment == 0 ? 0.0 : remaining / segment;
          routeMidpoint = Point(
            route[i - 1].x + (route[i].x - route[i - 1].x) * fraction,
            route[i - 1].y + (route[i].y - route[i - 1].y) * fraction,
          );
          break;
        }
        remaining -= segment;
      }
      final labelCenter =
          (group('rellabel_0').children.whereType<SceneShape>().single.geometry
                  as RectGeometry)
              .rect
              .center;
      expect(labelCenter.x, closeTo(routeMidpoint.x, 0.001));
      expect(labelCenter.y, closeTo(routeMidpoint.y, 0.001));
    });
  });

  group('C4', () {
    test('parses persons, systems, boundaries and rels', () {
      final d = parseC4Diagram('''
C4Context
  title System Context
  Person(customer, "Customer", "A bank customer")
  Enterprise_Boundary(b0, "Bank") {
    System(banking, "Internet Banking")
    SystemDb_Ext(mainframe, "Mainframe")
  }
  Rel(customer, banking, "Uses")
  BiRel(banking, mainframe, "Reads/Writes")
''');
      expect(d.title, 'System Context');
      expect(d.nodes['customer']!.kind, C4Kind.person);
      expect(d.nodes['customer']!.description, 'A bank customer');
      expect(d.nodes['banking']!.boundary, 'b0');
      expect(d.boundaries.single.label, 'Bank');
      expect(d.rels[0].label, 'Uses');
      expect(d.rels[1].bidirectional, isTrue);
    });
    test('layout renders boundary, person head and rel label', () {
      final s = layoutC4Diagram(
        parseC4Diagram(
          'C4Context\nPerson(p, "User")\n'
          'Enterprise_Boundary(b, "Org") {\nSystem(sys, "System")\n}\n'
          'Rel(p, sys, "Uses")',
        ),
        measurer: measurer,
        theme: theme,
      );
      expect(texts(s), containsAll(['User', 'System', 'Uses', 'Org']));
      // Person head circle present.
      expect(
        flattenScene(
          s.nodes,
        ).whereType<SceneShape>().any((n) => n.geometry is CircleGeometry),
        isTrue,
      );
      // Dashed boundary rect.
      expect(
        flattenScene(s.nodes).whereType<SceneShape>().any(
          (n) => n.geometry is RectGeometry && n.stroke?.dash != null,
        ),
        isTrue,
      );
    });
    test('database cap is filled by the body and stroked separately', () {
      final s = layoutC4Diagram(
        parseC4Diagram('''
C4Context
  Enterprise_Boundary(b0, "Bank") {
    SystemDb_Ext(mainframe, "Mainframe", "Stores core banking records")
  }
'''),
        measurer: measurer,
        theme: theme,
      );
      final database = flattenScene(
        s.nodes,
      ).whereType<SceneGroup>().singleWhere((group) => group.id == 'mainframe');
      final paths = database.children
          .whereType<SceneShape>()
          .where((shape) => shape.geometry is PathGeometry)
          .toList();

      expect(paths, hasLength(2));
      final body = paths.singleWhere((shape) => shape.fill != null);
      final seam = paths.singleWhere((shape) => shape.fill == null);
      expect((body.geometry as PathGeometry).commands.last, isA<ClosePath>());
      expect(seam.stroke, isNotNull);
    });
    test('deployment nodes reserve their header and use solid borders', () {
      final s = layoutC4Diagram(
        parseC4Diagram('''
C4Deployment
  Deployment_Node(mob, "Customer's mobile device", "Apple IOS or Android") {
    Container(mobile, "Mobile App", "Xamarin", "Customer application")
  }
'''),
        measurer: measurer,
        theme: theme,
      );
      final boundary = flattenScene(s.nodes)
          .whereType<SceneGroup>()
          .singleWhere((group) => group.id == 'boundary_mob');
      final mobile = flattenScene(
        s.nodes,
      ).whereType<SceneGroup>().singleWhere((group) => group.id == 'mobile');
      final boundaryRect =
          (boundary.children.whereType<SceneShape>().single.geometry
                  as RectGeometry)
              .rect;
      final mobileRect =
          (mobile.children.whereType<SceneShape>().first.geometry
                  as RectGeometry)
              .rect;
      final type = boundary.children.whereType<SceneText>().singleWhere(
        (text) => text.text == '[Apple IOS or Android]',
      );

      expect(
        boundary.children.whereType<SceneShape>().single.stroke?.dash,
        isNull,
      );
      expect(type.bounds.bottom, lessThan(mobileRect.top));
      expect(boundaryRect.contains(mobileRect.center), isTrue);
    });
    test('boundary header reserves room for its wrapped description', () {
      final s = layoutC4Diagram(
        parseC4Diagram('''
C4Context
  System_Boundary(b, "Banking platform", "System", "Everything the retail bank runs in its own data centre, including the batch jobs that reconcile the ledger overnight, the fraud scoring service, the payments gateway and the nightly statement generator") {
    System(s1, "Web app", "Serves the customer portal")
    System(s2, "Ledger", "Books every transaction")
  }
'''),
        measurer: measurer,
        theme: theme,
      );
      final nodes = flattenScene(s.nodes);
      final description = nodes.whereType<SceneText>().singleWhere(
        (text) => text.text.startsWith('Everything the retail bank'),
      );
      final boundaryRect =
          (nodes
                      .whereType<SceneGroup>()
                      .singleWhere((group) => group.id == 'boundary_b')
                      .children
                      .whereType<SceneShape>()
                      .first
                      .geometry
                  as RectGeometry)
              .rect;

      // The description wraps to more than one line, so this only holds when
      // the reserved header height is measured at the same wrap width.
      expect(description.bounds.height, greaterThan(40));
      expect(description.bounds.width, lessThanOrEqualTo(boundaryRect.width));
      for (final id in ['s1', 's2']) {
        final child =
            (nodes
                        .whereType<SceneGroup>()
                        .singleWhere((group) => group.id == id)
                        .children
                        .whereType<SceneShape>()
                        .first
                        .geometry
                    as RectGeometry)
                .rect;
        expect(description.bounds.bottom, lessThan(child.top));
        expect(boundaryRect.contains(child.center), isTrue);
      }
    });
    test('fixture 04 boundary header clears the elements it wraps', () {
      final s = layoutC4Diagram(
        parseC4Diagram(readFixture('upstream_c4/04.mmd')),
        measurer: measurer,
        theme: theme,
      );
      final nodes = flattenScene(s.nodes);
      final boundary = nodes.whereType<SceneGroup>().singleWhere(
        (group) => group.id == 'boundary_b',
      );
      final headerBottom = boundary.children
          .whereType<SceneText>()
          .map((text) => text.bounds.bottom)
          .reduce(math.max);
      for (final id in ['c2', 'c3']) {
        final child =
            (nodes
                        .whereType<SceneGroup>()
                        .singleWhere((group) => group.id == id)
                        .children
                        .whereType<SceneShape>()
                        .first
                        .geometry
                    as RectGeometry)
                .rect;
        expect(headerBottom, lessThan(child.top));
      }
    });
    test(
      'UpdateRelStyle moves the complete annotation while retaining clearance',
      () {
        const base = '''
C4Context
  Person(a, "User")
  System(b, "System")
  Rel(a, b, "Uses", "HTTPS")
''';
        final updated =
            '$base\n'
            'UpdateRelStyle(a, b, \$offsetX="-40", \$offsetY="-20")';
        final parsed = parseC4Diagram(updated).rels.single;
        expect(parsed.offsetX, -40);
        expect(parsed.offsetY, -20);

        RenderScene render(String source) => layoutC4Diagram(
          parseC4Diagram(source),
          measurer: measurer,
          theme: theme,
        );
        Point center(RenderScene scene, String value) =>
            flattenScene(scene.nodes)
                .whereType<SceneText>()
                .singleWhere((text) => text.text == value)
                .bounds
                .center;
        Point relationMidpoint(RenderScene scene) {
          final relation = flattenScene(scene.nodes)
              .whereType<SceneGroup>()
              .singleWhere((node) => node.id == 'rel_a_b_0');
          final points =
              (relation.children.whereType<SceneShape>().first.geometry
                      as PathGeometry)
                  .commands
                  .map(
                    (command) => switch (command) {
                      MoveTo(:final p) => p,
                      LineTo(:final p) => p,
                      _ => null,
                    },
                  )
                  .whereType<Point>()
                  .toList();
          return Point(
            (points.first.x + points.last.x) / 2,
            (points.first.y + points.last.y) / 2,
          );
        }

        final original = render(base);
        final shifted = render(updated);
        final deltas = <Point>[];
        for (final value in ['Uses', '[HTTPS]']) {
          final originalOffset =
              center(original, value) - relationMidpoint(original);
          final shiftedOffset =
              center(shifted, value) - relationMidpoint(shifted);
          deltas.add(shiftedOffset - originalOffset);
        }
        expect(deltas[1].x, closeTo(deltas[0].x, 0.001));
        expect(deltas[1].y, closeTo(deltas[0].y, 0.001));
        expect(deltas[0].x, isNegative);
        expect(deltas[0].y, isNegative);
      },
    );
    test('fixture 05 relation annotations clear headers and strokes', () {
      final source = readFixture('upstream_c4/05.mmd');
      final scene = layoutC4Diagram(
        parseC4Diagram(source),
        measurer: measurer,
        theme: theme,
      );
      final nodes = flattenScene(scene.nodes);
      SceneGroup group(String id) =>
          nodes.whereType<SceneGroup>().singleWhere((node) => node.id == id);
      bool overlaps(Rect a, Rect b) =>
          a.left < b.right &&
          a.right > b.left &&
          a.top < b.bottom &&
          a.bottom > b.top;
      double cross(Point a, Point b, Point c) =>
          (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x);
      int orientation(Point a, Point b, Point c) {
        final value = cross(a, b, c);
        if (value.abs() < 1e-9) return 0;
        return value > 0 ? 1 : -1;
      }

      bool onSegment(Point a, Point b, Point c) =>
          b.x >= math.min(a.x, c.x) - 1e-9 &&
          b.x <= math.max(a.x, c.x) + 1e-9 &&
          b.y >= math.min(a.y, c.y) - 1e-9 &&
          b.y <= math.max(a.y, c.y) + 1e-9;
      bool segmentsIntersect(Point a, Point b, Point c, Point d) {
        final o1 = orientation(a, b, c);
        final o2 = orientation(a, b, d);
        final o3 = orientation(c, d, a);
        final o4 = orientation(c, d, b);
        if (o1 != o2 && o3 != o4) return true;
        return (o1 == 0 && onSegment(a, c, b)) ||
            (o2 == 0 && onSegment(a, d, b)) ||
            (o3 == 0 && onSegment(c, a, d)) ||
            (o4 == 0 && onSegment(c, b, d));
      }

      bool segmentIntersectsRect(Point a, Point b, Rect rect) =>
          rect.contains(a) ||
          rect.contains(b) ||
          segmentsIntersect(
            a,
            b,
            Point(rect.left, rect.top),
            Point(rect.right, rect.top),
          ) ||
          segmentsIntersect(
            a,
            b,
            Point(rect.right, rect.top),
            Point(rect.right, rect.bottom),
          ) ||
          segmentsIntersect(
            a,
            b,
            Point(rect.right, rect.bottom),
            Point(rect.left, rect.bottom),
          ) ||
          segmentsIntersect(
            a,
            b,
            Point(rect.left, rect.bottom),
            Point(rect.left, rect.top),
          );
      List<Point> relationPoints(String id) =>
          (group(id).children.whereType<SceneShape>().first.geometry
                  as PathGeometry)
              .commands
              .map(
                (command) => switch (command) {
                  MoveTo(:final p) => p,
                  LineTo(:final p) => p,
                  _ => null,
                },
              )
              .whereType<Point>()
              .toList();

      final plcHeader = group('boundary_plc').children
          .whereType<SceneText>()
          .map((text) => text.bounds)
          .reduce((a, b) => a.union(b))
          .inflate(4);
      final apiCallAnnotations = nodes
          .whereType<SceneText>()
          .where(
            (text) =>
                text.text == 'Makes API calls to' ||
                text.text == '[json/HTTPS]',
          )
          .toList();
      expect(apiCallAnnotations, hasLength(4));
      for (final annotation in apiCallAnnotations) {
        expect(overlaps(annotation.bounds, plcHeader), isFalse);
      }
      final apiRelationIds = ['rel_mobile_api_0', 'rel_spa_api_1'];
      for (var i = 0; i < apiRelationIds.length; i++) {
        final edge = relationPoints(apiRelationIds[i]);
        final annotation = apiCallAnnotations[i * 2].bounds.union(
          apiCallAnnotations[i * 2 + 1].bounds,
        );
        expect(
          segmentIntersectsRect(edge.first, edge.last, annotation),
          isFalse,
        );
      }

      final vertical = relationPoints('rel_api_db_3');
      final lineX = vertical.first.x;
      final readAnnotations = nodes
          .whereType<SceneText>()
          .where((text) => text.text == 'Reads from and writes to')
          .toList();
      final readTechnologies = nodes
          .whereType<SceneText>()
          .where((text) => text.text == '[JDBC]')
          .toList();
      expect(readAnnotations, hasLength(2));
      expect(readTechnologies, hasLength(2));
      expect(
        overlaps(readAnnotations[0].bounds, readAnnotations[1].bounds),
        isFalse,
      );
      final reads = readAnnotations.reduce(
        (a, b) =>
            (a.bounds.center.x - lineX).abs() <
                (b.bounds.center.x - lineX).abs()
            ? a
            : b,
      );
      final readsIndex = readAnnotations.indexOf(reads);
      final verticalAnnotation = reads.bounds
          .union(readTechnologies[readsIndex].bounds)
          .inflate(3);
      expect(
        segmentIntersectsRect(
          vertical.first,
          vertical.last,
          verticalAnnotation,
        ),
        isFalse,
      );

      final diagonal = relationPoints('rel_api_db2_4');
      final diagonalAnnotation = readAnnotations[1].bounds.union(
        readTechnologies[1].bounds,
      );
      for (final bounds in [
        readAnnotations[1].bounds,
        readTechnologies[1].bounds,
      ]) {
        expect(
          segmentIntersectsRect(
            diagonal.first,
            diagonal.last,
            bounds.inflate(3),
          ),
          isFalse,
        );
      }
      final plcBounds =
          (group('boundary_plc').children.whereType<SceneShape>().first.geometry
                  as RectGeometry)
              .rect;
      expect(
        plcBounds.contains(
          Point(diagonalAnnotation.left, diagonalAnnotation.top),
        ),
        isTrue,
      );
      expect(
        plcBounds.contains(
          Point(diagonalAnnotation.right, diagonalAnnotation.bottom),
        ),
        isTrue,
      );

      final horizontal = relationPoints('rel_db_db2_5');
      final replicates = nodes.whereType<SceneText>().singleWhere(
        (text) => text.text == 'Replicates data to',
      );
      expect(
        replicates.bounds.bottom,
        lessThanOrEqualTo(horizontal.first.y - 4),
      );
    });
    test('horizontal relation technology clears its stroke', () {
      final fixture = readFixture('upstream_c4/05.mmd');
      for (final replacement in [
        'Rel_R(db, db2, "Replicates data to", "SYNC")',
        'Rel_R(db, db2, "", "SYNC")',
      ]) {
        final source = fixture.replaceFirst(
          'Rel_R(db, db2, "Replicates data to")',
          replacement,
        );
        final scene = layoutC4Diagram(
          parseC4Diagram(source),
          measurer: measurer,
          theme: theme,
        );
        final nodes = flattenScene(scene.nodes);
        final relation = nodes.whereType<SceneGroup>().singleWhere(
          (node) => node.id == 'rel_db_db2_5',
        );
        final points =
            (relation.children.whereType<SceneShape>().first.geometry
                    as PathGeometry)
                .commands
                .map(
                  (command) => switch (command) {
                    MoveTo(:final p) => p,
                    LineTo(:final p) => p,
                    _ => null,
                  },
                )
                .whereType<Point>()
                .toList();
        final annotations = nodes.whereType<SceneText>().where(
          (text) => text.text == 'Replicates data to' || text.text == '[SYNC]',
        );

        expect(annotations, isNotEmpty);
        for (final annotation in annotations) {
          final clearsAbove = annotation.bounds.bottom <= points.first.y - 3;
          final clearsBelow = annotation.bounds.top >= points.first.y + 3;
          expect(clearsAbove || clearsBelow, isTrue);
        }
      }
    });
    test('garbage throws', () {
      expect(
        () => parseC4Diagram('C4Context\nnonsense here'),
        throwsA(isA<MermaidParseException>()),
      );
    });
  });
}
