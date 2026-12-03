# elk

`elk` is a **partial** Dart port of the
[Eclipse Layout Kernel](https://eclipse.dev/elk/) (ELK) 0.12.2. It provides an
elkjs-style graph model and supports compound graphs, ports, configurable
spacing, model-order constraints, and orthogonal, polyline, and spline routes.

Use `const Elk().layout(graph)` to select the provider with
`ElkLayoutOptions(algorithm: 'radial')` or the JSON option `elk.algorithm`.
Short names and full `org.eclipse.elk.*` IDs are accepted.
The default is `layered`. The existing `ElkLayered` entry point always runs
the layered provider.

| Provider | Inputs and behavior |
| --- | --- |
| layered | Compound directed graphs, ports, labels, partitions, layer assignment, crossing minimization, and orthogonal, polyline, or spline routing |
| mrtree | Directed graphs with node or port endpoints. Mr. Tree extracts a spanning tree per component, restores the other edges and packs the components. Self-loops have no routed section. |
| radial | A connected, directed rooted tree with node endpoints. Crowded rings expand to provide node spacing. |
| vertiflex | A directed rooted tree with optional per-node vertical constraints and straight or bent edges |
| topdownpacking | Packs a grid of equally sized cells. With top-down layout enabled, the parent assigns space before laying out its children. |
| force, stress | Flat graphs with binary edges between nodes or declared ports |
| fixed | Existing node positions and edge sections |
| box, rectpacking | Rectangle packing with model sizes |
| random | Random positions and bends, repeatable with a nonzero random seed |
| disco | Repositions connected components of a positioned graph |
| sporeOverlap, sporeCompaction | Removes overlaps or reduces gaps between positioned nodes |

Compound nodes can select a separate provider for their contents. An interior
without an explicit provider uses layered. Edges between separate provider
scopes must attach to the compound node or its port. The demo gallery shows the same input in
Dart and a reference engine. VertiFlex and Topdown Packing use the JVM
reference because elkjs does not bundle them. The layered corpus covers 550 official models. The
[provider comparison](../../tool/experiments/elk_java_to_dart/provider_parity/README.md)
checks native layouts against the Java provider and option registry.

For provider-specific settings, pass ELK option names in `rawOptions`,
for example `ElkLayoutOptions(algorithm: 'random', rawOptions: {'randomSeed': 7})`.
The JSON importer reads the same keys from `layoutOptions`.

The five layered layout stages use Dart code generated from Eclipse Layout Kernel
0.12.2, with Dart adapters for the public graph model. Applications run the
layout synchronously in Dart. Java, Maven and Python are development tools.
The public JSON tests compare complete layouts with the Java release.
The typed Dart API also exposes Mermaid-specific defaults and extensions. For
example, it can expand a layered edge with several sources or targets into
branches. The ELK JSON entry point follows the stock layered provider and
rejects that input.

## Use

```dart
import 'package:elk/elk.dart';

void main() {
  final result = const ElkLayered().layout(
    ElkGraph(
      layoutOptions: const ElkLayoutOptions(direction: ElkDirection.down),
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
```

Node coordinates are relative to their parent. Use `result.nodesById` for a
flat map with absolute coordinates.

## Options

`ElkLayoutOptions` controls direction, spacing, node placement, fixed
alignment, hierarchy handling, model-order handling, edge merging, and cycle breaking. For
example:

```dart
const options = ElkLayoutOptions(
  direction: ElkDirection.right,
  spacingBaseValue: 24,
  forceNodeModelOrder: true,
);
```

A spacing that is not set derives from `spacingBaseValue`, as in ELK: the ELK
default of that spacing times `spacingBaseValue / 20`. The `resolved*` getters,
such as `resolvedEdgeEdge`, return the values that the layout uses.

Edges can refer to a node ID or to an `ElkPort` ID. A node with children is
laid out as a compound node. Existing elkjs graph JSON can be loaded with
`ElkGraph.fromJson`.

Both greedy-switch options accept `OFF`, `ONE_SIDED`, and `TWO_SIDED`.
For separate graphs, use `elk.layered.crossingMinimization.greedySwitch.type`.
It defaults to `TWO_SIDED` and runs on graphs with fewer than 40 nodes.
`greedySwitch.activationThreshold` under the same prefix changes this limit.
A threshold of zero enables the pass at every graph size.

For `INCLUDE_CHILDREN`, set
`elk.layered.crossingMinimization.greedySwitchHierarchical.type` on the root.
Its default is `OFF`. Enabling it includes eligible child graphs in the root
sweep. One-sided switching counts crossings toward the fixed neighboring
layer. Two-sided switching counts crossings toward both neighbors.

## Hierarchy modes

Set `hierarchyHandling` on root or compound `ElkLayoutOptions`. JSON accepts
`org.eclipse.elk.hierarchyHandling`, `elk.hierarchyHandling`, and
`hierarchyHandling`.

| Mode | Behavior |
| --- | --- |
| `includeChildren` / `INCLUDE_CHILDREN` | Routes edges across included compound boundaries. |
| `separateChildren` / `SEPARATE_CHILDREN` | Lays out groups independently. Edges internal to each group, including links from its own boundary ports to its children, remain routed; edges crossing a separated boundary remain in the result with empty `sections`. |
| `inherit` / `INHERIT` | Uses the enclosing mode; at the root, resolves to `SEPARATE_CHILDREN`. |

The typed `ElkGraph` constructor defaults to `includeChildren` and allows
included child graphs to override the flow direction. JSON uses ELK’s
`SEPARATE_CHILDREN` default. With `INCLUDE_CHILDREN`, JSON uses one flow
direction across the included hierarchy. Independently laid-out child graphs
can override their direction. A separated boundary retains cross-boundary
edge IDs with empty sections.

## Performance

### Dart and upstream Java on the same 550 models

The Dart port took **912 ms** of layout time for all 550 official Ptolemy
models. Java ELK 0.12.2 took **721 ms** on the same Apple M5 Pro. These are
medians for a complete pass over the corpus.

![Median milliseconds to lay out the official Ptolemy models on Apple M5 Pro. Flat models took 462 ms in Dart and 367 ms in Java. Nested models took 450 ms in Dart and 365 ms in Java.](doc/benchmarks/elk-corpus.png)

**Method.** Both backends received the same 294 flat and 256 nested graphs from
the upstream orthogonal-router test configuration. Each layout started with a
freshly imported graph. The timer covered the public layout call and stopped
before checking its output. Every measured layout reproduced the reference
width and height within 0.000001. The separate correctness suite checks the
full geometry. On macOS arm64, native Dart 3.13.3 AOT and OpenJDK 25.0.4
ran in four sequential processes in Dart, Java, Java, Dart order. Each process
warmed up on two complete corpus passes, then timed five. Each chart row is
the median of ten pass totals per backend. JSON import, file access, and
process startup are outside the timer.

[Corpus samples](https://github.com/orestesgaolin/mermaid/blob/main/tool/bench/results/elk-corpus-m5-pro.ndjson) · [Reproduce the corpus benchmark](https://github.com/orestesgaolin/mermaid/blob/main/tool/bench/README.md#upstream-elk-corpus)

### Mermaid source to SVG on Apple M5 Pro

With the default ELK engine, the small decision, grouped flowchart, and state
diagram each rendered in about 0.1 ms. Shape and edge count matter at larger
sizes. A 500-node tree took 10.3 ms with ELK and 3.8 ms with Dagre. The
500-node mesh with 200 additional labelled edges took 148.6 ms and 36.1 ms.

![Median time in milliseconds to render eight Mermaid diagrams to SVG with Dagre and ELK on an Apple M5 Pro.](doc/benchmarks/mermaid-render.png)

**Method.** One native AOT executable on macOS 26.6.2 (arm64, Dart 3.13.3)
rendered identical Mermaid source with an explicit engine selection. Timing
started before parsing and ended when the SVG string was ready. Both engines
used the same approximate text measurer. Each of four fresh processes ran six
warm-up pairs and 24 timed pairs per diagram. The first engine alternated, and
two processes visited the diagrams in reverse order. The chart shows the median
of 96 observations per engine and diagram. Each engine produced repeatable SVG.
Browser painting, Flutter rasterization, and application startup are outside
this measurement.

[Desktop samples](https://github.com/orestesgaolin/mermaid/blob/main/tool/bench/results/elk-mermaid-m5-pro.ndjson) · [Reproduce the desktop benchmark](https://github.com/orestesgaolin/mermaid/blob/main/tool/bench/README.md#native-mermaid-layout-comparison)

When the package switched to generated Dart, layout became faster on six of
seven Galaxy S23 workloads with the ordering preset used in that benchmark.
[Migration benchmark and phone results](https://github.com/orestesgaolin/mermaid/blob/main/tool/experiments/elk_java_to_dart/performance/README.md)

## Validation

In a source checkout, the comparison tool under `packages/elk/tool/validation` runs the same graph set through
this package and elkjs and writes side-by-side SVG output:

```console
$ cd tool/validation
$ npm install
$ node run_elkjs.mjs
$ cd ../..
$ dart run tool/validation/compare.dart
```

The comparison checks layer assignment, node overlap, ordering, and graph
bounds. Differences in within-layer ordering and exact coordinates are
expected.

The hierarchy tests also read retained elkjs 0.9.3 inputs and outputs from
`test/fixtures/hierarchy_handling_elkjs.json`. After an intentional reference
update, regenerate them from the package root with
`node tool/validation/generate_hierarchy_reference.mjs`. Ordinary tests never
regenerate reference data.

## License

MIT. Files translated from the Eclipse Layout Kernel keep their upstream
license (EPL-2.0 OR GPL-3.0-or-later), stated in each file's header. See `LICENSE`.
