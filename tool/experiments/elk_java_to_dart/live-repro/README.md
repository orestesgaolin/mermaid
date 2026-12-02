# Full layout check

Pass the output directory from the two-release probe to this script. It uses the generated native Dart executable and the verified ELK 0.12.2 classpath from that run.

```sh
python3 run.py /absolute/path/to/probe/output
```

The stock Java run lays out a 19-node graph with 27 directed edges, including edges spanning several layers. The second run substitutes a bridge for the body of the upstream layer insertion-sort method. At every call it sends the actual layer's node properties and computed barycenters to native Dart and applies the returned permutation. All other layout stages run in the upstream JVM. This probe uses a subprocess per call to make native execution independently observable. Its timings have no production significance.

The comparison covers root dimensions, all node rectangles, and every edge section's start, bends and end in iteration order. This example explicitly uses the model-order group strategy; the separate fixture suite exercises the two additional modes. Outputs and the call trace are saved under `0.12.2/integration` in the probe output directory.
