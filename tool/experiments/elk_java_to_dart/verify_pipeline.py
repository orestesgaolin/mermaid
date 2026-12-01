"""Install generated order code into the isolated output of tree/run.py."""
import argparse
import json
from pathlib import Path
import shutil
import subprocess

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("tree_output", type=Path)
parser.add_argument("sort_output", type=Path, help="directory with harness.dart and generated.dart for ELK 0.12.2")
args = parser.parse_args()
out = args.tree_output.resolve()
layered = out / "lib/src/layered"
fixtures = Path(__file__).resolve().parents[3] / "packages/elk/tool/validation/graphs.json"
cases = json.loads(fixtures.read_text())
for case in cases:
    case["graph"]["layoutOptions"].update({
        "elk.layered.considerModelOrder.strategy": "NODES_AND_EDGES",
        "elk.layered.crossingMinimization.forceNodeModelOrder": "true",
    })
(out / "forced.json").write_text(json.dumps(cases))

def capture(exe, name):
    with (out / name).open("w") as stream:
        subprocess.run([out / exe, out / "forced.json"], stdout=stream, check=True)

capture("layout", "forced-before.ndjson")
# Include only the data types required by the generated code. Fixture parsing is a host tool.
model = (args.sort_output / "harness.dart").read_text()
model = model[model.index("part 'generated.dart';"):model.index("void main(")]
(layered / "harness.dart").write_text(model)
shutil.copyfile(args.sort_output / "generated.dart", layered / "generated.dart")
phase = layered / "p3_layer_sweep_crossing_minimizer.dart"
source = phase.read_text().replace("import 'java_random.dart';", "import 'harness.dart' as generated;\nimport 'java_random.dart';")
call = "_insertionSort(layer, freeLayerIndex);"
assert source.count(call) == 1
# The public Dart API currently supports plain model indices. Group-specific
# and separate-layer properties are covered in the intermediate JVM fixtures.
source = source.replace(call, """
        final options = generated.LGraph({
          'MAX_MODEL_ORDER_NODES': layer.length,
          'CONSIDER_MODEL_ORDER_GROUP_MODEL_ORDER_CM_GROUP_ORDER_STRATEGY': 'NONE',
          'CONSIDER_MODEL_ORDER_GROUP_MODEL_ORDER_CM_ENFORCED_GROUP_ORDERS': <int>[],
        });
        final original = List<LNode>.of(layer);
        final adapted = [
          for (var i = 0; i < original.length; i++)
            generated.LNode(i, generated.State(bary[freeLayerIndex][original[i].id].barycenter), options, {
              if (original[i].hasProperty(modelOrder)) 'MODEL_ORDER': original[i].getProperty(modelOrder),
              'CONSIDER_MODEL_ORDER_GROUP_MODEL_ORDER_CROSSING_MINIMIZATION_ID': 0,
            }),
        ];
        final sorter = generated.Heuristic();
        sorter.insertionSort(adapted, sorter.compare, sorter);
        for (var i = 0; i < layer.length; i++) {
          layer[i] = original[adapted[i].id];
        }
        generatedSortCalls++;
""")
phase.write_text(source + "\nint generatedSortCalls = 0;\n")
main = (out / "layout.dart").read_text()
main = "import 'lib/src/layered/p3_layer_sweep_crossing_minimizer.dart' show generatedSortCalls;\n" + main
last = main.rindex("}")
(out / "forced.dart").write_text(main[:last] + """
  stderr.writeln('Generated sorter invoked $generatedSortCalls times');
  if (generatedSortCalls == 0) throw StateError('Forced ordering path was never reached');
""" + main[last:])
subprocess.run(["dart", "compile", "exe", "forced.dart", "-o", "forced"], cwd=out, check=True)
capture("forced", "forced-after.ndjson")
before = (out / "forced-before.ndjson").read_text().splitlines()
after = (out / "forced-after.ndjson").read_text().splitlines()
assert len(before) == len(after) == len(cases)
matches = sum(a == b for a,b in zip(before, after))
print(f"{matches}/{len(cases)} forced-order layouts retained baseline geometry")
