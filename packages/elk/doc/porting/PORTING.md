# ELK layered implementation status

Mermaid uses the native layered engine. Its reference is Java ELK 0.12.2. The package also provides 13 other algorithms, listed in the [package README](../../README.md).

## Pipeline

Implementation files are in `lib/src/layered/`.

| Stage | Implementation | Current behavior |
| --- | --- | --- |
| Graph/model and builder | `lgraph.dart`, `property.dart`, `elk_layered_engine.dart` | Public JSON graph, nested scopes, direction transforms, recursive layout and extraction |
| Cycle breaking | `cycle_stage.dart`, `generated/*cycle_breaker*.dart` | Nine strategies including node-order and strongly connected component variants, with reversed-edge restoration |
| Layering | `p2_network_simplex_layerer.dart`, `ordered_layerers.dart`, `longest_path_layerer.dart`, `width_layerers.dart` | Network simplex, model order, longest path, width-based and interactive layer assignment |
| Crossing minimization | `p3_layer_sweep_crossing_minimizer.dart` | Layer sweeps, seeded Java-compatible random generator, model order, explicit port ordering |
| Node placement | `p4_bk_node_placer.dart` | Brandes–Köpf, network simplex, linear segments, simple and interactive placers |
| Routing | `p5_orthogonal_routing.dart`, `p5_polyline_routing.dart`, `p5_spline_routing.dart` | Orthogonal, polyline, and spline routes including self-loops |
| Orchestration | `elk_layered_engine.dart` | All stages execute end-to-end for flat and nested graphs |

## Feature contracts and regression evidence

Paths below are relative to `packages/elk/` unless they name a phase file above.

| Feature | Contract | Tests / tracking |
| --- | --- | --- |
| Hierarchy | Recursive child graphs; edges split through every ancestor and reassembled at their original endpoints; positioned labels retained | `test/elk_hierarchy_test.dart`, #50 |
| Hierarchy modes | Root and per-compound INCLUDE_CHILDREN, SEPARATE_CHILDREN and INHERIT resolution; independent groups retain unrouted cross-boundary edge IDs with empty sections | `test/hierarchy_handling_test.dart`, #69 |
| Nested directions | Each child graph can override its parent's direction; descendant geometry, ports, labels, junctions and cross-boundary segments are converted bottom-up into the parent frame | `test/nested_direction_test.dart`, #62 |
| Output bounds | Root and compound extents come from the final ELK graph size and offset | `test/bounds_geometry_test.dart`, #68 |
| Ports | Four explicit sides, spaced N/S anchors, fixed-side preservation, fixed cross-boundary ports; configurable surrounding top/bottom spacing | `test/elk_ports_test.dart`, #51 |
| Labels | Edge center/head/tail roles, graph-level side selection and thickness clearance; node labels, outside port labels, direction-aware coordinates | [Label contract](../../LABELS.md), `test/elk_labels_test.dart`, #52 |
| Self-loops and sizing | Explicit side pairs, per-side loop spacing, content sizing constraints and BK edge straightening | `test/issue54_selfloop_routing_test.dart`, #54 |
| BK fixed alignment | Dart and ELK JSON options select single-pass or balanced BK compaction; NONE remains the default | `test/fixed_alignment_test.dart`, #66 |
| Advanced constraints and hyperedges | Weighted successor blocks and barycenter associates; shared-port branch expansion, critical segment splitting and junction output | `test/issue53_hyperedge_routing_test.dart`, #53 |
| Cycle strategy | JSON and Dart select the cycle breaker; interactive ordering uses supplied node centers in the selected direction | `test/cycle_breaking_strategies_test.dart`, `test/cycle_breaking_processors_test.dart`, #64 |
| Model order | Input order can constrain crossing minimization | `test/elk_spacing_modelorder_test.dart` |

Port coordinates locate the rectangle’s top-left corner relative to its node.
Declared anchors locate the connection point within that rectangle. With default
anchors, external edges meet the outward face and edges inside a compound meet
its inward face. Head and tail labels follow the original edge endpoints.
[Anchor tests](../../test/port_anchor_jvm_test.dart)

All graph element IDs must be globally unique. The typed Dart API can expand
multi-endpoint edges into one section per source-target branch and retain the
original edge ID. The layered JSON entry point rejects multi-endpoint input
as Java ELK does. Typed successor and associate lists refer to Dart nodes.
[Branch routing tests](../../test/issue53_hyperedge_routing_test.dart)

Leaf sizes remain fixed by default. `fixedSize: false` enables content sizing
in the Dart API. JSON `NODE_LABELS` and `PORTS` select content constraints;
`MINIMUM_SIZE` preserves the supplied dimensions while that content is fitted.
Measured large nodes use their full extents in compaction. This is distinct
from the specialized upstream optimization that splits a big node across
several layers, which is not exposed by this API.

## Validation and limits

Run `python3 tool/experiments/elk_java_to_dart/reproduce.py` from the repository root to regenerate the sources and compare the native layout with Java. The complete comparison covers 550 official models under the model-order and orthogonal-router configurations. It checks bounds, port and node rectangles, node/port/edge labels, routed sections and junctions. Separate stage comparisons use upstream inputs and assertions and compare the state of the seeded random generator where relevant.

The [provider comparison](../../../../tool/experiments/elk_java_to_dart/provider_parity/README.md)
reads the option registry from Java and checks geometry and input acceptance.
Checked-in JVM fixtures exercise spline routing, alternative layer assignments,
and compound graphs with mixed providers. The tests in
`test/elk_vs_elkjs_test.dart` retain the older elkjs 0.9.3 structural checks.

Flowchart consumers intentionally apply their own edge clipping, markers,
labels and restyling after layout; raw ELK coordinates do not replace that
renderer behavior.

## Historical work

[Archived stage notes](PORTING_HISTORY.md) retain prior checkpoints, reversions
and old evidence counts. They are history, not the current support matrix.
