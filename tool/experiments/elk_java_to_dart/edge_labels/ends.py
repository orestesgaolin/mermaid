"""Translate the three end label phases and their shared label-cell layout."""

import hashlib
import json
import os
from pathlib import Path
import re


def load_sources(here):
    root = Path(os.environ["ELK_UPSTREAM_DIR"])
    result = {}
    for path, digest in json.loads((here / "end_sources.json").read_text()).items():
        raw = (root / path).read_bytes()
        if hashlib.sha256(raw).hexdigest() != digest:
            raise ValueError(path)
        result[Path(path).stem] = re.sub(
            r"/\*.*?\*/|//[^\n]*", "", raw.decode(), flags=re.S
        )
    return result


def generate(t):
    def m(c, n, sig=None, extra=None, i=0):
        s = t.m(c, n, occ=i, sig=sig, extra=extra)
        rep = {
            "getCellRectangle()": "cellRectangle",
            "getMinimumWidth()": "minimumContentAreaSize.x",
            "getMinimumHeight()": "minimumContentAreaSize.y",
            ".getMargin()": ".margin",
            "LMargin": "LInsets",
            ".getAnchor()": ".anchor",
            ".getOverlappingNodes()": ".overlappingNodes",
            ".getRectangleNodes()": ".rectangleNodes",
            ".getRectangle()": ".rectangle",
            ".getVerticalGap()": ".gapVertical",
            ".anyMatch(": ".any(",
            "InternalProperties.END_LABELS": "endLabelCells",
            "InternalProperties.END_LABEL_EDGE": "endLabelEdge",
            "InternalProperties.MAX_EDGE_THICKNESS": "maxEndLabelThickness",
            "node.hasProperty(endLabelCells)": "node.getProperty(endLabelCells)!=null",
            " = node.getProperty(endLabelCells);": " = node.getProperty(endLabelCells)!;",
            "LGraphAdapters.adapt(label)": "label",
            "KVector.sum(portPos, port.anchor)": "portPos.clone().add(port.anchor)",
            "label.getProperty(endLabelEdge);": "label.getProperty(endLabelEdge)!;",
            "ElkRectangle": "EndLabelRectangle",
            "RectangleStripOverlapRemover .": "RectangleStripOverlapRemover.",
            ".getPorts(portSide)": ".ports.where((p)=>p.side==portSide)",
            "LabelAdapter<?>": "LLabel",
            "OverlapRemovalElkDirection": "OverlapRemovalDirection",
            "portSideToOverlapRemovalElkDirection": "portSideToOverlapRemovalDirection",
            "overlapRemovalElkDirection": "overlapRemovalDirection",
            "createForElkDirection": "createForDirection",
            "label.setPosition(labelPos);": "label.position.x = labelPos.x; label.position.y = labelPos.y;",
            "ElkPadding cellPadding = getPadding();": "",
            " + cellPadding.left": "",
            " - cellPadding.right": "",
            " + cellPadding.top": "",
            " - cellPadding.bottom": "",
            "Math.min": "math.min",
            "SortedSet<RectangleNode>": "SplayTreeSet<RectangleNode>",
            "Sets.newTreeSet( RectangleStripOverlapRemover::compareRightRectangleBorders)": "SplayTreeSet(compareRightRectangleBorders)",
            "Double.NEGATIVE_INFINITY": "double.negativeInfinity",
            "intersectingNodes.first()": "intersectingNodes.first",
            " : lGraph)": " in lGraph.layers)",
            "in lGraph)": "in lGraph.layers)",
            "for (LLabel label :": "for(final label in",
            "for (LabelCell labelCell :": "for(final labelCell in",
            "PortSide.NORTH": "PortSide.north",
            "PortSide.SOUTH": "PortSide.south",
            "PortSide.EAST": "PortSide.east",
            "PortSide.WEST": "PortSide.west",
        }
        for a, b in rep.items():
            s = s.replace(a, b)
        return s

    def cases(s, enum, values):
        for v in values.split():
            s = s.replace(
                "case " + v + ":", "case " + enum + "." + v.lower() + ":"
            ).replace(enum + "." + v, enum + "." + v.lower())
        return s

    c = "ElkRectangle"
    out = """class EndLabelRectangle {
    double x,y,width,height;
    EndLabelRectangle([this.x=0,this.y=0,this.width=0,this.height=0]);
    void move(KVector p){x+=p.x;y+=p.y;}
    void setRect(double x,double y,double w,double h){this.x=x;this.y=y;width=w;height=h;}
    """
    out += m(c, "union") + "}\n"
    c = "LabelCell"
    out += """
    enum HorizontalLabelAlignment {left,center,right}
    enum VerticalLabelAlignment {top,center,bottom}
    class LabelCell {
      final double gap;
      final bool horizontalLayoutMode;
      var horizontalAlignment=HorizontalLabelAlignment.center;
      var verticalAlignment=VerticalLabelAlignment.center;
      final labels=<LLabel>[];
      final minimumContentAreaSize=KVector();
      final cellRectangle=EndLabelRectangle();
      LabelCell(this.gap,this.horizontalLayoutMode);
    """
    for n in (
        "addLabel",
        "applyLabelLayout",
        "applyHorizontalModeLabelLayout",
        "applyVerticalModeLabelLayout",
    ):
        src = m(c, n, "void addLabel(LLabel label)" if n == "addLabel" else None)
        first = (
            "HorizontalLabelAlignment"
            if n == "applyHorizontalModeLabelLayout"
            else "VerticalLabelAlignment"
        )
        for enum in (
            first,
            "VerticalLabelAlignment"
            if first == "HorizontalLabelAlignment"
            else "HorizontalLabelAlignment",
        ):
            src = cases(
                src,
                enum,
                "LEFT RIGHT CENTER"
                if enum == "HorizontalLabelAlignment"
                else "TOP BOTTOM CENTER",
            )
        out += src
    out += "}\n"
    c = "RectangleStripOverlapRemover"
    out += """
    enum OverlapRemovalDirection {up,down,left,right}
    class RectangleNode {
      final EndLabelRectangle originalRectangle,rectangle;
      final overlappingNodes=<RectangleNode>[];
      RectangleNode(this.originalRectangle,this.rectangle);
    }
    class RectangleStripOverlapRemover {
      final OverlapRemovalDirection overlapRemovalDirection;
      double gapVertical=5, startCoordinate=0;
      final rectangleNodes=<RectangleNode>[];
      RectangleStripOverlapRemover(this.overlapRemovalDirection);
    """
    for n in (
        "withGap",
        "withStartCoordinate",
        "addRectangle",
        "importRectangle",
        "exportRectangle",
        "removeOverlaps",
        "computeOverlaps",
        "compareLeftRectangleBorders",
        "compareRightRectangleBorders",
    ):
        src = m(
            c,
            n,
            extra=(
                {
                    "withGap": {"gapHorizontal = theHorizontalGap;": ""},
                    "removeOverlaps": {
                        "if (overlapRemovalStrategy == null) { overlapRemovalStrategy = new GreedyRectangleStripOverlapRemover(); }": "",
                        "rectangleNodes.sort(RectangleStripOverlapRemover::compareLeftRectangleBorders);": "_stableSort(rectangleNodes,compareLeftRectangleBorders);",
                        "overlapRemovalStrategy.removeOverlaps(this)": "GreedyRectangleStripOverlapRemover().removeOverlaps(this)",
                    },
                    "importRectangle": {"default: assert false; return null;": ""},
                }
            ).get(n),
        )
        out += cases(src, "OverlapRemovalDirection", "UP DOWN LEFT RIGHT")
    out += "}\n"
    c = "GreedyRectangleStripOverlapRemover"
    out += "class GreedyRectangleStripOverlapRemover {"
    out += m(
        c,
        "removeOverlaps",
        extra={
            "Sets.newHashSet()": "<RectangleNode>{}",
            "currNode.getOverlappingNodes().sort(GreedyRectangleStripOverlapRemover::compareByYCoordinate);": "_stableSort(currNode.overlappingNodes,compareByYCoordinate);",
        },
    )
    out += m(c, "compareByYCoordinate") + "}\n"
    c = "EndLabelPreprocessor"
    out += "class EndLabelPreprocessor implements ILayoutProcessor {"
    out += m(
        c,
        "process",
        "@override void process(LGraph layeredGraph)",
        extra={
            "double edgeLabelSpacing =": "double edgeGap =",
            "processNode(node, edgeLabelSpacing,": "processNode(node, edgeGap,",
        },
    )
    out += m(
        c,
        "gatherLabels",
        "static List<LLabel>? gatherLabels(LPort port)",
        extra={
            "gatherLabels(port, labels)": "appendPortLabels(port, labels)",
            "gatherLabels(dummyPort, labels)": "appendPortLabels(dummyPort, labels)",
            "LNode dummyNode": "final dummyNode",
            "InternalProperties.PORT_DUMMY": "portDummy",
            "InternalProperties.ORIGIN": "northSouthOriginPort",
            "NO_INCIDENT_EDGE_THICKNESS": "-1",
        },
    )
    out += m(
        c,
        "gatherLabels",
        "static double appendPortLabels(LPort port,List<LLabel> targetList)",
        i=1,
        extra={
            "new LinkedList<>()": "<LLabel>[]",
            "if (incidentEdge.getSource() == port) { incidentEdge.getLabels().stream() .filter(label -> label.getProperty( LayeredOptions.EDGE_LABELS_PLACEMENT) == EdgeLabelPlacement.TAIL) .forEach(label -> labels.add(label)); } else { incidentEdge.getLabels().stream() .filter(label -> label.getProperty( LayeredOptions.EDGE_LABELS_PLACEMENT) == EdgeLabelPlacement.HEAD) .forEach(label -> labels.add(label)); }": "final placement = incidentEdge.getSource() == port ? EdgeLabelPlacement.TAIL : EdgeLabelPlacement.HEAD; labels.addAll(incidentEdge.getLabels().where((label)=>label.getProperty(labelPlacement)==placement));",
        },
    )
    out += m(
        c,
        "processNode",
        extra={
            "LabelCell[] portLabelCells = new LabelCell[portCount]": "final portLabelCells = List<LabelCell?>.filled(portCount,null)",
            "new HashMap<>()": "{}",
            "portToLabelCellMap.put(node.getPorts().get(index), portLabelCells[index]);": "portToLabelCellMap[node.getPorts().get(index)] = portLabelCells[index]!;",
        },
    )
    out += m(
        c,
        "createConfiguredLabelCell",
        "LabelCell? createConfiguredLabelCell(List<LLabel>? labels,double labelLabelSpacing,bool verticalLayout)",
    )
    out += m(
        c,
        "placeLabels",
        "void placeLabels(LNode node,List<LabelCell?> portLabelCells,double labelLabelSpacing,double edgeLabelSpacing,bool verticalLayout)",
        extra={
            "EnumSet<PortSide> portSidesWithLabels = EnumSet.noneOf(PortSide.class);": "",
            "portSidesWithLabels.add(port.getSide());": "",
            "placeLabels(port, portLabelCells[port.id],": "placePortLabels(port, portLabelCells[port.id]!, ",
        },
    )
    src = m(
        c,
        "placeLabels",
        "void placePortLabels(LPort port,LabelCell labelCell,double edgeLabelSpacing)",
        i=1,
    )
    src = cases(src, "PortSide", "NORTH EAST SOUTH WEST").replace(
        "switch (port.side) {", "switch (port.side) {case PortSide.undefined: break;"
    )
    for axis, values in [("Horizontal", "RIGHT LEFT"), ("Vertical", "BOTTOM TOP")]:
        for v in values.split():
            src = src.replace(
                f"labelCell.set{axis}Alignment({axis}LabelAlignment.{v});",
                f"labelCell.{axis.lower()}Alignment={axis}LabelAlignment.{v.lower()};",
            )
    out += src
    out += m(
        c,
        "removeLabelOverlaps",
        "void removeLabelOverlaps(LNode node,List<LabelCell?> portLabelCells,PortSide portSide,double labelLabelSpacing,double edgeLabelSpacing)",
        extra={
            "RectangleStripOverlapRemover .createForDirection(": "RectangleStripOverlapRemover(",
            "portLabelCells[port.id].": "portLabelCells[port.id]!.",
        },
    )
    out += cases(
        m(c, "calculateOverlapStartCoordinate"), "PortSide", "NORTH EAST SOUTH WEST"
    )
    out += m(
        c,
        "updateNodeMargins",
        "void updateNodeMargins(LNode node,List<LabelCell?> labelCells)",
    )
    out += m(
        c,
        "getLabelSide",
        extra={
            "assert labelCell != null;": "",
            "labelCell.hasLabels()": "labelCell.labels.isNotEmpty",
        },
    )
    out += m(c, "maxEdgeThickness")
    out += (
        cases(
            m(
                c,
                "portSideToOverlapRemovalDirection",
                extra={"return null;": "throw StateError('Expected a port side');"},
            ),
            "PortSide",
            "NORTH EAST SOUTH WEST",
        )
        .replace("OverlapRemovalDirection.UP", "OverlapRemovalDirection.up")
        .replace("OverlapRemovalDirection.DOWN", "OverlapRemovalDirection.down")
        .replace("OverlapRemovalDirection.LEFT", "OverlapRemovalDirection.left")
        .replace("OverlapRemovalDirection.RIGHT", "OverlapRemovalDirection.right")
        + "}\n"
    )
    c = "EndLabelSorter"
    out += """class LabelGroup {
      final LEdge edge;
      final labels=<LLabel>[];
      LabelGroup(this.edge);
    }
    class EndLabelSorter implements ILayoutProcessor {
    """
    out += m(c, "process", "@override void process(LGraph layeredGraph)")
    out += m(c, "processNode", extra={"labelCellMap.get(port)": "labelCellMap[port]!"})
    out += m(c, "needsSorting") + m(c, "initialize")
    out += m(
        c,
        "sort",
        extra={
            "labelGroups.sort(LABEL_GROUP_COMPARATOR);": "_stableSort(labelGroups, compare);"
        },
    )
    out += m(
        c,
        "createLabelGroups",
        extra={
            "new LinkedHashMap<>()": "{}",
            "edgeToGroupMap.put(edge, new LabelGroup(edge));": "edgeToGroupMap[edge] = LabelGroup(edge);",
            "edgeToGroupMap.get(edge).labels": "edgeToGroupMap[edge]!.labels",
            "new ArrayList<>(edgeToGroupMap.values())": "edgeToGroupMap.values.toList()",
        },
    )
    out += m(c, "compare").replace("Integer.compare(", "_intCompare(") + "}\n"
    out += "int _intCompare(int a,int b)=>a.compareTo(b);\n"
    c = "EndLabelPostprocessor"
    out += "class EndLabelPostprocessor implements ILayoutProcessor {"
    out += (
        m(c, "process", "@override void process(LGraph layeredGraph)")
        + m(
            c,
            "processNode",
            extra={
                "Map<LPort, LabelCell> endLabelCells": "Map<LPort, LabelCell> cells",
                "!endLabelCells.isEmpty()": "!cells.isEmpty()",
                "endLabelCells.values()": "cells.values()",
            },
        )
        + "}\n"
    )
    return out
