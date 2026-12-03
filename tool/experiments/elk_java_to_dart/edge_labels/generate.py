"""Generate ELK's center and end label phases from the pinned Java sources."""

import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import tempfile
import zipfile
import sys

sys.dont_write_bytecode = True
import ends

HERE = Path(__file__).resolve().parent
ENUMS = {
    "EdgeLabelSideSelection": "ALWAYS_UP ALWAYS_DOWN DIRECTION_UP DIRECTION_DOWN SMART_UP SMART_DOWN",
    "CenterEdgeLabelPlacementStrategy": "MEDIAN_LAYER TAIL_LAYER HEAD_LAYER SPACE_EFFICIENT_LAYER WIDEST_LAYER CENTER_LAYER",
    "PortSide": "NORTH EAST SOUTH WEST",
    "NodeType": "NORMAL LONG_EDGE LABEL EXTERNAL_PORT",
    "LabelSide": "ABOVE BELOW INLINE",
    "ElkEdgeLabelPlacement": "CENTER HEAD TAIL",
    "ElkDirection": "RIGHT LEFT DOWN UP",
}


def camel(s):
    head, *tail = s.lower().split("_")
    return head + "".join(i.title() for i in tail)


def method_source(src, name, index=0):
    pattern = (
        r"^ *(?:(?:public|private|protected|static|final) )*([\w<>\[\], ]+) "
        + name
        + r"\(([^)]*)\)\s*\{"
    )
    m = list(re.finditer(pattern, src, re.M))[index]
    depth = 1
    for end in range(m.end(), len(src)):
        depth += (src[end] == "{") - (src[end] == "}")
        if not depth:
            return m[1].strip(), m[2], re.sub(r"\s+", " ", src[m.end() : end]).strip()
    raise ValueError(name)


def dart(s):
    rep = {
        "Direction": "ElkDirection",
        "EdgeLabelPlacement.": "ElkEdgeLabelPlacement.",
        "EdgeLabelPlacement.CENTER": "ElkEdgeLabelPlacement.center",
        "Map<CenterEdgeLabelPlacementStrategy, List<LabelDummyInfo>>": "Map<CenterEdgeLabelPlacementStrategy,List<LabelDummyInfo>>",
        "Lists.newArrayList()": "[]",
        "new ArrayDeque<>()": "Queue()",
        "Collection<": "Iterable<",
        "Deque<": "Queue<",
        "ListIterator<": "Iterator<",
        ".isVertical()": ".vertical",
        ".getIncomingEdges()": ".incomingEdges",
        ".getOutgoingEdges()": ".outgoingEdges",
        ".getConnectedEdges()": ".connectedEdges",
        ".getSource()": ".source!",
        ".getTarget()": ".target!",
        ".getNode()": ".node",
        ".getPorts()": ".ports",
        ".getLabels()": ".labels",
        ".getType()": ".type",
        ".getNodes()": ".nodes",
        ".getPosition()": ".position",
        ".getSize()": ".size",
        ".getLayer()": ".layer!",
        ".getLayers()": ".layers",
        ".getLayerlessNodes()": ".layerlessNodes",
        ".getGraph()": ".graph",
        ".getSide()": ".side",
        ".getPort()": ".port",
        ".iterator().next()": ".first",
        ".iterator().hasNext()": ".isNotEmpty",
        ".peek()": ".first",
        ".peekLast()": ".last",
        ".poll()": ".removeFirst()",
        ".getPorts(PortType.INPUT).first": ".ports.firstWhere((p)=>p.incomingEdges.isNotEmpty)",
        ".getPorts(PortType.OUTPUT).first": ".ports.firstWhere((p)=>p.outgoingEdges.isNotEmpty)",
        ".isInlineEdgeLabel()": ".isInlineEdgeLabel",
        ".opposite()": ".opposite",
        ".setType(NodeType.LABEL)": ".type=NodeType.LABEL",
        ".getProperty(InternalProperties.REVERSED)": ".reversed",
        ".getProperty(InternalProperties.REPRESENTED_LABELS)": ".getProperty(representedLabels)!",
        "InternalProperties.REPRESENTED_LABELS": "representedLabels",
        "InternalProperties.ORIGIN": "labelDummyOriginEdge",
        "InternalProperties.LONG_EDGE_SOURCE": "longEdgeSource",
        "InternalProperties.LONG_EDGE_TARGET": "longEdgeTarget",
        "InternalProperties.LONG_EDGE_BEFORE_LABEL_DUMMY": "longEdgeBeforeLabelDummy",
        "InternalProperties.LABEL_SIDE": "selectedLabelSide",
        "LayeredOptions.PORT_CONSTRAINTS": "portConstraints",
        "PortConstraints.FIXED_POS": "PortConstraints.fixedPos",
        "LayeredOptions.EDGE_LABELS_CENTER_LABEL_PLACEMENT_STRATEGY": "centerLabelStrategy",
        "LayeredOptions.EDGE_LABELS_SIDE_SELECTION": "labelSideSelection",
        "LayeredOptions.EDGE_LABELS_PLACEMENT": "labelPlacement",
        "LayeredOptions.EDGE_LABELS_INLINE": "loopInlineLabel",
        "LayeredOptions.DIRECTION": "labelLayoutDirection",
        "LayeredOptions.EDGE_THICKNESS": "labelEdgeThickness",
        "LayeredOptions.SPACING_EDGE_LABEL": "edgeLabelSpacing",
        "LayeredOptions.SPACING_LABEL_LABEL": "labelStackSpacing",
        "LayeredOptions.SPACING_EDGE_NODE_BETWEEN_LAYERS": "labelEdgeNodeBetween",
        "LayeredOptions.SPACING_NODE_NODE_BETWEEN_LAYERS": "labelNodeNodeBetween",
        "LayeredOptions.ALIGNMENT": "labelAlignment",
        "Math.max": "math.max",
        "Math.floor(": "_floor(",
        "Math.ceil(": "_ceil(",
        ".doubleValue()": "",
        ".stream()": "",
        ".flatMap(": ".expand(",
        ".filter(": ".where(",
        ".allMatch(": ".every(",
        ".size()": ".length",
        ".isEmpty()": ".isEmpty",
        ".values()": ".values",
        ".subList(": ".sublist(",
        ".apply(": ".call(",
        "Function<LNode, LNode>": "LNode Function(LNode)",
        "boolean": "bool",
        "double[]": "List<double>",
        "LEdge[]": "List<LEdge>",
        " new ": " ",
        "new ": "",
        "=> new ": "=> ",
        " -> ": "=>",
        "Integer.MAX_VALUE": "2147483647",
        "Double.compare(": "_compare(",
        " : graph)": " : graph.layers)",
        " : layeredGraph)": " : layeredGraph.layers)",
        " : layer)": " : layer.nodes)",
        "(LEdge) ": "",
        "INCLUDE_LABEL": "includeLabel",
    }
    # Longest first avoids rewriting property prefixes and nested generic names.
    for a, b in sorted(rep.items(), key=lambda x: -len(x[0])):
        s = s.replace(a, b)
    s = re.sub(r"\bAlignment\.LEFT\b", "1", s)
    s = re.sub(r"\bAlignment\.RIGHT\b", "2", s)
    # Normalize Java enum names after the type conversion.
    s = (
        s.replace("getProperty(representedLabels)", "getProperty(_representedLabels)")
        .replace("setProperty(representedLabels", "setProperty(_representedLabels")
        .replace("assert(portSide != null);", "")
    )
    s = (
        s.replace("ElkElkEdgeLabelPlacement", "ElkEdgeLabelPlacement")
        .replace("layoutElkDirection", "layoutDirection")
        .replace("labelLayoutElkDirection", "labelLayoutDirection")
        .replace("basedOnElkDirection", "basedOnDirection")
        .replace("sideForRightwardEdges", "sideForRightwardEdges")
    )
    for enum, values in ENUMS.items():
        for value in values.split():
            s = re.sub(
                r"\b" + enum + r"\." + value + r"\b", enum + "." + camel(value), s
            )
    s = re.sub(r"\bfor\s*\((?:final )?[\w<>]+ (\w+) : ", r"for (final \1 in ", s)
    s = re.sub(r"\bassert (.*?);", r"assert(\1);", s)
    s = re.sub(r"\.get\(([^(),]+)\)", r"[\1]", s)
    s = re.sub(r"(?<![.\w])(\w+)\s*=>", r"(\1)=>", s)
    s = s.replace(
        ".getPorts(PortType.INPUT).first",
        ".ports.firstWhere((p)=>p.incomingEdges.isNotEmpty)",
    ).replace(
        ".getPorts(PortType.OUTPUT).first",
        ".ports.firstWhere((p)=>p.outgoingEdges.isNotEmpty)",
    )
    return s.replace("assert(portSide != null);", "")


class Translator:
    def __init__(self, src):
        self.src = src

    def m(self, c, n, *, extra=None, sig=None, occ=0, cases=None):
        typ, params, b = method_source(self.src[c], n, occ)
        if extra:
            for a, x in extra.items():
                if a not in b:
                    raise ValueError((n, a, b))
                b = b.replace(a, x)
        if cases:
            for enum in cases.split():
                for v in ENUMS[enum].split():
                    b = re.sub(r"case " + v + r":", "case " + enum + "." + v + ":", b)
        b = re.sub(r"monitor\.begin\([^;]+;|monitor\.done\(\);", "", b)
        return (
            dart(sig or (typ + " " + n + "(" + params.replace("final ", "") + ")"))
            + " {\n"
            + dart(b)
            + "\n}\n"
        )

    def phase(self, c, name="layeredGraph", **kwargs):
        return self.m(
            c, "process", sig="@override void process(LGraph " + name + ")", **kwargs
        )


def center(t):
    m = t.m
    c = "LabelDummyInserter"
    result = "class LabelDummyInserter implements ILayoutProcessor {\n"
    result += t.phase(
        c,
        extra={
            "Lists.newArrayListWithCapacity(edge.getLabels().size())": "<LLabel>[]",
            "ListIterator<LLabel> iterator = edge.getLabels().listIterator(); while (iterator.hasNext()) { LLabel label = iterator.next();": "for (LLabel label : edge.getLabels().toList()) {",
            "iterator.remove();": "edge.getLabels().remove(label);",
            "double edgeLabelSpacing =": "double edgeGap =",
            " += edgeLabelSpacing": " += edgeGap",
        },
    )
    result += m(
        c,
        "edgeNeedsToBeProcessed",
        extra={
            "Iterables.any(edge.getLabels(), CENTER_LABEL)": "edge.getLabels().any((l)=>l.getProperty(labelPlacement)==ElkEdgeLabelPlacement.center)"
        },
    )
    result += m(c, "retrieveThickness") + m(c, "createLabelDummy") + "}\n"
    c = "LabelDummyRemover"
    result += "class LabelDummyRemover implements ILayoutProcessor {\n"
    result += t.phase(
        c,
        extra={
            "ListIterator<LNode> nodeIterator = layer.getNodes().listIterator(); while (nodeIterator.hasNext()) { LNode node = nodeIterator.next();": "for(LNode node : layer.getNodes().toList()) {",
            "nodeIterator.remove();": "layer.getNodes().remove(node); node.layer=null;",
            "new KVector(node.getPosition())": "node.getPosition().clone()",
            "layeredGraph.getProperty(LayeredOptions.EDGE_ROUTING) == EdgeRouting.POLYLINE": "layeredGraph.getProperty(routedAsPolyline)",
            "double edgeLabelSpacing =": "double edgeGap =",
            "thickness + edgeLabelSpacing": "thickness + edgeGap",
            "-thickness - edgeLabelSpacing": "-thickness - edgeGap",
        },
    ).replace(
        "node.getProperty(labelDummyOriginEdge);",
        "node.getProperty(labelDummyOriginEdge)!;",
    )
    result += (
        m(c, "placeLabelsForHorizontalLayout")
        + m(
            c,
            "placeLabelsForVerticalLayout",
            extra={
                "Lists.reverse(effectiveLabels)": "effectiveLabels.reversed.toList()"
            },
        )
        + "}\n"
    )
    return result


def switcher(t):
    m = t.m
    c = "LabelDummySwitcher"
    result = "class LabelDummySwitcher implements ILayoutProcessor { late List<double> layerWidths;\n"
    result += t.phase(
        c,
        extra={
            "new double[layeredGraph.getLayers().size()]": "List.filled(layeredGraph.getLayers().size(),0)",
            "layerWidths = null;": "",
            "labelDummyInfos.get(strategy)": "labelDummyInfos[strategy]!",
        },
    )
    for name in "assignIdsToLayers gatherLabelDummyInfos calculateLayerWidths processStrategy findWidestLayerTargetId findCenterLayerTargetId computeLayerWidthSums findMedianLayerTargetId findEndLayerTargetId setEndLayerNodeAlignment isPartOfReversedEdge computeSpaceEfficientAssignment performTrivialAssignments assignToWiderLayer findPotentiallyWidestLayer assignLayer swapNodes updateLongEdgeSourceLabelDummyInfo doUpdateLongEdgeLabelDummyInfo".split():
        args = {}
        if name == "gatherLabelDummyInfos":
            args = {
                "extra": {
                    "new EnumMap<>(CenterEdgeLabelPlacementStrategy.class)": "{}",
                    "infos.put(strategy, new ArrayList<LabelDummyInfo>());": "infos[strategy]=[];",
                    "infos.get(dummyInfo.placementStrategy).add": "infos[dummyInfo.placementStrategy]!.add",
                }
            }
        if name == "calculateLayerWidths":
            args = {
                "extra": {
                    "LGraphUtil.findMaxNonDummyNodeWidth(layer, false)": "_maxNormalWidth(layer)"
                }
            }
        if name == "processStrategy":
            args = {
                "cases": "CenterEdgeLabelPlacementStrategy",
                "extra": {
                    "case CENTER_LAYER:": "case SPACE_EFFICIENT_LAYER: break; case CENTER_LAYER:"
                },
            }
        if name == "computeLayerWidthSums":
            args = {
                "extra": {
                    "new double[labelDummyInfo.totalDummyCount()]": "List.filled(labelDummyInfo.totalDummyCount(),0)"
                }
            }
        if name == "findMedianLayerTargetId":
            args = {"extra": {" / 2;": " ~/ 2;"}}
        if name == "setEndLayerNodeAlignment":
            args = {
                "extra": {
                    "boolean isPartOfReversedEdge =": "boolean reversed =",
                    "&& !isPartOfReversedEdge)": "&& !reversed)",
                    "&& isPartOfReversedEdge)": "&& reversed)",
                }
            }
        if name == "performTrivialAssignments":
            args = {"extra": {"new ArrayList<>(labelDummyInfos.size())": "[]"}}
        if name == "findPotentiallyWidestLayer":
            args = {
                "extra": {
                    "LabelDummyInfo largestUnassignedLabel = null;": "LabelDummyInfo? largestUnassignedLabel;"
                }
            }
        if name == "swapNodes":
            args = {
                "extra": {
                    "LGraphUtil.toEdgeArray(inputPort1.getIncomingEdges())": "inputPort1.getIncomingEdges().toList()",
                    "LGraphUtil.toEdgeArray(outputPort1.getOutgoingEdges())": "outputPort1.getOutgoingEdges().toList()",
                    "LGraphUtil.toEdgeArray(inputPort2.getIncomingEdges())": "inputPort2.getIncomingEdges().toList()",
                    "LGraphUtil.toEdgeArray(outputPort2.getOutgoingEdges())": "outputPort2.getOutgoingEdges().toList()",
                    "labelDummy.setLayer(dummy2LayerPosition, layer2);": "_moveTo(labelDummy, dummy2LayerPosition,layer2);",
                    "longEdgeDummy.setLayer(dummy1LayerPosition, layer1);": "_moveTo(longEdgeDummy,dummy1LayerPosition,layer1);",
                }
            }
        f = (
            m(c, name, **args)
            .replace(".setTarget(inputPort1)", ".target=inputPort1")
            .replace(".setTarget(inputPort2)", ".target=inputPort2")
            .replace(".setSource(outputPort1)", ".source=outputPort1")
            .replace(".setSource(outputPort2)", ".source=outputPort2")
            .replace(".usesLabelSizeInformation()", ".usesLabelSizeInformation")
            .replace("nonTrivialLabels.sort(", "_stableSort(nonTrivialLabels,")
        )
        result += f
    result += "}\nclass LabelDummyInfo { final LNode labelDummy; late CenterEdgeLabelPlacementStrategy placementStrategy; var leftLongEdgeDummies=<LNode>[],rightLongEdgeDummies=<LNode>[]; late int leftmostLayerId,rightmostLayerId;\n"
    raw = t.src[c].replace(
        "private LabelDummyInfo(final", "private void construct(final"
    )
    typ, params, b = method_source(raw, "construct")
    result += (
        "LabelDummyInfo(this.labelDummy,CenterEdgeLabelPlacementStrategy defaultPlacementStrategy){"
        + dart(b.replace("this.labelDummy = labelDummy;", ""))
        + "}\n"
    )
    for name in "gatherLeftLongEdgeDummies gatherRightLongEdgeDummies totalDummyCount ithDummyNode".split():
        f = (
            m(c, name)
            .replace(
                "Lists.reverse(leftLongEdgeDummies)",
                "leftLongEdgeDummies.reversed.toList()",
            )
            .replace(
                "rightLongEdgeDummies.get(i - leftLongEdgeDummies.length - 1)",
                "rightLongEdgeDummies[i-leftLongEdgeDummies.length-1]",
            )
        )
        result += f
    return result + "}\n"


def selector(t):
    m = t.m
    c = "LabelSideSelector"
    result = "class LabelSideSelector implements ILayoutProcessor {\n" + t.phase(
        c, cases="EdgeLabelSideSelection"
    )
    for name in "sameSide basedOnDirection smart smartForConsecutiveDummyNodeRun applyForDummyNodeRunWithSimpleLoops getLongEdgeEndNode applyLabelSidesToLabelDummyRun smartForRegularNode smartForRegularNodePortEndLabels".split():
        args = {}
        if name == "smart":
            args = {
                "cases": "NodeType",
                "extra": {
                    "labelDummiesInQueue++; case LONG_EDGE:": "labelDummiesInQueue++; continue addDummy; addDummy: case LONG_EDGE:",
                    "smartForRegularNode(node, defaultSide); default:": "smartForRegularNode(node, defaultSide); continue checkQueue; checkQueue: default:",
                },
            }
        if name == "applyForDummyNodeRunWithSimpleLoops":
            args = {
                "extra": {
                    "Lists.newArrayListWithCapacity(dummyNodes.size())": "<LNode>[]",
                    "LNode prevLongEdge": "LNode? prevLongEdge",
                    "LNode currLongEdge": "LNode? currLongEdge",
                }
            }
        if name == "getLongEdgeEndNode":
            args = {
                "sig": "LNode? getLongEdgeEndNode(LNode labelDummy,bool source)",
                "extra": {"LPort endPort": "final endPort"},
            }
        if name == "smartForRegularNode":
            args = {
                "extra": {
                    "new ArrayDeque<>(node.getPorts().size())": "Queue()",
                    "PortSide currentPortSide = null;": "PortSide? currentPortSide;",
                    "endLabelQueue, currentPortSide,": "endLabelQueue, currentPortSide!,",
                    "List<LLabel> portEndLabels": "final portEndLabels",
                    "EndLabelPreprocessor.gatherLabels": "gatherEndLabels",
                }
            }
        f = m(c, name, **args)
        f = (
            f.replace("doesEdgePointRight(node)", "nodePointsRight(node)")
            .replace("applyLabelSide(edge,", "applyEdgeSide(edge,")
            .replace("applyLabelSide(endLabelQueue", "applyLabelListSide(endLabelQueue")
            .replace("applyLabelSide(labelList", "applyLabelListSide(labelList")
        )
        result += f
    result += m(c, "applyLabelSide").replace(
        "labelDummy.getProperty(labelDummyOriginEdge);",
        "labelDummy.getProperty(labelDummyOriginEdge)!;",
    )
    result += m(
        c, "applyLabelSide", sig="void applyEdgeSide(LEdge edge,LabelSide side)", occ=1
    )
    result += m(
        c,
        "applyLabelSide",
        sig="void applyLabelListSide(List<LLabel> labels,LabelSide side)",
        occ=2,
    )
    result += m(c, "doesEdgePointRight") + m(
        c, "doesEdgePointRight", sig="bool nodePointsRight(LNode labelDummy)", occ=1
    )
    return result + "}\n"


def generate(jar):
    import json

    hashes = json.loads((HERE / "hashes.json").read_text())
    src = {}
    with zipfile.ZipFile(jar) as archive:
        for path, sha in hashes.items():
            raw = archive.read(path)
            if hashlib.sha256(raw).hexdigest() != sha:
                raise ValueError(path)
            src[Path(path).stem] = re.sub(
                r"/\*.*?\*/|//[^\n]*", "", raw.decode(), flags=re.S
            )
    src.update(ends.load_sources(HERE))
    t = Translator(src)
    return (
        "// SPDX-License-Identifier: EPL-2.0 OR GPL-3.0-or-later\n// Generated from Eclipse Layout Kernel 0.12.2.\npart of '../intermediate_labels.dart';\n"
        + center(t)
        + switcher(t)
        + selector(t)
        + ends.generate(t)
    )


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("jar", type=Path)
    parser.add_argument("--check", action="store_true")
    parser.add_argument(
        "--output",
        type=Path,
        default=HERE.parents[3]
        / "packages/elk/lib/src/layered/generated/edge_labels.dart",
    )
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as tmp:
        f = Path(tmp) / "edge_labels.dart"
        f.write_text(generate(args.jar))
        subprocess.run(["dart", "format", "--language-version=3.12", f], check=True)
        if args.check:
            if args.output.read_text() != f.read_text():
                raise SystemExit("Generated labels differ")
        else:
            args.output.write_text(f.read_text())
