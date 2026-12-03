# Compare the native providers with Java ELK

Run from the repository root with Dart, a JDK and Maven available. The runner resolves the Java artifacts for the pinned ELK 0.12.2 release, compiles the reference worker, and compiles the public Dart layout entry point to a native executable.

```sh
python3 tool/experiments/elk_java_to_dart/provider_parity/run.py /tmp/elk-reference --check
```

The runner reads the 14-provider registry from Java ELK 0.12.2. It
compares graph bounds, node and port rectangles, labels (including root
labels and labels on root ports), edge sections, junction points, and
selected provider-written properties. Coordinates use an absolute tolerance
of 0.000001. Enable `--section-metadata` to also compare section identifiers
and incoming and outgoing shape references.

The report distinguishes matching layouts, inputs rejected by both runtimes,
and options that left the reference layout unchanged. Java stores diagnostic
files under the output directory. The two DisCo properties that expose Java
debugger objects appear as unexercised.

Each run writes the registry to `inventory.json`, individual outcomes to `results.tsv`, and the input and both results for each difference to `differences.jsonl`. A timeout or crash in a worker fails the comparison. The first command below limits the run to layered. The second runs the full provider set with generated graph shapes, compaction inputs and edge-section metadata. Both reuse the Maven classpath saved by the initial run.

```sh
python3 tool/experiments/elk_java_to_dart/provider_parity/run.py /tmp/elk-layered \
  --classpath-file /tmp/elk-reference/classpath.txt --provider layered --check
python3 tool/experiments/elk_java_to_dart/provider_parity/run.py /tmp/elk-expanded \
  --classpath-file /tmp/elk-reference/classpath.txt --compaction-seeds 32 --topology-seeds 24 --section-metadata --check
```

The normal Dart test suite also checks saved Java results. Rebuild the public-option fixture from the compiled Java worker with the command below. It captures only stock Java output.

```sh
python3 tool/experiments/elk_java_to_dart/provider_parity/regressions.py \
  /tmp/elk-reference /tmp/elk-reference/classpath.txt
dart test packages/elk/test/public_options_jvm_test.dart
```
