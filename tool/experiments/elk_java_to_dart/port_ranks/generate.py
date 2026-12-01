"""Generate ELK 0.12.2 layer-total and node-relative port ranks from Java."""
import argparse
import hashlib
from pathlib import Path
import re
import subprocess
import tempfile
import zipfile

HERE = Path(__file__).resolve().parent
TARGET = HERE.parents[3] / "packages/elk/lib/src/layered/generated/port_ranks.dart"
SHA256 = "717516e34cbdb76a9d8723b2c0fc4fe1637ada7b5f4f2f8fb07d06aecbd20e88"
PREFIX = "org/eclipse/elk/alg/layered/p3order/"


def method(source, signature):
    source = re.sub(r"/\*.*?\*/|//[^\n]*", "", source, flags=re.DOTALL)
    start = source.index("{", source.index(signature))
    depth = 1
    for end in range(start + 1, len(source)):
        depth += (source[end] == "{") - (source[end] == "}")
        if depth == 0:
            return source[start + 1:end]
    raise ValueError(f"Unclosed Java method: {signature}")


def node_method(source, name):
    body = method(source, "protected float calculatePortRanks")
    # Only INPUT and OUTPUT are representable by the Dart boolean.
    body = re.sub(r'default:\s*throw new IllegalArgumentException\([^)]*\);', '', body)
    body = body.replace("float[] portRanks = getPortRanks();", "")
    body = body.replace("switch (type)", "switch (outputs)").replace("case INPUT:", "case false:").replace("case OUTPUT:", "case true:")
    body = body.replace("for (LPort port : node.getPorts())", "for (final port in node.ports)")
    for kind, adjacency in (("INPUT", "incomingEdges"), ("OUTPUT", "outgoingEdges")):
        body = body.replace(f"for (LPort port : node.getPorts(PortType.{kind})) {{",
                            f"for (final port in node.ports) {{\nif (port.{adjacency}.isEmpty) continue;")
    body = body.replace("!port.getIncomingEdges().isEmpty()", "port.incomingEdges.isNotEmpty")
    body = body.replace("!port.getOutgoingEdges().isEmpty()", "port.outgoingEdges.isNotEmpty")
    body = body.replace("port.getSide() == PortSide.NORTH", "port.side == PortSide.north")
    body = body.replace("portRanks[", "ranks[").replace("1.0f", "1.0")
    # Round each Java float operation, including the intermediate results of nested expressions.
    body = body.replace("northInputCount * incr", "_f32(northInputCount * incr)")
    body = body.replace("rankSum + 1 - incr", "_f32(rankSum + 1) - incr")
    body = re.sub(r"float (\w+) = ([^;]+);", r"double \1 = _f32(\2);", body)
    body = body.replace("rankSum + pos;", "_f32(rankSum + pos);")
    body = re.sub(r"(restPos|northPos)--;", r"\1 = _f32(\1 - 1);", body)
    body = re.sub(r"(restPos|northPos|pos) ([-+])= incr;", r"\1 = _f32(\1 \2 incr);", body)
    body = re.sub(r"return (inputCount|pos);", r"return \1.toDouble();", body)
    return f"double {name}(LNode node, double rankSum, bool outputs) {{\n{body}\n}}"


def generate(jar):
    with zipfile.ZipFile(jar) as archive:
        def read(name):
            return archive.read(PREFIX + name + ".java").decode()
        abstract = read("AbstractBarycenterPortDistributor")
        layer_total = read("LayerTotalPortDistributor")
        node_relative = read("NodeRelativePortDistributor")
    notices = [s[:s.index("*/") + 2] for s in (abstract, layer_total, node_relative)]
    out = ["\n".join(line.rstrip() for line in n.splitlines()) for n in dict.fromkeys(notices)]
    out.append("""// Generated from Eclipse ELK 0.12.2 by port_ranks/generate.py.
import 'dart:typed_data';

import '../lgraph.dart';

class PortRanker {
  PortRanker(this.ranks, {required this.nodeRelative});
  final List<double> ranks;
  final bool nodeRelative;
  static final _scratch = Float32List(1);
  static double _f32(double value) {
    _scratch[0] = value;
    return _scratch[0];
  }
""")
    loop = method(abstract, "public final void calculatePortRanks")
    loop = loop.replace("float consumedRank", "double consumedRank")
    loop = loop.replace("consumedRank += calculatePortRanks(layer[nodeIx], consumedRank, portType);",
                        "final node = layer[nodeIx];\n"
                        "final step = nodeRelative ? _nodeRelative(node, consumedRank, outputs) : _layerTotal(node, consumedRank, outputs);\n"
                        "consumedRank = _f32(consumedRank + step);")
    out.append("void calculate(List<LNode> layer, bool outputs) {" + loop + "}")
    out.extend([node_method(layer_total, "_layerTotal"), node_method(node_relative, "_nodeRelative"), "}\n"])
    return "\n".join(out)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("sources", type=Path)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    if hashlib.sha256(args.sources.read_bytes()).hexdigest() != SHA256:
        raise ValueError("Expected ELK Layered 0.12.2 Maven sources")
    with tempfile.TemporaryDirectory() as work:
        source = Path(work) / TARGET.name
        source.write_text(generate(args.sources))
        subprocess.run(["dart", "format", "--language-version=3.12", source], check=True)
        if args.check:
            if source.read_bytes() != TARGET.read_bytes():
                raise RuntimeError(f"Generated ranks differ from {TARGET}")
        else:
            TARGET.write_bytes(source.read_bytes())
