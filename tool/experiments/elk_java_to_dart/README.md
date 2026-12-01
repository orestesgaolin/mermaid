# Generating Dart crossing-minimization routines

The ELK package ships native Dart for barycenter calculation, unknown-value placement, the node model-order comparator and sorter, and the binary indexed tree. The generated code uses the existing typed nodes and layer state. Generation and JVM validation use Java and Python at development time.

## Reproduce

With Python 3, Maven, JDK 17+ and Dart 3.12+ on PATH, run the following command at the repository root.

```sh
python3 tool/experiments/elk_java_to_dart/reproduce.py
```

The script downloads pinned Eclipse ELK Layered Maven artifacts, prints the temporary output directory, and retains the native executables, generated sources and comparison results there. Run `dart test packages/elk` from the repository root to replay the intermediate barycenter states and layout regressions.

## What each comparison verifies

- **Ordering across releases.** On 2,052 intermediate inputs per release, the native comparator and insertion sort match the Java binaries for ELK 0.9.1 and 0.12.2. Four examples and 2,048 seeded cases exercise ties and unusual model properties. Across the two releases, 1,761 permutations change. The input corpus deliberately stresses ties. The shipping sorter also matches 670 JVM permutations for the supported model-order mode. The two-release harness includes group options. The shipping typed sorter specializes this code for the ungrouped model indices that the Dart public API exposes.
- **Barycenters.** The Java fixture captures node state after accumulation and after unknown-value placement, plus the next random value. This checks both floating-point calculations and the number of draws from the seeded generator. The Dart adapter rounds upstream float operations to binary32.
- **Crossing-count tree.** A JDK syntax-tree translator generates the Dart tree. For 1,605 add, remove and clear operations, the compiled Dart tree matches JVM size, emptiness and every valid prefix rank. The production adapter preserves the Dart graph's existing out-of-range add/remove handling.
- **Public layout path.** A native executable runs the checked-in Dart library on 12 layout fixtures with default and forced model ordering. The comparison covers root bounds, node and port rectangles, edge sections and edge labels. The references in `fixtures/` record the Dart layout before the generated routines were installed.
- **Full JVM layout with one Dart phase component.** The independent JVM layout comparison replaces the forced-order sort inside a 19-node, 27-edge graph with calls to the native Dart executable. It compares all node rectangles and routed edges to stock Java. The other phases run on the JVM in this comparison.

The source hashes in the generators identify the Java code each translation was written against. To update the upstream version, review changes to those Java methods and their dependencies, regenerate, then compare against the matching published JVM binary. The sweep driver, constraint resolver, port distributor, routing and other layout stages still use the existing Dart implementations.
