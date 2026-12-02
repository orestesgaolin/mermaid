"""Generate the active orthogonal north/south processors from ELK 0.12.2."""

import argparse
import hashlib
from pathlib import Path
import re
import subprocess
import tempfile
import zipfile

HERE = Path(__file__).resolve().parent
TARGET = (
    HERE.parents[3] / "packages/elk/lib/src/layered/generated/north_south_ports.dart"
)
FILES = {
    "NorthSouthPortPreprocessor": "c81e56e30fd10ce0cd475b20083e4e13a2cdb73e7fcb61e409a6332a273ec508",
    "NorthSouthPortPostprocessor": "e22580071b9097b5f47909934ff9fbb990924bb1a5ed47ad18f07b1553dc9231",
}
HEADER = """
import '../intermediate_edges.dart' show junctionPoints;
import '../intermediate_ports.dart' show PortConstraints, portConstraints, portDummy;
import '../lgraph.dart';
import '../phase.dart';
import '../property.dart';
import '../p3_layer_sweep_crossing_minimizer.dart' show barycenterAssociates, considerModelOrder, ModelOrderStrategy;
import '../port_distribution.dart' show northSouthOriginPort;
import 'forster_constraint_resolver.dart' show inLayerLayoutUnit, inLayerSuccessors;

const northSouthNodeOrigin = Property<Object?>('northSouthNodeOrigin');
const northSouthCrossingHint = Property<int>('crossingHint', 0);
const allowNorthSouthPortSwitch = Property<bool>('allowNonFlowPortsToSwitchSides', false);

void _successor(LNode node, LNode successor) {
  final list = node.getProperty(inLayerSuccessors);
  if (list == null) {
    node.setProperty(inLayerSuccessors, [successor]);
  } else {
    list.add(successor);
  }
}

void _insert(LNode node, int index, Layer layer) {
  node.layer = layer;
  layer.nodes.insert(index, node);
}
"""


def block(s, start):
    i = s.index("{", start)
    depth = 1
    for end in range(i + 1, len(s)):
        depth += (s[end] == "{") - (s[end] == "}")
        if depth == 0:
            return i, end
    raise ValueError("Unclosed Java block")


def condition(s, prefix, keep):
    pos = s.index(prefix)
    a, b = block(s, pos)
    true = s[a + 1 : b]
    alt = re.match(r"\s*else\s*\{", s[b + 1 :])
    false = ""
    if alt:
        c, d = block(s, b + 1)
        false = s[c + 1 : d]
        b = d
    return s[:pos] + (true if keep else false) + s[b + 1 :]


def body(source, name):
    pos = re.search(r"(?:private|public) [\w<>]+ " + name + r"\(", source).start()
    a, b = block(source, pos)
    return source[a + 1 : b]


PRE = {
    "process": "void process(LGraph layeredGraph)",
    "sortPortList": "void sortPortList(LNode node)",
    "modelOrderNorthSouthInputReversing": "List<LPort> modelOrderNorthSouthInputReversing(List<LPort> portList, LNode node)",
    "createDummyNodes": "void createDummyNodes(LGraph layeredGraph, List<LPort> ports, List<LNode> dummyNodes, List<LNode>? opposingSideDummyNodes, List<LNode> barycenterAssociates)",
    "createDummyNode": "LNode createDummyNode(LGraph layeredGraph, LPort? inPort, LPort? outPort, List<LNode> dummyNodes)",
    "createSameSideSelfLoopDummyNode": "void createSameSideSelfLoopDummyNode(LGraph layeredGraph, LEdge selfLoop, List<LNode> dummyNodes)",
    "createNorthSouthSelfLoopDummyNodes": "void createNorthSouthSelfLoopDummyNodes(LGraph layeredGraph, LEdge selfLoop, List<LNode> northDummyNodes, List<LNode> southDummyNodes, PortSide portSide)",
}
POST = {
    "process": "void process(LGraph layeredGraph)",
    "processInputPort": "void processInputPort(LPort inputPort, bool addJunctionPoints)",
    "processOutputPort": "void processOutputPort(LPort outputPort, bool addJunctionPoints)",
    "processSelfLoop": "void processSelfLoop(LNode dummy)",
}


def convert(s, name, pre):
    s = re.sub(r"monitor\.(begin|done)\([^;]*;", "", s)
    if name == "createDummyNodes":
        s = condition(s, "if (USE_NEW_APPROACH)", True)
    if name == "process" and pre:
        for i in range(2):
            s = condition(s, "if (!USE_NEW_APPROACH)", False)
    if name == "process" and not pre:
        s = re.sub(r"EdgeRouting routing = [^;]*;", "", s)
        pos = s.index("if (routing == EdgeRouting.SPLINES)")
        _, end = block(s, pos)
        s = s[:pos] + s[end + 1 :].lstrip().removeprefix("else ")
        # Java walks consecutive port pairs to check that all origins are identical.
        a = s.index("boolean sameOriginPort;")
        pos = s.index("for (LPort port :", a)
        s = (
            s[:a]
            + """final sameOriginPort = node.ports.length >= 2 && node.ports.every((p) =>
            p.getProperty(northSouthOriginPort) == node.ports.first.getProperty(northSouthOriginPort));
        """
            + s[pos:]
        )
    s = re.sub(r"\s+", " ", s).strip()
    for j, d in {
        "switch (port.getSide()) {": "switch (port.getSide()) { case PortSide.undefined: break;",
        "new LNode(": "LNode(",
        "new KVectorChain()": "KVectorChain()",
        "new KVector(x, y)": "KVector(x, y)",
        "layer : layeredGraph": "layer : layeredGraph.layers",
        "LGraphUtil.toNodeArray(layer.getNodes())": "layer.nodes.toList()",
        "LNode[]": "List<LNode>",
        "LEdge[]": "List<LEdge>",
        "PortSide.NORTH": "PortSide.north",
        "PortSide.SOUTH": "PortSide.south",
        "PortSide.EAST": "PortSide.east",
        "PortSide.WEST": "PortSide.west",
        "NodeType.NORMAL": "NodeType.normal",
        "NodeType.NORTH_SOUTH_PORT": "NodeType.northSouthPort",
        "PortConstraints.FIXED_POS": "PortConstraints.fixedPos",
        "LayeredOptions.PORT_CONSTRAINTS": "portConstraints",
        "LayeredOptions.CONSIDER_MODEL_ORDER_STRATEGY": "considerModelOrder",
        "OrderingStrategy.NONE": "ModelOrderStrategy.none",
        "InternalProperties.IN_LAYER_LAYOUT_UNIT": "inLayerLayoutUnit",
        "InternalProperties.BARYCENTER_ASSOCIATES": "_associatesKey",
        "InternalProperties.CROSSING_HINT": "northSouthCrossingHint",
        "InternalProperties.PORT_DUMMY": "portDummy",
        "LayeredOptions.ALLOW_NON_FLOW_PORTS_TO_SWITCH_SIDES": "allowNorthSouthPortSwitch",
        "getProperty(InternalProperties.ORIGIN) instanceof LEdge": "getProperty(northSouthNodeOrigin) is LEdge",
        "getPorts().size()": "ports.length",
        "getPorts().get(0)": "ports.first",
        ".getPorts()": ".ports",
        ".getSource()": ".source!",
        ".getTarget()": ".target!",
        ".getGraph()": ".graph",
        ".getNode()": ".node",
        ".getType()": ".type",
        ".getIncomingEdges()": ".incomingEdges",
        ".getOutgoingEdges()": ".outgoingEdges",
        ".getSide()": ".side",
        ".getPosition()": ".position",
        ".getAbsoluteAnchor()": ".absoluteAnchor",
        ".isSideFixed()": ".isSideFixed",
        ".isOrderFixed()": ".isOrderFixed",
        ".isEmpty()": ".isEmpty",
        ".size()": ".length",
        ".getBendPoints()": ".bendPoints",
        "case EAST:": "case PortSide.east:",
        "case WEST:": "case PortSide.west:",
        "case NORTH:": "case PortSide.north:",
        "case SOUTH:": "case PortSide.south:",
        ".ordinal()": ".index",
        "Collections.sort(node.ports, (port1, port2) -> {": "final initial = {for (var i = 0; i < node.ports.length; i++) node.ports[i]: i}; node.ports.sort((port1, port2) {",
        "return 0;": "return initial[port1]! - initial[port2]!;",
        "LinkedList<LPort>": "List<LPort>",
        "Lists.newLinkedList()": "[]",
        "Lists.newArrayList()": "[]",
        "new List<LPort>()": "[]",
        "Lists.reverse(incoming).addAll(outgoing)": "incoming.insertAll(0, outgoing.reversed)",
        "portList.addFirst(port)": "portList.insert(0, port)",
        "Iterables.addAll(portList, node.getPorts(PortSide.north))": "portList.addAll(node.ports.where((p) => p.side == PortSide.north))",
        "node.getPorts(PortSide.south)": "node.ports.where((p) => p.side == PortSide.south)",
        "dummy.setLayer(insertPoint, layer)": "_insert(dummy, insertPoint, layer)",
        "dummy.setLayer(++pointer, layer)": "_insert(dummy, ++pointer, layer)",
        "dummy.getProperty(InternalProperties.IN_LAYER_SUCCESSOR_CONSTRAINTS).add( successor)": "_successor(dummy, successor)",
        "predecessor.getProperty(InternalProperties.IN_LAYER_SUCCESSOR_CONSTRAINTS).add( dummy)": "_successor(predecessor, dummy)",
        "northDummyNodes.add(0, northDummy)": "northDummyNodes.insert(0, northDummy)",
        "dummyNodes, opposingSideDummyNodes, PortSide.east": "dummyNodes, opposingSideDummyNodes!, PortSide.east",
        "(LPort) dummyPort.getProperty(InternalProperties.ORIGIN)": "dummyPort.getProperty(northSouthOriginPort)!",
        "node.setLayer(null);": "layer.nodes.remove(node); node.layer = null;",
        "(LEdge) dummy.getProperty(InternalProperties.ORIGIN)": "dummy.getProperty(northSouthNodeOrigin) as LEdge",
        ".iterator().next()": ".first",
        ".bendPoints.addFirst(x, y)": ".bendPoints.points.insert(0, KVector(x, y))",
        ".bendPoints.addLast(x, y)": ".bendPoints.add(KVector(x, y))",
        "LayeredOptions.JUNCTION_POINTS": "_junctionsKey",
        "KVectorChain junctionPoints": "KVectorChain? junctionPoints",
    }.items():
        s = s.replace(j, d)
    s = re.sub(r"for \((?:Layer|LNode|LPort|LEdge) (\w+) : ", r"for (final \1 in ", s)
    s = re.sub(r"new ArrayList<\w+>\(ports.length\)", "[]", s)
    s = re.sub(r"LGraphUtil.toEdgeArray\(([^()]*)\)", r"\1.toList()", s)
    s = re.sub(
        r"\.set(Type|Target|Source|Side)\(([^()]*?)\);",
        lambda m: "." + m[1].lower() + " = " + m[2] + ";",
        s,
    )
    # A Java port has a nullable owner and registers itself when setNode is called.
    owners = dict(re.findall(r"(\w+)\.setNode\((\w+)\);", s))
    for port, node in owners.items():
        s = s.replace(f"{port} = new LPort()", f"{port} = LPort({node})").replace(
            f"{port}.setNode({node});", f"{node}.ports.add({port});"
        )
    s = re.sub(
        r"(\w+)\.setProperty\(InternalProperties.ORIGIN,",
        lambda m: (
            m[1]
            + ".setProperty("
            + ("northSouthOriginPort" if "Port" in m[1] else "northSouthNodeOrigin")
            + ","
        ),
        s,
    )
    s = re.sub(
        r"\(LPort\) (\w+)\.getProperty\(InternalProperties.ORIGIN\)",
        r"\1.getProperty(northSouthOriginPort)!",
        s,
    )
    s = re.sub(
        r"dummy.getPorts\((PortSide.\w+)\).first",
        r"dummy.ports.firstWhere((p) => p.side == \1)",
        s,
    )
    s = re.sub(r"new KVector\((\w+.node.position)\)", r"\1.clone()", s)
    s = (
        s.replace("boolean ", "bool ")
        .replace("bool in =", "bool hasInput =")
        .replace("bool out =", "bool hasOutput =")
        .replace("(in && out)", "(hasInput && hasOutput)")
        .replace("(in)", "(hasInput)")
        .replace("(out)", "(hasOutput)")
    )
    s = re.sub(r"assert !\((.*?)\);", r"assert(!(\1));", s)
    s = re.sub(r"assert dummy.ports.length >= 1;", "assert(dummy.ports.isNotEmpty);", s)
    return s


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("sources_jar", type=Path)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    with zipfile.ZipFile(args.sources_jar) as jar:
        pieces = []
        for cls, digest in FILES.items():
            raw = jar.read("org/eclipse/elk/alg/layered/intermediate/" + cls + ".java")
            if hashlib.sha256(raw).hexdigest() != digest:
                raise ValueError("Unexpected ELK source: " + cls)
            source = raw.decode()
            if not pieces:
                pieces = [
                    "\n".join(
                        line.rstrip()
                        for line in source[: source.index("*/") + 2].splitlines()
                    ),
                    "// Generated from ELK 0.12.2 by north_south/generate.py.",
                    HEADER,
                    "const _associatesKey = barycenterAssociates; const _junctionsKey = junctionPoints;",
                ]
            source = re.sub(r"/\*.*?\*/|//[^\n]*", "", source, flags=re.S)
            pre = cls.endswith("Preprocessor")
            pieces.append(f"class {cls} implements ILayoutProcessor {{")
            for name, signature in (PRE if pre else POST).items():
                if name == "process":
                    pieces.append("@override")
                pieces.extend(
                    [signature + " {", convert(body(source, name), name, pre), "}"]
                )
            pieces.append("}")
        code = "\n".join(pieces)
    with tempfile.TemporaryDirectory() as tmp:
        out = Path(tmp) / TARGET.name
        out.write_text(code)
        subprocess.run(["dart", "format", "--language-version=3.12", out], check=True)
        if args.check:
            if out.read_bytes() != TARGET.read_bytes():
                raise SystemExit("Generated north/south processors differ")
        else:
            TARGET.write_bytes(out.read_bytes())


if __name__ == "__main__":
    main()
