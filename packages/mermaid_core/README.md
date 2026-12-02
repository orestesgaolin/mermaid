# mermaid_core

`mermaid_core` parses Mermaid source, lays it out, and produces a
backend-independent render scene. It includes an SVG renderer and a
command-line tool and has no Flutter dependency.

See the [live comparison demo](https://roszkowski.dev/mermaid/) for
side-by-side output from this implementation and mermaid.js.

The package currently supports 28 diagram types, Mermaid theme directives,
`look: handDrawn`, icons, and math in labels. Flowcharts and state diagrams
use native Dart ELK by default. Set `config.layout: dagre` in frontmatter to
select Dagre. Flowcharts also accept `tidy-tree`. Mindmaps keep their radial
layout by default. Compatibility notes and known differences from mermaid.js are kept in
the repository's [`parity`](../../parity) directory.

## Library use

```dart
import 'package:mermaid_core/mermaid_core.dart';

void main() {
  const mermaid = Mermaid(measurer: ApproximateTextMeasurer());
  final scene = mermaid.render('''
graph TD
  A[Start] --> B{Works?}
  B -->|yes| C[Ship it]
  B -->|no| A
''');

  print(renderSceneToSvg(scene));
}
```

`Mermaid.render` returns a `RenderScene` containing shapes and text in absolute
coordinates. `renderSceneToSvg` serializes that scene to SVG.

`ApproximateTextMeasurer` uses bundled metrics suitable for SVG output and
tests. Flutter applications should use the `TextPainter`-based measurer from
`mermaid_flutter` when their layout must match Flutter font rendering.

## Defaults and how to change them

Diagrams follow the defaults of mermaid.js 12:

| Diagram types | Theme | Look | Layout |
|---|---|---|---|
| flowchart, state | `redux-color` | `neo` | ELK |
| class, ER, requirement | `redux-color` | `neo` | dagre (mermaid.js 12 uses ELK; not yet supported here) |
| sequence, venn | `redux-color` | `neo` | own |
| all other types | `default` | `classic` | own |

`redux-color` draws white nodes with dark borders, drop shadows, the
Recursive font, and a 12-colour palette for subgraphs, classes, entities,
participants and composite states. `neo` is the matching shape style.

To keep the mermaid.js 11 output, set the app-wide defaults:

```dart
const mermaid = Mermaid(
  measurer: ApproximateTextMeasurer(),
  appearance: MermaidAppearance.classic, // theme `default`, look `classic`
  layout: MermaidLayout.dagre, // dagre instead of ELK
);
```

A `theme`, `look` or `layout` set in the diagram source (frontmatter or
`%%{init}%%`) still wins over these settings, as in mermaid.js:

```
---
config:
  theme: default
  look: classic
  layout: dagre
---
flowchart TD
  A --> B
```

Passing a `theme` to `Mermaid` applies it to every diagram type, like
`mermaid.initialize({theme})`. Leave it null to get the per-type defaults.

## Flowchart geometry determinism

Repeated rendering of the same flowchart layout identity produces identical
scene size, node bounds, path commands, and text bounds. This contract applies
to Dagre and ELK layouts and to the hand-drawn look when its seed is fixed.

The layout identity includes the parsed topology and declaration order, node
and edge labels, text measurer and font metrics, selected engine and its
options, direction and spacing configuration, and theme values that affect
text measurement or shape size. Edge interpolation is also geometry input. A
change outside that identity, such as a fill or stroke color applied to
existing nodes and links, does not change geometry. Class or style statements
are not automatically paint-only: they can reference new node ids, and theme
font changes affect measurement.

The guarantee is about resolved geometry, not byte-identical `RenderScene`,
SVG, or PNG output. Paint data, serialization details, raster backends, and
platform font availability can differ while geometry remains unchanged.

For live flowchart highlighting, apply resolved paint updates to an existing
scene without parsing or laying it out again:

```dart
final highlighted = applyFlowchartPaintOverrides(
  scene,
  nodes: const {
    'current_step': FlowNodePaintOverride(
      fill: Color(0xffffcc00),
      stroke: Color(0xffcc3300),
      textColor: Color(0xff112233),
    ),
  },
  links: const {
    3: FlowLinkPaintOverride(stroke: Color(0xff0066ff), strokeWidth: 4),
  },
);
```

Node ids and link indices that are not present in the scene are ignored. Text,
topology, spacing, interpolation, and font-metric changes still require a full
render.

## Icons

Register an iconify-style pack to draw `prefix:name` icons, as with
mermaid.js `registerIconPacks`. Flowchart node labels also read the legacy
Font Awesome form `fa:fa-car`, which looks up the icon `fa:car`. The
package does not ship Font Awesome glyphs; without a registered `fa` pack
these icons are left out.

```dart
registerIconPack(const IconPack(prefix: 'fa', icons: {
  'car': IconDef('<path d="..."/>', width: 512, height: 512),
}));
```

## CSS colors

Diagram styles, theme variables, and color configuration accept CSS named
colors, `#rgb`, `#rgba`, `#rrggbb`, `#rrggbbaa`, numeric or percentage
`rgb()`/`rgba()`, and `hsl()`/`hsla()`. Eight-digit hex uses CSS channel order,
so the final pair is alpha.

An invalid color in Mermaid source or configuration is ignored and the
applicable theme or diagram default remains in use. Rendering does not emit a
color diagnostic. Applications that accept user-entered colors can report the
problem before rendering by checking `Color.tryParse`:

```dart
final color = Color.tryParse(input);
if (color == null) {
  // Tell the user that input is not a supported CSS color.
}
```

## Command-line tool

Activate the package globally:

```console
$ dart pub global activate mermaid_core
$ mermaid_dart diagram.mmd -o diagram.svg
$ cat diagram.mmd | mermaid_dart --theme dark
```

The output format is inferred from the file extension. PNG output requires
`rsvg-convert`, `resvg`, or ImageMagick on `PATH`.

## License

MIT. This package contains code derived from mermaid.js (MIT) and a vendored
derivative of dart_dagre (Apache-2.0). See `LICENSE` and the license under
`lib/src/vendor/dagre`.
