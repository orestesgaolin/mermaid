"""Generate ELK 0.12.2's two greedy phase-one strategies from the Java release."""
from argparse import ArgumentParser
from hashlib import sha256
from pathlib import Path
import re
import subprocess
from tempfile import TemporaryDirectory
from zipfile import ZipFile


JAVA_DIR = "org/eclipse/elk/alg/layered/p1cycles/"
HASHES = {
    "GreedyCycleBreaker": "f7adc4d3c77656c775ab25e75e320376381518c0f290f2e04e498bd8f10b20ed",
    "GreedyModelOrderCycleBreaker": "3aa36f8c3e5a2ce0124688fbe0736ff4fdff7640f22edbbe356a76263f578f1b",
}
OUTPUT = Path(__file__).resolve().parents[4] / "packages/elk/lib/src/layered/generated/greedy_cycle_breaker.dart"


def java_method(source, name):
    """The pinned Java methods have balanced braces after their comments are removed."""
    source = re.sub(r"/\*.*?\*/|//[^\n]*", "", source, flags=re.S)
    signature = re.search(r"(?:public|private|protected) (?:void|LNode) " + name + r"\([^)]*\) \{", source)
    if signature is None:
        raise ValueError(f"Missing Java method {name}")
    depth = 1
    for brace in re.finditer(r"[{}]", source[signature.end():]):
        depth += 1 if brace.group() == "{" else -1
        if depth == 0:
            return source[signature.start():signature.end() + brace.end()]
    raise ValueError(f"Unclosed Java method {name}")


def translate(source, name):
    method = java_method(source, name)
    method = re.sub(r"\s*monitor\.(begin|done)\([^;]*\);", "", method)
    method = re.sub(r"\b(public |protected |private |final )", "", method)
    method = re.sub(r"for \((LNode|LPort|LEdge) (\w+) : ", r"for (final \2 in ", method)
    substitutes = {
        ", IElkProgressMonitor monitor": "",
        "List<LNode> nodes =": "final nodes =",
        "List<LNode> maxNodes = Lists.newArrayList()": "final maxNodes = <LNode>[]",
        "LPort[] ports = LGraphUtil.toPortArray(node.getPorts())": "final ports = node.ports.toList()",
        "LEdge[] outgoingEdges = LGraphUtil.toEdgeArray(port.getOutgoingEdges())":
            "final outgoingEdges = port.outgoingEdges.toList()",
        "new int[unprocessedNodeCount]": "Int32List(unprocessedNodeCount)",
        "layeredGraph.getProperty(InternalProperties.RANDOM)": "_randomForGraph(layeredGraph)",
        "layeredGraph.setProperty(InternalProperties.CYCLIC, true)": "layeredGraph.setProperty(LProps.cyclic, true)",
        "edge.reverse(layeredGraph, true)": "reverseCycleEdge(layeredGraph, edge)",
        "LayeredOptions.PRIORITY_DIRECTION": "LProps.priorityDirection",
        "Integer.MIN_VALUE": "-2147483648",
        "Integer.MAX_VALUE": "2147483647",
        "outdeg[node.id] - indeg[node.id]": "(outdeg[node.id] - indeg[node.id]).toSigned(32)",
        "assert maxOutflow > -2147483648;": "assert(maxOutflow > -2147483648);",
        ".getLayerlessNodes()": ".layerlessNodes",
        ".getIncomingEdges()": ".incomingEdges",
        ".getOutgoingEdges()": ".outgoingEdges",
        ".getConnectedEdges()": ".connectedEdges",
        ".getPorts()": ".ports",
        ".getSource()": ".source!",
        ".getTarget()": ".target!",
        ".getNode()": ".node",
        ".size()": ".length",
        "!sinks.isEmpty()": "sinks.isNotEmpty",
        "!sources.isEmpty()": "sources.isNotEmpty",
        "nodes.get(random.nextInt(nodes.length))": "nodes[random.nextInt(nodes.length)]",
        "LNode returnNode = null": "LNode? returnNode",
        "Math.max(": "math.max(",
        "InternalProperties.MAX_MODEL_ORDER_NODES": "cycleMaxModelOrder",
        "offset * layeredGraph.getProperty(InternalProperties.CB_NUM_MODEL_ORDER_GROUPS)":
            "cycleIntProduct(offset, layeredGraph.getProperty(cycleModelOrderGroups))",
        "new GroupModelOrderCalculator()": "GroupModelOrderCalculator()",
        "boolean enforceGroupModelOrder": "bool enforceGroupModelOrder",
        "InternalProperties.MODEL_ORDER": "modelOrder",
        "int modelOrder = enforceGroupModelOrder": "int candidateOrder = enforceGroupModelOrder",
        "minimumModelOrder > modelOrder": "minimumModelOrder > candidateOrder",
        "minimumModelOrder = modelOrder": "minimumModelOrder = candidateOrder",
        "this.indeg = null": "indeg = _empty",
        "this.outdeg = null": "outdeg = _empty",
        "this.mark = null": "mark = _empty",
    }
    method = re.sub(r"layeredGraph.getProperty\(\s*LayeredOptions.CONSIDER_MODEL_ORDER_GROUP_MODEL_ORDER_CB_GROUP_ORDER_STRATEGY\) == GroupOrderStrategy.ENFORCED",
                    "layeredGraph.getProperty(cycleEnforceGroupOrder)", method)
    for old, new in substitutes.items():
        method = method.replace(old, new)
    for private in ["layeredGraph", "mark", "indeg", "outdeg", "sources", "sinks", "random", "updateNeighbors",
                    "chooseNodeWithMaxOutflow", "dispose"]:
        method = re.sub(r"\b" + private + r"\b", "_" + private, method)
    # Keep the Java field and parameter distinct for the graph used by the subclass.
    method = method.replace("void process(LGraph _layeredGraph)", "void process(LGraph graph)")
    if name == "process":
        method = method.replace("_layeredGraph", "graph").replace("this.graph = graph;", "_layeredGraph = graph;")
    return re.sub(r"\n\s*\n", "\n", method)


def generate(sources):
    greedy, ordered = sources
    licenses = [re.sub(r"[ \t]+$", "", s[:s.index("*/") + 2], flags=re.M) for s in sources]
    return f"""{licenses[0]}
{licenses[1]}
// Generated from the ELK Layered 0.12.2 greedy cycle breakers.
import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import '../cycle_edge_reversal.dart';
import '../cycle_int.dart';
import '../java_random.dart';
import '../lgraph.dart';
import '../p3_layer_sweep_crossing_minimizer.dart' show modelOrder;
import '../phase.dart';
import '../property.dart';
import 'ordered_cycle_breakers.dart';

const cycleBreakingRandom = Property<JavaRandom?>('p1.random');

class GeneratedGreedyCycleBreaker implements ILayoutProcessor {{
  GeneratedGreedyCycleBreaker({{JavaRandom? random}}) : _givenRandom = random;

  final JavaRandom? _givenRandom;
  late JavaRandom _random;
  late LGraph _layeredGraph;
  static final _empty = Int32List(0);
  late Int32List _indeg, _outdeg, _mark;
  final _sources = ListQueue<LNode>();
  final _sinks = ListQueue<LNode>();

  JavaRandom _randomForGraph(LGraph graph) {{
    final existing = _givenRandom ?? graph.getProperty(cycleBreakingRandom);
    if (existing != null) return existing;
    final random = JavaRandom(1);
    graph.setProperty(cycleBreakingRandom, random);
    return random;
  }}

  @override
  {translate(greedy, 'process')}

  {translate(greedy, 'chooseNodeWithMaxOutflow')}

  {translate(greedy, 'updateNeighbors')}

  {translate(greedy, 'dispose')}
}}

class GeneratedGreedyModelOrderCycleBreaker extends GeneratedGreedyCycleBreaker {{
  GeneratedGreedyModelOrderCycleBreaker({{super.random}});

  @override
  {translate(ordered, 'chooseNodeWithMaxOutflow')}
}}
"""


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("sources_jar", type=Path)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    with ZipFile(args.sources_jar) as jar:
        sources = []
        for name, digest in HASHES.items():
            raw = jar.read(JAVA_DIR + name + ".java")
            if sha256(raw).hexdigest() != digest:
                raise ValueError(f"Unexpected Java source for {name}")
            sources.append(raw.decode())
    with TemporaryDirectory() as work:
        result = Path(work) / OUTPUT.name
        result.write_text(generate(sources))
        subprocess.run(["dart", "format", "--language-version=3.12", str(result)], check=True)
        generated = result.read_bytes()
    if args.check:
        if OUTPUT.read_bytes() != generated:
            raise SystemExit(f"Generated output differs from {OUTPUT}")
    else:
        OUTPUT.write_bytes(generated)


if __name__ == "__main__":
    main()
