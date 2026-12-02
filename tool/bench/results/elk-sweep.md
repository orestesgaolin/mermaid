# Crossing minimization measurements

Baseline `91114e3` and optimized `a2f5349` both use generated ELK. During a three-second CPU sample of the baseline AOT renderer on the 500-node mesh, 1,285 of 2,555 Dart worker samples (50.3%) included the crossing-minimization phase. The changes reuse sort positions, iterate edge lists directly and skip port sorting when the order is already fixed.

## Apple M5 Pro

Dart 3.13.3 AOT, macOS 26.6.2 arm64. Both revisions ran sequentially on the same host. Four rounds alternated which revision ran first. For each revision and round, a fresh process ran the Mermaid source-to-SVG benchmark, then another ran the official corpus benchmark. The renderer used six warm-up pairs then 24 timed pairs per diagram. The corpus used two warm-up passes then five measured passes. The table shows medians of 96 renders per diagram and 20 complete corpus passes per revision. Small changes on the shortest renders varied between rounds.

| Workload | Before (ms) | After (ms) | Time change |
| --- | ---: | ---: | ---: |
| flowchart | 0.085 | 0.090 | +6.5% |
| subgraphs | 0.130 | 0.115 | -11.9% |
| state | 0.115 | 0.123 | +7.4% |
| tree50 | 0.578 | 0.599 | +3.5% |
| mesh50 | 3.075 | 2.703 | -12.1% |
| mesh150 | 13.118 | 11.463 | -12.6% |
| tree500 | 10.604 | 10.345 | -2.4% |
| mesh500 | 102.556 | 90.915 | -11.4% |
| 550 official models, layout only | 923.694 | 855.555 | -7.4% |

[Raw host samples](elk-sweep-m5-pro.json) · [Renderer and corpus reproduction instructions](../README.md#native-mermaid-layout-comparison)

## Galaxy S23

Unforced runs used the original Dart preset with model-order strategy NONE. The release APK timed both revisions on the same inputs in two sessions, with four warm-up pairs and 12 timed pairs per workload and session. The table shows median layout time over 24 observations per revision and case. The serialized layout matched exactly in all 28 session/workload/ordering combinations. Android reported thermal status zero throughout.

| Graph | Unforced before → after (ms) | Forced order before → after (ms) |
| --- | ---: | ---: |
| decision6 | 0.751 → 0.695 | 0.670 → 0.665 |
| chain32 | 2.446 → 2.239 | 2.273 → 2.208 |
| nested23 | 2.829 → 2.658 | 2.639 → 2.611 |
| feedback50 | 5.441 → 5.293 | 4.728 → 4.697 |
| wide64 | 27.820 → 25.474 | 31.986 → 30.137 |
| wide100 | 67.016 → 59.206 | 71.261 → 71.216 |
| stress100 | 27.265 → 24.002 | 68.760 → 57.629 |

[Raw phone samples](elk-sweep-s23.json) · [Phone harness and workload definitions](../../experiments/elk_java_to_dart/performance/README.md)

Reproduce the phone run from the repository root.

```sh
python3 tool/experiments/elk_java_to_dart/performance/run.py --original 91114e3 --generated a2f5349 --output /tmp/elk-sweep-phone.json
```

## Mermaid.js model ordering

The earlier measurements used the Dart integration’s original ordering preset. Mermaid.js 12.4.1 requests NODES_AND_EDGES even when forced node ordering is off. This second experiment uses that setting in both revisions. A CPU sample of the 500-node tree at `b90dc05` found 2,048 of 2,333 samples in the model-order preprocessor. At `aa2db9d`, a layer whose nodes all have explicit model indices can be ordered directly, preserving the original order of ties.

The same M5 Pro ran four fresh renderer processes per revision with alternating revision order. Each diagram has 96 timed renders per revision. The wide layers of the 500-node tree benefit most. The measured median time for the 500-node mesh increased by 2.0%.

| Mermaid input | Before (ms) | After (ms) |
| --- | ---: | ---: |
| flowchart | 0.096 | 0.090 |
| subgraphs | 0.126 | 0.134 |
| state | 0.124 | 0.126 |
| tree50 | 0.838 | 0.564 |
| mesh50 | 3.296 | 3.151 |
| mesh150 | 14.216 | 14.174 |
| tree500 | 116.537 | 10.335 |
| mesh500 | 145.758 | 148.619 |

[Before samples](elk-before-model-sort-m5-pro.ndjson) · [After samples](elk-mermaid-m5-pro.ndjson)
