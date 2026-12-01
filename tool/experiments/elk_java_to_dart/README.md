# Generating Dart layout stages from ELK

The ELK package ships native Dart for network-simplex layer assignment, ordering constraints, first-layer randomization, barycenter calculation, unknown-value placement, the node model-order comparator and sorter, the binary indexed tree, and the loops that count edge crossings between and within layers. A compile-time experiment adds generated port ranks and barycenter-based port ordering. The generated code uses the existing typed nodes and layer state. Generation and JVM validation use Java and Python at development time.

## Reproduce

With Python 3, Maven, JDK 17+ and Dart 3.12+ on PATH, run the following command at the repository root.

```sh
python3 tool/experiments/elk_java_to_dart/reproduce.py
```

The script downloads pinned Eclipse ELK Layered Maven artifacts, prints the temporary output directory, and retains the native executables, generated sources and comparison results there. Run `dart test packages/elk` from the repository root to replay the intermediate barycenter states and layout regressions.

## Upstream-authored tests

The CI job **Upstream ELK tests and regeneration** runs the reproduction command on pull requests and pushes to main. The package validation job runs the checked-in Dart tests. Both use the same shipping Dart sources. Set `ELK_UPSTREAM_DIR` and `ELK_MODELS_DIR` to reuse clean local checkouts of the revisions below.

- **ForsterConstraintResolverTest.** Two original assertions check successor order and layout units on the two upstream issue 528 diagrams. A separate replay checks each node order and barycenter returned by native Dart against the Java resolver during the 550 official Ptolemy layouts. Java supplies the intermediate graphs, including the north/south port dummies used to keep layout units together.
- **NetworkSimplexTest.** The original Java test builds 25 graphs of 4,000 nodes with weighted edges and minimum spans. The harness compares every Dart rank with Java, then runs the upstream edge assertions on the Dart results.
- **BasicLayerAssignmentTest.** The harness applies the three upstream assertions to the Dart results on 448 seeded graphs and on 12,690 stage inputs captured from 550 official models. Exact comparisons also cover 64 seeded inputs with self-loops. They check layer membership, order within each layer, and port and edge state. The public Dart layout uses this generated stage by default.
- **CrossingsCounterTest and InLayerEdgeTwoNodeCrossingCounterTest.** The 34 active upstream cases run on Java and again with the two counting routines running in native Dart. Java prepares the port ordering and executes the original assertions. A deliberate one-count error fails all 34 tests.
- **BinaryIndexedTreeTest.** All three upstream Java test methods are translated into Dart test operations and expectations. Regeneration checks the Java source hash and compares the resulting Dart file with the checked-in test. Package tests execute all seven expectations against the generated Dart tree. The upstream JUnit classes also run against the published Java release as a control.
- **BarycenterHeuristicTest.** The unchanged seven JUnit tests run on stock Java, then again with first-layer randomization, barycenter calculation and unknown-value placement delegated to a native Dart executable. The adapter sends the actual intermediate layer, ports, associations and ranks, forwards the upstream mock random draws, and returns Dart state to the Java fixture. All seven tests call Dart, including both orderings in the randomized first-layer test. The remaining graph processing and assertions run on the JVM.
- **AbstractBarycenterPortDistributorTest.** The active upstream tests exercise port order on intermediate graphs, including north/south dummy nodes. A native Dart bridge returns the new order to the original JUnit assertions. Public Dart graphs can also have direct north/south endpoints, for which the importer uses a compatibility path.
- **ModelOrderBarycenterHeuristicTest.** The harness extracts the upstream configuration and post-sweep assertion, reads the 550 official Ptolemy models, and delegates forced-layer sorting to the shipping Dart sorter. After each layer sweep, the original assertion checks that real nodes have strictly increasing model indices. Java handles model loading and the surrounding layout. This checks intermediate ordering; it makes no claim about coordinates from a full Dart layout of those models.

[ELK 0.12.2 test sources](https://github.com/eclipse-elk/elk/tree/cd287dc28adc79628ebaaee93d4e47b9e54f4622/test/org.eclipse.elk.alg.layered.test/src/org/eclipse/elk/alg/layered/p3order) · [Pinned Ptolemy models](https://github.com/eclipse-elk/elk-models/tree/ac5af2ba511c0037e4f347e8bd91f013950951c7/realworld/ptolemy)

## What each comparison verifies

- **Ordering across releases.** On 2,052 intermediate inputs per release, the native comparator and insertion sort match the Java binaries for ELK 0.9.1 and 0.12.2. Four examples and 2,048 seeded cases exercise ties and unusual model properties. Across the two releases, 1,761 permutations change. The input corpus deliberately stresses ties. The shipping sorter also matches 670 JVM permutations for the supported model-order mode. The two-release harness includes group options. The shipping typed sorter specializes this code for the ungrouped model indices that the Dart public API exposes.
- **Barycenters.** The Java fixture captures node state after accumulation and after unknown-value placement, plus the next random value. This checks both floating-point calculations and the number of draws from the seeded generator. The Dart adapter rounds upstream float operations to binary32.
- **Crossing counts.** On 258 small or deliberately dense graphs, the generated Dart routines matched all 774 counts from the published Java implementation. This includes parallel edges, multiple ports on one node, and signed integer overflow. Both Java and Dart counted two crossings on a four-port graph that the previous Dart implementation counted as zero. Java supplies the port positions for these comparisons.
- **Port ranks.** The node-relative and layer-total rank strategies are compared with Java on 400 arrays containing 14,016 rank values.
- **Crossing-count tree.** A JDK syntax-tree translator generates the Dart tree. For 1,605 add, remove and clear operations, the compiled Dart tree matches JVM size, emptiness and every valid prefix rank. The production adapter preserves the Dart graph's existing out-of-range add/remove handling.
- **Public layout path.** A native executable runs the checked-in Dart library on 12 layout fixtures with default and forced model ordering. The comparison covers root bounds, node and port rectangles, edge sections and edge labels. The default build must match all 24 original geometry records. A second build enables the port distributor with `-Delk.experimental.portDistribution=true` and checks each result, including seven reviewed geometry changes.
- **Full JVM layout with one Dart phase component.** The independent JVM layout comparison replaces the forced-order sort inside a 19-node, 27-edge graph with calls to the native Dart executable. It compares all node rectangles and routed edges to stock Java. The other phases run on the JVM in this comparison.

The source hashes in the generators identify the Java code each translation was written against. To update the upstream version, review changes to those Java methods and their dependencies, regenerate, then compare against the matching published JVM binary. The sweep driver, routing and other layout stages still use the existing Dart implementations.

## Cycle-breaking stage

The public layered engine runs the generated first stage by default. Compile with `-Delk.experimental.cycleBreaking=false` to reproduce the previous implementation. It covers all five cycle-breaking strategies exposed by the Dart API. The phase chooses which edges to temporarily reverse before assigning layers. Java has additional strategies outside this API.

The reproduction script compares complete observable phase output for 128 seeded inputs per strategy, including node IDs and order, edge endpoints and reversal flags, port lists and adjacency order, label placements, bend points, and the next random draw. It applies the original acyclicity assertion from `BasicCycleBreakerTest` to 160 native outputs with valid phase inputs. Skipping the stage fails the assertion.

The script also runs stock Java on the 550 pinned Ptolemy models with each strategy, captures the actual intermediate graph and RNG state at stage entry, and replays that input in native Dart. It compares 2,538 phase outputs per strategy, including connected components. Java test tooling reads the seed without consuming a draw. Some models contain NaN port positions, which the bridge preserves. The Java importer and subsequent layout stages have separate responsibilities. Dart still differs in graph preparation, including nested model ordering and interactive external ports.

## Port distribution experiment

In a paired Galaxy S23 release benchmark against commit `4eaa576`, the candidate took 22–41% longer on three default-order workloads (64–100 nodes). Five local package expectations failed with the candidate enabled. Java 0.12.2 confirmed two differences on these graphs: the candidate reverses a successor pair and separates two associated nodes. The other failures concern a Dart-only input, exact floating-point equality for routes, and an expected increase in straight edges that Java itself does not produce. The default build retains its previous port distribution and ranking.

On the 550 official Ptolemy models, both complete Dart builds finished every layout. The candidate changed geometry on 147 models. Neither build reproduced stock Java root bounds on any model at an absolute tolerance of 1e-6. This comparison exercises every Dart phase, including option handling and routing.
