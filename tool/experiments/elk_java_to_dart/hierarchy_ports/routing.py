"""Translate ELK's constraint and orthogonal routing processors for external ports."""
import argparse
import hashlib
from pathlib import Path
import re
import subprocess
import tempfile
import zipfile

parser=argparse.ArgumentParser(description=__doc__);parser.add_argument("sources_jar",type=Path);parser.add_argument("--check",action="store_true");args=parser.parse_args()
target=Path(__file__).resolve().parents[4]/"packages/elk/lib/src/layered/generated/hierarchy_port_routing.dart"
sources={}
with zipfile.ZipFile(args.sources_jar) as jar:
    for name,digest in {"HierarchicalPortConstraintProcessor":"42ea42f4d86baa0424f11da3f6dbed617d0980f98fad6a2d755fe821c36185f9","HierarchicalPortOrthogonalEdgeRouter":"1aa4faef038b7361dd86fd6852fd72a014ded18196abf41c9cc17109228f7067"}.items():
        raw=jar.read("org/eclipse/elk/alg/layered/intermediate/"+name+".java")
        if hashlib.sha256(raw).hexdigest()!=digest:raise ValueError(name)
        java=raw.decode()
        sources[name]=re.sub(r"/\*.*?\*/|//[^\n]*","",java,flags=re.S)
header=java[:java.index("*/")+2]
def body(cls,marker):
    text=sources[cls]
    start=text.index("{",text.index(marker))+1; depth=1
    for end in range(start,len(text)):
        depth+=(text[end]=="{")-(text[end]=="}")
        if not depth:return re.sub(r"\s+"," ",text[start:end].strip())
    raise ValueError(marker)
def translate(cls,marker,sig,extra=None):
    text=body(cls,marker)
    rules={
        "monitor.begin(\"Hierarchical port constraint processing\", 1);":"","monitor.begin(\"Orthogonally routing hierarchical port edges\", 1);":"","monitor.done();":"",
        "LayeredOptions.PORT_CONSTRAINTS":"portConstraintsKey","InternalProperties.PORT_RATIO_OR_POSITION":"portRatioOrPosition",
        "InternalProperties.EXT_PORT_SIDE":"extPortSide","InternalProperties.EXT_PORT_REPLACED_DUMMIES":"hierarchyReplacedDummies",
        "InternalProperties.EXT_PORT_REPLACED_DUMMY":"hierarchyReplacedDummy","InternalProperties.ORIGIN":"sweepOrigin",
        "InternalProperties.EXT_PORT_SIZE":"hierarchyExternalPortSize","LayeredOptions.PORT_ANCHOR":"hierarchyPortAnchor",
        "LayeredOptions.SPACING_NODE_NODE":"bkNodeNodeSpacing","LayeredOptions.SPACING_EDGE_EDGE":"bkEdgeEdgeSpacing","LayeredOptions.SPACING_PORT_PORT":"spacingPortPort",
        "InternalProperties.IN_LAYER_SUCCESSOR_CONSTRAINTS":"inLayerSuccessors",
        "LayeredOptions.ALIGNMENT, Alignment.CENTER":"_alignment,3",
        "NodeType.EXTERNAL_PORT":"NodeType.externalPort","PortConstraints.FIXED_POS":"PortConstraints.fixedPos",
        "PortConstraints.FIXED_RATIO":"PortConstraints.fixedRatio","PortSide.WEST":"PortSide.west","PortSide.EAST":"PortSide.east",
        "PortSide.NORTH":"PortSide.north","PortSide.SOUTH":"PortSide.south",
        "case FIXED_ORDER:":"case PortConstraints.fixedOrder:","case FREE:":"case PortConstraints.free:","case FIXED_RATIO:":"case PortConstraints.fixedRatio:",
        "case FIXED_POS:":"case PortConstraints.fixedPos:","case FIXED_SIDE:":"case PortConstraints.fixedSide:",
        "case NORTH:":"case PortSide.north:","case SOUTH:":"case PortSide.south:","case EAST:":"case PortSide.east:","case WEST:":"case PortSide.west:",
        ".getLayers()":".layers",".getNodes()":".nodes",".getType()":".type",".getSide()":".side",".getNode()":".node",
        ".getPosition()":".position",".getPadding()":".padding",".getSize()":".size",".getOffset()":".offset",".getAnchor()":".anchor",
        ".getConnectedEdges()":".connectedEdges",".getIncomingEdges()":".incomingEdges",".getOutgoingEdges()":".outgoingEdges",
        ".getSource()":".source!",".getTarget()":".target!",".getDegree()":".degree",".getMargin()":".margin",".getPorts()":".ports",
        ".getAbsoluteAnchor()":".absoluteAnchor",".getBendPoints()":".bendPoints",".getLabels()":".labels",
        ".get(DUMMY_OUTPUT_PORT)":"[1]",".get(DUMMY_INPUT_PORT)":"[0]",".get(0)":".first",".getFirst()":".points.first",".getLast()":".points.last",
        ".isSideFixed()":".isSideFixed",".isOrderFixed()":".isOrderFixed",".isEmpty()":".isEmpty",".size()":".length",
        ".doubleValue()":"",".get(layers.length - 1)":".last",".get(layeredGraph.layers.length - 1)":".last",
        "LNode lastHierarchicalDummy = null":"LNode? lastHierarchicalDummy","LNode prevLayerDummy =":"var prevLayerDummy =","LNode nextLayerDummy =":"var nextLayerDummy =",
        "Layer layer = null":"late Layer layer","new Layer(layeredGraph)":"Layer(layeredGraph)","layers.add(0, layer)":"layers.insert(0,layer)",
        "for (Layer layer : layeredGraph)":"for (final layer in layeredGraph.layers)","for (LNode node : layer)":"for (final node in layer.nodes)",
        "for (LNode currentNode : currentLayer)":"for(final currentNode in currentLayer.nodes)",
        "List<LNode> restoredDummies = Lists.newArrayList()":"final restoredDummies=<LNode>[]",
        "Lists.newArrayList()":"[]","Maps.newHashMap()":"{}","Math.max(":"math.max(",
        "new LNode(layeredGraph)":"LNode(layeredGraph)",".copyProperties(":".copyPropertiesFrom(",
        "List<Map<Object, LNode>> extPortToDummyNodeMap = Lists.newArrayListWithExpectedSize(layerCount + 2)":"final extPortToDummyNodeMap=<Map<LPort?,LNode>>[]",
        "List<List<LNode>> newDummyNodes = Lists.newArrayListWithExpectedSize(layerCount + 2)":"final newDummyNodes=<List<LNode>>[]",
        "new HashMap<Object, LNode>()":"{}","new ArrayList<LNode>()":"[]","Map<Object, LNode> ":"Map<LPort?,LNode> ",
        "prevExtPortToDummyNodesMap.get( sourceNode.getProperty(sweepOrigin))":"prevExtPortToDummyNodesMap[sourceNode.getProperty(sweepOrigin)]",
        "nextExtPortToDummyNodesMap.get( targetNode.getProperty(sweepOrigin))":"nextExtPortToDummyNodesMap[targetNode.getProperty(sweepOrigin)]",
        "prevExtPortToDummyNodesMap.put( sourceNode.getProperty(sweepOrigin), prevLayerDummy)":"prevExtPortToDummyNodesMap[sourceNode.getProperty(sweepOrigin)]=prevLayerDummy",
        "nextExtPortToDummyNodesMap.put( targetNode.getProperty(sweepOrigin), nextLayerDummy)":"nextExtPortToDummyNodesMap[targetNode.getProperty(sweepOrigin)]=nextLayerDummy",
        "LNode replacedDummy = (LNode)":"final replacedDummy =","KVector anchor =":"final anchor =",
        "routeEdges(monitor, ":"routeEdges(","LPadding ":"LInsets ","LMargin ":"LInsets ","KVector extPortSize = node.getProperty(hierarchyExternalPortSize)":"final extPortSize = node.getProperty(hierarchyExternalPortSize) ?? node.getProperty(sweepOrigin)?.size ?? node.size",
        "node.getProperty(hierarchyPortAnchor).y":"(node.getProperty(hierarchyPortAnchor)?.y ?? 0)",
        "dummy.borderToContentAreaCoordinates(true, false)":"dummy.position.x -= dummy.graph.padding.left + dummy.graph.offset.x",
        "node.borderToContentAreaCoordinates(false, true)":"node.position.y -= graph.padding.top+graph.offset.y",
        "graph.getActualSize()":"KVector(graph.size.x + graph.padding.left + graph.padding.right, graph.size.y + graph.padding.top + graph.padding.bottom)",
        "Sets.newLinkedHashSet()":"<LNode>{}","LNode[] ":"List<LNode> ","LNode nodeInPort = null":"LNode? nodeInPort",
        "LPort nodeInPort = null":"LPort? nodeInPort","LPort nodeOutPort = null":"LPort? nodeOutPort","LPort nodeOriginPort = null":"LPort? nodeOriginPort",
        "nodeOriginPort.outgoingEdges":"nodeOriginPort!.outgoingEdges","nodeInPort.incomingEdges":"nodeInPort!.incomingEdges",
        "nodeOutPort.outgoingEdges":"nodeOutPort!.outgoingEdges","LNode replacedDummy = (LNode) node.getProperty( hierarchyReplacedDummy)":"final replacedDummy = node.getProperty(hierarchyReplacedDummy)!",
        "node.getProperty( hierarchyReplacedDummy)":"node.getProperty(hierarchyReplacedDummy)!",
        "dummyPort.getConnectedPorts()":"dummyPort.connectedEdges.map((edge)=>edge.source==dummyPort?edge.target!:edge.source!)",
        "dummyInPort.getConnectedPorts()":"dummyInPort.connectedEdges.map((edge)=>edge.source==dummyInPort?edge.target!:edge.source!)",
        "lastHierarchicalDummy.getProperty(inLayerSuccessors).add(node)":"_addSuccessor(lastHierarchicalDummy,node)",
        "newDummy.setType(NodeType.externalPort)":"newDummy.type=NodeType.externalPort",
    }
    for a,b in (extra or {}).items():text=text.replace(a,b)
    for a,b in rules.items():text=text.replace(a,b)
    text=re.sub(r'for \((?:LNode|LPort|LEdge|LLabel|Layer) (\w+) : ',r'for (final \1 in ',text)
    text=re.sub(r'(\w+)\.setSide\(([^)]+)\)',r'\1.side=\2',text)
    text=re.sub(r'(\w+)\.setLayer\(([^)]+)\)',r'_setLayer(\1,\2)',text)
    text=re.sub(r'(\w+)\.set(Source|Target)\(([^)]+)\)',lambda m:f'{m[1]}.{m[2].lower()}={m[3]}',text)
    text=re.sub(r'\b(\w+)\.get\((\w+|i - 1)\)',r'\1[\2]',text)
    text=re.sub(r"assert ([^;]+);",r"assert(\1);",text)
    return sig+" { "+text+" }\n"

code=header+"""
// Generated from ELK 0.12.2 hierarchical port constraint and routing processors.
import 'dart:math' as math;
import '../lgraph.dart';
import '../phase.dart';
import '../property.dart';
import '../intermediate_ports.dart' show extPortSide,PortConstraints;
import '../intermediate_sizing.dart' show spacingPortPort,portRatioOrPosition,InnermostNodeMarginCalculator;
import '../p4_bk_node_placer.dart' show bkNodeNodeSpacing,bkEdgeEdgeSpacing;
import '../p5_orthogonal_routing.dart' show routeHierarchyChannel;
import 'forster_constraint_resolver.dart' show inLayerSuccessors;
import 'hierarchy_ports.dart';
import 'sweep_hierarchy.dart' show sweepOrigin;
const hierarchyExternalPortSize=Property<KVector?>('hierarchy.externalPortSize');
const hierarchyReplacedDummies=Property<List<LNode>>('hierarchy.replacedDummies',[]);
const hierarchyReplacedDummy=Property<LNode?>('hierarchy.replacedDummy');
const _alignment=Property<int>('p5.alignment',0);
const hierarchyIncludePortLabels=Property<bool>('hierarchy.includePortLabels',false);
const hierarchyInsidePortLabels=Property<bool>('hierarchy.insidePortLabels',false);
const hierarchyOutsidePortLabels=Property<bool>('hierarchy.outsidePortLabels',false);
const hierarchyPortLabelHorizontal=Property<double>('hierarchy.portLabelHorizontal',1);
const hierarchyPortLabelVertical=Property<double>('hierarchy.portLabelVertical',1);
const hierarchyLabelLabelSpacing=Property<double>('hierarchy.labelLabelSpacing',3);
void _addSuccessor(LNode node,LNode next){
  node.setProperty(inLayerSuccessors,[...?node.getProperty(inLayerSuccessors),next]);
}
void _setLayer(LNode node,Layer? layer){
  node.layer?.nodes.remove(node);
  node.layer=layer;
  layer?.nodes.add(node);
}
void _stableSort(List<LNode> nodes,int Function(LNode,LNode) compare){
  final original={for(int i=0;i<nodes.length;i++)nodes[i]:i};
  nodes.sort((a,b){final value=compare(a,b);return value!=0?value:original[a]!.compareTo(original[b]!);});
}
class HierarchicalPortConstraintProcessor implements ILayoutProcessor {
"""
cls="HierarchicalPortConstraintProcessor"
for marker,sig,extra in [
    ('public int compare','int compare(LNode node1,LNode node2)',{}),
    ('public void process','@override void process(LGraph layeredGraph)',{'processEasternAndWesternPortDummies(layeredGraph)':'_eastWest(layeredGraph)'}),
    ('private void processEasternAndWesternPortDummies(final LGraph','void _eastWest(LGraph layeredGraph)',{'processEasternAndWesternPortDummies(':'_eastWestLayer('}),
    ('private void processEasternAndWesternPortDummies(final Layer','void _eastWestLayer(Layer layer)',{'LGraphUtil.toNodeArray(layer.getNodes())':'List.of(layer.nodes)','Arrays.sort(nodes, new NodeComparator())':'_stableSort(nodes,compare)'}),
    ('private void processNorthern','void processNorthernAndSouthernPortDummies(LGraph layeredGraph)',{}),
    ('private boolean isNorthern','bool isNorthernOrSouthernDummy(LNode node)',{}),
    ('private LNode createDummy','LNode createDummy(LGraph layeredGraph,LNode originalDummy)',{'new LPort(); inputPort.setNode(newDummy)':'LPort(newDummy);newDummy.ports.add(inputPort)','new LPort(); outputPort.setNode(newDummy)':'LPort(newDummy);newDummy.ports.add(outputPort)'}),
]:code+=translate(cls,marker,sig,extra)
code+="}\nclass HierarchicalPortOrthogonalEdgeRouter implements ILayoutProcessor {\n double northernExtPortEdgeRoutingHeight=0;\n"
cls="HierarchicalPortOrthogonalEdgeRouter"
for marker,sig,extra in [
    ('public void process','@override void process(LGraph layeredGraph)',{}),
    ('private List<LNode> restoreNorth','List<LNode> restoreNorthSouthDummies(LGraph layeredGraph)',{}),
    ('private void restoreDummy','void restoreDummy(LNode dummy,LGraph graph)',{
        'graph.getProperty(LayeredOptions.NODE_SIZE_CONSTRAINTS).contains(SizeConstraint.PORT_LABELS)':'graph.getProperty(hierarchyIncludePortLabels)',
        'LayeredOptions.SPACING_LABEL_PORT_HORIZONTAL':'hierarchyPortLabelHorizontal','LayeredOptions.SPACING_LABEL_PORT_VERTICAL':'hierarchyPortLabelVertical','LayeredOptions.SPACING_LABEL_LABEL':'hierarchyLabelLabelSpacing',
        'Set<PortLabelPlacement> portLabelPlacement = graph.getProperty(LayeredOptions.PORT_LABELS_PLACEMENT);':'',
        'portLabelPlacement.contains(PortLabelPlacement.INSIDE)':'graph.getProperty(hierarchyInsidePortLabels)','portLabelPlacement.contains(PortLabelPlacement.OUTSIDE)':'graph.getProperty(hierarchyOutsidePortLabels)',
        'NodeDimensionCalculation.getNodeMarginCalculator(LGraphAdapters.adapt(graph, false)) .processNode(LGraphAdapters.adapt(dummy, false))':'InnermostNodeMarginCalculator().processNode(dummy)',
    }),
    ('private void connectNode','void connectNodeToDummy(LGraph layeredGraph,LNode node,LNode dummy)',{'new LPort(); outPort.setNode(node)':'LPort(node);node.ports.add(outPort)','new LEdge()':'LEdge()','PortSide extPortSide = node.getProperty(InternalProperties.EXT_PORT_SIDE)':'PortSide side = node.getProperty(InternalProperties.EXT_PORT_SIDE)','outPort.setSide(extPortSide)':'outPort.setSide(side)'}),
    ('private void setNorthSouthDummy','void setNorthSouthDummyCoordinates(LGraph layeredGraph,List<LNode> northSouthDummies)',{}),
    ('private void calculateNorth','void calculateNorthSouthDummyPositions(LNode dummy)',{}),
    ('private void applyNorthSouthDummyRatio','void applyNorthSouthDummyRatio(LNode dummy,double width)',{}),
    ('private void applyNorthSouthDummyPosition','void applyNorthSouthDummyPosition(LNode dummy)',{}),
    ('private void ensureUnique','void ensureUniquePositions(List<LNode> dummies,LGraph graph)',{'LGraphUtil.toNodeArray(dummies)':'List.of(dummies)','Arrays.sort(dummyArray, new Comparator<LNode>() { public int compare(final LNode a, final LNode b) { return Double.compare(a.getPosition().x, b.getPosition().x); } })':'_stableSort(dummyArray,(a,b)=>a.position.x.compareTo(b.position.x))'}),
    ('private void restoreProper','void restoreProperOrder(List<LNode> dummies,LGraph graph)',{'LGraphUtil.toNodeArray(dummies)':'List.of(dummies)','Arrays.sort(dummyArray, new Comparator<LNode>() { public int compare(final LNode a, final LNode b) { return Double.compare(a.getProperty(InternalProperties.PORT_RATIO_OR_POSITION), b.getProperty(InternalProperties.PORT_RATIO_OR_POSITION)); } })':'_stableSort(dummyArray,(a,b)=>a.getProperty(portRatioOrPosition).compareTo(b.getProperty(portRatioOrPosition)))'}),
    ('private void assignAscending','void assignAscendingCoordinates(List<LNode> dummies,LGraph graph)',{}),
    ('private void routeEdges','void routeEdges(LGraph layeredGraph,Iterable<LNode> northSouthDummies)',{
        'OrthogonalRoutingGenerator routingGenerator = new OrthogonalRoutingGenerator( RoutingDirection.SOUTH_TO_NORTH, edgeSpacing, "extnorth"); int slots = routingGenerator.routeEdges( monitor, layeredGraph, northernSourceLayer, 0, northernTargetLayer, -nodeSpacing - layeredGraph.getOffset().y)':'int slots=routeHierarchyChannel(layeredGraph,northernSourceLayer,northernTargetLayer,-nodeSpacing-layeredGraph.offset.y,edgeSpacing,northToSouth:false)',
        'OrthogonalRoutingGenerator routingGenerator = new OrthogonalRoutingGenerator( RoutingDirection.NORTH_TO_SOUTH, edgeSpacing, "extsouth"); int slots = routingGenerator.routeEdges( monitor, layeredGraph, southernSourceLayer, 0, southernTargetLayer, layeredGraph.getSize().y + nodeSpacing - layeredGraph.getOffset().y)':'int slots=routeHierarchyChannel(layeredGraph,southernSourceLayer,southernTargetLayer,layeredGraph.size.y+nodeSpacing-layeredGraph.offset.y,edgeSpacing,northToSouth:true)',
    }),
    ('private void removeTemporary','void removeTemporaryNorthSouthDummies(LGraph layeredGraph)',{
        'KVectorChain incomingEdgeBendPoints = new KVectorChain(nodeToOriginEdge.getBendPoints())':'final incomingEdgeBendPoints=[for(final p in nodeToOriginEdge.bendPoints.points)p.clone()]',
        'KVectorChain outgoingEdgeBendPoints = KVectorChain.reverse( nodeToOriginEdge.getBendPoints())':'final outgoingEdgeBendPoints=[for(final p in nodeToOriginEdge.bendPoints.points.reversed)p.clone()]',
        'new KVector(nodeOriginPort.getPosition())':'nodeOriginPort!.position.clone()','incomingEdgeBendPoints.add(0, firstBendPoint)':'incomingEdgeBendPoints.insert(0,firstBendPoint)',
        'LEdge[] edges = nodeInPort.getIncomingEdges().toArray(new LEdge[0])':'var edges=nodeInPort!.incomingEdges.toList()','LGraphUtil.toEdgeArray(nodeOutPort.getOutgoingEdges())':'nodeOutPort!.outgoingEdges.toList()',
        'edge.getBendPoints().addAllAsCopies( edge.getBendPoints().size(), incomingEdgeBendPoints)':'edge.bendPoints.addAll(incomingEdgeBendPoints.map((p)=>p.clone()))',
        'edge.getBendPoints().addAllAsCopies(0, outgoingEdgeBendPoints)':'edge.bendPoints.points.insertAll(0,outgoingEdgeBendPoints.map((p)=>p.clone()))',
    }),
    ('private void fixCoordinates(final LGraph','void fixCoordinates(LGraph layeredGraph)',{'fixCoordinates( ':'_fixLayer( '}),
    ('private void fixCoordinates(final Layer','void _fixLayer(Layer layer,PortConstraints constraints,LGraph graph)',{}),
    ('private void correctSlantedEdgeSegments(final LGraph','void correctSlantedEdgeSegments(LGraph layeredGraph)',{'correctSlantedEdgeSegments(':'_correctLayer('}),
    ('private void correctSlantedEdgeSegments(final Layer','void _correctLayer(Layer layer)',{}),
]:
    s=translate(cls,marker,sig,extra).replace('PortSide extPortSide = node.getProperty(extPortSide);','PortSide side = node.getProperty(extPortSide);').replace('switch (extPortSide)','switch (side)').replace('if (extPortSide == PortSide.east || extPortSide == PortSide.west)','if (side == PortSide.east || side == PortSide.west)')
    for match in reversed(list(re.finditer(r"switch \(",s))):
        opening=s.index("{",match.start());depth=1
        for closing in range(opening+1,len(s)):
            depth+=(s[closing]=="{")-(s[closing]=="}")
            if not depth:break
        if "default:" not in s[opening:closing]:s=s[:closing]+"default:break;"+s[closing:]
    s=s.replace("nodeOriginPort!.position.clone()","nodeOriginPort.position.clone()")
    code+=s
code+='}'
with tempfile.TemporaryDirectory() as temp:
    generated=Path(temp)/target.name
    generated.write_text("\n".join(line.rstrip() for line in code.splitlines())+"\n")
    subprocess.run(["dart","format","--language-version=3.12",generated],check=True)
    if args.check:
        if target.read_bytes()!=generated.read_bytes():raise ValueError(target)
    else: target.write_bytes(generated.read_bytes())
