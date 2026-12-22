## Unreleased

- Stop reading diagram configuration fields that have no scene effect.
  Architecture's `idealEdgeLengthMultiplier`, `edgeElasticity`, `numIter`,
  `seed`, and `randomize` remain unsupported until the deterministic grid is
  replaced by an fcose-compatible solver. Mermaid.js 12.4.1 does read those
  options, so its architecture layout can differ. Treemap's `borderWidth`,
  `valueFontSize`, and `labelFontSize`, plus C4's `wrapPadding`, are not read
  by Mermaid.js 12.4.1's active renderer either. Their config members remain
  deprecated for source compatibility; active scene output is unchanged.

## 0.8.1

- `LICENSE` holds only the MIT license text, so pub.dev detects it; the
  notices for mermaid.js, dart_dagre and the KaTeX fonts moved to `NOTICE`.

## 0.8.0

- Require `elk` 0.5.0 for the compound-edge routing fixes.

- **Breaking:** `flowchart.defaultRenderer` no longer selects the layout
  engine. mermaid 12 ignores it (mermaid-js/mermaid#8211); use `layout: elk`
  or `layout: dagre`. The `flowchart-elk` keyword still selects ELK.
- Flowchart (ELK): an edge between a subgraph and a node inside it (for
  example `two --> c2` with `c2` in `two`) enters the subgraph through its
  border and ends on the node, as in mermaid.js 12. Before, it was drawn
  under the node from the opposite border.
- Flowchart (ELK): every edge to or from a subgraph goes to ELK with the
  subgraph id, as mermaid-layout-elk passes it, instead of a member node
  that stood in for the subgraph. Edges such as `S1 --> S2` or `start --> I`
  no longer bend inside the subgraph, and members line up as in mermaid.js.
- State (ELK): `innerFirst` in upstream fixture 05 is centered under `1st`
  again, as in mermaid.js; edges from a composite leave its border side by
  side.
- The `mermaid` command line tool uses each diagram type's mermaid.js 12
  default theme and look when `--theme` is not given, as the library does.
  Before, it always used the `default` theme. `--theme` also accepts
  `redux-color`.

## 0.7.0

- Require `elk` 0.4.0. ELK layouts now match elkjs more often: each graph of
  a hierarchy has its own random tie-breaker (class `cls-ns` no longer
  mirrors a layer), state concurrency regions pack in rows, and a separate
  compound without a direction uses RIGHT. Some flowchart, state and class
  layouts change in both looks.
- ELK layouts use the root options mermaid.js passes to elkjs, with the
  spacings that ELK derives from `spacing.baseValue` (edge-edge 20,
  edge-node between layers 20, edge-label 4) and BK edge straightening.
  Edges between aligned nodes no longer jog. Flowchart edge labels sit where
  ELK places them, in their own layer, as in mermaid.js; before, they sat at
  the middle of the drawn path, often on a horizontal run. When two edges
  join the same two nodes, their labels move apart if they overlap.
- **Breaking:** follow the mermaid.js 12 defaults per diagram type.
  Flowchart, class, ER, requirement, sequence, state and venn diagrams use
  the `redux-color` theme and the `neo` look (white nodes, dark 2 px
  borders, drop shadows, the Recursive font, a 12-colour palette for
  subgraphs, classes, entities, participants and composite states).
  Flowchart, class, ER, requirement and state diagrams use ELK unless
  `layout` is set: orthogonal routes with rounded bends and line hops,
  ports spread along the box sides, and markers along the segment that
  enters the box. `layout: dagre` keeps the previous class, ER and
  requirement output unchanged. All other types keep the `default` theme
  and `classic` look.
- **Breaking:** `Mermaid.theme` is nullable. Null follows the per-type
  defaults; a theme applies to every diagram type, like
  `mermaid.initialize({theme})`.
- `Mermaid(appearance: MermaidAppearance.classic)` keeps the mermaid.js 11
  look and `Mermaid(layout: MermaidLayout.dagre)` the mermaid.js 11 layouts.
  A `theme`, `look` or `layout` in the diagram source still wins.
- `theme: redux-color` and `look: neo` can be selected in a diagram source.
- `SceneShape.shadow` paints drop shadows; `SceneTextStyle.lineHeight` sets
  the line height of label text.
- **Breaking:** state concurrency regions (`--`) are separate dashed
  boxes with their own start states, as in mermaid.js 11 and 12.
  `StateNode.regions` is removed; a divided composite's children are its
  region states (`StateNode.isRegion`).
- **Breaking:** `SeqParticipant.isActor` is now a getter of the new
  `SeqParticipant.type` (`SeqParticipantType`). Sequence participants read
  the `@{ "type": ... }` object and draw boundary, control, entity,
  database, collections and queue glyphs.
- Sequence fixes in both looks (mermaid.js 11 and 12 agree): autonumber
  counts every earlier message when it starts later, self-message labels
  sit above the loop, and single-side notes are at least the participant
  width.
- Class diagrams: lollipop relations (`A --() I`) draw `I` as an interface
  node, and `class C3 hot` names the class `C3hot`, as mermaid.js does.
- Venn diagrams use a port of the venn.js layout, so circles, labels and
  the title band match mermaid.js. Sets without unions no longer overlap.
- Flowchart: the neo look follows mermaid.js 12 for cluster insets and
  for words wider than the wrap width (kept whole). `fa:fa-car` in node
  labels draws the icon `fa:car` when an app registers an `fa` pack.
- `IconPack`, `IconDef` and `registerIconPack` are public.
  `IconPack.fromIconifyJson` reads an `@iconify-json/*` icon set. The
  README has an icons guide.
- **Breaking:** mindmap `::icon(fa fa-book)` now looks up `fa:book`, as
  flowchart `fa:fa-book` does (was `fa:fa-book`). `fas`, `far`, `fab` and
  `fa-solid`-style prefixes use the `fa` pack.
- Requirement diagrams follow `direction TB|BT|LR|RL` (ELK and dagre), as
  in mermaid.js; before, the line was ignored and the layout was always top
  to bottom. `RequirementDiagram.direction` holds the parsed value.
- Pie legends print values like mermaid.js (JS `String(number)`), so
  `100000000000000000000` no longer shows as `9223372036854775807`.
  Treemap values with the default `,` format follow d3-format: 12
  significant digits (`0.1 + 0.2` shows `0.3`) and exponent form for large
  values (`1e+20`).
- **Breaking:** `MermaidParseException` no longer has the `column` and
  `source` parameters and fields. No parser set them; `line` stays.
- **Breaking:** `package:mermaid_core/mermaid_core.dart` exports only the
  public API: `Mermaid`, the render scene types, `RenderSceneBounds`,
  `sceneBounds`, `geometryBounds`, `distanceToPath`, `renderSceneToSvg`,
  `TextMeasurer`, `ApproximateTextMeasurer`, `SceneTextStyle`,
  `MermaidTheme`, `MermaidLook`, `MermaidAppearance`, `MermaidLayout`, the
  flowchart paint overrides (`FlowNodePaintOverride`,
  `FlowLinkPaintOverride`, `applyFlowchartPaintOverrides`), `IconPack`,
  `IconDef`, `registerIconPack`, `MermaidParseException`, `Color`, `Point`,
  `Size` and `Rect`. These are no longer exported:
  - the per-diagram parsers, layouts, models and `*Config` classes of the
    16 diagram types that exported them (C4, class, ER, flowchart, gantt,
    journey, mindmap, packet, pie, quadrant, requirement, sankey, sequence,
    state, timeline, XY chart), for example `parseFlowchart`,
    `layoutFlowchart`, `FlowGraph` and `FlowchartConfig`. The other 12
    types never exported them. Render with `Mermaid.render`;
  - `DiagramType`, `detectDiagramType`, `stripMetadata` and
    `frontmatterTitle`;
  - the directive helpers `resolveTheme`, `canvasBackground`, `LookConfig`,
    `resolveLook`, `resolveDiagramConfig`, `resolveLayout`,
    `resolveElkConfig`, `resolveElkOrientFeedbackEdges`,
    `resolveElkStraightenEdges` and `resolveElkLineHops`;
  - the defaults helpers `reduxColorDiagramTypes`, `elkDiagramTypes`,
    `baseThemeFor`, `defaultLookFor` and `defaultLayoutFor`;
  - the theme helpers `neoNodeShadow`, `neoSmallShadow`, `paletteBorder`,
    `paletteBackground` and `themeTextStyle`;
  - `mathSceneGroupId`, `LabelText`, `LabelSpan` and `ElkLineHops` (now
    the internal `LineHops`).
- **Breaking:** render scene types use the `Scene` prefix: `Fill` →
  `SceneFill`, `Stroke` → `SceneStroke`, `TextAlignH` → `SceneTextAlign`
  and `TextStyleSpec` → `SceneTextStyle`. `TextMeasurer.measure` takes a
  `SceneTextStyle`.

## 0.6.0

Fixes found by comparing 57 real-world diagrams from public repositories with
mermaid.js 11.17.2:

- Flowcharts no longer throw "please add target Node" when an edge names a
  subgraph nested inside a subgraph with its own `direction`.
- Flowchart edges that end on a subgraph stop where their own route meets
  the subgraph border (upstream `cutPathAtIntersect`). Before, the end was
  intersected from the subgraph centre, so the curve bent sideways or hooked
  back into the border.
- Long flowchart edges into a subgraph member keep their straight run.
  Before, the bend added in front of the subgraph title replaced the whole
  run, and the edge became one long diagonal.
- Flowchart node labels written as blank brackets (`id[ ]`) stay blank
  instead of showing the id.
- A literal `\n` in a plain flowchart or block label is a line break, as in
  mermaid.js. Markdown strings keep it as text.
- `style <subgraphId> ...` and `class <subgraphId> <className>` restyle the
  subgraph box (fill, stroke, width, dash) and its title color.
- SVG output writes `fill-opacity="0"` / `stroke-opacity="0"` for fully
  transparent colors such as `#FFFFFF00`; before, they were drawn opaque.
- State diagrams: a state described at the root (`a: text`) or in another
  composite moves into the last composite state that mentions it, as in
  mermaid.js. Before, such states stayed outside the composite.
- **Breaking:** state diagram layout changes. A composite state that no
  transition crosses is laid out on its own and placed as one box, as
  mermaid.js does with dagre, so transitions between composites stack them
  instead of placing them side by side. Composite boxes grow to hold their
  transition labels and the transitions routed through them. `auto` layout
  uses ELK only when nested composites with crossing transitions remain.
- State diagrams: `direction` inside a composite applies to that composite
  only. Before, it changed the direction of the whole diagram.
- `themeVariables.background` no longer recolours the canvas; the canvas
  keeps the background of the named theme (or the app theme). mermaid.js
  uses the variable only for derived colours such as state fills.
- Architecture diagrams accept icon names with `:` and `-`
  (`azure:nat`, `logos:aws-s3`). Before, those `service` and `group` lines
  were dropped. Icons that no registered pack holds are drawn as mermaid's
  unknown icon (a blue box with "?").
- **Breaking:** mindmaps are laid out with a CoSE-style force layout using
  the cose-bilkent constants that mermaid.js uses, so wide mindmaps no longer
  overlap. Edges are straight, and their width follows mermaid.js's
  indentation-based `edge-depth` rule.
- The default theme's `git0`-`git7` colours match what mermaid.js renders
  (for example `#0000ec` for `main` and the mindmap root); they were the
  paler, once-darkened values.
- Mindmap node ids may contain spaces: `Key Risks (max 3)` is a rounded node
  labelled "max 3".
- Gantt: `dateFormat` accepts the one-digit and other dayjs tokens (`s`, `m`,
  `H`, `D`, `M`, `YY`, `SSS`, `X`, `x`, `A`), `axisFormat` accepts `%S`, `%L`,
  `%y`, `%B`, `%A`, `%I`, `%p`, `%j` and `%w`, `after` may name a task
  declared later, and the default axis ticks follow d3 `scaleTime().ticks()`
  (for example every 5 s for a 36 s chart).

## 0.5.0

- **Breaking:** the output of ELK layouts changes. Flowcharts with
  `layout: elk` use mermaid 12's `default` preset, spread edge ports along the
  node side, straighten short jogs at edge ends, round the bends and hop over
  crossings (#91, #92, #93). State diagrams with a nested composite state are
  laid out with ELK without `layout: elk`, so their default output changes
  too: ports are spread inside a 12 px margin and short jogs are straightened.
  `elk.preset: legacy`, `elk.straightenEdges: false` and `elk.lineHops: false`
  turn the new steps off, but the port placement of `elk` 0.3.0 and the
  rounded bends stay, so no config gives the 0.4.0 output. Dagre layouts do
  not change.
- Require `elk` 0.3.0. ELK layouts of graphs with wide layers no longer take
  seconds or minutes in crossing minimization (#100).
- Flowchart edges into a subgraph no longer kink above its border (#96).
- Labels break at `</br>` as in mermaid.js 12; timeline keeps it as text (#95).
- C4 labels break at `</br>`, `<br />` and `<BR>` too (#95).
- Ishikawa labels break at `</br>` and `<BR>` (#95).
- Read `elk` options from YAML frontmatter, not only from `%%{init}%%` directives.
- ELK flowcharts use mermaid 12's `default` preset (`elk.preset`: `default`,
  `legacy`, `modelOrder`, `depthFirst`) (#92).
- ELK state diagrams keep the `legacy` preset unless `elk.preset` is set.
- ELK layouts keep edges clear of node and subgraph corners, as mermaid 12 does (#92).
- ELK flowcharts: no small stair-step jog where one edge leaves a node and another arrives (#93).
- ELK: short jogs at edge ends are straightened, like mermaid 12 (`elk.straightenEdges`) (#93).
- ELK flowcharts round edge bends and hop over crossings, as in mermaid 12 (`elk.lineHops`).

## 0.4.0

- **Breaking:** model labels are `LabelText`, no longer `String`. A
  `LabelText` is plain text or lines of bold and italic spans
  (`LabelSpan`); `text` is the label without markup. Before, the string
  held `<b>`/`<i>` tags. Changed fields: `FlowNode.label`, `FlowEdge.label`,
  `FlowSubgraph.title`; `ClassNode.label`, `ClassRelation.label`, `cardFrom`
  and `cardTo`, `ClassNamespace.label`, `ClassNote.text`; `StateNode.label`,
  `StateTransition.label`, `StateNote.text`; `ErEntity.label`,
  `ErAttribute.comment`, `ErRelationship.label`; `MindmapNode.label`; and
  the values of `ReqNode.fields`. Read the text with `.text`; make a label
  with `LabelText('text')`. `ClassNamespace` has no const constructor now.
- A flowchart node label written as a Markdown string has its `**bold**`
  parts as spans in the model; `**` written with entity codes
  (`#42;#42;`) stays text.
- Decode entity codes in flowchart node labels, edge labels and subgraph
  titles, as mermaid.js does (#86): `#quot;`, `#lt;`, `#35;`, `#9829;` and
  the HTML forms `&lt;`, `&#35;`, `&#x23;`. A decoded `<` or `>` is text, so
  `#lt;b#gt;` shows `<b>`. An entity code in an unquoted edge label
  (`A -- say #quot;hi#quot; --> B`) no longer ends the statement at its `;`,
  which was a parse error.
- Decode the same entity codes in the other labels that mermaid.js shows as
  HTML: class labels, notes and relation labels; state descriptions, notes
  and transition labels; ER entity aliases, attribute comments and
  relationship labels; requirement names and field values; block and block
  edge labels; mindmap nodes; and kanban sections, cards and assigned
  labels.

## 0.3.2

- Keep flowchart nodes inside their subgraph box and sibling subgraph boxes
  apart when many edges cross between subgraphs (#82). A node used in
  several subgraphs now belongs to the first one that lists it, as in
  mermaid.js. Three defects in the vendored dagre are fixed: crossing counts
  were always 0, so edge-crossing reduction did not run; type-2 alignment
  conflicts were not found, so cluster borders drifted away from their
  members; and the initial node order used an unstable sort. Flowchart,
  class, state and requirement layouts can change; they now match
  dagre-d3-es, the dagre build mermaid.js uses.
- Render `<b>`/`<strong>` and `<i>`/`<em>` in flowchart node labels, edge
  labels and subgraph titles as bold and italic text, as mermaid.js does, and
  stop drawing other HTML tags as literal text (#79). Markdown-string labels
  with line breaks also keep their `**bold**` styling now.
- Render `<b>`/`<strong>` and `<i>`/`<em>` as bold and italic text, and
  stop drawing other HTML tags as literal text, in the labels that mermaid.js
  shows as HTML: state descriptions, notes, composite titles and transition
  labels; class labels, notes, relation labels, cardinalities and namespace
  titles (members and methods keep their tags as text, as in mermaid.js);
  ER entity aliases, attribute comments and relationship labels; requirement
  names and field values; block and block edge labels; mindmap nodes; and
  kanban sections, cards and assigned labels. `<br>` now breaks the line in
  ER, requirement and block labels and in multi-line state notes, and a
  quoted requirement name is shown without its quotes.
- Write each line of a styled label to SVG as one `<text>` with a `<tspan>`
  per bold or italic run, so browsers keep normal spaces between runs. The
  new optional `SceneText.run` (`SceneTextRun`) marks the runs of a line.
- Require `elk` 0.2.1.
- Paint state names and composite titles at normal weight, as mermaid.js
  renders them. They were measured at normal weight but painted bold, so the
  last letter wrapped outside the state box.

## 0.3.1

- Render faster: about 9x on a 500-node flowchart (28.4 ms to 3.1 ms, AOT)
  and 7x over the comparison-site samples, with byte-identical output. The
  dagre layout runs on an indexed graph with incremental network simplex;
  directives are parsed once per render; regexes are hoisted or replaced by
  scanners; SVG is written into a reused byte buffer.
- Fix a crash on a class diagram self relation (`C1 --> C1`).
- Fix a crash on flowchart edges to or from an empty subgraph, and draw empty
  subgraphs as mermaid.js does (a zero-height rect with the title below).

## 0.3.0

- Honor active per-diagram layout and style configuration through init directives
  and frontmatter, including nested flow collections. See the configuration
  support notes in `parity/` for backend and upstream limitations.
- Use the effective upstream ER cell padding default of 20 and allow overrides.
- Parse CSS named colors, HSL/HSLA, percentage RGB and alpha forms, with finite
  numeric validation and channel clamping.
- Honor Kanban ticket URLs and all radar margins. Keep Cynefin boundary
  randomness within 32-bit arithmetic on the Dart VM.

- Add registered Kanban task icons, task styles, and interaction directives.
- Apply requirement element styles and interaction directives.
- Correct right-to-left Git graph layout and adjacent class-note placement.
- Require ELK 0.2.0 for corrected compound routes, ports, labels, loops,
  spacing, and layout strategy handling.

## 0.2.1

- Version alignment with `mermaid_flutter` 0.2.1. No code changes.

## 0.2.0

**Behavior changes**

- Scene groups now carry a `SceneGroupRole`. `RenderScene.nodeBounds` and
  node hit-testing include only `SceneGroupRole.node` groups, so cluster,
  frame, namespace, boundary, section, and legend ids are no longer reported
  as nodes.
- `MermaidTheme` equality and `hashCode` now cover every palette field instead
  of the 16 base fields, so two themes that differ only in a palette no longer
  compare equal.
- Default `cScale*`, `cScaleInv*`, and `cScalePeer*` colors now match
  Mermaid.js 11, and `forestTheme` defines an XY chart plot palette.
- Multi-line subgraph titles (`subgraph S["a<br/>b"]`) now sit inside the
  cluster border instead of above it; the cluster reserves the full title band.
- Frontmatter `config:` YAML now strips trailing `# comments`, so
  `width: 800 # note` reads as the number 800 instead of silently falling back
  to the default. As in YAML, an unquoted value that starts with `#` is a
  comment, so quote color literals such as `linkColor: '#ff0000'`.
- Frontmatter config keys may contain hyphens and dots, and values accept
  flow-style maps such as `nodeColors: {Bio-conversion: '#f00'}`.
- `layoutSankey` takes a single `config: SankeyConfig` parameter instead of
  twelve named options. `Mermaid.render` is unaffected.
- `SankeyConfig.useMaxWidth` was removed; it was parsed but never read.
- `XyChart.horizontal`, `showDataLabel`, and `showDataLabelOutsideBar` are now
  getters over `XyChart.config`; the matching constructor parameters were
  removed.

**Changes**

- Add `resolveDiagramConfig` for reading per-diagram configuration from
  directives and frontmatter.
- Honor common layout configuration for sequence, flowchart, state, class,
  Gantt, pie, and gitGraph diagrams through directives and frontmatter.
- Add `SceneShape.copyWith` and `SceneText.copyWith`, and value equality on
  `SceneEdgeMetadata`.
- Compute `RenderScene.nodeBounds` once per scene and reuse the map, and make
  `MermaidTheme` equality short-circuit on identity with a cached hash code.
- Share edge geometry helpers (rect intersection, basis curves, path
  midpoints) and validated config readers across diagram layouts.
- Add scene-space node-bound lookup through `RenderScene.nodeBounds` and
  `RenderScene.boundsOfNode`.
- Add structured flowchart edge metadata and path-distance measurement for
  precise stroke and label interaction.
- Add paint-only flowchart node and link overrides that reuse an existing
  parsed and laid-out scene.
- Document and verify deterministic Dagre, ELK, and hand-drawn flowchart
  geometry, including geometry-preserving style changes.
- Wrap long flowchart labels at spaces, underscores, and hyphens before using
  hard character breaks.
- Place long flowchart edge labels at the midpoint of the routed path and
  adjust them away from node collisions.
- Honor Sankey frontmatter for dimensions, alignment, values, prefixes,
  suffixes, node colors, link colors, and label styles.
- Improve Sankey node ordering and link composition, and keep small node bars
  and gradient lanes visible at a consistent minimum thickness.
- Honor XY chart theme and layout configuration, including horizontal charts,
  data labels, plot spacing, axis typography, and stroke widths.
- Align quadrant dimensions, padding, quoted axis labels, trailing arrows, and
  rotated axes with the configured viewport.
- Improve nested state placement, fills, and routing, including states that
  are referenced before their composite declaration.
- Improve sequence participant sizing, note wrapping, activation alignment,
  side-note clearance, autonumber badges, frame layout, and nested `rect`
  paint order.
- Improve class, flowchart, C4, and requirement graph routing, edge-label
  clearance, relation markers, and dense-node ordering.
- Center titled flowchart subgraphs on their member rows, keep block arrowheads
  outside adjacent nodes, and align Git graph commit labels and tag notches
  with Mermaid.js.
- Correct ER entity spacing, Gantt paint order, Journey label contrast,
  Timeline section spans, Ishikawa label and arrow alignment, and Radar labels.
- Align Venn labels, treemap squarification, spanning block groups, C4
  deployment boundaries, and the default Mermaid color scale with Mermaid.js.
- Include all diagram palettes and specialized color roles in
  `MermaidTheme.copyWith`, equality, and hash-code calculations.
- Preserve hand-drawn edge markers and legacy Font Awesome labels, and add
  gradient strokes and multiply compositing to render scenes and SVG output.

**Fixes**

- Header-only diagrams (`flowchart TB`, `classDiagram`, `erDiagram`,
  `requirementDiagram`, `stateDiagram-v2`) render an empty scene instead of
  throwing from `render()`.
- A sequence block with no participants, a transition into an empty composite
  state, and a quadrant chart smaller than its title and axis bands render
  instead of throwing.
- Sankey values too large to scale (such as `1e308`) no longer throw; `NaN`
  and the infinities are reported as a `MermaidParseException` at parse time.
- `look: handDrawn` keeps gradient link colors and multiply blending instead
  of flattening them to a solid color.
- Long flowchart edge labels, flowchart titles, and isolated-direction
  subgraph titles carry explicit line breaks, so SVG output no longer
  overflows its label box.
- Block: a child's span is clamped to its group's column count so a wide span
  no longer paints over siblings, and round shapes are sized from the shorter
  side of their cell.
- C4: boundary descriptions are measured at the width they are drawn at, so a
  long description no longer paints over the elements inside the boundary;
  an empty boundary label reserves no space.
- Class: cross-namespace relations follow `direction`, relation labels use
  the theme's edge-label background, namespace separation repeats until no
  clusters overlap, and notes move with their class.
- Git: the LR commit-tag spear tip is drawn outside the tag body, matching
  upstream.
- Venn: the title band is sized from the measured title so it no longer
  overlaps the circles.
- ER: attribute bands grow with the minimum-height floor so they cover the
  whole entity.
- Requirement: the re-column pass is bounded by each rank's free space, so a
  relation source no longer drags its target past its neighbours.
- XY chart: negative, zero, or non-finite `config.xyChart` dimensions fall
  back to defaults; an all-equal value series maps to the middle of the range
  and a single category is centered, matching d3.
- Sankey: a node with a custom `nodeColors` entry no longer consumes a
  palette slot, and value-less labels are centered on their node.
- Sequence: a `create`d participant's top box is exposed as `actor_<id>`
  again, and message arrowheads stop on the target's activation bar.
- Radar: a body `title` line overrides the frontmatter title, matching every
  other diagram.
- Quadrant: a dangling axis label appends the long arrow with surrounding
  spaces, matching upstream's grammar.
- Journey section labels use the theme's title color; Ishikawa cause labels
  are centered on their box.

## 0.1.2

- Route flowchart edges into subgraphs with bends that more closely match
  Mermaid.js.
- Prevent command and read-model nodes from overlapping in Event Modeling
  diagrams.
- Align Kanban section titles, card insets, and bottom padding with Mermaid.js.
- Render C4 database cylinders without a white cutout in the top cap.

## 0.1.1

- Prevent late font fallback changes on Flutter web from wrapping flowchart
  labels outside their node boxes.

## 0.1.0

Initial release. Pure Dart port of mermaid.js.

- **28 diagram types**: flowchart, sequence, class, state, ER, pie, gantt,
  quadrant, journey, timeline, xychart, mindmap, requirement, C4, gitGraph,
  sankey, packet, block, radar, treemap, kanban, architecture, cynefin, venn,
  ishikawa, wardley, eventModeling, railroad.
- Diagram detection, hand-written parsers, layout (vendored dagre for
  graph diagrams; `elk` and `tidy-tree` alternate engines), and a
  backend-agnostic **render scene IR**.
- **SVG renderer** (`renderSceneToSvg`) and a **CLI** (`mermaid_dart`) that
  emits SVG, or PNG via an external rasterizer.
- Theme directives: `%%{init}%%` + frontmatter `config.theme`/`themeVariables`;
  named themes default/dark/forest/neutral.
- **Hand-drawn look** (`look: handDrawn`) — a faithful roughjs port.
- **Icons** on flowchart nodes via iconify-style packs (`@{ icon: }`).
- **Math** in labels (`$$...$$`): a TeX subset (super/subscripts, `\frac`,
  `\sqrt`, matrices, `cases`, braces, accents) laid out with scene primitives.
- Validated against 184 upstream demo fixtures.
