/// Parser + layout tests for the ER, pie and gantt diagrams.
library;

import 'support/scene.dart';

import 'package:mermaid_core/src/diagrams/er/er_layout.dart';
import 'package:mermaid_core/src/diagrams/er/er_model.dart';
import 'package:mermaid_core/src/diagrams/er/er_parser.dart';
import 'package:mermaid_core/src/diagrams/gantt/gantt_dates.dart';
import 'package:mermaid_core/src/diagrams/gantt/gantt_layout.dart';
import 'package:mermaid_core/src/diagrams/gantt/gantt_parser.dart';
import 'package:mermaid_core/src/diagrams/pie/pie_layout.dart';
import 'package:mermaid_core/src/diagrams/pie/pie_parser.dart';
import 'package:mermaid_core/src/geometry.dart';
import 'package:mermaid_core/src/ir/scene.dart';
import 'package:mermaid_core/src/mermaid.dart';
import 'package:mermaid_core/src/parse_error.dart';
import 'package:mermaid_core/src/text/approximate_text_measurer.dart';
import 'package:mermaid_core/src/theme/theme.dart';
import 'package:test/test.dart';

const measurer = ApproximateTextMeasurer();
const theme = MermaidTheme.defaultTheme;

void main() {
  group('ER parser', () {
    test('symbol relationship with label', () {
      final d = parseErDiagram('erDiagram\nCUSTOMER ||--o{ ORDER : places');
      expect(d.entities.keys, containsAll(['CUSTOMER', 'ORDER']));
      final r = d.relationships.single;
      expect(r.cardFrom, ErCardinality.onlyOne);
      expect(r.cardTo, ErCardinality.zeroOrMore);
      expect(r.identifying, isTrue);
      expect(r.label.text, 'places');
    });
    test('all cardinality tokens', () {
      final d = parseErDiagram(
        'erDiagram\n'
        'A |o..o| B : a\n'
        'C }|--|{ D : b\n'
        'E }o--o{ F : c',
      );
      expect(d.relationships[0].cardFrom, ErCardinality.zeroOrOne);
      expect(d.relationships[0].cardTo, ErCardinality.zeroOrOne);
      expect(d.relationships[0].identifying, isFalse);
      expect(d.relationships[1].cardFrom, ErCardinality.oneOrMore);
      expect(d.relationships[1].cardTo, ErCardinality.oneOrMore);
      expect(d.relationships[2].cardFrom, ErCardinality.zeroOrMore);
      expect(d.relationships[2].cardTo, ErCardinality.zeroOrMore);
    });
    test('word-form relationship', () {
      final d = parseErDiagram(
        'erDiagram\nMANUFACTURER only one to zero or more CAR : makes',
      );
      final r = d.relationships.single;
      expect(r.cardFrom, ErCardinality.onlyOne);
      expect(r.cardTo, ErCardinality.zeroOrMore);
    });
    test('attributes with keys and comments', () {
      final d = parseErDiagram(
        'erDiagram\nCUSTOMER {\n'
        'string name "the full name"\n'
        'int custNumber PK "unique"\n'
        'string sector FK,UK\n'
        '}',
      );
      final attrs = d.entities['CUSTOMER']!.attributes;
      expect(attrs[0].type, 'string');
      expect(attrs[0].name, 'name');
      expect(attrs[0].comment?.text, 'the full name');
      expect(attrs[1].keys, ['PK']);
      expect(attrs[2].keys, ['FK', 'UK']);
    });
    test('entity alias', () {
      final d = parseErDiagram('erDiagram\np[Person]\np ||--o| h : owns');
      expect(d.entities['p']!.label.text, 'Person');
    });
    test('quoted entity names', () {
      final d = parseErDiagram(
        'erDiagram\n"Order Line" }|--|| ORDER : belongs',
      );
      expect(d.entities.keys, contains('Order Line'));
    });
    test('garbage throws', () {
      expect(
        () => parseErDiagram('erDiagram\n!!!'),
        throwsA(isA<MermaidParseException>()),
      );
    });
  });

  group('ER layout', () {
    test('entity table with header and rows, crow feet rendered', () {
      final scene = layoutErDiagram(
        parseErDiagram(
          'erDiagram\n'
          'CUSTOMER ||--o{ ORDER : places\n'
          'CUSTOMER {\nstring name PK\nint age\n}',
        ),
        measurer: measurer,
        theme: theme,
      );
      final texts = flattenScene(
        scene.nodes,
      ).whereType<SceneText>().map((t) => t.text);
      expect(
        texts,
        containsAll(['CUSTOMER', 'ORDER', 'name', 'age', 'places']),
      );
      // Crow's foot: at least one circle marker (zero side) present.
      expect(
        flattenScene(
          scene.nodes,
        ).whereType<SceneShape>().any((s) => s.geometry is CircleGeometry),
        isTrue,
      );
      expect(scene.size.width, greaterThan(0));
    });
    test('non-identifying relationship is dashed', () {
      final scene = layoutErDiagram(
        parseErDiagram('erDiagram\nA |o..o| B : maybe'),
        measurer: measurer,
        theme: theme,
      );
      expect(
        flattenScene(scene.nodes).whereType<SceneShape>().any(
          (s) => s.geometry is PathGeometry && s.stroke?.dash != null,
        ),
        isTrue,
      );
    });
    test('attribute cells keep right-side padding', () {
      final scene = layoutErDiagram(
        parseErDiagram('erDiagram\nCAR {\nstring registrationNumber PK\n}'),
        measurer: measurer,
        theme: theme,
      );
      final entity = scene.nodes.whereType<SceneGroup>().single;
      final outerRect = entity.children
          .whereType<SceneShape>()
          .where((shape) => shape.geometry is RectGeometry)
          .map((shape) => (shape.geometry as RectGeometry).rect)
          .reduce((a, b) => a.width * a.height > b.width * b.height ? a : b);
      final key = entity.children.whereType<SceneText>().singleWhere(
        (text) => text.text == 'PK',
      );

      // Mermaid's erBox splits the configured 20 px column padding evenly
      // between the text inset on each side.
      expect(outerRect.right - key.bounds.right, closeTo(10, 0.001));
    });
    test('entity labels and attribute rows use Mermaid vertical spacing', () {
      final scene = layoutErDiagram(
        parseErDiagram(
          'erDiagram\n'
          'CUSTOMER ||--o{ ORDER : places\n'
          'ORDER ||--|{ LINE_ITEM : contains\n'
          'CUSTOMER {\nstring name PK\nstring email UK\n}',
        ),
        measurer: measurer,
        theme: theme,
      );

      SceneGroup entity(String id) =>
          scene.nodes.whereType<SceneGroup>().singleWhere((g) => g.id == id);
      Rect outerRect(SceneGroup group) => group.children
          .whereType<SceneShape>()
          .map((shape) => shape.geometry)
          .whereType<RectGeometry>()
          .map((geometry) => geometry.rect)
          .reduce((a, b) => a.width * a.height > b.width * b.height ? a : b);

      for (final id in ['ORDER', 'LINE_ITEM']) {
        final group = entity(id);
        final box = outerRect(group);
        final label = group.children.whereType<SceneText>().singleWhere(
          (text) => text.text == id,
        );
        expect(label.bounds.center.x, closeTo(box.center.x, 0.001));
        expect(label.bounds.center.y, closeTo(box.center.y, 0.001));
        expect(label.bounds.height, lessThan(box.height));
      }

      final customer = entity('CUSTOMER');
      final customerBox = outerRect(customer);
      final rowRects = customer.children
          .whereType<SceneShape>()
          .map((shape) => shape.geometry)
          .whereType<RectGeometry>()
          .map((geometry) => geometry.rect)
          .where((rect) => rect != customerBox)
          .toList();
      final name = customer.children.whereType<SceneText>().singleWhere(
        (text) => text.text == 'name',
      );
      expect(rowRects, hasLength(2));
      expect(rowRects.first.height - name.bounds.height, closeTo(15, 0.001));
      expect(
        rowRects.first.top - customerBox.top - name.bounds.height,
        closeTo(15, 0.001),
      );
    });
    test('attribute bands cover a short entity to its bottom edge', () {
      // One short attribute measures under the 75px minimum entity height, so
      // the box is floored -- the bands have to grow with it.
      final scene = layoutErDiagram(
        parseErDiagram('erDiagram\nCAR {\nstring vin PK\n}'),
        measurer: measurer,
        theme: theme,
      );
      final entity = scene.nodes.whereType<SceneGroup>().single;
      final rects = entity.children
          .whereType<SceneShape>()
          .map((shape) => shape.geometry)
          .whereType<RectGeometry>()
          .map((geometry) => geometry.rect)
          .toList();
      final outer = rects.reduce(
        (a, b) => a.width * a.height > b.width * b.height ? a : b,
      );
      final bands = rects.where((rect) => rect != outer).toList();

      expect(outer.height, closeTo(75, 0.001));
      expect(bands, hasLength(1));
      expect(bands.last.bottom, closeTo(outer.bottom, 0.001));
      expect(bands.first.left, closeTo(outer.left, 0.001));
      expect(bands.first.right, closeTo(outer.right, 0.001));
      // The header is the only part of the box the bands leave uncovered.
      final header = entity.children.whereType<SceneText>().singleWhere(
        (text) => text.text == 'CAR',
      );
      expect(bands.first.top, greaterThan(header.bounds.bottom));
      expect(
        bands.fold(0.0, (sum, rect) => sum + rect.height) +
            (bands.first.top - outer.top),
        closeTo(outer.height, 0.001),
      );
    });
    test('entityPadding config overrides the 15 px default end to end', () {
      const source = '''
%%{init: {"er": {"entityPadding": 24}}}%%
erDiagram
    CUSTOMER {
        string name PK
        string email UK
    }
''';
      final scene = const Mermaid(measurer: measurer).render(source);
      final customer = scene.nodes.whereType<SceneGroup>().singleWhere(
        (group) => group.id == 'CUSTOMER',
      );
      final outer = customer.children
          .whereType<SceneShape>()
          .map((shape) => shape.geometry)
          .whereType<RectGeometry>()
          .map((geometry) => geometry.rect)
          .reduce((a, b) => a.width * a.height > b.width * b.height ? a : b);
      final row = customer.children
          .whereType<SceneShape>()
          .map((shape) => shape.geometry)
          .whereType<RectGeometry>()
          .map((geometry) => geometry.rect)
          .firstWhere((rect) => rect != outer);
      final name = customer.children.whereType<SceneText>().singleWhere(
        (text) => text.text == 'name',
      );

      expect(row.height - name.bounds.height, closeTo(24, 0.001));
    });
  });

  group('pie parser', () {
    test('title and slices', () {
      final p = parsePieChart('pie title Pets\n"Dogs" : 386\n"Cats" : 85.9');
      expect(p.title, 'Pets');
      expect(p.slices.length, 2);
      expect(p.slices[0].label, 'Dogs');
      expect(p.slices[1].value, 85.9);
    });
    test('showData flag', () {
      expect(parsePieChart('pie showData\n"A" : 1').showData, isTrue);
    });
    test('invalid value throws', () {
      expect(
        () => parsePieChart('pie\n"A" : abc'),
        throwsA(isA<MermaidParseException>()),
      );
    });
  });

  group('pie layout', () {
    test('slices sum to full circle with legend and percentages', () {
      final scene = layoutPieChart(
        parsePieChart('pie title P\n"A" : 75\n"B" : 25'),
        measurer: measurer,
        theme: theme,
      );
      final texts = flattenScene(
        scene.nodes,
      ).whereType<SceneText>().map((t) => t.text).toList();
      expect(texts, containsAll(['A', 'B', '75%', '25%', 'P']));
      expect(
        flattenScene(scene.nodes).whereType<SceneGroup>().where(
          (g) => (g.id ?? '').startsWith('slice_'),
        ),
        hasLength(2),
      );
    });
  });

  group('gantt dates', () {
    test('parse YYYY-MM-DD', () {
      expect(parseGanttDate('2014-01-06', 'YYYY-MM-DD'), DateTime(2014, 1, 6));
    });
    test('parse with time', () {
      expect(
        parseGanttDate('2014-01-06 13:30', 'YYYY-MM-DD HH:mm'),
        DateTime(2014, 1, 6, 13, 30),
      );
    });
    test('mismatch returns null', () {
      expect(parseGanttDate('06/01/2014', 'YYYY-MM-DD'), isNull);
    });
    test('durations', () {
      expect(parseGanttDuration('2d'), const Duration(days: 2));
      expect(parseGanttDuration('1w'), const Duration(days: 7));
      expect(parseGanttDuration('90m'), const Duration(minutes: 90));
    });
    test('axis formatting', () {
      expect(formatGanttDate(DateTime(2014, 1, 6), '%Y-%m-%d'), '2014-01-06');
      expect(formatGanttDate(DateTime(2014, 1, 6), '%b %e'), 'Jan 6');
    });
  });

  group('gantt parser', () {
    test('sections, tags, ids, explicit dates and durations', () {
      final g = parseGanttChart('''
gantt
    dateFormat YYYY-MM-DD
    title Plan
    section Design
    Mockups : done, des1, 2014-01-06, 2014-01-08
    Review  : active, des2, 2014-01-09, 3d
    section Build
    Code    : crit, after des2, 5d
    Ship    : milestone, 2014-01-25, 1d
''');
      expect(g.title, 'Plan');
      expect(g.sections.map((s) => s.name), ['Design', 'Build']);
      final mockups = g.sections[0].tasks[0];
      expect(mockups.done, isTrue);
      expect(mockups.start, DateTime(2014, 1, 6));
      expect(mockups.end, DateTime(2014, 1, 8));
      final review = g.sections[0].tasks[1];
      expect(review.active, isTrue);
      expect(review.end, DateTime(2014, 1, 12));
      final code = g.sections[1].tasks[0];
      expect(code.crit, isTrue);
      expect(code.start, review.end);
      expect(code.end, review.end.add(const Duration(days: 5)));
      final ship = g.sections[1].tasks[1];
      expect(ship.milestone, isTrue);
      expect(ship.start, ship.end);
    });
    test('task without start chains after previous', () {
      final g = parseGanttChart(
        'gantt\ndateFormat YYYY-MM-DD\n'
        'A : 2024-01-01, 2d\nB : 3d',
      );
      expect(g.sections[0].tasks[1].start, DateTime(2024, 1, 3));
      expect(g.sections[0].tasks[1].end, DateTime(2024, 1, 6));
    });
  });

  // From a real-world timing chart (servicetitan/Stl.Fusion docs); dates and
  // axis labels as mermaid.js 11.17.2 renders them.
  group('gantt seconds and forward references', () {
    const source = '''
gantt
  dateFormat s
  axisFormat %S
  section Out
    Invalidated : done, i0, after a1, 1s
    Delay       : after i0, 3s
  section State
    Computing   : crit, a0, 0, 1s
    Consistent  : a1, after a0, 10s
    Later       : b0, 27, 9s
''';
    test('`dateFormat s` places tasks by second', () {
      final g = parseGanttChart(source);
      final state = g.sections[1].tasks;
      expect(state[0].start, DateTime(1970));
      expect(state[2].start, DateTime(1970, 1, 1, 0, 0, 27));
    });
    test('`after` may name a task declared later', () {
      final g = parseGanttChart(source);
      final out = g.sections[0].tasks;
      expect(out[0].start, DateTime(1970, 1, 1, 0, 0, 11));
      expect(out[1].start, DateTime(1970, 1, 1, 0, 0, 12));
      expect(out[1].end, DateTime(1970, 1, 1, 0, 0, 15));
    });
    test('the axis ticks every 5 s as d3 scaleTime does', () {
      final scene = layoutGanttChart(
        parseGanttChart(source),
        measurer: measurer,
        theme: theme,
      );
      final labels = textsOf(scene.nodes).map((t) => t.text).toSet();
      expect(
        labels,
        containsAll(['00', '05', '10', '15', '20', '25', '30', '35']),
      );
      expect(labels, isNot(contains('S')));
    });
  });

  group('gantt layout', () {
    test('bars positioned by time, axis labels present', () {
      final scene = layoutGanttChart(
        parseGanttChart(
          'gantt\ndateFormat YYYY-MM-DD\ntitle T\n'
          'section S\nA : a1, 2024-01-01, 2d\nB : after a1, 2d',
        ),
        measurer: measurer,
        theme: theme,
      );
      Rect barOf(String id) {
        final g = flattenScene(
          scene.nodes,
        ).whereType<SceneGroup>().firstWhere((g) => g.id == id);
        final shape = flattenScene(
          g.children,
        ).whereType<SceneShape>().firstWhere((s) => s.geometry is RectGeometry);
        return (shape.geometry as RectGeometry).rect;
      }

      final a = barOf('a1');
      final b = barOf('task0');
      expect(b.left, closeTo(a.right, 2));
      expect(b.top, greaterThan(a.top));
      // Axis tick labels exist (upstream default %Y-%m-%d format).
      expect(
        flattenScene(scene.nodes).whereType<SceneText>().any(
          (t) => RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(t.text),
        ),
        isTrue,
      );
    });
    test('milestone renders a diamond', () {
      final scene = layoutGanttChart(
        parseGanttChart(
          'gantt\ndateFormat YYYY-MM-DD\n'
          'M : milestone, 2024-01-05, 1d',
        ),
        measurer: measurer,
        theme: theme,
      );
      expect(
        flattenScene(
          scene.nodes,
        ).whereType<SceneShape>().any((s) => s.geometry is PolygonGeometry),
        isTrue,
      );
    });
  });
}
