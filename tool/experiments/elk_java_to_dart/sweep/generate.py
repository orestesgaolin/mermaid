"""Generate the restart and direction decisions used by the layered barycenter sweep."""
import argparse
import hashlib
from pathlib import Path
import re
import subprocess
import tempfile
import zipfile

SOURCE = "org/eclipse/elk/alg/layered/p3order/LayerSweepCrossingMinimizer.java"
HASH = "6d5af864a42bcf1a4fea0635a875fc9c23bfd5dc0585a8973aec56b71cf05884"
TARGET = Path(__file__).resolve().parents[4] / "packages/elk/lib/src/layered/generated/sweep_driver.dart"


def block(source, marker):
    start = source.index("{", source.index(marker)) + 1
    depth = 1
    for end in range(start, len(source)):
        depth += (source[end] == "{") - (source[end] == "}")
        if depth == 0:
            return source[start:end]
    raise ValueError(marker)


def translate(source):
    license = source[:source.index("*/") + 2]
    java = re.sub(r"/\*.*?\*/|//[^\n]*", "", source, flags=re.S)
    # The weighted and integral loops make the same restart and sweep decisions.
    restarts = block(block(java, "private void compareDifferentRandomizedLayouts"), "else {")
    iteration = block(java, "private int minimizeCrossingsWithCounter")
    methods = "void run() {" + restarts + "}\nnum runOnce() {" + iteration + "}"
    no_counter = block(java, "private void minimizeCrossingsNoCounter")
    methods += "\nvoid runNoCounter() {" + no_counter.replace("improved |= sweepReducingCrossings(gData, isForwardSweep, false);", "improved = sweep(isForwardSweep, false) || improved;") + "}"
    for java, dart in {
        "gData.lGraph().getProperty(LayeredOptions.CONSIDER_MODEL_ORDER_STRATEGY) != OrderingStrategy.NONE": "useModelOrder",
        "gData.lGraph().getProperty(LayeredOptions.CONSIDER_MODEL_ORDER_STRATEGY) == OrderingStrategy.NONE": "!useModelOrder",
        "gData.lGraph().getProperty(LayeredOptions.THOROUGHNESS)": "thoroughness",
        "int bestCrossings": "num bestCrossings",
        "int crossings": "num crossings",
        "int oldNumberOfCrossings": "num oldNumberOfCrossings",
        "Integer.MAX_VALUE": "double.infinity",
        "minimizeCrossingsWithCounter(gData)": "runOnce()",
        "saveAllNodeOrdersOfChangedGraphs()": "saveBest()",
        "setCurrentlyBestNodeOrders()": "saveCurrent()",
        "countCurrentNumberOfCrossings(gData)": "count()",
        "double initialCrossings": "num initialCrossings",
        "boolean improved": "bool improved",
        "boolean isForwardSweep": "bool isForwardSweep",
        "gData.crossMinimizer().setFirstLayerOrder(gData.currentNodeOrder(), ": "setFirstLayer(",
        "sweepReducingCrossings(gData, ": "sweep(",
        "thouroughness": "runCount",
    }.items():
        methods = methods.replace(java, dart)
    for prop, field in [("FIRST", "firstTry"), ("SECOND", "secondTry")]:
        key = f"InternalProperties.{prop}_TRY_WITH_INITIAL_ORDER"
        methods = methods.replace(f"gData.lGraph().getProperty({key})", field)
        methods = re.sub(r"gData\.lGraph\(\)\.setProperty\("+re.escape(key)+r", (true|false)\)", field+r" = \1", methods)
    return "\n".join(line.rstrip() for line in license.splitlines()) + """
// Generated from ELK 0.12.2 LayerSweepCrossingMinimizer.java.
import '../java_random.dart';

/// Controls retries for the barycenter minimizer with weighted or integral crossing counts.
class SweepDriver {
  SweepDriver({required this.random, required this.thoroughness,
    required this.useModelOrder, required this.count, required this.setFirstLayer,
    required this.sweep, required this.saveCurrent, required this.saveBest});
  final JavaRandom random;
  final int thoroughness;
  final bool useModelOrder;
  final num Function() count;
  final bool Function(bool forward) setFirstLayer;
  final bool Function(bool forward, bool firstSweep) sweep;
  final void Function() saveCurrent, saveBest;
  bool firstTry = false;
  // Both ELK 0.12.2 properties have the id "firstTryWithInitialOrder".
  bool get secondTry => firstTry;
  set secondTry(bool value) => firstTry = value;

""" + methods + "\n}\n"


parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("sources_jar", type=Path)
parser.add_argument("--check", action="store_true")
args = parser.parse_args()
with zipfile.ZipFile(args.sources_jar) as archive:
    source = archive.read(SOURCE)
if hashlib.sha256(source).hexdigest() != HASH:
    raise ValueError("Unexpected LayerSweepCrossingMinimizer.java")
with tempfile.TemporaryDirectory() as temp:
    generated = Path(temp) / TARGET.name
    generated.write_text(translate(source.decode()))
    subprocess.run(["dart", "format", "--language-version=3.12", generated], check=True)
    if args.check:
        if TARGET.read_bytes() != generated.read_bytes():
            raise ValueError(f"{TARGET} differs from generated output")
    else:
        TARGET.write_bytes(generated.read_bytes())
