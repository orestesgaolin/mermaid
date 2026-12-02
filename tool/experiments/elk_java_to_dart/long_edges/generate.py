"""Generate long-edge splitting and joining from the released Java processors."""
import argparse
import hashlib
from pathlib import Path
import re
import subprocess
import tempfile
import zipfile

HERE = Path(__file__).resolve().parent
TARGET = HERE.parents[3] / "packages/elk/lib/src/layered/generated/long_edges.dart"
PKG = "org/eclipse/elk/alg/layered/intermediate/"
SIGNATURES = {
    "process": "void process(LGraph layeredGraph)",
    "createDummyNode": "LNode createDummyNode(LGraph layeredGraph, Layer targetLayer, LEdge edgeToSplit)",
    "splitEdge": "static LEdge splitEdge(LEdge edge, LNode dummyNode)",
    "setDummyNodeProperties": "static void setDummyNodeProperties(LNode dummyNode, LEdge inEdge, LEdge outEdge)",
    "moveHeadLabels": "static void moveHeadLabels(LEdge oldEdge, LEdge newEdge)",
    "joinAt": "static void joinAt(LNode longEdgeDummy, bool addUnnecessaryBendpoints)",
}
def method_body(source, name):
    marker = re.search(r"(?:public|private) (?:static )?\w+ "+name+r"\([^)]*\)\s*\{",source)
    if not marker: return None
    depth=1
    for end in range(marker.end(),len(source)):
        depth+=(source[end]=="{")-(source[end]=="}")
        if not depth:return source[marker.end():end]
    raise ValueError(name)

def translate(s):
    s=re.sub(r"monitor\.(begin|done)\([^;]*;","",s)
    s=s.replace("ListIterator<Layer> layerIter = layeredGraph.getLayers().listIterator();","int nextIndex = 0;")
    s=s.replace("layerIter.hasNext()","nextIndex < layeredGraph.layers.length").replace("layerIter.next()","layeredGraph.layers[nextIndex++]")
    s=s.replace("assert nextIndex < layeredGraph.layers.length;","assert(nextIndex < layeredGraph.layers.length);")
    for decl,loop,read,remove in [
            ("ListIterator<LLabel> labelIterator = oldEdge.getLabels().listIterator();","while (labelIterator.hasNext())","LLabel label = labelIterator.next();","labelIterator.remove();"),
            ("ListIterator<LNode> nodeIterator = layer.getNodes().listIterator();","while (nodeIterator.hasNext())","LNode node = nodeIterator.next();","nodeIterator.remove();")]:
        is_label="label" in decl
        owner="oldEdge.labels" if is_label else "layer.nodes"
        s=s.replace(decl,"").replace(loop,"for (final "+("label" if is_label else "node")+" in "+owner+".toList())").replace(read,"").replace(remove,owner+".remove("+("label" if is_label else "node")+");")
    mappings={
        "for (Layer layer : layeredGraph)":"for (final layer in layeredGraph.layers)",
        "for (LNode node : layer)":"for (final node in layer.nodes)",
        "for (LPort port : node.getPorts())":"for (final port in node.ports)",
        "for (LEdge edge : port.getOutgoingEdges())":"for (final edge in port.outgoingEdges)",
        "for (LLabel label: droppedEdge.getLabels())":"for (final label in droppedEdge.labels)",
        "for (KVector bendPoint : droppedEdge.getBendPoints())":"for (final bendPoint in droppedEdge.bendPoints.points)",
        "for (KVector jp : droppedJunctionsPoints)":"for (final jp in droppedJunctionsPoints.points)",
        "node.setLayer(targetLayer);":"node.layer=targetLayer; targetLayer.nodes.add(node);",
        "dummyNode.setLayer(targetLayer);":"dummyNode.layer=targetLayer; targetLayer.nodes.add(dummyNode);",
        "new LPort()":"LPort(dummyNode)",".setNode(dummyNode);":".node = dummyNode;",
        "dummyInput.node = dummyNode;":"dummyNode.ports.add(dummyInput);","dummyOutput.node = dummyNode;":"dummyNode.ports.add(dummyOutput);",
        "Layer targetLayer =":"Layer? targetLayer =",
        "InternalProperties.ORIGIN":"longEdgeOrigin","LayeredOptions.EDGE_THICKNESS":"labelEdgeThickness",
        "LayeredOptions.PORT_CONSTRAINTS":"portConstraints","PortConstraints.FIXED_POS":"PortConstraints.fixedPos",
        "LayeredOptions.JUNCTION_POINTS":"junctionPoints","InternalProperties.LONG_EDGE_SOURCE":"longEdgeSource",
        "InternalProperties.LONG_EDGE_TARGET":"longEdgeTarget","InternalProperties.LONG_EDGE_HAS_LABEL_DUMMIES":"longEdgeHasLabelDummies",
        "InternalProperties.END_LABEL_EDGE":"endLabelEdge","LayeredOptions.UNNECESSARY_BENDPOINTS":"unnecessaryBendpoints",
        "LayeredOptions.EDGE_LABELS_PLACEMENT":"labelPlacement","EdgeLabelPlacement labelPlacement =":"final placement =",
        "labelPlacement == EdgeLabelPlacement.HEAD":"placement == ElkEdgeLabelPlacement.head",
        "longEdgeDummy.getPorts(PortSide.WEST).iterator().next()":"longEdgeDummy.ports.firstWhere((p)=>p.side==PortSide.west)",
        "longEdgeDummy.getPorts(PortSide.EAST).iterator().next()":"longEdgeDummy.ports.firstWhere((p)=>p.side==PortSide.east)",
        "NodeType.LONG_EDGE":"NodeType.longEdge","NodeType.LABEL":"NodeType.label","PortSide.WEST":"PortSide.west","PortSide.EAST":"PortSide.east",
        "Math.floor(thickness / 2)":"(thickness/2).floorToDouble()",
        ".getTarget()":".target!",".getSource()":".source!",".getLayer()":".layer",".getLayers()":".layers",".getNode()":".node",
        ".getPorts()":".ports",".getAbsoluteAnchor()":".absoluteAnchor",".getType()":".type",".getPosition()":".position",
        ".getSize()":".size",".getBendPoints()":".bendPoints",".getLabels()":".labels",
        ".getIncomingEdges()":".incomingEdges",".getOutgoingEdges()":".outgoingEdges",".size()":".length",".get(0)":".first",
        "dummyEdge.copyProperties(edge);":"dummyEdge.copyPropertiesFrom(edge); dummyEdge.reversed=edge.reversed;","boolean ":"bool ","new ":"",
        "KVector(unnecessaryBendpoint)":"unnecessaryBendpoint.clone()","KVector(bendPoint)":"bendPoint.clone()","KVector(jp)":"jp.clone()",
        "KVectorChain survivingJunctionPoints":"KVectorChain? survivingJunctionPoints","KVectorChain droppedJunctionsPoints":"KVectorChain? droppedJunctionsPoints",
        "survivingEdge.setTargetAndInsertAtIndex(droppedEdge.target!, droppedEdgeListIndex);":"survivingEdge.target=droppedEdge.target!; targetIncomingEdges.remove(survivingEdge); targetIncomingEdges.insert(droppedEdgeListIndex,survivingEdge);",
    }
    for old,new in mappings.items():s=s.replace(old,new)
    # ELK lazily installs an empty KVectorChain when JUNCTION_POINTS is read.
    # Preserve that state change on both edges even for empty chains.
    s=re.sub(r"(survivingEdge|droppedEdge)\.getProperty\(\s*junctionPoints\s*\)",r"_readJunctionPoints(\1)",s)
    if "KVectorChain? survivingJunctionPoints" in s:
        # Both getter calls materialize a chain, so Java's nullable fallback
        # can be eliminated from the generated method.
        s = re.sub(r"if \(droppedJunctionsPoints != null\) \{\s*if \(survivingJunctionPoints == null\) \{.*?\}\s*(for \(final jp.*?\})\s*\}", r"\1", s, flags=re.S)
        s = s.replace("KVectorChain? survivingJunctionPoints", "final survivingJunctionPoints").replace("KVectorChain? droppedJunctionsPoints", "final droppedJunctionsPoints")
    for setter in ["Source","Target","Type","Side"]:
        s=re.sub(r"\.set"+setter+r"\(([^;]+)\);","."+setter.lower()+r" = \1;",s)
    return s

parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument("sources",type=Path)
parser.add_argument("--check",action="store_true")
args=parser.parse_args()
with zipfile.ZipFile(args.sources) as jar:
    raw=[jar.read(PKG+n+".java") for n in ["LongEdgeSplitter","LongEdgeJoiner"]]
if hashlib.sha256(b"".join(raw)).hexdigest()!="f2c6d1c6104dceeb61d6b343e7fb2335a18c996dec419808a64d5a0d8903f7dd":raise ValueError("Unexpected long edge sources")
out=["\n".join(line.rstrip() for line in raw[0].decode().split("*/",1)[0].splitlines())+"*/",
     "// Generated from ELK Layered 0.12.2.", "part of '../intermediate_edges.dart';"]
for name,source in zip(["LongEdgeSplitter","LongEdgeJoiner"],raw):
    java=re.sub(r"/\*.*?\*/|//[^\n]*","",source.decode(),flags=re.S)
    out.append(f"class {name} implements ILayoutProcessor {{")
    for method,sig in SIGNATURES.items():
        s=method_body(java,method)
        if s is not None:out.append(("@override\n" if method=="process" else "")+sig+"{"+translate(s)+"}")
    out.append("}")
with tempfile.TemporaryDirectory() as tmp:
    file=Path(tmp)/TARGET.name
    file.write_text("\n".join(out))
    subprocess.run(["dart","format","--language-version=3.12",file],check=True)
    if args.check:
        if TARGET.read_bytes()!=file.read_bytes():raise ValueError("Long edge regeneration differs")
    else:TARGET.write_bytes(file.read_bytes())
