# Dart ELK migration benchmark on Galaxy S23

The generated layout stages from Java ELK 0.12.2 replaced the earlier Dart
implementation. We compared the previous backend (`fd086a9`) and the generated
backend (`89ff33f`) in the same Android release APK.
[How the Dart port is generated and checked against upstream](../README.md)

With the original unforced ordering preset, six of seven workloads became faster. The 100-node graph
with extra forward links went from 47.3 to 28.2 ms. The wide 100-node graph went
from 58.1 to 64.0 ms. With forced ordering, four workloads became faster and the
forward-link graph went from 30.3 to 69.2 ms.

![Median layout time in milliseconds for seven Galaxy S23 workloads using both backends and ordering modes.](elk-phone.png)

The phone was a Galaxy S23 (SM-S911B) running Android 16, Flutter 3.47.4 and
Dart 3.13.3. Reported thermal status stayed at zero. Each backend produced
repeatable geometry. Only the chain produced identical geometry across backends
in both ordering modes. [Raw timing and device data](galaxy-s23.json)

## Reproduce the comparison

The runner builds two revisions of `packages/elk/lib` into one temporary arm64 Flutter release APK. It executes layout in a background Flutter engine on a connected Android device. The device needs USB debugging and an authorized adb connection. The host needs Python 3, Git, Flutter, the Android SDK and both Git revisions in its checkout.

Run from the repository root. Supply `--device SERIAL` when adb lists multiple devices.

```sh
python3 tool/experiments/elk_java_to_dart/performance/run.py --output /tmp/elk-device-results.json
```

`--original REV` and `--generated REV` select the two commits. Defaults reproduce the revisions in [the recorded run](galaxy-s23.json). The script removes its temporary APK and build directory after the run. It refuses to overwrite an existing result file or an installed app with the same package name.

## Measurements

- [Workloads](workloads.py) constructs seven deterministic graphs. The nested case includes both container nodes and their children in its node count. Its edges include internal and cross-boundary routes. Fixed node and label sizes make font measurement independent of device settings.
- Both [adapters](backend.dart.in) use the same typed layout options from the Dart integration at the measured revisions. All graphs run rightward, with included children, balanced Brandes–Köpf placement, depth-first cycle breaking, 40-unit node and layer spacing and 12-unit vertical port margins. The unforced fixture sets model-order strategy to NONE. The forced fixture sets it to NODES_AND_EDGES and enables force-node-order. Mermaid.js 12.4.1 uses NODES_AND_EDGES even when force-node-order is off.
- Each workload and ordering configuration runs in two fresh processes. Workloads are shuffled with seed 6285 for the first session and run in reverse sequence for the second. In each process both engines warm up for four pairs. Twelve timed pairs follow, with execution order alternating each pair. The second session also reverses which engine runs first.
- Each raw timing measures one synchronous `ElkLayered.layout` call in microseconds. Parsing, app startup, drawing, and output verification occur outside the timer. The reported median pools 24 measurements per engine. Percent change is `100 × (generated median / original median − 1)`.
- After every pair, the runner serializes graph bounds, the nested node/port rectangles, labels, edge sections and junction points. It checks repeatability within each backend and coverage of all input nodes and routed edges. The recorded `identical_geometry` flag compares the complete serialized output between engines using exact equality. Numerical differences can set it to false. Correctness against upstream Java ELK is verified separately by the PR’s oracle tests.
- The [raw evidence](galaxy-s23.json) records each individual timing, the device and SDK versions, firmware, and Android thermal status before and after each session/workload combination.
