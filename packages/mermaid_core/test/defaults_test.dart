/// mermaid.js 12 per-diagram-type defaults and the app-level overrides.
///
/// Resolution follows mermaid.js 12 (`config.schema.yaml`, #8193), highest
/// first: the diagram source, the app (`Mermaid(theme:, appearance:,
/// layout:)`), the diagram type's default, the global default.
library;

import 'support/scene.dart';

import 'package:mermaid_core/mermaid_core.dart';
import 'package:mermaid_core/src/diagrams/state/state_layout.dart';
import 'package:mermaid_core/src/diagrams/state/state_parser.dart';
import 'package:mermaid_core/src/directives.dart';
import 'package:mermaid_core/src/line_jumps.dart';
import 'package:test/test.dart';

const _measurer = ApproximateTextMeasurer();
const _flowchart = 'flowchart TD\n  A --> B\n  A --> C\n  B --> D\n  C --> D';

String _withConfig(String config, String body) =>
    '---\nconfig:\n$config\n---\n$body';

void main() {
  group('theme and look', () {
    const standard = Mermaid(measurer: _measurer);

    test('the seven mermaid 12 types default to redux-color and neo', () {
      for (final source in [
        _flowchart,
        'classDiagram\n  A <|-- B',
        'erDiagram\n  A ||--o{ B : has',
        'requirementDiagram\n  requirement r {\n    id: 1\n  }',
        'sequenceDiagram\n  A->>B: hi',
        'stateDiagram-v2\n  [*] --> A',
        'venn-beta\n  set A\n  set B',
      ]) {
        final theme = standard.themeFor(source);
        expect(theme.look, MermaidLook.neo, reason: source);
        expect(theme.hasItemPalette, isTrue, reason: source);
        expect(theme.fontFamily, contains('Recursive'), reason: source);
      }
    });

    test('other types keep the default theme and the classic look', () {
      for (final source in [
        'pie\n  "a": 1',
        'gantt\n  dateFormat YYYY-MM-DD\n  A : 2024-01-01, 1d',
        'mindmap\n  root\n    A',
        'gitGraph\n  commit',
      ]) {
        final theme = standard.themeFor(source);
        expect(theme.look, MermaidLook.classic, reason: source);
        expect(theme.hasItemPalette, isFalse, reason: source);
        expect(theme.fontFamily, contains('trebuchet'), reason: source);
      }
    });

    test('the classic appearance restores mermaid 11 for every type', () {
      const classic = Mermaid(
        measurer: _measurer,
        appearance: MermaidAppearance.classic,
      );
      final theme = classic.themeFor(_flowchart);
      expect(theme.look, MermaidLook.classic);
      expect(theme.mainBkg, MermaidTheme.defaultTheme.mainBkg);
      expect(theme.fontFamily, MermaidTheme.defaultTheme.fontFamily);
    });

    test('an app theme applies to every type; the look stays per type', () {
      const app = Mermaid(measurer: _measurer, theme: MermaidTheme.forestTheme);
      final theme = app.themeFor(_flowchart);
      expect(theme.mainBkg, MermaidTheme.forestTheme.mainBkg);
      expect(theme.look, MermaidLook.neo);
      expect(
        app.themeFor('pie\n  "a": 1').mainBkg,
        MermaidTheme.forestTheme.mainBkg,
      );
    });

    test('the source wins over the app and the type default', () {
      final theme = standard.themeFor(
        _withConfig('  theme: default\n  look: classic', _flowchart),
      );
      expect(theme.look, MermaidLook.classic);
      expect(theme.mainBkg, MermaidTheme.defaultTheme.mainBkg);

      // mermaid.js keeps theme and look independent: `theme: default` alone
      // keeps the neo look of the type.
      expect(
        standard.themeFor(_withConfig('  theme: default', _flowchart)).look,
        MermaidLook.neo,
      );
      // An explicit neo look applies to a type that defaults to classic.
      const classic = Mermaid(
        measurer: _measurer,
        appearance: MermaidAppearance.classic,
      );
      expect(
        classic.themeFor(_withConfig('  look: neo', 'pie\n  "a": 1')).look,
        MermaidLook.neo,
      );
    });
  });

  // Chrome `measureText` of the font mermaid-cli 12 embeds, at 14 px.
  group('approximate Recursive metrics', () {
    for (final (text, weight, chrome) in [
      ('Hello World', 400, 81.059),
      ('Shared Business Logic Server', 400, 204.257),
      ('Vehicle', 700, 50.679),
      ('Requirement name', 700, 129.498),
    ]) {
      test('"$text" at $weight', () {
        final width = _measurer
            .measure(
              text,
              TextStyleSpec(
                fontFamily: MermaidTheme.reduxColorTheme.fontFamily,
                fontSize: 14,
                fontWeight: weight,
              ),
            )
            .width;
        // Integer advances summed without kerning, then rounded up.
        expect(width, inInclusiveRange(chrome, chrome + 2));
      });
    }
  });

  // The state layout draws ELK line hops; `elk.lineHops` in the source must
  // reach it like it reaches flowcharts.
  test('elk.lineHops in a state diagram source reaches the layout', () {
    const source = '''
stateDiagram-v2
  [*] --> A
  [*] --> B
  A --> D
  B --> C
  A --> C
  B --> D
''';
    const mermaid = Mermaid(measurer: _measurer);
    final none = layoutStateDiagram(
      parseStateDiagram(source),
      measurer: _measurer,
      theme: mermaid.themeFor(source),
      engine: 'elk',
      elkOptions: resolveElkConfig(source),
      lineHops: ElkLineHops.none,
    );
    expect(
      sceneGeometry(
        mermaid.render(_withConfig('  elk:\n    lineHops: false', source)),
      ),
      sceneGeometry(none),
    );
  });

  group('layout', () {
    String geometry(Mermaid m, String source) =>
        sceneGeometry(m.render(source));

    test('the app layout replaces the type default', () {
      const dagre = Mermaid(measurer: _measurer, layout: MermaidLayout.dagre);
      const standard = Mermaid(measurer: _measurer);
      final dagreSource = _withConfig('  layout: dagre', _flowchart);
      expect(geometry(dagre, _flowchart), geometry(standard, dagreSource));
      expect(
        geometry(standard, _flowchart),
        isNot(geometry(standard, dagreSource)),
      );
    });

    test('a layout in the source wins over the app layout', () {
      const dagre = Mermaid(measurer: _measurer, layout: MermaidLayout.dagre);
      const standard = Mermaid(measurer: _measurer);
      final elkSource = _withConfig('  layout: elk', _flowchart);
      expect(geometry(dagre, elkSource), geometry(standard, _flowchart));
    });
  });
}
