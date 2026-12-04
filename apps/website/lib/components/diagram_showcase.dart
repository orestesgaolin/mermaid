/// Diagrams at the top of the landing page, rendered by `mermaid_core` when
/// the page is pre-rendered. The page gets static SVG, so they show at once,
/// before the Flutter preview loads.
library;

import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';
import 'package:mermaid_core/mermaid_core.dart';

import '../constants/theme.dart';
import '../samples.dart';

/// The sample ids shown, in order.
const showcaseSampleIds = ['flowchart', 'sequence', 'class'];

/// SVG markup for each showcase sample, keyed by sample id.
Map<String, String> renderShowcaseSvgs() {
  const mermaid = Mermaid(measurer: ApproximateTextMeasurer());
  return {
    for (final id in showcaseSampleIds)
      id: renderSceneToSvg(
        mermaid.render(samples.singleWhere((sample) => sample.id == id).source),
      ),
  };
}

class DiagramShowcase extends StatelessComponent {
  const DiagramShowcase({super.key});

  @override
  Component build(BuildContext context) {
    final svgs = renderShowcaseSvgs();
    return div(classes: 'showcase-wrap', [
      div(classes: 'showcase', [
        for (final id in showcaseSampleIds)
          figure(classes: 'showcase-card', [
            div(classes: 'showcase-svg', [RawText(svgs[id]!)]),
            figcaption([
              .text(samples.singleWhere((sample) => sample.id == id).name),
            ]),
          ]),
      ]),
      p(classes: 'showcase-note', [
        .text('Rendered to SVG by mermaid_core when this page was built.'),
      ]),
    ]);
  }

  @css
  static List<StyleRule> get styles => [
    css('.showcase').styles(
      display: .grid,
      gridTemplate: GridTemplate(
        columns: GridTracks([
          GridTrack(.fr(1)),
          GridTrack(.fr(1)),
          GridTrack(.fr(1)),
        ]),
      ),
      gap: .all(16.px),
    ),
    css('.showcase-wrap').styles(margin: .only(bottom: 32.px)),
    css('.showcase-note').styles(
      margin: .only(top: 10.px, bottom: .zero),
      color: SiteColors.muted,
      fontSize: 0.85.rem,
    ),
    css.media(MediaQuery.screen(maxWidth: 900.px), [
      css('.showcase').styles(
        gridTemplate: GridTemplate(columns: GridTracks([GridTrack(.fr(1))])),
      ),
    ]),
    css('.showcase-card').styles(
      display: .flex,
      flexDirection: .column,
      margin: .zero,
      radius: .circular(12.px),
      border: .all(
        style: BorderStyle.solid,
        color: SiteColors.border,
        width: 1.px,
      ),
      overflow: .hidden,
      backgroundColor: Colors.white,
    ),
    css('.showcase-svg').styles(
      display: .flex,
      height: 300.px,
      padding: .all(16.px),
      alignItems: .center,
      justifyContent: .center,
    ),
    css('.showcase-svg svg').styles(
      maxWidth: 100.percent,
      maxHeight: 100.percent,
      width: .auto,
      height: .auto,
    ),
    css('.showcase-card figcaption').styles(
      padding: .symmetric(vertical: 10.px, horizontal: 14.px),
      border: .only(
        top: BorderSide(color: SiteColors.border, width: 1.px),
      ),
      backgroundColor: SiteColors.surface,
      color: SiteColors.ink,
      fontSize: 0.85.rem,
      fontWeight: .w600,
    ),
  ];
}
