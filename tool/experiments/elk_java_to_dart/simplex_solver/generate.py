"""Generate the P2 network simplex solver from the ELK 0.12.2 common module."""
import argparse
import hashlib
from pathlib import Path
import re
import subprocess
import tempfile


PACKAGE = Path("plugins/org.eclipse.elk.alg.common/src/org/eclipse/elk/alg/common/networksimplex")
OUTPUT = Path(__file__).resolve().parents[4] / "packages/elk/lib/src/layered/generated/network_simplex.dart"
HASHES = {
    "NetworkSimplex": "d23d8e0f9c897c492b3b00676c7d2d8ae3b9ee94c24b3f902467f79ec569173d",
    "NEdge": "b65a7ce25f7b8c0d8214eabdc37263591fa74219ede0cf8ce886768b3693a0f3",
    "NNode": "35cdb28900d391391e244d60da83aeca30d40b5e1ab5b4ea152cdc751f0f2717",
    "NGraph": "ca1a25b1ce17c11a4b253754ce095617b7ffc2822959642f4f2355a351ab090d",
}

# The P2 adapter uses a typed origin and Dart construction instead of builders.
# As in NNode.getConnectedEdges, incident edges keep incoming-then-outgoing order.
GRAPH = """
import 'dart:collection';
import 'dart:math' as math;


class NGraph {
  final nodes = <NNode>[];
  // COMPONENT_METHODS
}

class NNode {
  NNode(NGraph graph, this.origin) { graph.nodes.add(this); }
  final Object? origin;
  int layer = 0;
  int _internalId = 0;
  bool _treeNode = false;
  final _unknownCutvalues = <NEdge>[];
  final _incoming = <NEdge>[];
  final _outgoing = <NEdge>[];
  List<NEdge>? _cachedEdges;

  List<NEdge> get _connected => _cachedEdges ??= [..._incoming, ..._outgoing];
  void _attachIncoming(NEdge e) { _incoming.add(e); _cachedEdges = null; }
  void _attachOutgoing(NEdge e) { _outgoing.add(e); _cachedEdges = null; }
  void _detachIncoming(NEdge e) { _incoming.remove(e); _cachedEdges = null; }
  void _detachOutgoing(NEdge e) { _outgoing.remove(e); _cachedEdges = null; }
}

class NEdge {
  NEdge(this.source, this.target, {this.delta = 1, num weight = 1}) : weight = weight.toDouble() {
    if (identical(source, target)) {
      throw ArgumentError('Network simplex does not accept self-loops');
    }
    source._attachOutgoing(this);
    target._attachIncoming(this);
  }
  final NNode source, target;
  final int delta;
  double weight;
  int _internalId = 0;
  bool _treeEdge = false;
"""

STATE = """
class NetworkSimplex {
  NetworkSimplex(this.graph, {
    this.iterationLimit = 0x7fffffff, this.previousLayering, this.balance = false,
  });
  final NGraph graph;
  final int iterationLimit;
  final List<int>? previousLayering;
  final bool balance;
  List<NEdge> _edges = [];
  Set<NEdge> _treeEdges = {};
  List<NNode> _sources = [];
  List<bool> _edgeVisited = [];
  List<double> _cutvalue = [];
  List<int> _poID = [], _lowestPoID = [];
  int _postOrder = 0;
  List<(NNode, NEdge)> _subtreeNodesStack = [];
"""


def java_method(source, name, args=r"[^)]*"):
    match = re.search(r"(?:private|public) [\w<>\[\], ]+ " + name + r"\(" + args + r"\)\s*\{", source)
    if not match:
        raise ValueError(f"Missing Java method {name}")
    depth = 1
    for brace in re.finditer(r"[{}]", source[match.end():]):
        depth += 1 if brace.group() == "{" else -1
        if not depth:
            return source[match.start():match.end() + brace.end()]
    raise ValueError(f"Unclosed Java method {name}")


METHODS = [
    "initialize", "dispose", "execute", "removeSubtrees", "reattachSubtrees", "feasibleTree",
    "layeringTopologicalNumbering", "minimalSpan", "tightTreeDFS", "minimalSlack", "postorderTraversal",
    "isInHead", "cutvalues", "leaveEdge", "enterEdge", "exchange", "normalize", "balance",
]


def translate(s):
    s = re.sub(r"(?:public|private|final) ", "", s)
    s = re.sub(r"\s*monitor\.(begin|done)\([^;]*\);", "", s)
    s = re.sub(r"for \((?:NNode|NEdge|int) (\w+) : ([^)]+)", r"for (var \1 in \2", s)
    s = re.sub(r"\b(new )?Pair<Integer, Integer>\(", "(", s)
    s = s.replace("Pair<Integer, Integer>", "(int, int)").replace("Pair<NNode, NEdge>", "(NNode, NEdge)")
    s = s.replace("Pair.of(node, edge)", "(node, edge)")
    primitives = {
        "boolean ": "bool ", "int[] ": "List<int> ", "IElkProgressMonitor monitor": "",
        ".getTarget()": ".target", ".getSource()": ".source",
        ".getIncomingEdges().add(": "._attachIncoming(", ".getOutgoingEdges().add(": "._attachOutgoing(",
        ".getIncomingEdges().remove(": "._detachIncoming(", ".getOutgoingEdges().remove(": "._detachOutgoing(",
        ".getConnectedEdges()": "._connected", ".getIncomingEdges()": "._incoming",
        ".getOutgoingEdges()": "._outgoing", ".getOther(": "._other(", ".size()": ".length",
        ".get(0)": ".first", ".iterator().next()": ".first", ".getFirst()": ".$1", ".getSecond()": ".$2",
        "Lists.newArrayList()": "[]", "Lists.newLinkedList(initialRootNodes)": "Queue<NNode>.of(initialRootNodes)",
        "Lists.newLinkedList()": "Queue<NNode>()", "LinkedList<NNode> roots": "Queue<NNode> roots",
        "new ArrayDeque<>()": "[]", ".push(": ".add(", ".pop()": ".removeLast()", ".poll()": ".removeFirst()",
        "Sets.newLinkedHashSetWithExpectedSize(edges.length)": "<NEdge>{}",
        "Arrays.fill(edgeVisited, false)": "edgeVisited.fillRange(0, edgeVisited.length, false)",
        "Math.": "math.", "Integer.MAX_VALUE": "0x7fffffff", "Integer.MIN_VALUE": "-0x80000000",
        "new IllegalArgumentException(": "ArgumentError(",
        "cutvalue == null || ": "", "NEdge e = leaveEdge()": "NEdge? e = leaveEdge()",
        "NEdge minSlackEdge = null": "NEdge? minSlackEdge", "NEdge replace = null": "NEdge? replace",
        "NNode opposite = null": "NNode opposite", "(int, int) range = null": "(int, int) range",
        "return minSlackEdge;": "return minSlackEdge!;", "return replace;": "return replace!;",
        "NEdge leaveEdge()": "NEdge? leaveEdge()", "boolean[]": "List<bool>",
        "previousLayeringNodeCounts": "previousLayering", "in previousLayering)": "in previousLayering!)",
        "NEdge edge = ": "final edge = ",
        "source.equals(edge.source)": "(source == edge.source)",
        "target.equals(edge.target)": "(target == edge.target)", "!edge.equals(toDetermine)": "edge != toDetermine",
        "node.equals(source)": "node == source", "edge.source.equals(node)": "edge.source == node",
        "source.equals(node)": "source == node", "edge.source.treeNode ^ edge.target.treeNode":
            "edge.source.treeNode != edge.target.treeNode",
        "bool removeSubtrees =": "bool pruneLeaves =", "if (removeSubtrees)": "if (pruneLeaves)",
        "!leafs.isEmpty()": "leafs.isNotEmpty", "!roots.isEmpty()": "roots.isNotEmpty",
        "!subtreeNodesStack.isEmpty()": "subtreeNodesStack.isNotEmpty",
    }
    for old, new in primitives.items():
        s = s.replace(old, new)
    for java, dart, initial in [("int", "int", "0"), ("double", "double", "0"), ("boolean", "bool", "false")]:
        s = re.sub(r"new " + java + r"\[([^\]]+)\]", rf"List<{dart}>.filled(\1, {initial})", s)
    s = re.sub(r"this\.(\w+) = null;", lambda m: m[1] + (" = {};" if m[1] == "treeEdges" else " = [];"), s)
    s = re.sub(r"\b(" + "|".join(METHODS[:2] + METHODS[3:]) + r")\(", r"_\1(", s)
    s = re.sub(r"\b(edges|treeEdges|sources|edgeVisited|postOrder|poID|lowestPoID|cutvalue|subtreeNodesStack"
               r"|internalId|treeNode|treeEdge|unknownCutvalues)\b", r"_\1", s)
    return s


def generate(sources):
    def plain(name):
        return re.sub(r"/\*.*?\*/", "", sources[name], flags=re.S)
    s = plain("NetworkSimplex")
    constants = []
    for java_type, name, dart_name in (("int", "REMOVE_SUBTREES_THRESH", "_removeSubtreesThreshold"),
                                      ("double", "FUZZY_ST_ZERO", "_fuzzySmallerThanZero")):
        value = re.search(rf"static final {java_type} {name} = ([^;]+);", s)[1]
        constants.append(f"static const {java_type} {dart_name} = {value};")
    methods = []
    for name in METHODS:
        args = r"final IElkProgressMonitor monitor" if name == "execute" else r"[^)]*"
        methods.append(translate(java_method(s, name, args)))
    methods = "\n\n".join(methods).replace("REMOVE_SUBTREES_THRESH", "_removeSubtreesThreshold")
    methods = methods.replace("FUZZY_ST_ZERO", "_fuzzySmallerThanZero")
    other = java_method(plain("NEdge"), "getOther").replace('public NNode getOther(final NNode some)',
                                                            'NNode _other(NNode some)')
    other = other.replace('new IllegalArgumentException("Node " + some + " not part of edge " + this)',
                          "ArgumentError('Node is not part of this edge')")
    headers = list(dict.fromkeys(source.split("*/", 1)[0].rstrip() + "*/" for source in sources.values()))
    header = "\n".join(line.rstrip() for block in headers for line in block.splitlines())
    components = []
    for name in ("makeConnected", "createArtificialRootAndConnect", "findConCompRepresentatives", "dfs"):
        text = java_method(plain("NGraph"), name)
        text = re.sub(r"\b(public |private |final )", "", text)
        for before, after in {
            "NNode makeConnected()": "NNode? makeConnected()",
            "NNode root = null;": "NNode? root;",
            "for (NNode ": "for (var ", "for (NEdge ": "for (var ", " : ": " in ",
            "internalId": "_internalId", "getConnectedEdges()": "_connected", "getOther(": "_other(",
            "nodes.size()": "nodes.length", "ccRep.size()": "ccRep.length",
            "Lists.newArrayList()": "[]", "boolean[]": "List<bool>",
            "new boolean[nodes.length]": "List<bool>.filled(nodes.length, false)", "Arrays.fill(mark, false);": "",
            "NNode.of().create(this)": "NNode(this, null)",
        }.items():
            text = text.replace(before, after)
        text = re.sub(r"NEdge\.of\(\)\s*\.delta\(0\)\s*\.weight\(0\)\s*\.source\(root\)\s*\.target\(src\)\s*\.create\(\);",
                      "NEdge(root, src, delta: 0, weight: 0);", text)
        components.append(text)
    graph = GRAPH.replace("// COMPONENT_METHODS", "\n".join(components))
    return (header + "\n// Generated from ELK 0.12.2 NetworkSimplex.java.\n"
            + graph + other + "\n}\n" + STATE + "\n".join(constants) + "\n" + methods + "\n}\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("upstream", type=Path)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    sources = {}
    for name, digest in HASHES.items():
        raw = (args.upstream / PACKAGE / (name + ".java")).read_bytes()
        if hashlib.sha256(raw).hexdigest() != digest:
            raise ValueError(f"Unexpected Java source for {name}")
        sources[name] = raw.decode()
    with tempfile.TemporaryDirectory() as work:
        result = Path(work) / OUTPUT.name
        result.write_text(generate(sources))
        subprocess.run(["dart", "format", "--language-version=3.12", result], check=True)
        generated = result.read_bytes()
    if args.check:
        if OUTPUT.read_bytes() != generated:
            raise SystemExit(f"Generated output differs from {OUTPUT}")
    else:
        OUTPUT.write_bytes(generated)


if __name__ == "__main__":
    main()
