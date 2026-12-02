"""Generate ELK's west-to-east orthogonal routing phase for the normalized Dart graph."""
import argparse
import hashlib
from pathlib import Path
import re
import subprocess
import tempfile
import zipfile

here = Path(__file__).resolve().parent
target = here.parents[3] / "packages/elk/lib/src/layered/generated/orthogonal_router.dart"
root = "org/eclipse/elk/alg/layered/"
paths = ["p5edges/OrthogonalEdgeRouter", "graph/LGraphUtil", "p5edges/orthogonal/OrthogonalRoutingGenerator",
         "p5edges/orthogonal/HyperEdgeSegmentSplitter", "p5edges/orthogonal/HyperEdgeSegment",
         "p5edges/orthogonal/direction/WestToEastRoutingStrategy", "p5edges/orthogonal/direction/BaseRoutingDirectionStrategy", "p5edges/orthogonal/HyperEdgeSegmentDependency",
         "p5edges/orthogonal/direction/NorthToSouthRoutingStrategy", "p5edges/orthogonal/direction/SouthToNorthRoutingStrategy"]


def body(code, method, occurrence=0):
    starts = list(re.finditer(r"(?m)^\s*(?:(?:private|public|protected|static|final) )*[\w<>, ]+ " + method + r"\([^;{]*?\)\s*\{", code))
    if occurrence >= len(starts):
        raise ValueError(f"Missing Java method {method}")
    start = starts[occurrence].end()
    depth = 1
    for end in range(start,len(code)):
        depth += (code[end]=="{")-(code[end]=="}")
        if depth==0:
            return code[start:end]
    raise ValueError(method)


def translate(s):
    s=re.sub(r"for \((?:double|LNode|LPort|LEdge|HyperEdgeSegment(?:Dependency)?) (\w+) : ",r"for (final \1 in ",s)
    s=s.replace("HyperEdgeSegmentDependency.createAndAddRegular","HyperEdgeSegmentDependency.createRegular")
    s=s.replace("HyperEdgeSegmentDependency.createAndAddCritical","HyperEdgeSegmentDependency.createCritical")
    for getter,field in {
        "StartCoordinate":"startCoordinate","EndCoordinate":"endCoordinate","IncomingConnectionCoordinates":"incomingCoords",
        "OutgoingConnectionCoordinates":"outgoingCoords","IncomingSegmentDependencies":"incomingDeps","OutgoingSegmentDependencies":"outgoingDeps",
        "RoutingSlot":"routingSlot","InWeight":"inWeight","OutWeight":"outWeight","Source":"source!","Target":"target!",
        "SourcePortSide":"sourcePortSide","TargetPortSide":"targetPortSide","Length":"length","Weight":"weight",
        "Ports":"ports","Position":"position","Size":"size","Node":"node","Nodes":"nodes","Margin":"margin",
        "OutgoingEdges":"outgoingEdges","IncomingEdges":"incomingEdges","Side":"side","AbsoluteAnchor":"absoluteAnchor",
        "Anchor":"anchor","BendPoints":"bendPoints","SplitBy":"splitBy!","SplitPartner":"splitPartner",
    }.items():
        s=s.replace("get"+getter+"()",field)
    for setter,field in {"InWeight":"inWeight","OutWeight":"outWeight","RoutingSlot":"routingSlot","SplitBy":"splitBy","SplitPartner":"splitPartner"}.items():
        s=re.sub(r"\.set"+setter+r"\(([^;]+)\);",lambda m: "."+field+" = "+m[1]+";",s)
    for a,b in {
        "new ArrayList<>()":"[]","Lists.newArrayList()":"[]","Maps.newHashMap()":"{}","new LinkedHashSet<>()":"LinkedHashSet()",
        "OrthogonalRoutingGenerator.TOLERANCE":"_Channel.tolerance","OrthogonalRoutingGenerator.countCrossings":"_Channel.countCrossings",
        "CRITICAL_CONFLICTS_DETECTED":"(-1)","TOLERANCE":"tolerance","CRITICAL_CONFLICT_THRESHOLD_FACTOR":"criticalThresholdFactor",
        "CONFLICT_PENALTY":"conflictPenalty","CROSSING_PENALTY":"crossingPenalty",
        "HyperEdgeCycleDetector":"_GeneratedRoutingCycles","HyperEdgeSegmentSplitter":"_Splitter",
        "HyperEdgeSegment":"_HyperEdgeSegment","FreeArea":"_FreeArea","AreaRating":"_AreaRating","boolean ":"bool ",
        "Math.min":"math.min","Math.max":"math.max","KVectorChain junctionPoints = edge.getProperty(LayeredOptions.JUNCTION_POINTS)":
            "KVectorChain? points = edge.getProperty(junctionPoints)",
        "if (junctionPoints == null)":"if (points == null)","junctionPoints = new KVectorChain()":"points = KVectorChain()",
        "edge.setProperty(LayeredOptions.JUNCTION_POINTS, junctionPoints)":"edge.setProperty(junctionPoints, points)",
        "junctionPoints.add(jpoint)":"points.add(jpoint)","new KVector(pos)":"pos.clone()",
        "createdJunctionPoints.contains(pos)":"createdJunctionPoints.contains((pos.x,pos.y))",
        "createdJunctionPoints.add(jpoint)":"createdJunctionPoints.add((jpoint.x,jpoint.y))",
        "pointAtSegmentBoundary |=":"pointAtSegmentBoundary = pointAtSegmentBoundary ||",
        ".getFirst()":".first",".getLast()":".last",".doubleValue()":"","Double.MAX_VALUE":"double.maxFinite",
        ".get(0)":"[0]",".remove(0)":".removeAt(0)",".size()":".length",
        "freeAreas.remove(usedAreaIndex)":"freeAreas.removeAt(usedAreaIndex)",
        "freeAreas.add(insertIndex":"freeAreas.insert(insertIndex", "isDummy()":"isDummy",
        "representsHyperedge()":"representsHyperedge","isSelfLoop()":"isSelfLoop",
        "Pair<_HyperEdgeSegment, _HyperEdgeSegment>":"(_HyperEdgeSegment, _HyperEdgeSegment)",
        "splitSegments.first":"splitSegments.$1","splitSegments.getSecond()":"splitSegments.$2",
        "List<Double>":"List<double>","Double ":"double ","new ":"",
    }.items(): s=s.replace(a,b)
    s=re.sub(r"!(\w+(?:\.\w+)*)\.isEmpty\(\)",r"\1.isNotEmpty",s).replace(".isEmpty()",".isEmpty")
    s=re.sub(r"(\w+)\.get\(([\w +]+)\)",r"\1[\2]",s)
    s=re.sub(r"Math\.abs\(([^()]*)\)",r"(\1).abs()",s)
    for a,b in {"Double.NaN":"double.nan","Double.isNaN(startPosition)":"startPosition.isNaN",
                "Double.isNaN(endPosition)":"endPosition.isNaN","incomingConnectionCoordinates":"incomingCoords",
                "outgoingConnectionCoordinates":"outgoingCoords","incomingSegmentDependencies":"incomingDeps",
                "outgoingSegmentDependencies":"outgoingDeps","DependencyType.REGULAR":"_DependencyType.regular",
                "DependencyType.CRITICAL":"_DependencyType.critical","CRITICAL_DEPENDENCY_WEIGHT":"1"}.items():
        s=s.replace(a,b)
    return s.replace("create_HyperEdgeSegments","createHyperEdgeSegments").replace("portTo_HyperEdgeSegmentMap","portToHyperEdgeSegmentMap")


def generate(sources,license):
    router,util,channel,splitter,segment,west,base,dependency,north,south=sources
    out=["\n".join(line.rstrip() for line in license.splitlines()), "// Generated from the ELK Layered 0.12.2 orthogonal router.", "part of '../p5_orthogonal_routing.dart';"]
    def emit(source,name,signature,rules=(),occurrence=0):
        s=body(source,name,occurrence)
        for a,b in rules:
            if a not in s: raise ValueError(f"{name}: missing {a!r}")
            s=s.replace(a,b)
        out.append(signature+" {"+translate(s)+"}")
    phase=body(router,"process")
    phase=phase[phase.index("double nodeNodeSpacing"):phase.index("monitor.done();")]
    phase=re.sub(r"new OrthogonalRoutingGenerator\(\s*RoutingDirection.WEST_TO_EAST, edgeEdgeSpacing, \"phase5\"\)",
                 "_Channel(edgeEdgeSpacing, layeredGraph.getProperty(cycleBreakingRandom) ?? JavaRandom(1))",phase)
    phase=phase.replace("OrthogonalRoutingGenerator routingGenerator","final routingGenerator")
    for a,b in {"SPACING_NODE_NODE_BETWEEN_LAYERS":"_nodeNodeBetweenLayers","SPACING_EDGE_EDGE_BETWEEN_LAYERS":"_edgeEdgeProp","SPACING_EDGE_NODE_BETWEEN_LAYERS":"_edgeNodeProp"}.items():
        phase=phase.replace("LayeredOptions."+a,b)
    phase=phase.replace("float xpos = 0.0f","double xpos = 0.0").replace("ListIterator<Layer> layerIter = layeredGraph.getLayers().listIterator()","int layerIndex = 0")
    phase=phase.replace("Layer leftLayer","Layer? leftLayer").replace("Layer rightLayer","Layer? rightLayer").replace("List<LNode> leftLayerNodes","List<LNode>? leftLayerNodes").replace("List<LNode> rightLayerNodes","List<LNode>? rightLayerNodes")
    phase=re.sub(r"\s*(int (left|right)LayerIndex = -1;|rightLayerIndex = layerIter.previousIndex\(\);|leftLayerIndex = rightLayerIndex;)","",phase)
    phase=phase.replace("layerIter.hasNext() ? layerIter.next() : null","layerIndex < layeredGraph.layers.length ? layeredGraph.layers[layerIndex++] : null").replace("LGraphUtil.placeNodesHorizontally","_placeNodesHorizontally")
    phase=re.sub(r"monitor, layeredGraph, leftLayerNodes, leftLayerIndex,\s*rightLayerNodes","leftLayerNodes, rightLayerNodes",phase)
    phase=re.sub(r"Iterables.all\((\w+),\s*PolylineEdgeRouter.PRED_EXTERNAL_WEST_OR_EAST_PORT\)",r"\1!.every(_externalHorizontal)",phase)
    phase=re.sub(r"xpos \+= ([^;]+);",r"xpos = _float32(xpos + \1);",phase)
    out+=["void _routeOrthogonal(LGraph layeredGraph){"+translate(phase)+"}",
          "bool _externalHorizontal(LNode n) => n.type == NodeType.externalPort && {PortSide.west,PortSide.east}.contains(n.getProperty(extPortSide));"]
    emit(util,"placeNodesHorizontally","void _placeNodesHorizontally(Layer layer, double xoffset)",[
        ("Alignment alignment = node.getProperty(LayeredOptions.ALIGNMENT)","int alignment = node.getProperty(_routingAlignment)"),
        ("case LEFT:","case 1:"),("case RIGHT:","case 2:"),("case CENTER:","case 3:"),("(double) outports","outports")])
    out+=["""class _Channel {
      _Channel(this.edgeSpacing,this.random,[_RoutingDirectionStrategy? strategy]) : routingStrategy = strategy ?? _WestToEastRoutingStrategy();
      final double edgeSpacing; final JavaRandom random;
      final _RoutingDirectionStrategy routingStrategy;
      late final double conflictThreshold = 0.5 * edgeSpacing;
      late double criticalConflictThreshold;
      static const tolerance=1e-3, criticalThresholdFactor=0.2;
      static const conflictPenalty=1, crossingPenalty=16;
      late final segmentSplitter = _Splitter(this);
    """]
    s=body(channel,"routeEdges")
    s=re.sub(r"if \(debugPrefix.*?\n\s*\}","",s,flags=re.S)
    s=s.replace("Random random = layeredGraph.getProperty(InternalProperties.RANDOM);","")
    out+=["int routeEdges(Iterable<LNode>? sourceLayerNodes,Iterable<LNode>? targetLayerNodes,double startPos){"+translate(s)+"}"]
    emit(channel,"minimumHorizontalSegmentDistance","double minimumHorizontalSegmentDistance(List<_HyperEdgeSegment> edgeSegments)",
         [(f"edgeSegments.stream().flatMap(segment -> segment.get{side}ConnectionCoordinates().stream())",
           f"edgeSegments.expand((segment) => segment.get{side}ConnectionCoordinates())") for side in ["Incoming","Outgoing"]])
    emit(channel,"minimumDifference","double minimumDifference(Iterable<double> numberStream)",[
        ("numberStream.sorted().distinct().collect(Collectors.toList())","(numberStream.toSet().toList()..sort())"),
        ("Iterator<Double> iter = numbers.iterator();","int index=0;"),("iter.next()","numbers[index++]"),("iter.hasNext()","index < numbers.length")])
    emit(channel,"createHyperEdgeSegments","void createHyperEdgeSegments(Iterable<LNode>? nodes,PortSide portSide,List<_HyperEdgeSegment> hyperEdges,Map<LPort,_HyperEdgeSegment> portToHyperEdgeSegmentMap)",[
        ("node.getPorts(PortType.OUTPUT, portSide)","node.ports.where((p) => p.side == portSide && p.outgoingEdges.isNotEmpty)"),
        ("HyperEdgeSegment hyperEdge =","HyperEdgeSegment? hyperEdge =")])
    emit(channel,"createDependencyIfNecessary","int createDependencyIfNecessary(_HyperEdgeSegment he1,_HyperEdgeSegment he2)")
    emit(channel,"countConflicts","int countConflicts(List<double> posis1,List<double> posis2)",[
        (f"Iterator<Double> iter{i} = posis{i}.iterator();",f"int i{i}=0;") for i in [1,2]]+
        [(f"iter{i}.next()",f"posis{i}[i{i}++]") for i in [1,2]]+[(f"iter{i}.hasNext()",f"i{i} < posis{i}.length") for i in [1,2]])
    emit(channel,"countCrossings","static int countCrossings(List<double> posis,double start,double end)")
    emit(channel,"breakCriticalCycles","void breakCriticalCycles(List<_HyperEdgeSegment> edgeSegments,JavaRandom random)",[
         ("if (segmentSplitter == null) {\n            segmentSplitter = new HyperEdgeSegmentSplitter(this);\n        }","")])
    emit(channel,"breakNonCriticalCycles","void breakNonCriticalCycles(List<_HyperEdgeSegment> edgeSegments,JavaRandom random)")
    emit(channel,"topologicalNumbering","static void topologicalNumbering(List<_HyperEdgeSegment> segments)")
    out+=["}","class _Splitter { _Splitter(this.routingGenerator); final _Channel routingGenerator;"]
    emit(splitter,"splitSegments","void splitSegments(List<_HyperEdgeSegmentDependency> dependenciesToResolve,List<_HyperEdgeSegment> segments,double criticalConflictThreshold)",[
        ("segmentsToSplit.stream()\n            .sorted((hes1, hes2) -> Double.compare(hes1.getLength(), hes2.getLength()))\n            .forEach(segment -> split(segment, segments, freeAreas, criticalConflictThreshold));",
         "final ordered=segmentsToSplit.indexed.toList()..sort((a,b){final byLength=a.$2.length.compareTo(b.$2.length);return byLength!=0?byLength:a.$1.compareTo(b.$1);}); for(final entry in ordered){split(entry.$2,segments,freeAreas,criticalConflictThreshold);}")])
    find=body(splitter,"findFreeAreas")
    stream=find[find.index("Stream<Double> inCoordinates"):find.index("for (int i")]
    emit(splitter,"findFreeAreas","List<_FreeArea> find_FreeAreas(List<_HyperEdgeSegment> segments,double criticalConflictThreshold)",[
        (stream,"final sortedCoordinates=[for(final s in segments) ...s.incomingCoords,for(final s in segments) ...s.outgoingCoords]..sort();\n")])
    emit(splitter,"decideWhichSegmentsToSplit","LinkedHashSet<_HyperEdgeSegment> decideWhichSegmentsToSplit(List<_HyperEdgeSegmentDependency> dependencies)")
    emit(splitter,"split","void split(_HyperEdgeSegment segment,List<_HyperEdgeSegment> segments,List<_FreeArea> freeAreas,double criticalConflictThreshold)")
    emit(splitter,"updateDependencies","void updateDependencies(_HyperEdgeSegment segment,List<_HyperEdgeSegment> segments)",[("= segment.getSplitPartner();","= segment.getSplitPartner()!;")])
    emit(splitter,"computePositionToSplitAndUpdateFreeAreas","double computePositionToSplitAndUpdate_FreeAreas(_HyperEdgeSegment segment,List<_FreeArea> freeAreas,double criticalConflictThreshold)",[
        ("center(segment)","segmentCenter(segment)"),("center(freeAreas.get(bestAreaIndex))","areaCenter(freeAreas.get(bestAreaIndex))")])
    emit(splitter,"chooseBestAreaIndex","int chooseBestAreaIndex(_HyperEdgeSegment segment,List<_FreeArea> freeAreas,int fromIndex,int toIndex)")
    emit(splitter,"rateArea","_AreaRating rateArea(_HyperEdgeSegment segment,_HyperEdgeSegment splitSegment,_HyperEdgeSegment splitPartner,_FreeArea area)",[("center(area)","areaCenter(area)")])
    emit(splitter,"updateConsideringBothOrderings","void updateConsideringBothOrderings(_AreaRating rating,_HyperEdgeSegment s1,_HyperEdgeSegment s2)")
    emit(splitter,"countCrossingsForSingleOrdering","int countCrossingsForSingleOrdering(_HyperEdgeSegment left,_HyperEdgeSegment right)")
    emit(splitter,"isBetter","bool isBetter(_FreeArea currArea,_AreaRating currRating,_FreeArea bestArea,_AreaRating bestRating)")
    emit(splitter,"useArea","void useArea(List<_FreeArea> freeAreas,int usedAreaIndex,double criticalConflictThreshold)",[("center(oldArea)","areaCenter(oldArea)")])
    for i,signature in enumerate(["double segmentCenter(_HyperEdgeSegment s)","double areaCenter(_FreeArea a)","double center(double p1,double p2)"]):
        emit(splitter,"center",signature,occurrence=i)
    out+=["}", """class _FreeArea { _FreeArea(this.startPosition,this.endPosition); final double startPosition,endPosition;
                   double get size=>endPosition-startPosition; }
        class _AreaRating { _AreaRating(this.dependencies,this.crossings); int dependencies,crossings; }
        abstract class _RoutingDirectionStrategy {
          final createdJunctionPoints=<(double,double)>{}; void clearCreatedJunctionPoints()=>createdJunctionPoints.clear();
          PortSide get sourcePortSide; PortSide get targetPortSide;
          double getPortPositionOnHyperNode(LPort port);
          void calculateBendPoints(_HyperEdgeSegment segment,double startPos,double edgeSpacing);
    """]
    emit(base,"addJunctionPointIfNecessary","void addJunctionPointIfNecessary(LEdge edge,_HyperEdgeSegment segment,KVector pos,bool vertical)")
    for direction, source in [("WestToEast",west),("NorthToSouth",north),("SouthToNorth",south)]:
        out.append("} class _"+direction+"RoutingStrategy extends _RoutingDirectionStrategy {")
        emit(source,"getPortPositionOnHyperNode","double getPortPositionOnHyperNode(LPort port)")
        for side in ["Source","Target"]:
            side_body=body(source,"get"+side+"PortSide")
            value=re.fullmatch(r"\s*return PortSide\.(\w+);\s*",side_body)[1].lower()
            out.append(f"PortSide get {side.lower()}PortSide => PortSide.{value};")
        emit(source,"calculateBendPoints","void calculateBendPoints(_HyperEdgeSegment segment,double startPos,double edgeSpacing)",[("HyperEdgeSegment splitPartner =","HyperEdgeSegment? splitPartner =")])
    out+=["}", """class _HyperEdgeSegment {
        _HyperEdgeSegment(this.routingStrategy);
        final _RoutingDirectionStrategy routingStrategy;
        final ports = <LPort>[];
        int mark=0, routingSlot=0, inWeight=0, outWeight=0, criticalInWeight=0, criticalOutWeight=0;
        double startPosition=double.nan, endPosition=double.nan; double get startCoordinate=>startPosition; double get endCoordinate=>endPosition;
        final incomingCoords=<double>[], outgoingCoords=<double>[];
        final incomingDeps=<_HyperEdgeSegmentDependency>[], outgoingDeps=<_HyperEdgeSegmentDependency>[];
        _HyperEdgeSegment? splitBy,splitPartner;
    """]
    emit(segment,"getLength","double get length")
    emit(segment,"representsHyperedge","bool get representsHyperedge")
    emit(segment,"isDummy","bool get isDummy")
    emit(segment,"addPortPositions","void addPortPositions(LPort port,Map<LPort,_HyperEdgeSegment> map)",[
         ("hyperEdgeSegmentMap.put(port, this)","map[port] = this"),("hyperEdgeSegmentMap","map"),
         ("port.getConnectedPorts()","[for(final edge in port.incomingEdges) edge.source!,for(final edge in port.outgoingEdges) edge.target!]")])
    emit(segment,"insertSorted","static void insertSorted(List<double> list,double value)",[
        ("ListIterator<Double> listIter = list.listIterator();","int index=0;"),("listIter.hasNext()","index < list.length"),
        ("listIter.next().floatValue()","_float32(list[index++])"),("listIter.previous()","index--"),("listIter.add(Double.valueOf(value))","list.insert(index,value)")])
    emit(segment,"recomputeExtent","void recomputeExtent()",[("recomputeExtent(","_extend(")])
    emit(segment,"recomputeExtent","void _extend(List<double> positions)",occurrence=1)
    emit(segment,"simulateSplit","(_HyperEdgeSegment,_HyperEdgeSegment) simulateSplit()",[("Pair.of(","(")])
    emit(segment,"splitAt","_HyperEdgeSegment splitAt(double splitPosition)",[
        ("splitPartner = new HyperEdgeSegment(routingStrategy);","final partner = new HyperEdgeSegment(routingStrategy); this.splitPartner=partner;"),
        ("splitPartner.setSplitPartner","partner.setSplitPartner"),("splitPartner.outgoing","partner.outgoing"),
        ("splitPartner.incoming","partner.incoming"),("splitPartner.recomputeExtent()","partner.recomputeExtent()"),("return splitPartner;","return partner;")])
    out+=["}", """enum _DependencyType { regular,critical }
        class _HyperEdgeSegmentDependency {
          _HyperEdgeSegmentDependency(this.type,_HyperEdgeSegment source,_HyperEdgeSegment target,this.weight) {
            setSource(source); setTarget(target);
          }
          final _DependencyType type;
          final int weight;
          _HyperEdgeSegment? source,target;
    """]
    emit(dependency,"createAndAddRegular","static _HyperEdgeSegmentDependency createRegular(_HyperEdgeSegment source,_HyperEdgeSegment target,int weight)")
    emit(dependency,"createAndAddCritical","static _HyperEdgeSegmentDependency createCritical(_HyperEdgeSegment source,_HyperEdgeSegment target)")
    emit(dependency,"remove","void remove()")
    emit(dependency,"reverse","void reverse()",[("HyperEdgeSegment old","HyperEdgeSegment? old")])
    emit(dependency,"setSource","void setSource(_HyperEdgeSegment? newSource)",[("source.getOutgoing","source!.getOutgoing")])
    emit(dependency,"setTarget","void setTarget(_HyperEdgeSegment? newTarget)",[("target.getIncoming","target!.getIncoming")])
    out+=["}"]
    return "\n".join(out).replace("find_FreeAreas","findFreeAreas").replace("Update_FreeAreas","UpdateFreeAreas")


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("sources",type=Path)
    parser.add_argument("--check",action="store_true")
    args=parser.parse_args()
    with zipfile.ZipFile(args.sources) as jar:
        raw=[jar.read(root+p+".java") for p in paths]
    digest=hashlib.sha256(b"".join(raw)).hexdigest()
    if digest!='d82980149d9b15811455ae13f63fed6e2f04070354fb4eec49b26a6f9ab2eea0': raise ValueError(f"Unexpected orthogonal routing source {digest}")
    sources=[re.sub(r"/\*.*?\*/|//[^\n]*","",r.decode(),flags=re.S) for r in raw]
    result=generate(sources,raw[0].decode().split("*/",1)[0]+"*/")
    with tempfile.TemporaryDirectory() as tmp:
        f=Path(tmp)/target.name
        f.write_text(result)
        subprocess.run(["dart","format","--language-version=3.12",f],check=True)
        if args.check:
            if f.read_bytes()!=target.read_bytes(): raise ValueError("Orthogonal routing regeneration differs")
        else: target.write_bytes(f.read_bytes())
