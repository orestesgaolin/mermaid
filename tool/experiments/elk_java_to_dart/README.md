# Generating a Dart slice of ELK Layered

Run `python3 reproduce.py` from this directory with Python 3, JDK 17 or newer, Maven and the Dart SDK on PATH. The first run downloads Maven artifacts. The script prints the temporary output directory and retains the generated Dart, native executables, Java and Dart results, and isolated layout source there.

## What runs

* The ordering generator reads Java method bodies from the pinned 0.9.1 and 0.12.2 ELK Layered source JARs. It translates the forced-model-order comparator, insertion sort, transitive ordering updates, and, for the newer version, group-order calculation. Its named rewrites cover these methods. The graph-property adapter is handwritten. The independent JVM runner takes the actual comparator and sort from each corresponding binary JAR and supplies identical intermediate barycenters and node properties.
* The tree generator uses the JDK syntax tree API to translate the upstream 0.12.2 binary indexed tree, which counts edge crossings. It compares native Dart with Java for every valid operation in a seeded trace, including every prefix rank after each change. The input domain is valid indices and counts within Java's integer range.
* The pipeline check copies the package library to the temporary directory and replaces the tree there. It then connects the generated sorter to the forced-model-order path using the plain model indices exposed by the package. The ordinary and forced-order runs capture root bounds, node and port rectangles, edge sections and edge labels. Real layer groups and separate-layer constraints are exercised in the intermediate fixtures. The remaining layout phases come from the existing Dart package.

## Observed results

Both releases matched their JVM node permutations in 2,052 of 2,052 intermediate cases. Across releases, 1,761 permutations changed. For the first input, two nodes have equal model indices and barycenters 9 and 1. ELK 0.9.1 keeps their input order. ELK 0.12.2 puts the smaller barycenter first. Regeneration produces both behaviors.

The tree matched Java after 1,605 operations. All 12 ordinary layouts retained their Dart baseline geometry after substituting the generated tree. With forced model ordering enabled on all 12 fixtures, the generated sorter ran 21 times and all 12 retained baseline geometry. Coordinates in these integration checks are compared with the current Dart package. The JVM comparisons cover intermediate permutations and tree operations.

The native executable uses the Dart runtime. Java, Maven and Python are build or validation tools. Extending to the full crossing-minimization phase requires the sweep driver, barycenter calculation, port distribution, constraint processing, and their graph and random-state dependencies. Runtime speed and mobile package size were not measured in this experiment.
