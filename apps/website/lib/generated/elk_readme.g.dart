// GENERATED — do not edit. Source: packages/elk/README.md
// Regenerate: dart run tool/gen_readme_html.dart
library;

/// The elk README rendered to HTML (minus its top-level title).
const elkReadmeHtml = r'''
<p><code>elk</code> provides all 14 built-in layout algorithms from the Eclipse Layout
Kernel 0.12.2 registry as a <strong>partial Dart port</strong>. Applications run layout
synchronously in Dart. The gallery shows each algorithm alongside its reference
on the same graph. <a href="https://roszkowski.dev/mermaid/elk/">ELK gallery</a></p>
<p>Use <code>const Elk().layout(graph)</code> to select an algorithm. Set
<code>ElkLayoutOptions(algorithm: 'radial')</code> in Dart or <code>elk.algorithm</code> in graph
JSON. Short names and full <code>org.eclipse.elk.*</code> IDs are accepted.
The default is <code>layered</code>. The <code>ElkLayered</code> entry point always selects layered.</p>
<table>
<thead>
<tr>
<th>Provider</th>
<th>Inputs and behavior</th>
</tr>
</thead>
<tbody>
<tr>
<td>layered</td>
<td>Compound directed graphs, ports, labels, partitions, layer assignment, crossing minimization, and orthogonal, polyline, or spline routing</td>
</tr>
<tr>
<td>mrtree</td>
<td>Directed graphs with node or port endpoints. Mr. Tree extracts a spanning tree per component, restores the other edges and packs the components. Self-loops have no routed section.</td>
</tr>
<tr>
<td>radial</td>
<td>A connected, directed rooted tree with node endpoints. Crowded rings expand to provide node spacing.</td>
</tr>
<tr>
<td>vertiflex</td>
<td>A directed rooted tree with optional per-node vertical constraints and straight or bent edges</td>
</tr>
<tr>
<td>topdownpacking</td>
<td>Packs a grid of equally sized cells. With top-down layout enabled, the parent assigns space before laying out its children.</td>
</tr>
<tr>
<td>force, stress</td>
<td>Flat graphs with binary edges between nodes or declared ports</td>
</tr>
<tr>
<td>fixed</td>
<td>Existing node positions and edge sections</td>
</tr>
<tr>
<td>box, rectpacking</td>
<td>Rectangle packing with model sizes</td>
</tr>
<tr>
<td>random</td>
<td>Random positions and bends, repeatable with a nonzero random seed</td>
</tr>
<tr>
<td>disco</td>
<td>Repositions connected components of a positioned graph</td>
</tr>
<tr>
<td>sporeOverlap, sporeCompaction</td>
<td>Removes overlaps or reduces gaps between positioned nodes</td>
</tr>
</tbody>
</table>
<p>A compound node can select a provider for its children. The default for an
interior with no provider setting is <code>layered</code>. Each provider decides how to
handle edges between its contents and an outside node. The JVM reference tests
cover routed edges, edges with empty sections, and inputs that a provider rejects.</p>
<p>For provider-specific settings, pass ELK option names in <code>rawOptions</code>,
for example <code>ElkLayoutOptions(algorithm: 'random', rawOptions: {'randomSeed': 7})</code>.
The JSON importer reads the same keys from <code>layoutOptions</code>.</p>
<p>The five layered layout stages use Dart code generated from Eclipse Layout Kernel
0.12.2, with Dart adapters for the public graph model. Applications run the
layout synchronously in Dart. Java, Maven and Python are development tools.
The public JSON tests compare complete layouts with the Java release.
The typed Dart API also exposes Mermaid-specific defaults and extensions. For
example, it can expand a layered edge with several sources or targets into
branches. The ELK JSON entry point follows the stock layered provider and
rejects that input.</p>
<h2 id="use">Use</h2>
<pre><code class="language-dart">import 'package:elk/elk.dart';

void main() {
  final result = const Elk().layout(
    ElkGraph(
      layoutOptions: const ElkLayoutOptions(algorithm: 'radial'),
      children: [
        ElkNode(id: 'a', width: 80, height: 40),
        ElkNode(id: 'b', width: 80, height: 40),
        ElkNode(id: 'c', width: 80, height: 40),
      ],
      edges: [
        ElkEdge(id: 'e1', sources: ['a'], targets: ['b']),
        ElkEdge(id: 'e2', sources: ['a'], targets: ['c']),
      ],
    ),
  );

  for (final node in result.children) {
    print('${node.id}: ${node.x}, ${node.y}');
  }
}
</code></pre>
<p>Node coordinates are relative to their parent. Use <code>result.nodesById</code> for a
flat map with absolute coordinates.</p>
<h2 id="options">Options</h2>
<p><code>ElkLayoutOptions</code> controls direction, spacing, node placement, fixed
alignment, hierarchy handling, model-order handling, edge merging, and cycle breaking. For
example:</p>
<pre><code class="language-dart">const options = ElkLayoutOptions(
  direction: ElkDirection.right,
  spacingBaseValue: 24,
  forceNodeModelOrder: true,
);
</code></pre>
<p>A spacing that is not set derives from <code>spacingBaseValue</code>, as in ELK: the ELK
default of that spacing times <code>spacingBaseValue / 20</code>. The <code>resolved*</code> getters,
such as <code>resolvedEdgeEdge</code>, return the values that the layout uses.</p>
<p>Edges can refer to a node ID or to an <code>ElkPort</code> ID. A node with children is
laid out as a compound node. Existing elkjs graph JSON can be loaded with
<code>ElkGraph.fromJson</code>.</p>
<p>Both greedy-switch options accept <code>OFF</code>, <code>ONE_SIDED</code>, and <code>TWO_SIDED</code>.
For separate graphs, use <code>elk.layered.crossingMinimization.greedySwitch.type</code>.
It defaults to <code>TWO_SIDED</code> and runs on graphs with fewer than 40 nodes.
<code>greedySwitch.activationThreshold</code> under the same prefix changes this limit.
A threshold of zero enables the pass at every graph size.</p>
<p>For <code>INCLUDE_CHILDREN</code>, set
<code>elk.layered.crossingMinimization.greedySwitchHierarchical.type</code> on the root.
Its default is <code>OFF</code>. Enabling it includes eligible child graphs in the root
sweep. One-sided switching counts crossings toward the fixed neighboring
layer. Two-sided switching counts crossings toward both neighbors.</p>
<h2 id="layered-hierarchy-modes">Layered hierarchy modes</h2>
<p>Set <code>hierarchyHandling</code> on root or compound <code>ElkLayoutOptions</code>. JSON accepts
<code>org.eclipse.elk.hierarchyHandling</code>, <code>elk.hierarchyHandling</code>, and
<code>hierarchyHandling</code>.</p>
<table>
<thead>
<tr>
<th>Mode</th>
<th>Behavior</th>
</tr>
</thead>
<tbody>
<tr>
<td><code>includeChildren</code> / <code>INCLUDE_CHILDREN</code></td>
<td>Routes edges across included compound boundaries.</td>
</tr>
<tr>
<td><code>separateChildren</code> / <code>SEPARATE_CHILDREN</code></td>
<td>Lays out groups independently. Edges internal to each group, including links from its own boundary ports to its children, remain routed; edges crossing a separated boundary remain in the result with empty <code>sections</code>.</td>
</tr>
<tr>
<td><code>inherit</code> / <code>INHERIT</code></td>
<td>Uses the enclosing mode; at the root, resolves to <code>SEPARATE_CHILDREN</code>.</td>
</tr>
</tbody>
</table>
<p>The typed <code>ElkGraph</code> constructor defaults to <code>includeChildren</code> and allows
included child graphs to override the flow direction. JSON uses ELK’s
<code>SEPARATE_CHILDREN</code> default. With <code>INCLUDE_CHILDREN</code>, JSON uses one flow
direction across the included hierarchy. Independently laid-out child graphs
can override their direction. A separated boundary retains cross-boundary
edge IDs with empty sections.</p>
<h2 id="performance">Performance</h2>
<h3 id="performance-after-adding-all-14-providers">Performance after adding all 14 providers</h3>
<p>On an Apple M5 Pro, native Dart at <code>1c7e342</code> took 931 ms for the 550-model
layered corpus, 6.2% longer than the 877 ms at <code>3894e77</code> on main. Across the
13 other gallery providers, 200 layouts per provider took 149 ms in total,
down from 374 ms before cleanup at <code>54f8ff3</code>. Each timed layout produced
the expected Java bounds.</p>
<p>In the end-to-end Mermaid benchmark, all eight examples produced identical
SVG bytes on both revisions with each renderer. With ELK, the 500-node tree
went from 10.88 to 8.66 ms and the 500-node mesh from 140.47 to 139.21 ms.
These desktop AOT measurements exclude startup. The corpus and renderer
benchmarks each used two fresh processes per revision in interleaved order.</p>
<p><a href="https://github.com/orestesgaolin/mermaid/blob/main/tool/bench/results/elk-provider-review-m5-pro.json">Per-process benchmark samples</a></p>
<h3 id="dart-and-upstream-java-on-the-same-550-models">Dart and upstream Java on the same 550 models</h3>
<p>In the layered benchmark recorded in commit <code>5f47ca2</code>, Dart took <strong>912 ms</strong> of layout time for all 550 official Ptolemy
models. Java ELK 0.12.2 took <strong>721 ms</strong> on the same Apple M5 Pro. These are
medians for a complete pass over the corpus.</p>
<p><img src="images/elk-benchmarks/elk-corpus.png" alt="Median milliseconds to lay out the official Ptolemy models on Apple M5 Pro. Flat models took 462 ms in Dart and 367 ms in Java. Nested models took 450 ms in Dart and 365 ms in Java." /></p>
<p><strong>Method.</strong> Both backends received the same 294 flat and 256 nested graphs from
the upstream orthogonal-router test configuration. Each layout started with a
freshly imported graph. The timer covered the public layout call and stopped
before checking its output. Every measured layout reproduced the reference
width and height within 0.000001. The separate correctness suite checks the
full geometry. On macOS arm64, native Dart 3.13.3 AOT and OpenJDK 25.0.4
ran in four sequential processes in Dart, Java, Java, Dart order. Each process
warmed up on two complete corpus passes, then timed five. Each chart row is
the median of ten pass totals per backend. JSON import, file access, and
process startup are outside the timer.</p>
<p><a href="https://github.com/orestesgaolin/mermaid/blob/main/tool/bench/results/elk-corpus-m5-pro.ndjson">Corpus samples</a> · <a href="https://github.com/orestesgaolin/mermaid/blob/main/tool/bench/README.md#upstream-elk-corpus">Reproduce the corpus benchmark</a></p>
<h3 id="mermaid-source-to-svg-on-apple-m5-pro">Mermaid source to SVG on Apple M5 Pro</h3>
<p>In the renderer benchmark recorded in <code>5f47ca2</code>, the small decision, grouped flowchart, and state
diagram each rendered in about 0.1 ms. Shape and edge count matter at larger
sizes. A 500-node tree took 10.3 ms with ELK and 3.8 ms with Dagre. The
500-node mesh with 200 additional labelled edges took 148.6 ms and 36.1 ms.</p>
<p><img src="images/elk-benchmarks/mermaid-render.png" alt="Median time in milliseconds to render eight Mermaid diagrams to SVG with Dagre and ELK on an Apple M5 Pro." /></p>
<p><strong>Method.</strong> One native AOT executable on macOS 26.6.2 (arm64, Dart 3.13.3)
rendered identical Mermaid source with an explicit engine selection. Timing
started before parsing and ended when the SVG string was ready. Both engines
used the same approximate text measurer. Each of four fresh processes ran six
warm-up pairs and 24 timed pairs per diagram. The first engine alternated, and
two processes visited the diagrams in reverse order. The chart shows the median
of 96 observations per engine and diagram. Each engine produced repeatable SVG.
Browser painting, Flutter rasterization, and application startup are outside
this measurement.</p>
<p><a href="https://github.com/orestesgaolin/mermaid/blob/main/tool/bench/results/elk-mermaid-m5-pro.ndjson">Desktop samples</a> · <a href="https://github.com/orestesgaolin/mermaid/blob/main/tool/bench/README.md#native-mermaid-layout-comparison">Reproduce the desktop benchmark</a></p>
<p>When the package switched to generated Dart, layout became faster on six of
seven Galaxy S23 workloads with the ordering preset used in that benchmark.
<a href="https://github.com/orestesgaolin/mermaid/blob/main/tool/experiments/elk_java_to_dart/performance/README.md">Migration benchmark and phone results</a></p>
<h2 id="validation">Validation</h2>
<p>From the repository root, run <code>dart test packages/elk</code> to check the native
providers against saved references. To compare fresh layouts with the Java
0.12.2 release, use the <a href="https://github.com/orestesgaolin/mermaid/blob/main/tool/experiments/elk_java_to_dart/provider_parity/README.md">provider comparison runner</a>.
It compares public geometry and whether each engine accepts the input. Its
section metadata check compares section IDs and endpoint shape references.
Two DisCo properties expose Java debugger objects and are outside the comparison.</p>
<p>The separate <a href="https://github.com/orestesgaolin/mermaid/blob/main/tool/experiments/elk_java_to_dart/README.md">layered tests</a>
compare 550 official Ptolemy models with Java under model-order and
orthogonal-routing configurations. A legacy structural comparison checks
layer assignment, overlap, ordering and bounds against elkjs 0.9.3 and writes
side-by-side SVGs. Run it from the <code>packages/elk</code> directory.</p>
<pre><code class="language-sh">(cd tool/validation &amp;&amp; npm ci &amp;&amp; node run_elkjs.mjs)
dart run tool/validation/compare.dart
</code></pre>
<p>The hierarchy tests also read retained elkjs 0.9.3 inputs and outputs from
<code>test/fixtures/hierarchy_handling_elkjs.json</code>. After an intentional reference
update, regenerate them from the package root with
<code>node tool/validation/generate_hierarchy_reference.mjs</code>. Ordinary tests never
regenerate reference data.</p>
<h2 id="license">License</h2>
<p>MIT. Files translated from the Eclipse Layout Kernel keep their upstream
license (EPL-2.0 OR GPL-3.0-or-later), stated in each file's header. See <code>LICENSE</code>.</p>
''';
