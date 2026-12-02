"""Translate the north/south dummy and shared-port crossing counters from ELK."""
import argparse
import hashlib
from pathlib import Path
import re
import subprocess
import tempfile
import zipfile

PKG = "org/eclipse/elk/alg/layered/p3order/counting/"
OUT = Path(__file__).resolve().parents[4] / "packages/elk/lib/src/layered/generated"
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("sources_jar", type=Path)
parser.add_argument("--check", action="store_true")
args = parser.parse_args()


def load(name, sha):
    with zipfile.ZipFile(args.sources_jar) as jar:
        raw = jar.read((PKG + name + ".java").replace("counting/../", ""))
    if hashlib.sha256(raw).hexdigest() != sha:
        raise ValueError(f"Unexpected {name} source")
    text = raw.decode()
    return text[:text.index("*/") + 2], re.sub(r"/\*.*?\*/|//[^\n]*", "", text, flags=re.S)


def method(java, name):
    marker = re.search(r"(?:private|public) [\w<>\[\]]+ " + name + r"\(", java)
    start = java.index("{", marker.end()) + 1
    depth = 1
    for end in range(start, len(java)):
        depth += (java[end] == "{") - (java[end] == "}")
        if depth == 0:
            return re.sub(r"\s+", " ", java[start:end].strip())
    raise ValueError(name)


def save(name, code):
    p = OUT / name
    with tempfile.TemporaryDirectory() as temp:
        t = Path(temp)/name
        t.write_text("\n".join(line.rstrip() for line in code.splitlines()) + "\n")
        subprocess.run(["dart","format","--language-version=3.12",t],check=True)
        if args.check:
            if p.read_bytes() != t.read_bytes(): raise ValueError(p)
        else:
            p.write_bytes(t.read_bytes())


def map_body(text, rules):
    for old,new in rules.items():
        text = text.replace(old,new)
    return re.sub(r"for \((?:LNode|LPort|LEdge|Hyperedge|Pair<LPort, Integer>) (\w+) : ",r"for (final \1 in ",text)


header, java = load("CrossingsCounter","bef379c241474ad90f3279525db9362a5caacaffc72c90de7139a6f9da20c96a")
code = header + """
// Generated from ELK 0.12.2 CrossingsCounter.java.
import '../lgraph.dart';
import '../intermediate_ports.dart' show portDummy;
import '../port_distribution.dart' show northSouthOriginPort;
import 'forster_constraint_resolver.dart' show inLayerLayoutUnit;
import 'binary_indexed_tree.dart';

class NorthSouthCrossings {
  NorthSouthCrossings(this.portPositions);
  final List<int> portPositions;
  final ends = <int>[];
  late BinaryIndexedTree indexTree;
  Iterable<LPort> sidePorts(LNode node, PortSide side) =>
    node.ports.where((port) => port.side == side);

"""
for name, signature in {
    "countNorthSouthPortCrossingsInLayer":"int count(List<LNode> layer)",
    "countNorthSouthCrossingsOnPorts":"int countNorthSouthCrossingsOnPorts(Iterable<LPort> ports)",
    "initPositionsForNorthSouthCounting":"List<LPort> initPositionsForNorthSouthCounting(List<LNode> nodes)",
    "emptyStack":"int emptyStack(List<LNode> stack, List<LPort> ports, PortSide side, int startIndex)",
    "getNorthSouthPortsWithIncidentEdges":"Iterable<LPort> getNorthSouthPortsWithIncidentEdges(LNode node, PortSide side)",
    "isLayoutUnitChanged":"bool isLayoutUnitChanged(LNode? lastUnit, LNode node)",
    "positionOf":"int positionOf(LPort port)",
}.items():
    raw=method(java,name)
    body=map_body(raw,{
        "final List<Pair<LPort, Integer>> targetsAndDegrees = Lists.newArrayList()":"final targetsAndDegrees = <(LPort,int)>[]",
        "Lists.newArrayList()":"[]", "final Deque<LNode> stack = new ArrayDeque<>()":"final stack = <LNode>[]",
        "List<LPort> ports = []":"List<LPort> ports = []",
        "LNode lastLayoutUnit = null":"LNode? lastLayoutUnit",
        ".getNode()":".node",".getType()":".type",".getPorts()":".ports",".getDegree()":".degree",
        "LNode dummy = (LNode) port.getProperty(InternalProperties.PORT_DUMMY)":"final dummy = port.getProperty(portDummy)!",
        "assert dummy != null;":"",
        "dummy.ports.forEach(p -> targetsAndDegrees.add(Pair.of(p, p.degree)))":"for (final p in dummy.ports) { targetsAndDegrees.add((p,p.degree)); }",
        "port.node.ports.stream() .filter(p -> p != port).findFirst() .ifPresent(p -> targetsAndDegrees.add(Pair.of(p, p.degree)))":"for (final p in port.node.ports.where((p) => p != port).take(1)) { targetsAndDegrees.add((p,p.degree)); }",
        "LPort dummyPort = (LPort) port.getProperty(InternalProperties.ORIGIN)":"final dummyPort = port.getProperty(northSouthOriginPort)!",
        "Pair.of(dummyPort, port.degree)":"(dummyPort, port.degree)",
        ".getFirst()":".$1",".getSecond()":".$2","ends.push(":"ends.add(","ends.pop()":"ends.removeLast()","!ends.isEmpty()":"ends.isNotEmpty",
        "InternalProperties.IN_LAYER_LAYOUT_UNIT":"inLayerLayoutUnit","LNode unit = node.getProperty":"final unit = node.getProperty",
        "case NORMAL:":"case NodeType.normal:","case NORTH_SOUTH_PORT:":"case NodeType.northSouthPort:","case LONG_EDGE:":"case NodeType.longEdge:",
        "PortSide.WEST":"PortSide.west","PortSide.EAST":"PortSide.east","PortSide.SOUTH":"PortSide.south","PortSide.NORTH":"PortSide.north",
        "INDEXING_SIDE":"PortSide.west","STACK_SIDE":"PortSide.east",
        "current.getPortSideView(":"sidePorts(current,","dummy.getPortSideView(":"sidePorts(dummy,",
        "sidePorts(current,PortSide.east).forEach(p -> stack.push(current))":"for (final _ in sidePorts(current,PortSide.east)) { stack.add(current); }",
        "stack.push(":"stack.add(","stack.pop()":"stack.removeLast()","!stack.isEmpty()":"stack.isNotEmpty",
        ".get(0)":".first",".isEmpty()":".isEmpty",".size()":".length",
        "Iterables.filter(node.getPortSideView(side), p -> p.hasProperty(InternalProperties.PORT_DUMMY))":"sidePorts(node,side).where((p) => p.hasProperty(portDummy))",
        "case NodeType.northSouthPort: LPort":"case NodeType.northSouthPort: LPort",
        "new BinaryIndexedTree":"BinaryIndexedTree","++i":"i++","return crossings;":"return crossings.toSigned(32);",
        "break; } for (Pair":"break; default: break; } for (Pair",
        "default: }":"default: break; }",
    })
    code+=signature+"{"+body.replace("};","}")+"}\n"
save("north_south_crossings.dart",code+"}\n")

header,java = load("HyperedgeCrossingsCounter","56db471a99349375fb8673c01bc874b0369e43a9dc9ef53cdbe138312c035d38")
code=header+"""
// Generated from ELK 0.12.2 HyperedgeCrossingsCounter.java.
import 'dart:math' as math;
import '../lgraph.dart';

class _Hyperedge implements Comparable<_Hyperedge> {
  final edges = <LEdge>[];
  final ports = <LPort>[];
  int upperLeft = 0, upperRight = 0, lowerLeft = 0, lowerRight = 0;
  @override
  int compareTo(_Hyperedge other) {
"""
first=method(java,"compareTo")
code+=first.replace("this.hashCode() - other.hashCode()","hashCode - other.hashCode")+"}\n}\n"
code+="""
enum _CornerType {upper, lower}
class _Corner implements Comparable<_Corner> {
  _Corner(this.hyperedge, this.position, this.oppositePosition, this.type);
  final _Hyperedge hyperedge;
  final int position, oppositePosition;
  final _CornerType type;
  @override
  int compareTo(_Corner other) {
"""
code+=method(java[java.index("private static class HyperedgeCorner"):],"compareTo").replace(".hashCode()",".hashCode").replace("Type.UPPER","_CornerType.upper").replace("Type.LOWER","_CornerType.lower")+"}\n}\n"
code+="int countHyperedgeCrossings(List<LNode> leftLayer, List<LNode> rightLayer, List<int> portPos) {"
raw=method(java,"countCrossings")
rules={
    "ListIterator<LPort> portIter = node.getPorts().listIterator(node.getPorts().size()); while (portIter.hasPrevious()) { LPort port = portIter.previous();":"for (final port in node.ports.reversed) {",
    ".getPorts()":".ports",".getNode()":".node",".getLayer()":".layer",".getOutgoingEdges()":".outgoingEdges",
    ".getIncomingEdges()":".incomingEdges",".getSource()":".source!",".getTarget()":".target!",".getSide()":".side",
    "PortSide.NORTH":"PortSide.north",
    "Map<LPort, Hyperedge> port2HyperedgeMap = Maps.newHashMap()":"final port2HyperedgeMap = <LPort,_Hyperedge>{}",
    "Set<Hyperedge> hyperedgeSet = Sets.newLinkedHashSet()":"final hyperedgeSet = <_Hyperedge>{}",
    "Hyperedge sourceHE = port2HyperedgeMap.get(sourcePort)":"final sourceHE = port2HyperedgeMap[sourcePort]",
    "Hyperedge targetHE = port2HyperedgeMap.get(targetPort)":"final targetHE = port2HyperedgeMap[targetPort]",
    "Hyperedge hyperedge = new Hyperedge()":"final hyperedge = _Hyperedge()",
    "targetHE.edges.add(edge); targetHE.ports.add(sourcePort)":"targetHE!.edges.add(edge); targetHE.ports.add(sourcePort)",
    "Hyperedge[] hyperedges = hyperedgeSet.toArray(new Hyperedge[hyperedgeSet.size()])":"final hyperedges = hyperedgeSet.toList()",
    "Layer leftLayerRef":"final leftLayerRef","Layer rightLayerRef":"final rightLayerRef",
    "Math.max(":"math.max(", "(index - 1) / 2":"(index - 1) ~/ 2", "return crossings;":"return crossings.toSigned(32);",
    "HyperedgeCorner[] leftCorners = new HyperedgeCorner[hyperedges.length * 2]":"final leftCorners = <_Corner>[]",
    "HyperedgeCorner[] rightCorners = new HyperedgeCorner[hyperedges.length * 2]":"final rightCorners = <_Corner>[]",
    "HyperedgeCorner.Type.UPPER":"_CornerType.upper","HyperedgeCorner.Type.LOWER":"_CornerType.lower",
    "case UPPER:":"case _CornerType.upper:","case LOWER:":"case _CornerType.lower:",
}
raw=map_body(raw,rules)
raw=re.sub(r"port2HyperedgeMap\.put\((\w+), (\w+)\)",r"port2HyperedgeMap[\1] = \2",raw)
raw=re.sub(r"int\[\] (\w+) = new int\[([^\]]+)\]",r"final \1 = List<int>.filled(\2,0)",raw)
raw=re.sub(r"Arrays\.sort\((\w+)\)",r"\1.sort()",raw)
raw=re.sub(r"(leftCorners|rightCorners)\[[^\]]+\] = new HyperedgeCorner\((.*?)\);",r"\1.add(_Corner(\2));",raw)
save("hyperedge_crossings.dart",code+raw+"}\n")

header,java = load("../SweepCopy","197a8beb19c45901014e0727784b53f0b4b30c1fa9a94409128b63a929645489")
body=map_body(method(java,"assertCorrectPortSides"), {
    "assert dummy.getType() == NodeType.NORTH_SOUTH_PORT;":"assert(dummy.type == NodeType.northSouthPort);",
    "dummy.getProperty(InternalProperties.IN_LAYER_LAYOUT_UNIT)":"dummy.getProperty(inLayerLayoutUnit)!",
    ".getPorts()":".ports", ".get(0)":".first", ".getProperty(InternalProperties.ORIGIN)":".getProperty(northSouthOriginPort)",
    "port.equals(dummyPort.getProperty(northSouthOriginPort))":"port == dummyPort.getProperty(northSouthOriginPort)",
    ".getSide()":".side", "port.setSide(PortSide.SOUTH)":"port.side = PortSide.south",
    "port.setSide(PortSide.NORTH)":"port.side = PortSide.north","PortSide.NORTH":"PortSide.north","PortSide.SOUTH":"PortSide.south",
    ".isExplicitlySuppliedPortAnchor()":".explicitlySuppliedPortAnchor",".getSize()":".size",".getAnchor()":".anchor",
})
save("sweep_copy.dart",header+"""
// Generated from ELK 0.12.2 SweepCopy.java.
import '../lgraph.dart';
import '../port_distribution.dart' show northSouthOriginPort;
import 'forster_constraint_resolver.dart' show inLayerLayoutUnit;
LNode correctPortSides(LNode dummy) {
"""+body+"}\n")

header,java = load("../LayerSweepTypeDecider","b6a9a0b311a0ef842341bba0822d00b8b3d410d331b90c8725fafe3f7d2e8ed8")
code = header + """
// Generated from ELK 0.12.2 LayerSweepTypeDecider and LayerSweepCrossingMinimizer.
import '../lgraph.dart';
import '../intermediate_ports.dart' show portConstraints, portDummy;
import '../property.dart';

const sweepiness = Property<double>('hierarchicalSweepiness', 0.1);
const sweepOrigin = Property<LPort?>('sweepExternalOrigin');
const insideConnections = Property<bool>('insideConnections', false);
const sweepHierarchy = Property<bool>('hierarchicalSweep', false);
class _NodeInfo {
  int connectedEdges = 0, randomInfluence = 0, hierarchicalInfluence = 0;
  void transfer(_NodeInfo other) {
    connectedEdges = (connectedEdges + other.connectedEdges).toSigned(32);
    randomInfluence = (randomInfluence + other.randomInfluence).toSigned(32);
    hierarchicalInfluence = (hierarchicalInfluence + other.hierarchicalInfluence).toSigned(32);
  }
}
bool useBottomUp(LGraph graph, List<List<LNode>> order, LNode? parent, {bool deterministic = false}) {
  final info = <LNode, _NodeInfo>{for(final layer in order) for(final n in layer)n:_NodeInfo()};
  void transferInfoTo(_NodeInfo current, LNode target){
    final to = info[target]!;
    to.transfer(current);
    to.connectedEdges = (to.connectedEdges + 1).toSigned(32);
  }
  Iterable<LPort> ports(LNode n,PortSide side) => n.ports.where((p) => p.side == side);
"""
raw=method(java,"useBottomUp")
rules={
 "graphData.lGraph().getProperty(LayeredOptions.CROSSING_MINIMIZATION_HIERARCHICAL_SWEEPINESS)":"graph.getProperty(sweepiness)",
 "bottomUpForced(boundary)":"boundary < -1","rootNode()":"parent == null",
 "fixedPortOrder()":"parent.getProperty(portConstraints).isOrderFixed",
 "fewerThanTwoInOutEdges()":"ports(parent,PortSide.east).length < 2 && ports(parent,PortSide.west).length < 2",
 "graphData.crossMinDeterministic()":"deterministic",
 "List<LNode> nsPortDummies = new ArrayList<>()":"final nsPortDummies = <LNode>[]",
 "for (LNode[] layer : graphData.currentNodeOrder())":"for (final layer in order)",
 "isNorthSouthDummy(node)":"node.type == NodeType.northSouthPort","isExternalPortDummy(node)":"node.type == NodeType.externalPort",
 "isEasternDummy(node)":"node.getProperty(sweepOrigin)?.side == PortSide.east",
 "NodeInfo currentNode = nodeInfoFor(node)":"final currentNode = info[node]!",
 "hasNoWesternPorts(node)":"!ports(node,PortSide.west).any((p) => p.degree > 0)","hasNoEasternPorts(node)":"!ports(node,PortSide.east).any((p) => p.degree > 0)",
 "node.getOutgoingEdges()":"node.ports.expand((p) => p.outgoingEdges)",
 "transferInfoToTarget(currentNode, edge)":"transferInfoTo(currentNode,edge.target!.node)",
 "Iterables.concat(node.getPortSideView(PortSide.NORTH), node.getPortSideView(PortSide.SOUTH))":"[...ports(node,PortSide.north),...ports(node,PortSide.south)]",
 "LNode nsDummy = port.getProperty(InternalProperties.PORT_DUMMY)":"final nsDummy = port.getProperty(portDummy)",
 "double allPaths = pathsToRandom + pathsToHierarchical":"final allPaths = (pathsToRandom + pathsToHierarchical).toSigned(32)",
 "Double.POSITIVE_INFINITY":"double.infinity","(pathsToRandom - pathsToHierarchical) /":"(pathsToRandom - pathsToHierarchical).toSigned(32) /",
}
import re
raw=map_body(raw,rules)
raw=re.sub(r"(pathsTo(?:Random|Hierarchical)) \+= ([^;]+);",r"\1 = (\1 + \2).toSigned(32);",raw)
code+=raw+"}\n"
_, java=load("../LayerSweepCrossingMinimizer","6d5af864a42bcf1a4fea0635a875fc9c23bfd5dc0585a8973aec56b71cf05884")
for name, signature in {
    "sortPortsByDummyPositionsInLastLayer":"void sortParentPorts(List<List<LNode>> nodeOrder,LNode parent,bool onRightMostLayer)",
    "sortPortDummiesByPortPositions":"List<LNode> sortedPortDummies(LNode parentNode,List<LNode> layerCloseToNodeEdge,PortSide side)"
}.items():
    raw=method(java,name)
    rules={
      "endIndex(onRightMostLayer, nodeOrder.length)":"onRightMostLayer ? nodeOrder.length-1 : 0",
      "LNode[] lastLayer":"final lastLayer", "firstIndex(onRightMostLayer, lastLayer.length)":"onRightMostLayer ? 0 : lastLayer.length-1",
      "if (!isExternalPortDummy(lastLayer[j]))":"if (lastLayer.isEmpty || lastLayer[j].type != NodeType.externalPort)",
      "List<LPort> ports = parent.getPorts()":"final ports = parent.ports",".size()":".length",
      "ports.get(i)":"ports[i]","isOnEndOfSweepSide(port, onRightMostLayer)":"port.side == (onRightMostLayer ? PortSide.east : PortSide.west)",
      "isHierarchical(port)":"port.getProperty(insideConnections)","ports.set(i, originPort(lastLayer[j]))":"ports[i] = lastLayer[j].getProperty(sweepOrigin)!",
      "next(onRightMostLayer)":"onRightMostLayer ? 1 : -1",
      "Iterable<LPort> ports = CrossMinUtil.inNorthSouthEastWestOrder(parentNode, side)":"final sidePorts = parentNode.ports.where((p) => p.side == side); final ports = side == PortSide.west ? sidePorts.toList().reversed : sidePorts",
      "LNode[] sortedDummies = new LNode[layerCloseToNodeEdge.length]":"final sortedDummies = <LNode>[]",
      "sortedDummies[i++] = dummyNodeFor(port)":"sortedDummies.add(port.getProperty(portDummy)!); i++",
      'throw new IllegalStateException("Expected " + layerCloseToNodeEdge.length + " hierarchical ports, but found only " + i + ".")':"throw StateError('Expected ${layerCloseToNodeEdge.length} hierarchical ports, found $i')",
    }
    code+=signature+"{"+map_body(raw,rules)+"}\n"
save("sweep_hierarchy.dart",code)
