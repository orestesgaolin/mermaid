# Compare gallery layouts with Java ELK

From the repository root, run the following command with a JDK 17 or newer, Maven, Python 3, and the repository's Dart SDK on PATH. Resolve the Dart workspace dependencies first.

```sh
python3 tool/experiments/elk_java_to_dart/provider_layout/run.py /tmp/elk-provider-jvm
```

Set `JAVA_HOME`, `MVN`, or `DART` to select a particular JDK or executable. The first run downloads the ELK 0.12.2 artifacts from Maven Central. Runtime applications have no Java or Maven dependency.

The script extracts the 13 non-layered input graphs from the checked-in gallery, builds the existing `public_layout/JsonLayout.java` driver, and runs each graph through Java's `RecursiveGraphLayoutEngine`. It ignores the stored elkjs outputs. Supply `--inputs SNAPSHOT.json` to use another snapshot from the website generator. Inputs must exercise all 13 providers.

The output directory contains the Maven POM and resolved classpath, the public JSON input and Java output for every graph, and a combined JVM snapshot. The final comparison calls the native Dart public layout API and checks the following geometry by node and edge ID.

- Root width and height.
- Each child node's x, y, width, and height.
- Edge sections, including the number and order of all start, bend, and end points.

The command exits unsuccessfully for mismatched IDs or route shapes, nonfinite geometry, or a coordinate difference above `1e-6`. The `jvm-deltas.tsv` file records each maximum absolute difference at full precision. These flat gallery inputs contain no port or label geometry.

In the December 3, 2026 run, all 13 matched within the tolerance. The largest difference was `9.947598300641403e-13` on a stress node coordinate.

To generate reference JSON without running Dart, pass an input array of objects with `title` and `input` fields.

```sh
python3 tool/experiments/elk_java_to_dart/provider_layout/run.py /tmp/elk-provider-jvm --reference-inputs inputs.json --reference-output references.json
```

The optional `--typed-topdown-approximators` adapter sets `CoreOptions.TOPDOWN_SIZE_APPROXIMATOR` from its Java enum before layout. Java exposes this setting as an object, so the standard JSON importer cannot set it from text. The gallery uses the standard importer. To reproduce the separate hierarchy tests, extract the fixture inputs and compare against Java again.

```sh
jq 'to_entries | map({title: .key, input: .value.input})' packages/elk/test/fixtures/topdown_jvm.json > /tmp/elk-topdown-inputs.json
python3 tool/experiments/elk_java_to_dart/provider_layout/run.py /tmp/elk-topdown-jvm --typed-topdown-approximators --reference-inputs /tmp/elk-topdown-inputs.json --reference-output /tmp/elk-topdown-reference.json
dart test packages/elk/test/topdown_packing_test.dart
```
