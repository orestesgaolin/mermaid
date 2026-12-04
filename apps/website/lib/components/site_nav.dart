/// Shared header navigation linking the site's pages plus the sibling katex
/// comparison site.
///
/// Rendered at the top of every route (`/` comparison and `/elk` layout demo).
/// Uses **base-relative** hrefs (`.` for home, `elk` for the demo) so they
/// resolve against the page's `<base href>` and keep working under the
/// `/mermaid/` sub-path on GitHub Pages.
///
/// These are plain full-page `<a>` links (not client-side SPA navigation): the
/// site is a static multi-page build where each route is its own pre-rendered
/// HTML file hosting an embedded Flutter engine that must boot fresh per page
/// load. (Mirrors the katex comparison site's `SiteNav`.)
library;

import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';

import '../constants/theme.dart';

/// Identifies which route is currently active, to highlight its nav link.
enum SiteRoute { comparison, elk }

/// The shared top navigation bar.
class SiteNav extends StatelessComponent {
  const SiteNav({required this.active, super.key});

  /// The currently-active route (its link is marked `aria-current`).
  final SiteRoute active;

  @override
  Component build(BuildContext context) {
    Component link(String label, String href, SiteRoute route) => a(
      href: href,
      classes: active == route ? 'nav-link active' : 'nav-link',
      attributes: active == route ? const {'aria-current': 'page'} : const {},
      [.text(label)],
    );
    Component external(String label, String href) => a(
      classes: 'nav-link',
      href: href,
      target: .blank,
      attributes: const {'rel': 'noopener noreferrer'},
      [.text(label)],
    );

    return nav(classes: 'site-nav', [
      div(classes: 'site-nav-inner', [
        // `.` resolves against the page's <base href> to the site root, so the
        // home link works from `/elk/` and under the Pages sub-path.
        a(href: '.', classes: 'nav-brand', [.text('mermaid dart')]),
        div(classes: 'nav-links', [
          link('Comparison', '.', SiteRoute.comparison),
          link('ELK layout', 'elk', SiteRoute.elk),
          // Sibling katex renderer comparison site, which supplies mermaid
          // dart's TeX math rendering.
          external('KaTeX ↗', 'https://orestesgaolin.github.io/katex/'),
          external('GitHub ↗', 'https://github.com/orestesgaolin/mermaid'),
        ]),
      ]),
    ]);
  }

  @css
  static List<StyleRule> get styles => [
    css('.site-nav').styles(
      position: .sticky(top: .zero),
      border: .only(
        bottom: BorderSide(color: SiteColors.border, width: 1.px),
      ),
      raw: {
        'z-index': '100',
        'background': 'rgba(255, 255, 255, 0.85)',
        'backdrop-filter': 'saturate(180%) blur(8px)',
      },
    ),
    css('.site-nav-inner').styles(
      display: .flex,
      maxWidth: 1240.px,
      margin: .symmetric(horizontal: .auto),
      padding: .symmetric(vertical: 10.px, horizontal: 24.px),
      alignItems: .center,
      justifyContent: .spaceBetween,
      gap: .all(16.px),
    ),
    css('.nav-brand').styles(
      color: SiteColors.ink,
      fontWeight: .w700,
      fontSize: 1.05.rem,
      letterSpacing: (-0.01).em,
      textDecoration: const TextDecoration(line: TextDecorationLine.none),
    ),
    css('.nav-links').styles(
      display: .flex,
      alignItems: .center,
      flexWrap: .wrap,
      gap: .all(4.px),
    ),
    css('.nav-link', [
      css('&').styles(
        padding: .symmetric(horizontal: 10.px, vertical: 6.px),
        radius: .circular(6.px),
        color: SiteColors.muted,
        textDecoration: const TextDecoration(line: TextDecorationLine.none),
        fontSize: 0.92.rem,
        fontWeight: .w500,
      ),
      css(
        '&:hover',
      ).styles(color: SiteColors.ink, backgroundColor: SiteColors.hover),
      css('&.active').styles(color: SiteColors.ink, fontWeight: .w600),
    ]),
  ];
}
