"""Generate hierarchical boundary-port sizing and positioning from Java ELK."""
import argparse
import hashlib
from pathlib import Path
import re
import subprocess
import tempfile
import zipfile

HERE = Path(__file__).resolve().parent
OUT = HERE.parents[3] / "packages/elk/lib/src/layered/generated/hierarchy_ports.dart"
PKG = "org/eclipse/elk/alg/layered/intermediate/"
SOURCES = {
    "HierarchicalPortDummySizeProcessor": "af2f7fb9b18fd0746f9436bd7089e3aee4ede05a16f0d02938b6f1384ca86611",
    "HierarchicalPortPositionProcessor": "6643b4ecf3f8cc3a67ab2dbe44fccc099febdcfb528c8272f749333ea382e224",
}
HEADER = """
import '../intermediate_ports.dart' show PortConstraints, portConstraints, extPortSide;
import '../intermediate_sizing.dart' show portRatioOrPosition;
import '../lgraph.dart';
import '../phase.dart';
import '../property.dart';

const hierarchyPortAnchor = Property<KVector?>('hierarchy.portAnchor');
const _betweenEdges = Property<double>('p5.spacing.edgeEdge', 10.0);
const _alignment = Property<int>('p5.alignment', 0);
"""

def methods(java):
    for match in re.finditer(r"(public|private) void (\w+)\(([^)]*)\)\s*\{", java):
        start = match.end()
        depth = 1
        for end in range(start, len(java)):
            depth += (java[end] == "{") - (java[end] == "}")
            if not depth:
                yield match[2], match[3], java[start:end]
                break
        else:
            raise ValueError(f"Unclosed Java method {match[2]}")

def translate(text):
    text = re.sub(r"monitor\.(begin|done)\([^;]*;", "", text)
    for old, new in {
        ", final IElkProgressMonitor monitor": "",
        "final ": "", "boolean ": "bool ",
        "Lists.newArrayList()": "<LNode>[]",
        " : ": " in ",
        "layer in layeredGraph)": "layer in layeredGraph.layers)",
        "node in layer)": "node in layer.nodes)",
        ".getLayers()": ".layers", ".getType()": ".type",
        "NodeType.EXTERNAL_PORT": "NodeType.externalPort",
        "LayeredOptions.SPACING_EDGE_EDGE_BETWEEN_LAYERS": "_betweenEdges",
        "InternalProperties.EXT_PORT_SIDE": "_externalSide",
        "LayeredOptions.PORT_CONSTRAINTS": "portConstraintsKey",
        "InternalProperties.PORT_RATIO_OR_POSITION": "portRatioOrPosition",
        "LayeredOptions.ALIGNMENT, Alignment.CENTER": "_alignment, 3",
        ".getPorts(PortSide.EAST)": ".ports.where((p) => p.side == PortSide.east)",
        ".getSize()": ".size", ".getPosition()": ".position",
        ".size()": ".length", "layers.get(0)": "layers.first",
        "layers.get(layers.length - 1)": "layers.last",
        ".isRatioFixed()": ".isRatioFixed", ".isPosFixed()": ".isPosFixed",
        "PortConstraints.FIXED_RATIO": "PortConstraints.fixedRatio",
        "layeredGraph.getActualSize().y": "(layeredGraph.size.y + layeredGraph.padding.top + layeredGraph.padding.bottom)",
        "node.getProperty(LayeredOptions.PORT_ANCHOR).y": "(node.getProperty(hierarchyPortAnchor)?.y ?? 0.0)",
        "node.borderToContentAreaCoordinates(false, true)": "node.position.y = node.position.y - layeredGraph.padding.top - layeredGraph.offset.y",
        "PortSide.NORTH":"PortSide.north", "PortSide.SOUTH":"PortSide.south",
        "PortSide.WEST":"PortSide.west", "PortSide.EAST":"PortSide.east",
    }.items():
        text = text.replace(old, new)
    return text

def generate(jar):
    result = []
    for name, digest in SOURCES.items():
        raw = jar.read(PKG + name + ".java")
        if hashlib.sha256(raw).hexdigest() != digest:
            raise ValueError(f"Unexpected {name} source")
        java = raw.decode()
        if not result:
            result.extend(["\n".join(line.rstrip() for line in java.split("*/", 1)[0].splitlines())+"*/",
                           "// Generated from ELK Layered 0.12.2.", HEADER, "const portConstraintsKey = portConstraints;\nconst _externalSide = extPortSide;"])
        java = re.sub(r"/\*.*?\*/|//[^\n]*", "", java, flags=re.S)
        result.append(f"class {name} implements ILayoutProcessor {{")
        for method, args, body in methods(java):
            if method == "process": result.append("@override")
            result.append(f"void {method}({translate(args)}) {{ {translate(body)} }}")
        result.append("}")
    return "\n".join(result)

if __name__ == "__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("sources", type=Path)
    parser.add_argument("--check", action="store_true")
    args=parser.parse_args()
    with zipfile.ZipFile(args.sources) as jar, tempfile.TemporaryDirectory() as tmp:
        output = Path(tmp) / OUT.name
        output.write_text(generate(jar))
        subprocess.run(["dart","format","--language-version=3.12",output],check=True)
        if args.check:
            if output.read_bytes() != OUT.read_bytes(): raise ValueError("Hierarchy regeneration differs")
        else: OUT.write_bytes(output.read_bytes())
