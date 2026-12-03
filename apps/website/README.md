# website

A new Jaspr project

## Running the project

Run your project using `jaspr serve`.

The development server will be available on `http://localhost:8080`.

## Building the project

Build your project using `jaspr build`.

The output will be located inside the `build/jaspr/` directory.

## ELK reference comparison

The `/elk` gallery compares Dart ELK with precomputed elkjs and Java ELK output. Both engines
receive the exact JSON shown in each example. SVG styling and coordinate scale
are shared; the amber outline shows each engine's returned layout bounds.

After changing graph examples or serialized options, regenerate references:

```sh
(cd ../../packages/elk/tool/validation && npm ci)
dart run tool/generate_elk_reference.dart
flutter test test/elk_demos_test.dart test/elk_reference_test.dart
```

Run these commands from `apps/website`. The generator records the installed
reference engine and version. Regeneration requires Node, Python 3, a JDK 17+
and Maven. Set `JAVA_HOME` and `MVN` if they are outside the default path. Tests reject missing
or stale references. References remain checked in so site builds use the stored reference geometry.
The comparison covers the graph fields used by this gallery, not all ELK options.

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

The website integration test checks all 13 non-layered examples against their
reference geometry with a tolerance of 0.000001 layout units.
