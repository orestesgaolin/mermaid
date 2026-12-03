"""Translate ELK's node and port comparators for the public model-order options."""
import argparse
import hashlib
from pathlib import Path
import re
import subprocess
import tempfile
import zipfile

parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument("sources_jar",type=Path)
parser.add_argument("--check",action="store_true")
args=parser.parse_args()
target=Path(__file__).resolve().parents[4]/"packages/elk/lib/src/layered/generated/sort_by_input.dart"
prefix="org/eclipse/elk/alg/layered/intermediate/"
sources={}
with zipfile.ZipFile(args.sources_jar) as jar:
    for name,digest in {
        "SortByInputModelProcessor":"bfcff73f3262abacffdbc674d10ccfacf99734119e135750a1746d9cebd2d47a",
        "preserveorder/ModelOrderNodeComparator":"4cca70361fa0b624ce197eb546784e182ba28ca42fdca1875d7aaf34eb0e41c7",
        "preserveorder/ModelOrderPortComparator":"6ea5cd9b942d37a4a8c18e01bb4a43f85d03f6f5f58109f188bb9371aac3f6c4",
    }.items():
        raw=jar.read(prefix+name+".java")
        if hashlib.sha256(raw).hexdigest()!=digest:raise ValueError(name)
        java=raw.decode()
        sources[name.split("/")[-1]]=re.sub(r"/\*.*?\*/|//[^\n]*","",java,flags=re.S)
header=java[:java.index("*/")+2]

def method(cls,name):
    text=sources[cls]
    marker=re.search(r"(?:private|public) (?:static )?[\w<>\[\] ,]+ "+name+r"\(",text)
    start=text.index("{",marker.end())+1
    depth=1
    for end in range(start,len(text)):
        depth+=(text[end]=="{")-(text[end]=="}")
        if not depth:return re.sub(r"\s+"," ",text[start:end].strip())
    raise ValueError(name)

def translate(cls,name,signature,extra=None):
    text=method(cls,name)
    rules={
        ".getPorts()":".ports",".getIncomingEdges()":".incomingEdges",".getOutgoingEdges()":".outgoingEdges",
        ".getSource()":".source!",".getTarget()":".target!",".getNode()":".node",".getLayer()":".layer!",".getType()":".type",".getSide()":".side",
        ".get(0)":".first",".isEmpty()":".isEmpty",".size()":".length",
        "NodeType.LONG_EDGE":"NodeType.longEdge","NodeType.NORMAL":"NodeType.normal",
        "OrderingStrategy.PREFER_EDGES":"ModelOrderStrategy.preferEdges","OrderingStrategy.PREFER_NODES":"ModelOrderStrategy.preferNodes",
        "PortSide.EAST":"PortSide.east","PortSide.WEST":"PortSide.west","PortSide.SOUTH":"PortSide.south","PortSide.NORTH":"PortSide.north",
        "LPort p1SourcePort = null":"LPort? p1SourcePort","LPort p2SourcePort = null":"LPort? p2SourcePort",
        "LPort sourcePort =":"final sourcePort =","if (edge != null)":"", "p1Node != null && ":"",
        "InternalProperties.MODEL_ORDER":"modelOrder","InternalProperties.LONG_EDGE_TARGET_NODE":"_longTargetNode",
        "InternalProperties.LONG_EDGE_TARGET":"longEdgeTarget","Integer.MAX_VALUE":"0x7fffffff",
        "longEdgeNodeOrder.returnValue()":"missingEdgeOrder","boolean ":"bool ","assert (false);":"",
        "return this.compare(":"return compare(","new ModelOrderPortComparator(":"_PortComparator(",
        "new PortSideComparator().compare(p1.side, p2.side)":"p1.side.index.compareTo(p2.side.index)",
        "Arrays.stream(previousLayer).collect(Collectors.toList())":"previousLayer",
        "Layer previousLayer = p1Node.layer!":"final feedbackLayer = p1Node.layer!.nodes",
        "checkReferenceLayer(previousLayer, p1Node, p2Node, p1, p2); if (inPreviousLayer != 0) { if (p1.side":"checkReferenceLayer(feedbackLayer, p1Node, p2Node, p1, p2); if (inPreviousLayer != 0) { if (p1.side",
        "LNode p1TargetNode =":"final p1TargetNode =","LNode p2TargetNode =":"final p2TargetNode =",
        "Integer.compare(p1Order, p2Order)":"p1Order.compareTo(p2Order)",
        "this.biggerThan = new HashMap<>()":"biggerThan.clear()","this.smallerThan = new HashMap<>()":"smallerThan.clear()",
        ".stream().filter(p -> !p.incomingEdges.isEmpty).findFirst().orElse(null)":".where((p)=>p.incomingEdges.isNotEmpty).firstOrNull",
        ".stream().filter(p -> !p.outgoingEdges.isEmpty).findFirst().orElse(null)":".where((p)=>p.outgoingEdges.isNotEmpty).firstOrNull",
        "getFirstIncomingPortOfNode(node).":"getFirstIncomingPortOfNode(node)!.",
        "getFirstOutgoingPortOfNode(node).":"getFirstOutgoingPortOfNode(node)!.",
        "targetNodeModelOrder.containsKey(":"targetNodeModelOrder!.containsKey(",
        "edge.getProperty(modelOrder)":"_order(edge)","targetNodeModelOrder.get(p1TargetNode)":"targetNodeModelOrder![p1TargetNode]!",
        "targetNodeModelOrder.get(p2TargetNode)":"targetNodeModelOrder![p2TargetNode]!",
    }
    for a,b in (extra or {}).items():text=text.replace(a,b)
    for a,b in rules.items():text=text.replace(a,b)
    text=text.replace("CMGroupModelOrderCalculator.calculateModelOrderOrGroupModelOrder(", "_groupedOrder(")
    text=text.replace("graph.getProperty(InternalProperties.MAX_MODEL_ORDER_NODES)", "graph.getProperty(maximumNodeOrder)")
    text=re.sub(r'(\w+)\.hasProperty\(modelOrder\)',r'_hasOrder(\1)',text)
    text=re.sub(r'(p[12]\.outgoingEdges\.first)\.hasProperty\(modelOrder\)',r'_hasOrder(\1)',text)
    text=re.sub(r'(\w+)\.equals\((\w+)\)',r'\1==\2',text)
    text=re.sub(r'(biggerThan|smallerThan)\.put\((\w+), new HashSet<>\(\)\)',r'\1[\2]={}',text)
    text=re.sub(r'(biggerThan|smallerThan)\.get\((\w+)\)',r'\1[\2]!',text)
    text=re.sub(r'HashSet<(\w+)>',r'Set<\1>',text)
    text=re.sub(r'for \((?:LPort|LNode) (\w+) : ',r'for (final \1 in ',text)
    text=re.sub(r"(p[12]\.outgoingEdges)\._hasOrder\(first\)", r"_hasOrder(\1.first)",text)
    return signature+" { "+text+" }\n"

code=header+"""
// Generated from ELK 0.12.2 SortByInputModelProcessor and its comparators.
import '../lgraph.dart';
import '../phase.dart';
import '../model_order_groups.dart';
import '../property.dart';
import '../intermediate_ports.dart' show portConstraints,PortConstraints;
import '../intermediate_edges.dart' show longEdgeTarget;
import '../p3_layer_sweep_crossing_minimizer.dart' show modelOrder,edgeModelOrder,considerModelOrder,ModelOrderStrategy;

part '../weighted_model_order.dart';

int _groupedOrder(LGraphElement element,LGraphElement other,LGraph graph,int offset) =>
    groupedModelOrder(element,other,graph,offset,_order(element));
const _longTargetNode=Property<LNode?>('longEdgeTargetNode');
const _targetOrders=Property<Map<LNode,int>?>('targetNodeModelOrder');
bool _hasOrder(LGraphElement e)=>e.hasProperty(e is LEdge?edgeModelOrder:modelOrder);
int _order(LGraphElement e)=>_hasOrder(e)?e.getProperty(e is LEdge?edgeModelOrder:modelOrder):-1;

class _NodeComparator {
  _NodeComparator(this.graph,this.previousLayer,this.orderingStrategy,this.beforePorts,{int? missingOrder}) : missingEdgeOrder=missingOrder ?? graph.getProperty(longEdgeMissingOrder);
  final LGraph graph;
  final List<LNode> previousLayer;
  final ModelOrderStrategy orderingStrategy;
  final bool beforePorts;
  final int missingEdgeOrder;
  final biggerThan=<LNode,Set<LNode>>{},smallerThan=<LNode,Set<LNode>>{};
"""
for name,sig in {
    "compare":"int compare(LNode n1,LNode n2)","getModelOrderFromConnectedEdges":"int getModelOrderFromConnectedEdges(LNode n)",
    "updateBiggerAndSmallerAssociations":"void updateBiggerAndSmallerAssociations(LNode bigger,LNode smaller)",
    "handleHelperDummyNodes":"int handleHelperDummyNodes(LNode n1,LNode n2)",
    "getFirstIncomingPortOfNode":"LPort? getFirstIncomingPortOfNode(LNode node)",
    "getFirstIncomingSourcePortOfNode":"LPort getFirstIncomingSourcePortOfNode(LNode node)",
    "getFirstOutgoingPortOfNode":"LPort? getFirstOutgoingPortOfNode(LNode node)",
    "getFirstOutgoingTargetPortOfNode":"LPort getFirstOutgoingTargetPortOfNode(LNode node)",
    "clearTransitiveOrdering":"void clearTransitiveOrdering()",
}.items():code+=translate("ModelOrderNodeComparator",name,sig)
code+="""
}
class _PortComparator {
  _PortComparator(this.graph,this.previousLayer,this.strategy,this.targetNodeModelOrder,this.portModelOrder);
  final LGraph graph;
  final List<LNode> previousLayer;
  final ModelOrderStrategy strategy;
  final Map<LNode,int>? targetNodeModelOrder;
  final bool portModelOrder;
  final biggerThan=<LPort,Set<LPort>>{},smallerThan=<LPort,Set<LPort>>{};
"""
for name,sig in {
    "compare":"int compare(LPort originalP1,LPort originalP2)",
    "checkPortModelOrder":"int checkPortModelOrder(LPort p1,LPort p2)",
    "updateBiggerAndSmallerAssociations":"void updateBiggerAndSmallerAssociations(LPort biggerOri,LPort smallerOri,int reverseOrder)",
    "checkReferenceLayer":"int checkReferenceLayer(Iterable<LNode> layer,LNode p1Node,LNode p2Node,LPort p1,LPort p2)",
}.items():code+=translate("ModelOrderPortComparator",name,sig)
code+="""
}
class SortByInputModelProcessor implements ILayoutProcessor {
  @override
  void process(LGraph graph) {
    final strategy=graph.getProperty(considerModelOrder);
    if(strategy==ModelOrderStrategy.none)return;
    for(var i=0;i<graph.layers.length;i++) {
      final layer=graph.layers[i]..id=i;
      final previousLayer=graph.layers[i==0?0:i-1];
      final explicitOrder = strategy != ModelOrderStrategy.preferEdges && graph.getProperty(crossingGroupStrategy) != 'ENFORCED' &&
          _sortByExplicitOrder(layer.nodes);
      if (!explicitOrder) {
        insertionSort(layer.nodes, _NodeComparator(graph, List.of(previousLayer.nodes), strategy, true));
      }
      // Port comparisons never change the previous layer's node order.
      final referenceNodes = previousLayer.nodes;
      for(final node in layer.nodes){
        final constraints=node.getProperty(portConstraints);
        if(constraints!=PortConstraints.fixedOrder && constraints!=PortConstraints.fixedPos){
          final comparator=_PortComparator(graph,referenceNodes,strategy,_targets(node),graph.getProperty(portModelOrderEnabled));
          _sortPorts(node.ports,comparator.compare);
        }
      }
      if (!explicitOrder) {
        insertionSort(layer.nodes, _NodeComparator(graph, List.of(previousLayer.nodes), strategy, false));
      }
    }
  }
  // With an explicit model index on every node, the upstream comparator
  // only compares those indices. Its insertion sort preserves tied nodes'
  // input order and port sorting cannot change its result.
  static bool _sortByExplicitOrder(List<LNode> nodes) {
    var sorted = true;
    int? previous;
    for (final node in nodes) {
      if (!_hasOrder(node)) return false;
      final order = node.getProperty(modelOrder);
      if (previous != null && previous > order) sorted = false;
      previous = order;
    }
    if (!sorted) {
      final entries = [
        for (var i = 0; i < nodes.length; i++)
          (order: nodes[i].getProperty(modelOrder), index: i, node: nodes[i]),
      ];
      entries.sort((a, b) {
        final comparison = a.order.compareTo(b.order);
        return comparison == 0 ? a.index.compareTo(b.index) : comparison;
      });
      for (var i = 0; i < nodes.length; i++) {
        nodes[i] = entries[i].node;
      }
    }
    return true;
  }
  static Map<LNode,int> _targets(LNode node){
    final cached=node.getProperty(_targetOrders);
    if(cached!=null)return cached;
    final targets=<LNode,int>{};
    for(final port in node.ports.where((p)=>p.outgoingEdges.isNotEmpty)){
      final target=getTargetNode(port);
      port.setProperty(_longTargetNode,target);
      final edge=port.outgoingEdges.first;
      if(target!=null && !edge.reversed){
        final order=_order(edge);
        if(order<(targets[target]??0x7fffffff))targets[target]=order;
      }
    }
    node.setProperty(_targetOrders,targets);
    return targets;
  }
"""
code+=translate("SortByInputModelProcessor","getTargetNode","static LNode? getTargetNode(LPort port)",{
    "LNode node = null;":"late LNode node;",
    "node.getOutgoingEdges().iterator().hasNext()":"node.ports.any((p)=>p.outgoingEdges.isNotEmpty)",
    "node.getOutgoingEdges().iterator().next()":"node.ports.expand((p)=>p.outgoingEdges).first",
    "node != null && ":"","node.getProperty(InternalProperties.LONG_EDGE_TARGET).getNode()":"node.getProperty(longEdgeTarget)!.node",
})
code+=translate("SortByInputModelProcessor","insertionSort","static void insertionSort(List<LNode> layer,_NodeComparator comparator)",{
    "layer.size()":"layer.length","layer.get(i)":"layer[i]","layer.get(j - 1)":"layer[j-1]","layer.set(j, layer[j-1])":"layer[j]=layer[j-1]","layer.set(j, temp)":"layer[j]=temp",
})
code+="""
  // Java Collections.sort detects an initial ascending or descending run
  // before inserting the remaining ports using binary search.
  static void _sortPorts(List<LPort> ports,int Function(LPort,LPort) compare){
    if(ports.length<2)return;
    int run=2;
    final descending=compare(ports[1],ports[0])<0;
    while(run<ports.length && (compare(ports[run],ports[run-1])<0)==descending){run++;}
    if(descending){ports.setRange(0,run,ports.take(run).toList().reversed);}
    for(int i=run;i<ports.length;i++){
      final port=ports[i];
      var lower=0,upper=i;
      while(lower<upper){final middle=(lower+upper)~/2;if(compare(port,ports[middle])<0){upper=middle;}else{lower=middle+1;}}
      for(var j=i;j>lower;j--){ports[j]=ports[j-1];}
      ports[lower]=port;
    }
  }
}
"""
with tempfile.TemporaryDirectory() as temp:
    generated=Path(temp)/target.name
    generated.write_text("\n".join(line.rstrip() for line in code.splitlines())+"\n")
    subprocess.run(["dart","format","--language-version=3.12",generated],check=True)
    if args.check:
        if target.read_bytes()!=generated.read_bytes():raise ValueError(target)
    else: target.write_bytes(generated.read_bytes())
