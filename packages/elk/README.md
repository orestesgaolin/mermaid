# elk

`elk` is a pure Dart implementation of layered graph layout. It provides an
elkjs-style graph model and supports compound graphs, ports, configurable
spacing, model-order constraints, and orthogonal edge routing.

The five layout stages use Dart code generated from Eclipse Layout Kernel
0.12.2, with Dart adapters for the public graph model. Applications run the
layout synchronously in Dart. Java, Maven and Python are development tools.
The public JSON tests compare complete layouts with the Java release.
The typed Dart API also exposes Mermaid-specific defaults and extensions.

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
