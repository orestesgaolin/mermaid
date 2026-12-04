import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';
import 'package:jaspr_router/jaspr_router.dart';

import 'constants/theme.dart';

import 'pages/elk_demo.dart';
import 'pages/home.dart';

/// Server-rendered shell. Two statically-generated routes: the comparison
/// home (`/`, with the interactive CompareView @client island) and the
/// standalone ELK layout demo (`/elk`). Both are pre-rendered to HTML by
/// `jaspr build`; navigation between them is a full page load.
class App extends StatelessComponent {
  const App({super.key});

  @override
  Component build(BuildContext context) {
    return Router(
      routes: [
        Route(
          path: '/',
          title: 'mermaid dart — comparison',
          builder: (context, state) => const Home(),
        ),
        Route(
          path: '/elk',
          title: 'elk — pure-Dart ELK layout algorithms',
          builder: (context, state) => const ElkDemoPage(),
        ),
      ],
    );
  }

  @css
  static List<StyleRule> get styles => [
    css('a').styles(color: SiteColors.accent),
    css('.page').styles(
      maxWidth: 1240.px,
      margin: .symmetric(horizontal: .auto),
      padding: .symmetric(horizontal: 24.px, vertical: 8.px),
    ),
    // ---- Hero ----
    css('.hero').styles(
      maxWidth: 860.px,
      padding: .only(top: 64.px, bottom: 48.px),
    ),
    css('.hero-kicker').styles(
      display: .inlineBlock,
      margin: .only(bottom: 20.px),
      padding: .symmetric(vertical: 4.px, horizontal: 12.px),
      radius: .circular(999.px),
      border: .all(
        style: BorderStyle.solid,
        color: SiteColors.border,
        width: 1.px,
      ),
      color: SiteColors.muted,
      fontSize: 0.85.rem,
      fontWeight: .w500,
    ),
    css('.hero-title').styles(
      margin: .only(top: .zero, bottom: 16.px),
      color: SiteColors.ink,
      fontSize: 3.2.rem,
      fontWeight: .w700,
      lineHeight: 1.08.em,
      letterSpacing: (-0.03).em,
    ),
    css('.hero-lead').styles(
      maxWidth: 680.px,
      margin: .only(top: .zero, bottom: 28.px),
      color: SiteColors.text,
      fontSize: 1.15.rem,
      lineHeight: 1.6.em,
    ),
    css('.hero-actions').styles(
      display: .flex,
      alignItems: .center,
      flexWrap: .wrap,
      gap: .all(12.px),
    ),
    css('.btn').styles(
      display: .inlineFlex,
      alignItems: .center,
      padding: .symmetric(vertical: 10.px, horizontal: 18.px),
      radius: .circular(8.px),
      fontSize: 0.95.rem,
      fontWeight: .w600,
      textDecoration: const TextDecoration(line: TextDecorationLine.none),
      border: .all(
        style: BorderStyle.solid,
        color: SiteColors.ink,
        width: 1.px,
      ),
    ),
    css(
      '.btn-primary',
    ).styles(backgroundColor: SiteColors.ink, color: Colors.white),
    css('.btn-primary:hover').styles(raw: {'opacity': '0.88'}),
    css('.btn-secondary').styles(
      backgroundColor: Colors.white,
      color: SiteColors.ink,
      border: .all(
        style: BorderStyle.solid,
        color: SiteColors.border,
        width: 1.px,
      ),
    ),
    css('.btn-secondary:hover').styles(backgroundColor: SiteColors.hover),
    css('.install').styles(
      padding: .symmetric(vertical: 10.px, horizontal: 14.px),
      radius: .circular(8.px),
      backgroundColor: SiteColors.surface,
      border: .all(
        style: BorderStyle.solid,
        color: SiteColors.border,
        width: 1.px,
      ),
      color: SiteColors.ink,
      fontSize: 0.88.rem,
    ),
    // ---- Features ----
    css('.features').styles(
      display: .grid,
      gridTemplate: GridTemplate(
        columns: GridTracks([
          GridTrack(.fr(1)),
          GridTrack(.fr(1)),
          GridTrack(.fr(1)),
          GridTrack(.fr(1)),
        ]),
      ),
      gap: .all(16.px),
      margin: .only(bottom: 56.px),
    ),
    css.media(MediaQuery.screen(maxWidth: 1000.px), [
      css('.features').styles(
        gridTemplate: GridTemplate(
          columns: GridTracks([GridTrack(.fr(1)), GridTrack(.fr(1))]),
        ),
      ),
    ]),
    css.media(MediaQuery.screen(maxWidth: 600.px), [
      css('.features').styles(
        gridTemplate: GridTemplate(columns: GridTracks([GridTrack(.fr(1))])),
      ),
      css('.hero-title').styles(fontSize: 2.3.rem),
    ]),
    css('.feature').styles(
      padding: .all(20.px),
      radius: .circular(12.px),
      border: .all(
        style: BorderStyle.solid,
        color: SiteColors.border,
        width: 1.px,
      ),
      backgroundColor: Colors.white,
    ),
    css('.feature h3').styles(
      margin: .only(top: .zero, bottom: 8.px),
      color: SiteColors.ink,
      fontSize: 1.rem,
      fontWeight: .w600,
    ),
    css('.feature p').styles(
      margin: .zero,
      color: SiteColors.muted,
      fontSize: 0.92.rem,
      lineHeight: 1.55.em,
    ),
    css('.feature code, .theme-bridge-copy code').styles(
      padding: .symmetric(horizontal: 4.px, vertical: 1.px),
      radius: .circular(4.px),
      backgroundColor: SiteColors.hover,
      color: SiteColors.ink,
      fontSize: 0.85.em,
    ),
    // ---- Section headings ----
    css('p.section-kicker, .section-head p.section-kicker').styles(
      margin: .only(top: .zero, bottom: 8.px),
      color: SiteColors.accent,
      fontSize: 0.8.rem,
      fontWeight: .w600,
      letterSpacing: 0.02.em,
    ),
    css('.section-head').styles(
      maxWidth: 720.px,
      margin: .only(bottom: 20.px),
    ),
    css('.section-head h2, .theme-bridge h2').styles(
      margin: .only(top: .zero, bottom: 8.px),
      color: SiteColors.ink,
      fontSize: 1.75.rem,
      fontWeight: .w700,
      letterSpacing: (-0.02).em,
    ),
    css(
      '.section-head p, .theme-bridge p',
    ).styles(margin: .zero, color: SiteColors.text, lineHeight: 1.6.em),
    css('.theme-bridge').styles(
      display: .grid,
      gridTemplate: GridTemplate(
        columns: GridTracks([GridTrack(.fr(2)), GridTrack(.fr(3))]),
      ),
      gap: .all(24.px),
      alignItems: .center,
      margin: .only(bottom: 64.px),
      padding: .all(24.px),
      radius: .circular(16.px),
      border: .all(
        style: BorderStyle.solid,
        color: SiteColors.border,
        width: 1.px,
      ),
      backgroundColor: SiteColors.surface,
    ),
    css('.theme-bridge-code').styles(
      margin: .zero,
      minWidth: .zero,
      padding: .all(20.px),
      radius: .circular(10.px),
      overflow: .auto,
      backgroundColor: SiteColors.code,
      color: SiteColors.codeText,
      fontSize: 0.85.rem,
      lineHeight: 1.6.em,
    ),
    css.media(MediaQuery.screen(maxWidth: 760.px), [
      css('.theme-bridge').styles(
        gridTemplate: GridTemplate(columns: GridTracks([GridTrack(.fr(1))])),
      ),
    ]),
    // ---- Shared page header (ELK page) ----
    css('.site-header').styles(
      margin: .only(top: 40.px, bottom: 24.px),
    ),
    css('.header-top').styles(
      display: .flex,
      alignItems: .baseline,
      justifyContent: .spaceBetween,
      flexWrap: .wrap,
      gap: .all(12.px),
    ),
    css('.site-header h1').styles(
      margin: .only(top: .zero, bottom: 6.px),
      color: SiteColors.ink,
      fontSize: 2.4.rem,
      fontWeight: .w700,
      letterSpacing: (-0.02).em,
    ),
    css('.subtitle').styles(
      margin: .only(top: 4.px, bottom: .zero),
      color: SiteColors.text,
      fontSize: 1.05.rem,
    ),
    css('.intro').styles(
      maxWidth: 880.px,
      margin: .only(bottom: 24.px),
    ),
    css('.intro p').styles(
      margin: .only(bottom: 10.px),
      color: SiteColors.text,
      fontSize: 1.rem,
      lineHeight: 1.6.em,
    ),
    // ---- Comparison controls ----
    css('.actions').styles(
      display: .flex,
      alignItems: .center,
      flexWrap: .wrap,
      gap: .all(10.px),
      margin: .only(top: 10.px),
    ),
    css('.report-btn').styles(
      padding: .symmetric(vertical: 6.px, horizontal: 12.px),
      radius: .circular(8.px),
      border: .all(
        style: BorderStyle.solid,
        color: SiteColors.border,
        width: 1.px,
      ),
      backgroundColor: Colors.white,
      color: SiteColors.text,
      fontSize: 0.88.rem,
      cursor: .pointer,
    ),
    css(
      '.report-btn:hover',
    ).styles(backgroundColor: SiteColors.hover, color: SiteColors.ink),
    css(
      '.actions-hint, .layout-hint',
    ).styles(fontSize: 0.85.rem, color: SiteColors.muted),
    css('.cat-label, .layout-label').styles(
      color: SiteColors.muted,
      fontSize: 0.75.rem,
      fontWeight: .w600,
      letterSpacing: 0.04.em,
      textTransform: .upperCase,
    ),
    css('.cat-label').styles(
      margin: .only(top: 14.px, bottom: 8.px),
    ),
    css('.chips').styles(
      display: .flex,
      flexWrap: .wrap,
      gap: .all(6.px),
      margin: .only(bottom: 4.px),
    ),
    css('.chip').styles(
      padding: .symmetric(vertical: 5.px, horizontal: 12.px),
      radius: .circular(999.px),
      border: .all(
        style: BorderStyle.solid,
        color: SiteColors.border,
        width: 1.px,
      ),
      backgroundColor: Colors.white,
      color: SiteColors.text,
      fontSize: 0.88.rem,
      cursor: .pointer,
    ),
    css('.chip:hover').styles(
      backgroundColor: SiteColors.hover,
      border: .all(
        style: BorderStyle.solid,
        color: SiteColors.borderStrong,
        width: 1.px,
      ),
    ),
    css('.chip.selected').styles(
      backgroundColor: SiteColors.ink,
      color: Colors.white,
      fontWeight: .w500,
      border: .all(
        style: BorderStyle.solid,
        color: SiteColors.ink,
        width: 1.px,
      ),
    ),
    css('.doc').styles(
      margin: .only(top: 28.px, bottom: 8.px),
    ),
    css('.doc h2').styles(
      margin: .only(top: .zero, bottom: 4.px),
      color: SiteColors.ink,
      fontSize: 1.3.rem,
      fontWeight: .w600,
    ),
    css('.doc-desc').styles(
      maxWidth: 760.px,
      margin: .only(top: .zero, bottom: 12.px),
      color: SiteColors.text,
      fontSize: 0.98.rem,
    ),
    css('.layout-row').styles(
      display: .flex,
      alignItems: .center,
      flexWrap: .wrap,
      gap: .all(8.px),
      margin: .only(bottom: 10.px),
    ),
    css('.source').styles(
      padding: .all(14.px),
      radius: .circular(10.px),
      border: .all(
        style: BorderStyle.solid,
        color: SiteColors.border,
        width: 1.px,
      ),
      backgroundColor: SiteColors.surface,
      fontSize: 0.85.rem,
      overflow: .auto,
      maxHeight: 220.px,
    ),
    // Editable source box: full-width monospace textarea, edits both
    // previews live.
    css('.editor').styles(
      display: .block,
      width: 100.percent,
      boxSizing: .borderBox,
      fontFamily: .list([
        FontFamily('ui-monospace'),
        FontFamily('SFMono-Regular'),
        FontFamily('Menlo'),
        FontFamilies.monospace,
      ]),
      lineHeight: 1.5.em,
      color: SiteColors.ink,
      raw: {'resize': 'vertical'},
    ),
    css('.editor:focus').styles(
      border: .all(
        style: BorderStyle.solid,
        color: SiteColors.accent,
        width: 1.px,
      ),
      raw: {
        'outline': 'none',
        'box-shadow': '0 0 0 3px rgba(79, 70, 229, 0.15)',
      },
    ),
    // ---- Renderer panes ----
    css('.panes').styles(
      display: .grid,
      gridTemplate: GridTemplate(
        columns: GridTracks([
          GridTrack(.fr(1)),
          GridTrack(.fr(1)),
          GridTrack(.fr(1)),
        ]),
      ),
      gap: .all(16.px),
      margin: .only(top: 16.px),
    ),
    css.media(MediaQuery.screen(maxWidth: 1100.px), [
      css('.panes').styles(
        gridTemplate: GridTemplate(columns: GridTracks([GridTrack(.fr(1))])),
      ),
    ]),
    css('.pane').styles(
      radius: .circular(12.px),
      border: .all(
        style: BorderStyle.solid,
        color: SiteColors.border,
        width: 1.px,
      ),
      overflow: .hidden,
      backgroundColor: Colors.white,
    ),
    css('.pane-title').styles(
      padding: .symmetric(vertical: 10.px, horizontal: 14.px),
      border: .only(
        bottom: BorderSide(color: SiteColors.border, width: 1.px),
      ),
      backgroundColor: SiteColors.surface,
      color: SiteColors.ink,
      fontSize: 0.85.rem,
      fontWeight: .w600,
    ),
    css('.pane-body').styles(
      display: .flex,
      height: 480.px,
      padding: .all(8.px),
      alignItems: .center,
      justifyContent: .center,
      overflow: .auto,
      backgroundColor: Colors.white,
    ),
    css('.pane-body svg').styles(maxWidth: 100.percent, maxHeight: 100.percent),
    // FlutterEmbedView mounts the Flutter view inside a wrapper div. The
    // pane-body centres its child with flexbox, which collapses that
    // wrapper (and the flutter-view) to width 0 — so render as a plain
    // block and make the wrapper fill the pane.
    css(
      '.flutter-host',
    ).styles(display: .block, padding: .zero, overflow: .hidden),
    css('.flutter-host > div').styles(width: 100.percent, height: 100.percent),
    // The embedded Flutter pane promoted to a full-page overlay (the
    // viewer's popup button toggles this — see web/embed_bridge.js).
    css('.flutter-host.mermaid-fullscreen').styles(
      position: .fixed(top: .zero, left: .zero),
      width: 100.vw,
      height: 100.vh,
      backgroundColor: Colors.white,
      raw: {'z-index': '2000'},
    ),
    css('#mermaid-fs-close').styles(
      position: .fixed(top: 16.px, right: 16.px),
      padding: .symmetric(vertical: 8.px, horizontal: 14.px),
      radius: .circular(8.px),
      border: .all(
        style: BorderStyle.solid,
        color: SiteColors.border,
        width: 1.px,
      ),
      backgroundColor: Colors.white,
      color: SiteColors.ink,
      fontSize: 0.92.rem,
      fontWeight: .w600,
      cursor: .pointer,
      raw: {'z-index': '2001'},
    ),
    // ---- Footer ----
    css('.foot').styles(
      margin: .only(top: 64.px),
      padding: .symmetric(vertical: 24.px),
      border: .only(
        top: BorderSide(color: SiteColors.border, width: 1.px),
      ),
      color: SiteColors.muted,
      fontSize: 0.88.rem,
    ),
    css('.foot a').styles(color: SiteColors.text),
  ];
}
