# elk

`elk` is a pure Dart implementation of layered graph layout. It provides an
elkjs-style graph model and supports compound graphs, ports, configurable
spacing, model-order constraints, and orthogonal edge routing.

The five layout stages use Dart code generated from Eclipse Layout Kernel
0.12.2, with Dart adapters for the public graph model. Applications run the
layout synchronously in Dart. Java, Maven and Python are development tools.
The public JSON tests compare complete layouts with the Java release.
The typed Dart API also exposes Mermaid-specific defaults and extensions.

## Performance

### Dart and upstream Java on the same 550 models

The Dart port took **915 ms** of layout time for all 550 official Ptolemy
models. Java ELK 0.12.2 took **659 ms** on the same Apple M5 Pro. These are
medians for a complete pass over the corpus.

![Median milliseconds to lay out the official Ptolemy models on Apple M5 Pro. Flat models took 465 ms in Dart and 337 ms in Java. Nested models took 452 ms in Dart and 307 ms in Java.](doc/benchmarks/elk-corpus.png)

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

[Corpus samples](../../tool/bench/results/elk-corpus-m5-pro.ndjson) · [Reproduce the corpus benchmark](../../tool/bench/README.md#upstream-elk-corpus)

### Generated and previous Dart backends on Galaxy S23

With Mermaid’s default ordering, generated ELK was faster on six of seven
graphs. The 100-node graph with extra forward links fell from **47.3 to
28.2 ms**. The wider 100-node graph rose from **58.1 to 64.0 ms**. Forcing
model order changed the trade-off. Four graphs became faster, while the
forward-link graph rose from **30.3 to 69.2 ms**.

![Median layout time in milliseconds for seven Galaxy S23 workloads, each with default and forced node ordering. The generated engine was faster on six default-order cases and four forced-order cases.](doc/benchmarks/elk-phone.png)

**Method.** One arm64 release APK contained the previous Dart backend
(`fd086a9`) and the generated backend (`89ff33f`). A Galaxy S23 (SM-S911B,
Android 16, Flutter 3.47.4, Dart 3.13.3) timed only the synchronous layout
call. Both backends received the same measured nodes, labels, and explicit
Mermaid preset. Each case used two fresh processes, four warm-up pairs and
12 timed pairs per process. Engine order alternated. The second process
reversed the starting engine, and the second pass reversed the workload order.
Each value is the median of 24 measurements. Reported thermal status stayed at
zero. Both engines produced repeatable results. Only the chain produced
identical geometry across backends in both ordering modes.

[Phone samples](../../tool/experiments/elk_java_to_dart/performance/galaxy-s23.json) · [Workloads and reproduction](../../tool/experiments/elk_java_to_dart/performance/README.md)

### Mermaid source to SVG on Apple M5 Pro

With the default ELK engine, the small decision, grouped flowchart, and state
diagram each rendered in about 0.1 ms. Shape and edge count matter at larger
sizes. A 500-node tree took 10.7 ms with ELK and 3.6 ms with Dagre. The
500-node mesh with 200 additional labelled edges took 109.5 ms and 33.8 ms.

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

[Desktop samples](../../tool/bench/results/elk-mermaid-m5-pro.ndjson) · [Reproduce the desktop benchmark](../../tool/bench/README.md#native-mermaid-layout-comparison)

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

MIT.
