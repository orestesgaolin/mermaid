import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';

import '../components/compare_view.dart';
import '../components/site_nav.dart';

const _external = {'rel': 'noopener noreferrer'};

class Home extends StatelessComponent {
  const Home({super.key});

  @override
  Component build(BuildContext context) {
    return div(classes: 'site', [
      const SiteNav(active: SiteRoute.comparison),
      div(classes: 'page', [
        section(classes: 'hero', [
          p(classes: 'hero-kicker', [
            .text('Pure Dart · 28 diagram types · No WebView'),
          ]),
          h1(classes: 'hero-title', [
            .text('Mermaid diagrams, rendered natively in Flutter'),
          ]),
          p(classes: 'hero-lead', [
            .text('mermaid dart is a port of '),
            a(
              href: 'https://mermaid.js.org',
              target: .blank,
              attributes: _external,
              [.text('mermaid.js')],
            ),
            .text(
              '. It parses and lays out the same diagram source in Dart, '
              'then paints it with Flutter: no JavaScript, no WebView and no '
              'SVG round trip.',
            ),
          ]),
          div(classes: 'hero-actions', [
            a(
              classes: 'btn btn-primary',
              href: 'https://pub.dev/packages/mermaid_flutter',
              target: .blank,
              attributes: _external,
              [.text('Get started')],
            ),
            a(
              classes: 'btn btn-secondary',
              href: 'https://github.com/orestesgaolin/mermaid',
              target: .blank,
              attributes: _external,
              [.text('View on GitHub')],
            ),
            code(classes: 'install', [
              .text('flutter pub add mermaid_flutter'),
            ]),
          ]),
        ]),
        section(classes: 'features', [
          _feature('Pure Dart core', [
            code([.text('mermaid_core')]),
            .text(
              ' detects, parses and lays out each diagram into a '
              'backend-agnostic render scene. It has an SVG renderer and a '
              'CLI, and needs no Flutter.',
            ),
          ]),
          _feature('Native Flutter widgets', [
            code([.text('mermaid_flutter')]),
            .text(
              ' measures text with TextPainter and paints the scene with a '
              'CustomPainter, with pan, zoom and tap callbacks.',
            ),
          ]),
          _feature('ELK layout in Dart', [
            .text(
              'Flowchart, class, ER, requirement and state diagrams use a '
              'Dart port of the ELK layered algorithm, as mermaid.js 12 '
              'does. See the ',
            ),
            a(href: 'elk', [.text('ELK layout')]),
            .text(' page.'),
          ]),
          _feature('TeX math', [
            .text('Math labels use '),
            a(
              href: 'https://orestesgaolin.github.io/katex/',
              target: .blank,
              attributes: _external,
              [.text('katex')],
            ),
            .text(', a Dart port of KaTeX, laid out natively in Flutter.'),
          ]),
        ]),
        section(classes: 'theme-bridge', [
          div(classes: 'theme-bridge-copy', [
            p(classes: 'section-kicker', [.text('Flutter integration')]),
            h2([.text('Follow ThemeData with one call')]),
            p([
              .text(
                'Diagrams use the mermaid.js colors by default. Pass '
                'MaterialMermaidTheme to map the color and text roles of your '
                'Material theme into every diagram type. In the preview below, '
                'the Material theme and light/dark buttons do the same.',
              ),
            ]),
          ]),
          pre(classes: 'theme-bridge-code', [
            code([
              .text(
                'MermaidView(\n'
                '  source: source,\n'
                '  theme: MaterialMermaidTheme.fromTheme(\n'
                '    Theme.of(context),\n'
                '  ),\n'
                ')',
              ),
            ]),
          ]),
        ]),
        section(classes: 'compare-section', [
          div(classes: 'section-head', [
            p(classes: 'section-kicker', [.text('Live comparison')]),
            h2([.text('Same source, three renderers')]),
            p([
              .text(
                'Pick a sample or edit the source. mermaid.js and Pele render '
                'in your browser; mermaid dart renders in an embedded Flutter '
                'view.',
              ),
            ]),
          ]),
          const CompareView(),
        ]),
        footer(classes: 'foot', [
          p([
            .text('mermaid dart is open source under the MIT license. '),
            a(
              href: 'https://github.com/orestesgaolin/mermaid',
              target: .blank,
              attributes: _external,
              [.text('GitHub')],
            ),
            .text(' · '),
            a(
              href: 'https://pub.dev/packages/mermaid_flutter',
              target: .blank,
              attributes: _external,
              [.text('pub.dev')],
            ),
          ]),
        ]),
      ]),
    ]);
  }

  static Component _feature(String title, List<Component> body) =>
      div(classes: 'feature', [
        h3([.text(title)]),
        p(body),
      ]);
}
