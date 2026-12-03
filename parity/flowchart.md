# flowchart — parity analysis

The Dart renderer defaults to native ELK. Eight flowcharts in the [Mermaid.js 12.4.1 reference test](../packages/mermaid_core/test/mermaid_elk_reference_test.dart) check layer and sibling order. Node sizes, fonts and edge styling can differ. Select `config.layout: dagre` to reproduce the upstream Dagre comparisons below.

## How mermaid.js implements it
- Entry/render: `flowchart/flowRenderer-v3-unified.ts:draw` builds `LayoutData` from `flowDb.getData()`, selects the registered layout algorithm (`getRegisteredLayoutAlgorithm(layout)`), and calls the unified `rendering-util/render.ts`. `nodeSpacing`/`rankSpacing` default 50; markers `['point','circle','cross']`; `diagramPadding` default 8 (`setupViewPortForSVG`).
- The upstream mermaid.js layout default is **dagre** (`rendering-util/layout-algorithms/dagre/index.js`). `layout: elk` for flowchart logs a warning and **falls back to dagre** (flowchart-elk moved to an external package in v11 — see flowRenderer-v3-unified.ts:36).
- Node sizing lives in `rendering-util/rendering-elements/shapes/*` via `labelHelper` (`util.ts`): `bbox` from the rendered label, `halfPadding = node.padding/2`. `node.padding` for a vertex is `config.flowchart?.padding || 8`, but the schema default `flowchart.padding` is **15**, so effective padding = 15 (`flowDb.ts:1049`). Subgraph padding = 8 (`flowDb.ts:1125`).
- Per-shape sizing (key ones):
  - `squareRect.ts` (`[text]`, and default bare node): `labelPaddingX = padding*2 = 30`, `labelPaddingY = padding = 15`; `drawRect.ts` → `totalWidth = bbox.w + 2*labelPaddingX = bbox.w + 60`, `totalHeight = bbox.h + 30`.
  - `roundedRect.ts` (`(text)`): rx=ry=`themeVariables.radius ?? 5`, `labelPaddingX/Y = padding = 15` → `bbox.w + 30`, `bbox.h + 30`.
  - `stadium.ts`: `h = bbox.h + padding`, `w = bbox.w + h/4 + padding`, radius `h/2`.
  - `question.ts` (diamond): `w=bbox.w+padding`, `h=bbox.h+padding`, `s=w+h`; intersect offset −0.5,−0.5.
  - `hexagon.ts`: `h=bbox.h+padding`, `m=h/4`, `w=bbox.w+2m+padding`.
  - `circle.ts`: `radius = bbox.w/2 + halfPadding`.
- Theme/styles: `flowchart/styles.ts` — node fill `mainBkg`, stroke `nodeBorder`, stroke-width `strokeWidth ?? 1`; edges `lineColor` width `strokeWidth ?? 2`; edge label bg `edgeLabelBackground` with **opacity 0.5** rect; cluster fill `clusterBkg`/border `clusterBorder`; title 18px `textColor` (`.flowchartTitleText`).
- Edges: default curve **basis** (`config.schema.yaml`), per-edge `interpolate` via `linkStyle … interpolate`. Markers defined in `markers.js`: point = path `M 0 0 L 10 5 L 0 10 z` (10×10, refX 5, markerUnits scale with strokeWidth); circle and cross variants; thick stroke for `==>`, dotted dash for `-.->`.
- Diagram title via `utils.insertTitle` (above content, 18px, anchored middle, `titleTopMargin` default 0).

## How mermaid_dart implements it
- `flow_layout.dart:layoutFlowchart` measures labels, sizes shapes, runs the vendored dagre, routes edges (curveBasis port), emits `RenderScene`. Constants: `_nodePadding=15`, `_diagramPadding=8`, `_clusterPadding=8`, `_nodeSpacing=50`, `_rankSpacing=50`, `_wrappingWidth=200` (all match upstream defaults).
- Shapes: `_Shape.forNode` (`flow_layout.dart:969`) ports the upstream shape math. Notably rect/plain use `lw + 2*p`/`lh + 2*p` (= +30/+30); rounded rx=5; stadium, cylinder, circle, doubleCircle, question/diamond, hexagon, lean/trapezoid, asymmetric, plus the full v11 `@{ shape: }` family (document, triangle, card, hourglass, fork/join, crossed-circle, etc.).
- Intersections ported from upstream `intersect/*` (`_intersectRect`, `_intersectEllipse`, `_intersectPolygon`, `_intersectLine`).
- Edges: `_resolveEdgeStyle` — normal width 2.0, thick 3.5, dotted dash `[3,3]`; curve dispatch `_edgeCurve` (basis default; linear/step/catmull-rom families). Markers `_marker`: point triangle (len 10, half-width 4, shorten 9), circle r5, cross. Edge label bg rect rx2 fill `edgeLabelBackground` (no opacity).
- Subgraph membership: `flow_parser.dart:_closeSubgraph` drops ids that an earlier-closed subgraph already lists, as upstream `FlowDB.addSubGraph` does with `makeUniq` (`flowDb.ts:742`). A node belongs to the first subgraph that closes with it listed: a nested subgraph closes before its parent, so the innermost one wins; among siblings the first one wins, also when a later subgraph uses the node in an edge (issue #82).
- Subgraphs/clusters: compound dagre nodes; per-subgraph `direction` handled by recursive isolated-cluster layout; edges targeting subgraph ids routed via a representative member and clipped to the cluster rect (`_dropInsideRect`). Self-loops routed manually (`_selfLoop`).
- Title via `layoutFlowchart` — bold 700 style at `theme.fontSize`, placed above content.
- Engines: `layout_engines.dart` — `tidy-tree` (Reingold–Tilford over BFS forest, no clusters) and `elk` (keeps dagre placement but routes edges orthogonally). Selected by `engine` arg.

## Discrepancies
1. `[open] (high) Square/plain rect X-padding is half of upstream`
   - Upstream `[text]` and bare-default nodes use `labelPaddingX = padding*2 = 30` → width `bbox.w + 60`. Our `rect`/`plain` use `lw + 2*15 = lw + 30`. Rectangles render ~30px narrower than mermaid.js; cascades into dagre spacing and overall size.
2. `[open] (high) layout: elk should fall back to dagre, not change routing`
   - Upstream v11 flowchart ignores elk (external package) and renders with dagre + curveBasis edges. Our `elk` engine reroutes every edge as orthogonal Manhattan paths and uses `linear` curve — a visibly different diagram from mermaid.js.
3. `[open] (medium) Edge-label background lacks 0.5 opacity`
   - `styles.ts` `.edgeLabel rect { opacity: 0.5 }`. Our `_edgeLabelGroup` fills the bg rect at full opacity, so labels over edges look heavier/more opaque than upstream.
4. `[open] (medium) Diagram title size/weight differs`
   - Upstream `.flowchartTitleText` is fixed 18px, normal weight, `textColor`. Our title uses `theme.fontSize` (≈16) with `fontWeight:700` and `theme.titleColor`. Title is smaller, bolder, and possibly a different color.
5. `[open] (medium) Cluster title is vertically inside the cluster body, not in a reserved title band`
   - Upstream reserves a title band and offsets node area; our isolated-cluster `titleBand` adds only `titleSize.height + 4`, and non-isolated clusters extend the rect upward by `titleSize.height` only — title-to-content gap and top padding can differ from upstream `rectWithTitle` spacing.
6. `[open] (low) Stadium/question/hexagon use padding (15) where upstream uses the same — OK, but circle uses full padding not halfPadding`
   - Upstream `circle.ts` radius = `bbox.w/2 + halfPadding` (halfPadding = 7.5). Our `_CircleShape` uses `max(lw,lh)/2 + p` (p=15) and also takes `max(w,h)` instead of just width. Circles are larger and sized off height too.
7. `[open] (low) doubleCircle outer radius uses full padding + uses max(w,h)`
   - Same root as #6 (`circle.ts` uses halfPadding and width-only); our doubleCircle inherits the larger sizing.
8. `[open] (low) Marker geometry approximate`
   - Upstream point marker is `M 0 0 L 10 5 L 0 10 z` scaled by stroke-width (markerUnits), with refX 5 / margin variants (refX 11.5). Our fixed triangle (half-width 4, shorten 9) is close but not stroke-width-scaled, so thick edges get a proportionally smaller head than upstream.
9. `[open] (low) tidy-tree engine has no upstream equivalent`
   - mermaid.js flowchart only ships dagre (and elk→dagre fallback). `tidy-tree` produces a layout mermaid.js never renders; harmless if unused, but cannot be "parity" against upstream.

## Proposed fixes
1. In `flow_layout.dart:_Shape.forNode`, give `rect`/`plain` width `lw + 4*p` (60) while keeping height `lh + 2*p`, matching `squareRect.ts` labelPaddingX*2.
2. In `flow_layout.dart:_layoutGraph`, treat `engine == 'elk'` as dagre (drop `orthogonalEdges`/`linear`); keep elk only as an explicit opt-in, defaulting flowchart to dagre to mirror the v11 fallback.
3. In `flow_layout.dart:_edgeLabelGroup`, set the bg rect `Fill` to `edgeLabelBackground` at 0.5 opacity (or fade the color) to match `styles.ts`.
4. In `flow_layout.dart:layoutFlowchart` title block, use fixed 18px, `fontWeight:400`, `theme.textColor` to match `.flowchartTitleText`.
5. In `flow_layout.dart` cluster emission, reserve a proper title band (height + label gap) consistent with upstream `rectWithTitle`, applying the same offset for both isolated and compound clusters.
6. In `_Shape.forNode` circle case, use `lw/2 + p/2` (halfPadding) and base radius on width only, per `circle.ts`.
7. In `_Shape.forNode` doubleCircle case, apply the same halfPadding/width-only sizing as fix 6 before adding the gap.
8. In `flow_layout.dart:_marker`, scale the point triangle by `style.width/2` (markerUnits-equivalent) and align lengths with the `M 0 0 L 10 5 L 0 10 z` path.
9. Document `tidy-tree` as a non-upstream extension; ensure flowchart never selects it implicitly (only via explicit config).

## Implementation log
1. Done — `_Shape.forNode` rect/plain now `lw + 4*p` width (= bbox.w + 60), height unchanged `lh + 2*p`, matching `squareRect.ts` (labelPaddingX = padding*2) + `drawRect.ts` (total = bbox + 2*labelPadding).
2. Done — `engine == 'elk'` is now a no-op alias for dagre (mirrors v11 fallback in flowRenderer-v3-unified.ts:36). Removed the orthogonal rerouting + `linear` curve branch; elk keeps dagre placement with default basis curves. `orthogonalRoute` in layout_engines.dart is left intact (still exported) but no longer called by flowchart.
3. Done — edge-label bg rect now multiplies the resolved `edgeLabelBackground` alpha by 0.5 (CSS `opacity: 0.5` semantics), so default 0xcce8e8e8 → ~0.4 effective alpha.
4. Done — diagram title now fixed 18px, fontWeight 400, `theme.textColor` (was theme.fontSize/700/titleColor), matching `.flowchartTitleText`.
5. Done — cluster title placed flush at `rect.top` (subGraphTitleMargin.top default 0) for both compound and isolated clusters; `titleBand` reduced from `titleSize.height + 4` to `titleSize.height`, matching upstream `clusters.js` label translate.
6. Done — circle radius now `lw/2 + p/2` (halfPadding, width-only) per `circle.ts`.
7. Done — doubleCircle inner radius now `lw/2 + p/2 + gap` (same halfPadding/width-only basis as #6).
8. Done — point marker corrected to upstream `userSpaceOnUse` geometry: 8px length (10-unit viewBox → 8px marker), half-height 4px, path shorten 8. NOTE: the original proposed fix ("scale by stroke-width") was inaccurate — upstream markers use `markerUnits: userSpaceOnUse` and do NOT scale with stroke width; the real gap was marker length (10 → 8). Cross/circle markers left unchanged (different viewBoxes, not in scope).
9. Done — documented `tidy-tree` as a Dart-only extension; confirmed it is only reachable via explicit `engine: 'tidy-tree'` (Dagre and ELK never select it). No behavior change needed.

10. Done (issue #82) — subgraph membership follows upstream `makeUniq` (first subgraph to close owns a node); before, the last subgraph that listed a node won, so a later sibling took nodes it only used in an edge. Three porting defects in the vendored dagre also broke compound layouts with many cross-cluster edges, so cluster boxes overlapped and members fell outside their box: `order/cross_count.dart` sorted all edge entries by south position (every layering counted 0 crossings, so the order sweeps never ran past the first and, for graphs without clusters, never ran at all); `position/bk.dart:_findType2Conflicts` reduced the layers with swapped arguments (no type-2 conflicts between inner segments, so long edges were aligned across cluster borders); `order/init_order.dart` sorted by rank with the unstable `List.sort` where dagre.js uses the stable `_.sortBy`. The indexed pipeline (`indexed_layout.dart`, `order_indexed.dart`, `bk_indexed.dart`) has the same fixes. Verified by feeding the dagre input of every dagre-based fixture (94 layouts: flowchart, class, state, ER, requirement, issue #82 sources) to dagre-d3-es 7.0.14 (the version mermaid 11.15 and 12.2 ship): before, 72 of the 91 then-collected layouts matched node positions within 0.01 px; after, 92 of 94 match.

11. Done (issue #96) — `_bendBeforeCluster` inserted its bend above the cluster even when the edge had already reached the cluster border, so the edge turned back up into an S-shape. The bend is now added only when it comes after the preceding point; otherwise the edge keeps dagre's points, as mermaid.js does.

## Remaining dagre differences
- `order/index.dart` and `indexed_layout.dart` return before the order sweeps when a graph without clusters has 0 crossings in its initial order (from dagrejs/dagre PR 335). dagre-d3-es 7.0.14 has no such early exit; it always runs the sweeps and keeps the first sweep's layering when nothing has fewer crossings. This is the only cause of the 2 remaining mismatches (fixtures `class/05`, `state/03`; node order within a rank). It does not apply to flowcharts with subgraphs. It was left in place because the state diagram graph differs from the mermaid.js one in other ways, and mermaid.js 12.2 renders `state/03` in the order the early exit produces.
- `position/bk.dart:_findSmallestWidthAlignment` starts its maximum at `double.minPositive` instead of `-Infinity`. The rightmost node of every alignment has x + width/2 >= 0, so this does not change the result.

## HTML markup in labels (issue #79)
- Upstream: with `htmlLabels` (the default), `rendering-elements/shapes/util.ts` passes the label through `sanitizeText(decodeEntities(label))` (`diagrams/common/common.ts`). At the default `securityLevel: strict` that is DOMPurify, which keeps ordinary HTML elements and removes script-like elements with their content. `rendering-util/createText.ts:addHtmlSpan` then sets the result as `innerHTML` of a `<div>` in a `foreignObject` (`white-space: nowrap`; a label wider than `wrappingWidth` switches to `white-space: break-spaces` at that width). So `<b>Endpoint</b>` shows as bold "Endpoint", and any other tag shows only its text with the browser default style.
- Ours: `text/html_tags.dart:normalizeHtmlTags` (through `normalizeHtmlMarkup`, called from `flow_parser.dart:_normalizeLabel`) runs only when the label has a `<`. It maps `<b>`/`<strong>` to `<b>` and `<i>`/`<em>` to `<i>`, removes every other tag and HTML comments, keeps their text, and removes `script`, `style`, `iframe`, `noscript`, `noembed`, `noframes`, `template`, `title` and `xmp` together with their content. A `<` that does not start a tag (`a < b`) stays text. `html_tags.dart:parseLabelMarkup` then turns the two canonical tags into the spans of a `LabelText` (`text/label_text.dart`), the type of the model label: plain text, or lines of bold and italic spans; `**bold**` of a Markdown string node label becomes a span in the same step. `text/markdown_label.dart:layoutStyledLabel` measures the spans as bold (700) and italic runs with the style they paint with, one line per `<br>`, wrapped greedily at whitespace at `wrappingWidth`. Node labels, edge labels and subgraph titles use it; semantic labels are `LabelText.text`, which has no markup.
- Deviations: other tags that change the look in a browser (`<u>`, `<s>`, `<code>`, `<sub>`, `<sup>`, `<small>`, `<mark>`, `<span style>`, `<a href>`, `<font>`) show only their text, unstyled and without links. A rich label wraps only at whitespace, and the label width is the widest line rather than the full `wrappingWidth` that upstream uses after it switches to `break-spaces`. Each run is a separate scene text placed at its measured advance; the Flutter painter paints them so. The SVG backend writes each line as one `<text xml:space="preserve">` with a `<tspan>` per run, anchored at the line's measured center (or start/end), so the browser places the runs with its own glyph widths and keeps the spaces between them. Icon (`@{ icon: }`) nodes paint the label without emphasis.

## `</br>` in labels (issue #95)
- Upstream: mermaid 12 `common.lineBreakRegex` matches `</br>`, and HTML labels break there.
- Ours: `text/html_tags.dart:htmlLineBreak` matches it too, for every HTML label and sequence text.

## Entity codes in labels (issue #86)
- Upstream: `utils.ts:encodeEntities` runs on the diagram text before the parser. It replaces each `#\w+;` with a placeholder (not on `style`/`classDef` lines, where `#` starts a color), so the `;` does not end a statement. `decodeEntities` turns the placeholder into `&name;` or, for digits, `&#123;` before `sanitizeText`, and the label becomes `innerHTML`. The browser reads the tags first and decodes the character references after, so `#quot;`, `#35;`, `&lt;` and `&#x23;` show as the character and `#lt;b#gt;` shows as the text `<b>`, not as bold.
- Ours: `html_tags.dart:parseLabelMarkup` (called at the end of `flow_parser.dart:_normalizeLabel`) calls `text/label_entities.dart:decodeLabelEntities` for the text between the tags, on node labels, edge labels and subgraph titles. One scan decodes `#name;` and `&name;` (the 252 HTML 4 names and `apos`), `#123;` and `&#123;` (decimal) and `&#x7b;` (hexadecimal), each once. The decoded text goes into the spans of the `LabelText` and is not read again, so a decoded `<b>` is text. For the same reason, `**` made from codes (`#42;#42;`) in a Markdown string is text. The statement splitter keeps a `;` that closes a known entity code in the statement; a decimal code directly after `:` (`fill:#123;`) is a color and still ends the statement.
- Deviations: a code with a name outside the table (`#foo;`, HTML 5 names such as `#check;`) stays as written; upstream shows `&foo;` for an unknown name. `&#35;` shows `#`; upstream shows `&#`, because `encodeEntities` also takes the `#35;` inside it. Numeric codes 128–159 are not mapped through Windows-1252. The labels that the other diagrams show as HTML labels (class, state, ER, requirement, block, mindmap, kanban) decode the same codes through `html_tags.dart:parseHtmlLabel`, but only the flowchart statement splitter knows that the `;` of a code does not end a statement. Block labels turn `&nbsp;` into a normal space where the label is trimmed, so a label of only `&nbsp;` is empty. Sequence, timeline and the other diagrams draw the codes as text.

## Layout engines
- **dagre (upstream default, primary mermaid.js parity target):** Upstream `rendering-util/layout-algorithms/dagre/index.js` runs graphlib dagre with `rankdir` from direction, `nodesep`/`ranksep` = 50, compound clusters for subgraphs, and edge points from dagre then clipped to shape intersect. Our vendored `dart_dagre` is driven the same way (`flow_layout.dart` step 3–5), with the same nodeSep/rankSep and intersect clipping, plus manual self-loops and representative-member routing for edges to subgraph ids (mirrors `adjustClustersAndEdges`). This is the closest-parity path; remaining gaps are the rect-padding (#1) and cluster-title-band (#5) sizing differences feeding dagre, not the algorithm itself. Edge curve = basis on both sides.
- **elk:** mermaid 12 ships ELK in core (`layout-algorithms/elk/render.ts`). Ours runs the Dart `elk` package via `elk_adapter.dart`, with options from `directives.dart:resolveElkConfig`. See "ELK presets" below.
- **tidy-tree:** No upstream counterpart for flowchart (mermaid.js ships only dagre for `graph`/`flowchart`). Our implementation (`layout_engines.dart:tidyTreeLayout`) is a Reingold–Tilford/Walker tidy tree over a BFS spanning forest, ignoring clusters (disabled when subgraphs exist) and routing straight edges. Cannot be assessed for parity; treat as a Dart-only extension (discrepancy #9). Sibling/level gaps reuse nodeSpacing/rankSpacing (50/50).

## ELK presets (issue #92)
- Upstream: `elk.preset` selects `default` (BALANCED alignment, DEPTH_FIRST cycle breaking), `legacy` (NONE, GREEDY), `modelOrder` or `depthFirst`. Explicit `elk.*` keys win. `spacing.portsSurrounding` is 12 on every side.
- Ours: `resolveElkConfig` uses the same table and resolution, and passes the 12px margin.
- Deviations: only the top and bottom `portsSurrounding` margins exist: the ends of the sides edges use. Not passed, as the engine lacks them: `unnecessaryBendpoints`, `mergeHierarchyEdges`, `selfLoopDistribution`, `wrapping.multiEdge.*`, and per-subgraph spacing and padding.
- Tests: `elk_preset_test.dart` compares node positions for every preset, in frontmatter and `%%{init}%%`, with mermaid.js 12.4.1 (`test/fixtures/mermaid_elk_presets.json`).

## ELK edge clean-up after layout (issue #93)
- Upstream: mermaid 12.3 `elk/render.ts:applyElkEdgeLayout` cleans up ELK routes after layout.
- Ours: `elk_adapter.dart:straightenEdgeTerminals` ports `elk.straightenEdges` (same limits and crossing/label checks; labels follow the moved run and are drawn there). `elk.orientFeedbackEdges` is ported.
- Ours: subgraph endpoints go to ELK as the subgraph id, as `mermaid-layout-elk` passes them; `elk` routes edges between a compound and its own members and spaces ports on a crossed compound like ELK's `CompoundGraphPreprocessor`.
- Not done as separate steps: node alignment at small nodes, subgraph title padding and stale endpoints, the 12.3 subgraph-edge fix (#8661), `sanitizeElkEdgePoints` and the marker segment checks. Side-by-side renders of the upstream cases for #8199, #8204, #8228 and #8661 show no visible difference from mermaid.js 12.4.1 after the changes above.
- Deviations: straightening runs before shape clipping (same result for rectangles); points a route only passes straight through are ignored.

## ELK line hops and rounded corners (issue #91)
- Upstream: every ELK edge is `curve: "rounded"` (radius 5); `elk.lineHops` (`true`/`"arc"`, `"gap"`, `false`) adds a radius-6 hop on the horizontal segment of each crossing (`lineJump.ts`).
- Ours: `line_jumps.dart` ports it with the same constants, run in `flow_layout.dart` after all ELK edges are routed.
- Deviations:
  - Arc hops are two cubics (`C` in SVG, not `A`).
  - Self-loops and invisible edges take no part.
  - Edges inside a subgraph with its own `direction` are not hopped against outer edges.
  - State diagrams with ELK get no hops. Their port placement and edge ends do change (see `parity/stateDiagram.md`).

## mermaid.js 12 default look (`redux-color` + `neo`)
- Upstream: mermaid.js 12.4.1 draws flowcharts with theme `redux-color` and look `neo` (spec `build/mermaid12_look_spec.md`, parts 3, 4 and 11). Nodes are white with a 2px `#28253D` border and a hard (+4, +4) 6% black shadow; per-shape neo paddings (`shapes/*.ts`, `node.look === 'neo'`) and `flowchart.minNodeWidth` 120 size them; `flowchart.wrappingWidth` is 120. Subgraphs take `borderColorArray`/`bkgColorArray` slot N (`flowDb.ts`, declaration order, parent first, mod 12) with a 1px border and the shadow. Edges are `#000000` 2px, dotted edges 2/2 dashes; the `-margin` markers sit 4px (point) before the node, and an inline dash array leaves 4px (point) or 12.5px (circle, cross) of the line out under the marker. Edge labels sit on an opaque `#CCCCCC` box the size of the text.
- Ours: `flow_layout.dart`, only when `theme.look == MermaidLook.neo`, for dagre and ELK: `_resolveNodeStyle` (stroke width, shadow), `_Shape.forNeoNode` (paddings, min width, rounded rx `theme.nodeRadius`, sine-wave `doc`), `_resolveClusterStyle` (palette slot from `clusterSlots`, `classDef`/`style` applied on top, no-palette border `nodeBorder`), `_neoMarker`/`_neoMarkerOffset`/`_neoMarkerGap` (the gap is cut from the drawn path, `_trimPolyline`, instead of a dash array), `_edgeLabelGroup` (no padding, no radius), `FlowchartConfig.nodeWrappingWidth`/`effectiveMinNodeWidth` (an explicit `wrappingWidth`/`minNodeWidth` wins). Labels wrap at browser break opportunities only (`_wrapLabelAtSpaces`, simplified UAX #14); a word wider than the limit stays whole, `snake_case` included, and the other lines fill up to its width (the label is a table that cannot be narrower than its widest word). ELK clusters use ELK's bounds (24px padding) without the classic 8px extra; the title goes to ELK 2px shorter than measured (`getMeasuredLabelData`), so the title band is 48px. Dagre clusters are drawn at dagre's compound bounds (35px at the sides, rankSep / 2 above and below), widened to title + 8 when the title is wider. Classic output is unchanged.
- Deviations:
  - The classic look still breaks a too-wide word after its underscores (`_wrapLabel`, ce3ece6) and hard-breaks a word with no break opportunity; mermaid.js 11 keeps both whole.
  - Font Awesome icons (`fa:fa-…`): mermaid.js draws `fa:fa-car` as the registered icon `fa:car` (`replaceIconSubstring`), else as `<i class="fa fa-car">`, which shows only when the page loads Font Awesome (mermaid-cli does). We draw node-label icons from the icon registry (`_IconLabel`, 1em high, inline with the text) and leave out the others; no Font Awesome pack ships with the package, and `registerIconPack` is not exported yet. Edge labels and cluster titles still leave every icon out.
  - Shapes without a neo constant in the table (bolt, hourglass, ellipse, …) keep their classic paddings but get the 120 minimum width. `div-rect` keeps its classic geometry.
