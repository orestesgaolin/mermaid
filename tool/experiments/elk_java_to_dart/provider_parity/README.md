# Compare the native providers with Java ELK

Run from the repository root with Dart, a JDK and Maven available. The runner resolves the Java artifacts for the pinned ELK 0.12.2 release, compiles the reference worker, and compiles the public Dart layout entry point to a native executable.

```sh
python3 tool/experiments/elk_java_to_dart/provider_parity/run.py /tmp/elk-reference --check
```

The runner reads the provider and option registry from Java. It compares root bounds, nested node positions, port rectangles, all three label types, route endpoints and bends, junction points, and selected provider-written node properties. Pass `--section-metadata` to also compare section identifiers and their incoming and outgoing shapes. Coordinates use an absolute tolerance of 0.000001. A graph rejected by both runtimes is recorded separately from matching geometry. A setting that leaves the reference drawing unchanged gets its own status. The geometry comparison also runs with diagnostic output enabled. Java writes its diagnostic files under the output directory. DisCo exposes two Java objects to its debugger, which are listed as unexercised.

Pass `--section-metadata` to compare section identifiers and their incoming and outgoing shape references alongside geometry. Geometry comparisons include labels and ports attached to the root graph.

Each run writes the registry to `inventory.json`, individual outcomes to `results.tsv`, and the input and both results for each difference to `differences.jsonl`. A timeout or crash in a worker fails the comparison. To repeat a narrower check using the same Maven dependencies, pass the saved classpath.

```sh
python3 tool/experiments/elk_java_to_dart/provider_parity/run.py /tmp/elk-layered \
  --classpath-file /tmp/elk-reference/classpath.txt --provider layered --check
python3 tool/experiments/elk_java_to_dart/provider_parity/run.py /tmp/elk-components \
  --classpath-file /tmp/elk-reference/classpath.txt --compaction-seeds 32 --topology-seeds 24 --section-metadata --check
```

The normal Dart test suite also checks saved Java results. Rebuild the public-option fixture from the compiled Java worker with the command below. It captures only stock Java output.

```sh
python3 tool/experiments/elk_java_to_dart/provider_parity/regressions.py \
  /tmp/elk-reference /tmp/elk-reference/classpath.txt
dart test packages/elk/test/public_options_jvm_test.dart
```
