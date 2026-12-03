# Mermaid comparison website

The Jaspr site compares Mermaid renderers at `/` and hosts the standalone
ELK layout gallery at `/elk/`. From `apps/website`, run `jaspr serve` and
open the gallery at <http://localhost:8080/elk/>. Run `jaspr build` to
generate the static website in `build/jaspr/`.

The gallery includes the package README. After editing `packages/elk/README.md`,
run `dart run tool/gen_readme_html.dart` from `apps/website` and commit the
updated `lib/generated/elk_readme.g.dart`.

## ELK reference comparison

The gallery covers the 14 built-in ELK 0.12.2 providers. Each card shows
the input JSON and the native result. Enable the comparison checkbox to show
the reference geometry at the same scale. The amber outline marks the bounds
returned by each engine.

Run these commands from `apps/website` after changing example inputs or options.

```sh
(cd ../../packages/elk/tool/validation && npm ci)
dart run tool/generate_elk_reference.dart
flutter test test/elk_demos_test.dart test/elk_reference_test.dart
```

Regeneration requires Node, Python 3, a JDK 17+ and Maven. Set `JAVA_HOME`
and `MVN` to select tools outside the default path. Commit the regenerated
reference file with the input changes. The tests check for missing or stale
references. Site builds read the saved geometry.

The original layered examples retain their elkjs 0.9.3 references. VertiFlex
and Top-down Packing use Java ELK 0.12.2. The other providers use elkjs 0.12.2.
Each gallery card identifies its reference version.

To compare coordinates, run these commands from `apps/website` after installing
the validation dependencies as shown above. The first command regenerates the
website snapshots and writes the same inputs and outputs to a JSON file.

```sh
dart run tool/generate_elk_reference.dart --json /tmp/elk-gallery.json
dart run ../../packages/elk/tool/validation/compare_algorithms.dart /tmp/elk-gallery.json
```

The report covers the non-layered gallery graphs. It reports maximum absolute
coordinate differences in layout units for root bounds, node rectangles and
edge-section points. A missing element, a different route structure or a delta
above 0.000001 produces a nonzero exit status. Edge differences of zero on
edgeless packing examples measure an empty edge set.

The website test applies the same tolerance to all 13 non-layered examples.
For a wider set of layouts and algorithm options, run the [Java provider comparison](../../tool/experiments/elk_java_to_dart/provider_parity/README.md).
