"""Generate ELK's greedy switch modes and its crossing comparisons."""
import argparse
import hashlib
from pathlib import Path
import re
import subprocess
import tempfile
import zipfile

PKG = "org/eclipse/elk/alg/layered/"
TARGET = Path(__file__).resolve().parents[4] / "packages/elk/lib/src/layered/generated/greedy_switch.dart"
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("sources_jar", type=Path)
parser.add_argument("--check", action="store_true")
args = parser.parse_args()
hashes = {
    "intermediate/greedyswitch/BetweenLayerEdgeTwoNodeCrossingsCounter": "ad3d04a3da9f0c47d16dcf58f0b9f6681bf2b009f9dc80f3926d264c2d81f441",
    "intermediate/greedyswitch/NorthSouthEdgeNeighbouringNodeCrossingsCounter": "5fa5aa116367786843cffcc3a901326a0eb4ff18b604d4bb204ec14b06bdd6a6",
    "intermediate/greedyswitch/SwitchDecider": "c0d114989982901f430c8b6685227fcbbf3aaa104c00d997326130619f37c164",
    "intermediate/greedyswitch/GreedySwitchHeuristic": "a327ce171e59e3604600b237d832afc00e00412c7b77ce0d144de4bc42411ab6",
    "p3order/GreedyPortDistributor": "7d2db390c5795b773879f1c7fee6cfe0d42a862e1c96796a036421c49a3d2b07",
    "p3order/LayerSweepCrossingMinimizer":"6d5af864a42bcf1a4fea0635a875fc9c23bfd5dc0585a8973aec56b71cf05884",
    "p3order/counting/CrossingsCounter":"bef379c241474ad90f3279525db9362a5caacaffc72c90de7139a6f9da20c96a",
}
src = {}
with zipfile.ZipFile(args.sources_jar) as jar:
    for path, digest in hashes.items():
        raw = jar.read(PKG + path + ".java")
        if hashlib.sha256(raw).hexdigest() != digest: raise ValueError(path)
        java = raw.decode()
        src[path.split("/")[-1]] = re.sub(r"/\*.*?\*/|//[^\n]*", "", java, flags=re.S)
header = java[:java.index("*/")+2]

def method(cls, name):
    marker = re.search(r"(?:private|public) [\w<>\[\] ,]+ "+name+r"\(",src[cls])
    start=src[cls].index("{", marker.end())+1
    depth=1
    for end in range(start,len(src[cls])):
        ch=src[cls][end]
        depth+=(ch=="{")-(ch=="}")
        if not depth: return re.sub(r"\s+"," ",src[cls][start:end].strip())
    raise ValueError(name)

def translated(cls, name, signature, pairs=None):
    raw=method(cls,name)
    rules = {
        "PortSide.NORTH":"PortSide.north","PortSide.SOUTH":"PortSide.south","PortSide.EAST":"PortSide.east","PortSide.WEST":"PortSide.west",
        "NodeType.LONG_EDGE":"NodeType.longEdge","NodeType.NORMAL":"NodeType.normal","NodeType.NORTH_SOUTH_PORT":"NodeType.northSouthPort",
        ".getType()":".type",".getSide()":".side",".getDegree()":".degree",".getPorts()":".ports",".get(0)":".first",
        ".isEmpty()":".isEmpty","boolean ":"bool ","InternalProperties.PORT_DUMMY":"portDummy",
        "InternalProperties.IN_LAYER_LAYOUT_UNIT":"inLayerLayoutUnit","InternalProperties.IN_LAYER_SUCCESSOR_CONSTRAINTS":"inLayerSuccessors",
        " != null && constraints.size() != 0 && constraints.contains(lowerNode)":"?.contains(lowerNode) ?? false",
        "node.getPortSideView(side)":"_ports(node,side)",".getConnectedEdges().iterator().hasNext()":".connectedEdges.isNotEmpty",
        "nodesHaveLayoutUnits |= ":"nodesHaveLayoutUnits = nodesHaveLayoutUnits || ",
        "CrossMinUtil.inNorthSouthEastWestOrder(node, side)":"_ordered(node,side)",
        "for (LPort port : ":"for (final port in ","for (LNode node : ":"for (final node in ",
        " != null && layoutUnit != node":" != null && layoutUnit != node",
        "LNode upperLayoutUnit =":"final upperLayoutUnit =","LNode lowerLayoutUnit =":"final lowerLayoutUnit =",
        "List<LNode> constraints =":"final constraints =",
    }
    for old,new in (pairs or {}).items(): raw=raw.replace(old,new)
    for old,new in rules.items():raw=raw.replace(old,new)
    return signature+" { "+raw+" }\n"

code=header+"""
// Generated from ELK 0.12.2's greedy switch and crossing counters.
import 'dart:collection';
import '../lgraph.dart';
import '../intermediate_ports.dart' show portConstraints,portDummy;
import '../port_distribution.dart' show northSouthOriginPort;
import 'sweep_hierarchy.dart' show sweepOrigin;
import 'forster_constraint_resolver.dart' show inLayerLayoutUnit,inLayerSuccessors;
import 'crossing_count.dart';
import 'binary_indexed_tree.dart';

List<LPort> _ports(LNode node, PortSide side) => node.ports.where((p)=>p.side==side).toList();
Iterable<LPort> _ordered(LNode node,PortSide side) {
  final ports=_ports(node,side);
  return side==PortSide.west || side==PortSide.south ? ports.reversed : ports;
}
class _NorthSouth {
  _NorthSouth(this.layer){initializePortPositions();}
  final List<LNode> layer;
  final portPositions=<LPort,int>{};
  int upperLowerCrossings=0, lowerUpperCrossings=0;
"""
for name,signature in {
    "initializePortPositions":"void initializePortPositions()","setPortIdsOn":"void setPortIdsOn(LNode node,PortSide side)",
    "countCrossings":"void countCrossings(LNode upperNode,LNode lowerNode)",
    "processIfTwoNorthSouthNodes":"void processIfTwoNorthSouthNodes(LNode upperNode,LNode lowerNode)",
    "countCrossingsOfTwoNorthSouthDummies":"void countCrossingsOfTwoNorthSouthDummies(LNode furtherFromNormalNode,LNode closerToNormalNode)",
    "processIfNorthSouthLongEdgeDummyCrossing":"void processIfNorthSouthLongEdgeDummyCrossing(LNode upperNode,LNode lowerNode)",
    "processIfNormalNodeWithNSPortsAndLongEdgeDummy":"void processIfNormalNodeWithNSPortsAndLongEdgeDummy(LNode upperNode,LNode lowerNode)",
    "numberOfNorthSouthEdges":"int numberOfNorthSouthEdges(LNode node,PortSide side)",
    "hasConnectedNorthSouthEdge":"bool hasConnectedNorthSouthEdge(LPort port)",
    "haveDifferentOrigins":"bool haveDifferentOrigins(LNode upperNode,LNode lowerNode)",
    "originPortPositionOf":"int originPortPositionOf(LNode node)","originPortOf":"LPort originPortOf(LNode node)",
    "isNorthOfNormalNode":"bool isNorthOfNormalNode(LNode upperNode)","isLongEdgeDummy":"bool isLongEdgeDummy(LNode node)",
    "isNormal":"bool isNormal(LNode node)","isNorthSouth":"bool isNorthSouth(LNode node)"
}.items():
    code+=translated("NorthSouthEdgeNeighbouringNodeCrossingsCounter",name,signature,{
        "portPositions.put(port, portId++)":"portPositions[port]=portId++","portPositions.get(port)":"portPositions[port]!",
        "(LPort) port.getProperty(InternalProperties.ORIGIN)":"port.getProperty(northSouthOriginPort)!",
        "originOf(upperNode)":"originPortOf(upperNode).node","originOf(lowerNode)":"originPortOf(lowerNode).node",
        "closerToNormalNode.getPortSideView(":"_ports(closerToNormalNode,","furtherFromNormalNode.getPortSideView(":"_ports(furtherFromNormalNode,",
    })

code+="""
}
class _Adjacencies {
  _Adjacencies(this.positions);
  final List<int> positions;
  int i=0;
  bool get empty=>i==positions.length;
  int get first=>positions[i];
  int get size=>positions.length-i;
  int below(){
    // Upper-bound search preserves the upstream multiplicity of parallel edges.
    var lo=i+1, hi=positions.length;
    while(lo<hi){ final mid=(lo+hi)~/2; if(positions[mid]==first){lo=mid+1;}else{hi=mid;} }
    return positions.length-lo;
  }
}
class _Between {
  _Between(this.order,this.index) {
    for(final side in [PortSide.west,PortSide.east]){
      var pos=0;
      final neighbour=side==PortSide.west ? index-1 : index+1;
      if(neighbour<0 || neighbour>=order.length)continue;
      for(final n in order[neighbour]){
        for(final p in _ordered(n,side==PortSide.west?PortSide.east:PortSide.west)){
          positions[p]=pos++;
        }
      }
    }
  }
  final List<List<LNode>> order; final int index;
  final positions=<LPort,int>{};
  final cache=<(LNode,PortSide),List<int>>{};
  List<int> adjacent(LNode n,PortSide side)=>cache.putIfAbsent((n,side),()=>[
    for(final p in _ordered(n,side))
      for(final edge in (side==PortSide.west?p.incomingEdges:p.outgoingEdges))
        if(!edge.isSelfLoop && edge.source!.node.layer!=edge.target!.node.layer)
          positions[(side==PortSide.west?edge.source:edge.target)!]!,
  ]..sort());
  (int,int) count(LNode upper,LNode lower,[PortSide? selected]){
    int upperLowerCrossings=0,lowerUpperCrossings=0;
    for(final side in [PortSide.west,PortSide.east]){
      if(selected!=null && selected!=side)continue;
      final upperAdjacencies=_Adjacencies(adjacent(upper,side));
      final lowerAdjacencies=_Adjacencies(adjacent(lower,side));
"""
s=method("BetweenLayerEdgeTwoNodeCrossingsCounter","countCrossingsByMergingAdjacencyLists")
for a,b in {".isEmpty()":".empty",".first()":".first",".size()":".size",".countAdjacenciesBelowNodeOfFirstPort()":".below()",".removeFirst()":".i++","isBelow(upperAdjacencies.first, lowerAdjacencies.first)":"upperAdjacencies.first > lowerAdjacencies.first","isBelow(lowerAdjacencies.first, upperAdjacencies.first)":"lowerAdjacencies.first > upperAdjacencies.first"}.items():s=s.replace(a,b)
code+=s+"} return (upperLowerCrossings,lowerUpperCrossings); }}\n"
code+="""
class _PairCounter extends CrossingCount {
  _PairCounter(super.portPositions);
  late BinaryIndexedTree tree;
  void init(List<LNode> left,List<LNode>? right,PortSide side){
    int pos=0;
    for(final node in left){for(final port in _ordered(node,side)){portPositions[port.id]=pos++;}}
    if(right!=null){for(final node in right.reversed){for(final port in _ports(node,PortSide.west)){portPositions[port.id]=pos++;}}}
    tree=BinaryIndexedTree(pos);
  }
  int positionOf(LPort port)=>portPositions[port.id];
  int compare(LPort a,LPort b)=>positionOf(a).compareTo(positionOf(b));
  LPort other(LEdge e,LPort p)=>e.source==p?e.target!:e.source!;
  List<LPort> connectedPortsSortedByPosition(LPort upper,LPort lower){
    final ports=SplayTreeSet<LPort>(compare);
    for(final p in [upper,lower]){ports.add(p);for(final e in p.connectedEdges){if(e.source!=e.target)ports.add(other(e,p));}}
    return ports.toList();
  }
  List<LPort> connectedInLayerPortsSortedByPosition(LNode upper,LNode lower,PortSide side){
    final ports=SplayTreeSet<LPort>(compare);
    for(final node in [upper,lower]){for(final p in _ordered(node,side)){for(final e in p.connectedEdges){
      if(!e.isSelfLoop){ports.add(p);if(e.source!.node.layer==e.target!.node.layer)ports.add(other(e,p));}
    }}}
    return ports.toList();
  }
"""
for name,signature in {
    'switchPorts':'void switchPorts(LPort topPort,LPort bottomPort)','switchNodes':'void switchNodes(LNode wasUpperNode,LNode wasLowerNode,PortSide side)',
    'countCrossingsBetweenPortsInBothOrders':'(int,int) portCounts(LPort upperPort,LPort lowerPort)',
    'countInLayerCrossingsBetweenNodesInBothOrders':'(int,int) nodeCounts(LNode upperNode,LNode lowerNode,PortSide side)'
}.items():
    code+=translated("CrossingsCounter",name,signature,{
        'nodeCardinalities[wasLowerNode.id]':'_ports(wasLowerNode,side).length','nodeCardinalities[wasUpperNode.id]':'_ports(wasUpperNode,side).length',
        'CrossMinUtil.inNorthSouthEastWestOrder(':'_ordered(','indexTree.clear()':'tree.clear()',
        'Collections.sort(ports, (a, b) -> Integer.compare(positionOf(a), positionOf(b)))':'ports.sort(compare)',
        'countInLayerCrossingsOnPorts(ports)':'countInLayerCrossingsOnPorts(ports,tree)',
        'countCrossingsOnPorts(ports)':'countCrossingsOnPorts(ports,tree)','Pair.of(':'(',
    })
code+="""
}
class _GreedyLayer {
  _GreedyLayer(this.order,this.index,List<int> positions,this.selected,this.parentCounter):freeLayer=order[index],between=_Between(order,index),ns=_NorthSouth(order[index]),left=_PairCounter(positions),right=_PairCounter(positions){
    left.init(freeLayer,null,PortSide.west);right.init(freeLayer,null,PortSide.east);
  }
  final List<List<LNode>> order;final int index; final List<LNode> freeLayer;
  final PortSide? selected; final _PairCounter? parentCounter;
  final _Between between;final _NorthSouth ns;final _PairCounter left,right;
  bool doesSwitchReduceCrossings(int i,int j){
    if(constraintsPreventSwitch(i,j))return false;
    final upper=freeLayer[i],lower=freeLayer[j];
    final l=left.nodeCounts(upper,lower,PortSide.west),r=right.nodeCounts(upper,lower,PortSide.east);
    ns.countCrossings(upper,lower);
    final pair=between.count(upper,lower,selected);
    final external = parentCounter?.portCounts(upper.getProperty(sweepOrigin)!,lower.getProperty(sweepOrigin)!) ?? (0,0);
    return external.$1+pair.$1+l.$1+r.$1+ns.upperLowerCrossings>external.$2+pair.$2+l.$2+r.$2+ns.lowerUpperCrossings;
  }
  void exchangeNodes(int i,int j,int layerIndex){
    final upper=freeLayer[i],lower=freeLayer[j];
    left.switchNodes(upper,lower,PortSide.west);right.switchNodes(upper,lower,PortSide.east);
    parentCounter?.switchPorts(upper.getProperty(sweepOrigin)!,lower.getProperty(sweepOrigin)!);
    freeLayer[i]=lower;freeLayer[j]=upper;
  }
"""
for name,signature in {
    "constraintsPreventSwitch":"bool constraintsPreventSwitch(int nodeIndex,int lowerNodeIndex)",
    "haveSuccessorConstraints":"bool haveSuccessorConstraints(LNode upperNode,LNode lowerNode)",
    "haveLayoutUnitConstraints":"bool haveLayoutUnitConstraints(LNode upperNode,LNode lowerNode)",
    "hasEdgesOnSide":"bool hasEdgesOnSide(LNode node,PortSide side)","partOfMultiNodeLayoutUnit":"bool partOfMultiNodeLayoutUnit(LNode node,LNode? layoutUnit)",
    "areNormalAndNorthSouthPortDummy":"bool areNormalAndNorthSouthPortDummy(LNode upperNode,LNode lowerNode)",
    "isNormalNode":"bool isNormalNode(LNode node)","isNorthSouthPortNode":"bool isNorthSouthPortNode(LNode node)",
}.items():code+=translated("SwitchDecider",name,signature)
for name,signature in {
    "continueSwitchingUntilNoImprovementInLayer":"bool untilStable(int freeLayerIndex)",
    "sweepDownwardInLayer":"bool sweepDownwardInLayer(int layerIndex)",
    "switchIfImproves":"bool switchIfImproves(int layerIndex,int upperNodeIndex,int lowerNodeIndex)",
}.items():
    code+=translated("GreedySwitchHeuristic",name,signature,{'currentNodeOrder':'order','switchDecider.doesSwitchReduceCrossings':'doesSwitchReduceCrossings',
        'improved |= continueSwitching':'improved = continueSwitching || improved','continueSwitching |= switchIfImproves(layerIndex, upperNodeIndex, lowerNodeIndex)':'continueSwitching = switchIfImproves(layerIndex, upperNodeIndex, lowerNodeIndex) || continueSwitching'})
code+="""
}
class GreedySwitch {
  GreedySwitch(this.order,int portCount,{required this.oneSided,this.parentOrder,this.parentNode}): positions=List.filled(portCount,0),portCounter=_PairCounter(List.filled(portCount,0));
  final List<List<LNode>> order;
  final List<int> positions;
  final _PairCounter portCounter;
  bool distribute(int index,bool forward) {
    final side=forward?PortSide.west:PortSide.east;
    if(forward && index>0){portCounter.init(order[index-1],order[index],PortSide.east);}
    else if(!forward && index<order.length-1){portCounter.init(order[index],order[index+1],PortSide.east);}
    else{portCounter.init(order[index],null,side);}
    bool improved=false;
    for(final node in order[index]){
      if(node.getProperty(portConstraints).isOrderFixed)continue;
      final ports=_ordered(node,side).toList();
      final nested=node.nestedGraph;
      final inner=nested==null || ports.isEmpty ? null : [for(final layer in nested.layers)layer.nodes];
      final innerCount=inner==null || inner.isEmpty?null:_Between(inner,forward?0:inner.length-1);
      bool changed;
      do{
        changed=false;
        for(var i=1;i<ports.length;i++){
          final upper=ports[i-1],lower=ports[i];
          final outside=portCounter.portCounts(upper,lower);
          final u=upper.getProperty(portDummy),l=lower.getProperty(portDummy);
          final inside=innerCount!=null && u!=null && l!=null?innerCount.count(u,l):(0,0);
          if(outside.$1+inside.$1<=outside.$2+inside.$2)continue;
          portCounter.switchPorts(upper,lower);
          final a=node.ports.indexOf(upper),b=node.ports.indexOf(lower);
          node.ports[a]=lower;node.ports[b]=upper;
          ports[i-1]=lower;ports[i]=upper;
          improved=changed=true;
        }
      }while(changed);
    }
    return improved;
  }
  final bool oneSided;
  final List<List<LNode>>? parentOrder;
  final LNode? parentNode;
  _GreedyLayer layer(int index,bool forward) {
    _PairCounter? counter;
    if (!oneSided && parentOrder != null && order[index].isNotEmpty &&
        order[index].first.type == NodeType.externalPort) {
      final parent = parentOrder!;
      final at = parent.indexWhere((layer) => layer.contains(parentNode));
      final ports = parent.expand((layer) => layer).fold<int>(0,(n,node)=>n+node.ports.length);
      counter = _PairCounter(List.filled(ports,0));
      if(index==order.length-1){
        counter.init(parent[at],at+1<parent.length?parent[at+1]:[],PortSide.east);
      }else{
        counter.init(at>0?parent[at-1]:[],parent[at],PortSide.east);
      }
    }
    return _GreedyLayer(order,index,positions,oneSided?(forward?PortSide.west:PortSide.east):null,counter);
  }
  bool setFirstLayerOrder(bool forward) {
    final i=forward?0:order.length-1;
    return layer(i,forward).sweepDownwardInLayer(i);
  }
  bool minimizeLayer(int index,bool forward)=>layer(index,forward).untilStable(index);
}
"""
with tempfile.TemporaryDirectory() as temp:
    generated=Path(temp)/TARGET.name
    generated.write_text("\n".join(line.rstrip() for line in code.splitlines())+"\n")
    subprocess.run(["dart","format","--language-version=3.12",generated],check=True)
    if args.check:
        if TARGET.read_bytes()!=generated.read_bytes():raise ValueError(TARGET)
    else: TARGET.write_bytes(generated.read_bytes())
