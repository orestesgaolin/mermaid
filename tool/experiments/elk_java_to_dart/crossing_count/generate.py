"""Translate the two port-scan methods from ELK's CrossingsCounter to Dart."""
import argparse
import hashlib
from pathlib import Path
import re
import subprocess
import tempfile
import zipfile


SOURCE = "org/eclipse/elk/alg/layered/p3order/counting/CrossingsCounter.java"
SHA256 = "bef379c241474ad90f3279525db9362a5caacaffc72c90de7139a6f9da20c96a"
TARGET = (Path(__file__).resolve().parents[4] /
          "packages/elk/lib/src/layered/generated/crossing_count.dart")


def method(source, name):
    """Extract one method, including nested loops and conditions."""
    signature = re.search(r"private (?:boolean|int|LPort) " + name + r"\([^)]*\) \{", source)
    if signature is None:
        raise ValueError(f"Missing Java method {name}")
    depth = 1
    for brace in re.finditer(r"[{}]", source[signature.end():]):
        depth += 1 if brace.group() == "{" else -1
        if depth == 0:
            return source[signature.start():signature.end() + brace.end()]
    raise ValueError(f"Unclosed Java method {name}")


def translate(source):
    license_header = "\n".join(line.rstrip() for line in source[:source.index("*/") + 2].splitlines())
    methods = "\n\n".join(method(source, name) for name in (
        "countCrossingsOnPorts", "countInLayerCrossingsOnPorts",
        "isInLayer", "positionOf", "otherEndOf",
    ))
    rules = {
        "private ": "",
        "boolean ": "bool ",
        "final Iterable<LPort> ports)": "Iterable<LPort> ports, BinaryIndexedTree indexTree)",
        "final LPort ": "LPort ",
        "final LEdge ": "LEdge ",
        "for (LPort port : ports)": "for (final port in ports)",
        "for (LEdge edge : port.getConnectedEdges())": "for (final edge in _edgesOf(port))",
        "ends.push(": "_ends.add(",
        "!ends.isEmpty()": "_ends.isNotEmpty",
        "ends.pop()": "_ends.removeLast()",
        "Layer sourceLayer": "final sourceLayer",
        "Layer targetLayer": "final targetLayer",
        ".getSource()": ".source!",
        ".getTarget()": ".target!",
        ".getNode()": ".node",
        ".getLayer()": ".layer",
        "isInLayer(": "_isInLayer(",
        "positionOf(": "_positionOf(",
        "otherEndOf(": "_otherEndOf(",
    }
    for old, new in rules.items():
        methods = methods.replace(old, new)
    # Java's return value is a signed 32-bit int. The counts only accumulate.
    methods = methods.replace("return crossings;", "return crossings.toSigned(32);")
    return f"""{license_header}
// Generated from ELK Layered 0.12.2 CrossingsCounter.java.
import '../lgraph.dart';
import 'binary_indexed_tree.dart';

class CrossingCount {{
  CrossingCount(this.portPositions);
  final List<int> portPositions;
  final _ends = <int>[];

  // Most layered ports have edges in one direction. Reuse that list when
  // counting crossings. Mixed ports retain incoming-then-outgoing ordering.
  Iterable<LEdge> _edgesOf(LPort port) {{
    if (port.incomingEdges.isEmpty) return port.outgoingEdges;
    if (port.outgoingEdges.isEmpty) return port.incomingEdges;
    return port.connectedEdges;
  }}

{methods}
}}
"""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("sources_jar", type=Path)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    with zipfile.ZipFile(args.sources_jar) as archive:
        source = archive.read(SOURCE)
    if hashlib.sha256(source).hexdigest() != SHA256:
        raise ValueError("Unexpected ELK 0.12.2 CrossingsCounter.java source hash")
    with tempfile.TemporaryDirectory() as work:
        result = Path(work) / TARGET.name
        result.write_text(translate(source.decode()), encoding="utf-8")
        subprocess.run(["dart", "format", "--language-version=3.12", result], check=True)
        generated = result.read_bytes()
    if args.check:
        if TARGET.read_bytes() != generated:
            raise SystemExit(f"Generated output differs from {TARGET}")
    else:
        TARGET.write_bytes(generated)


if __name__ == "__main__":
    main()
