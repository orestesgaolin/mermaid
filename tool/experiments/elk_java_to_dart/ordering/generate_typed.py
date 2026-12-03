"""Generate the model-order sorter for the native Dart layout graph (ELK 0.12.2)."""
import argparse
import hashlib
from pathlib import Path
import re
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
TARGET = HERE.parents[3] / "packages/elk/lib/src/layered/generated/model_order_sort.dart"
SOURCE_JAR_SHA256 = "717516e34cbdb76a9d8723b2c0fc4fe1637ada7b5f4f2f8fb07d06aecbd20e88"


def method_body(source, declaration):
    start = source.index("{", source.index(declaration))
    depth = 1
    for end in range(start + 1, len(source)):
        depth += (source[end] == "{") - (source[end] == "}")
        if depth == 0:
            return source[start + 1:end].strip()
    raise ValueError(f"unclosed method {declaration}")


def specialize(source):
    # Reuse the two-release generator's method bodies. Bind its typed graph
    # operations to ELK Dart's actual node IDs, layer states and property keys.
    head = source[source.index("/*"):source.index("part of")]
    head = "\n".join(line.rstrip() for line in head.splitlines())
    out = [head, """// GENERATED from ELK 0.12.2 with ordering/generate_typed.py.
import '../barycenter_calculation.dart';
import '../model_order_groups.dart';
import '../intermediate_constraints.dart' show LayerConstraint, layerConstraint;
import '../lgraph.dart' show LNode;
import '../property.dart' show Property;

/// Applies the node model index and barycenter strategies exposed by ElkLayoutOptions.
class ModelOrderSort {
  ModelOrderSort(this.modelOrder, {required this.preferNodeOrder});
  final Property<int> modelOrder;
  final bool preferNodeOrder;
  final Map<LNode, Set<LNode>> _biggerThan = {};
  final Map<LNode, Set<LNode>> _smallerThan = {};
"""]
    methods = [
        ("int compare(", "int compare(LNode n1, LNode n2, List<BarycenterState> states)"),
        ("int compareBasedOnTansitiveDependencies(", "int _compareTransitive(LNode n1, LNode n2)"),
        ("int compareBasedOnBarycenter(", "int _compareBarycenter(LNode n1, LNode n2, List<BarycenterState> states)"),
        ("void updateBiggerAndSmallerAssociations(", "void _updateOrdering(LNode bigger, LNode smaller)"),
        ("void insertionSort(", "void sort(List<LNode> layer, List<BarycenterState> states)"),
        ("void clearTransitiveOrdering(", "void _clearOrdering()"),
    ]
    for declaration, signature in methods:
        block = method_body(source, declaration)
        if declaration == "int compare(":
            start = block.index("int value = intCompare(")
            end = block.index("if (value < 0)", start)
            block = block[:start] + """final graph=n1.graph;
                final offset=graph.getProperty(maximumNodeOrder);
                final id=n1.getProperty(crossingGroupId);
                final otherId=n2.getProperty(crossingGroupId);
                // The Java heuristic compares boxed Integer ids by identity.
                final onlyWithin=graph.getProperty(crossingGroupStrategy)=='ONLY_WITHIN_GROUP';
                final separateGroups=id != otherId || id < -128 || id > 127;
                final value = onlyWithin && separateGroups ? 0 :
                    groupedModelOrder(n1,n2,graph,offset,n1.getProperty(modelOrder)).compareTo(
                      groupedModelOrder(n2,n1,graph,offset,n2.getProperty(modelOrder)));
                """ + block[end:]
            block = block.replace("LGraph lgraph = n1.getGraph();", "")
            block = "if (!preferNodeOrder) return _compareBarycenter(n1, n2, states);\n" + block
        if declaration == "void updateBiggerAndSmallerAssociations(":
            # The regular (non-model-order) strategy only compares barycenters.
            block = "if (!preferNodeOrder) return;\n" + block
        rules = {
            "'MODEL_ORDER'": "modelOrder",
            "'LAYERING_LAYER_CONSTRAINT'": "layerConstraint",
            "'FIRST_SEPARATE'": "LayerConstraint.firstSeparate",
            "'LAST_SEPARATE'": "LayerConstraint.lastSeparate",
            "compareBasedOnTansitiveDependencies(": "_compareTransitive(",
            "compareBasedOnBarycenter(n1, n2)": "_compareBarycenter(n1, n2, states)",
            "updateBiggerAndSmallerAssociations(": "_updateOrdering(",
            "State s1 = stateOf(n1)": "final s1 = states[n1.id]",
            "State s2 = stateOf(n2)": "final s2 = states[n2.id]",
            "comparator(layer[j - 1], temp)": "compare(layer[j - 1], temp, states)",
            "barycenterHeuristic.clearTransitiveOrdering()": "_clearOrdering()",
            "biggerThan = <LNode, Set<LNode>>{}": "biggerThan.clear()",
            "smallerThan = <LNode, Set<LNode>>{}": "smallerThan.clear()",
        }
        for original, mapped in rules.items():
            block = block.replace(original, mapped)
        block = re.sub(r"\b(biggerThan|smallerThan)\b", r"_\1", block)
        out.append(signature + " {\n" + block + "\n}")
    out.append("}")
    return "\n".join(out) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("sources", type=Path)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--output", type=Path, default=TARGET)
    args = parser.parse_args()
    if hashlib.sha256(args.sources.read_bytes()).hexdigest() != SOURCE_JAR_SHA256:
        parser.error("expected the Maven Central ELK Layered 0.12.2 source JAR")
    with tempfile.TemporaryDirectory() as temp:
        path = Path(temp) / "model_order_sort.dart"
        subprocess.run([sys.executable, HERE / "generate.py", args.sources, path], check=True)
        path.write_text(specialize(path.read_text()))
        subprocess.run(["dart", "format", "--language-version", "3.12", path], check=True)
        if args.check:
            if args.output.read_bytes() != path.read_bytes():
                sys.exit(f"Generated output differs from {args.output}")
        else:
            args.output.write_bytes(path.read_bytes())


if __name__ == "__main__":
    main()
