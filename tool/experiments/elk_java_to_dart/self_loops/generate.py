"""Generate ELK 0.12.2's self-loop processors and orthogonal routing machinery."""

import argparse
import hashlib
from pathlib import Path
import re
import subprocess
import tempfile
import zipfile

HERE = Path(__file__).resolve().parent
TYPES = {
    "SelfLoopType": "ONE_SIDE TWO_SIDES_CORNER TWO_SIDES_OPPOSING THREE_SIDES FOUR_SIDES",
    "PortSide": "NORTH EAST SOUTH WEST UNDEFINED",
    "SelfLoopDistributionStrategy": "NORTH NORTH_SOUTH EQUALLY",
    "SelfLoopOrderingStrategy": "STACKED REVERSE_STACKED SEQUENCED",
    "PortSideArea": "START END MIDDLE",
    "AddMode": "APPEND PREPEND",
    "Alignment": "CENTER LEFT RIGHT TOP",
    "EdgeRoutingDirection": "CLOCKWISE COUNTER_CLOCKWISE",
    "PortConstraints": "FREE FIXED_SIDE",
}


def camel(value):
    first, *rest = value.lower().split("_")
    return first + "".join(word.title() for word in rest)


def extract(java, name, occ=0):
    pattern = (
        r"^    (?:(?:public|private|protected|static|final) )*([\w<>\[\], ]+) "
        + name
        + r"\(([^)]*)\)\s*\{"
    )
    match = list(re.finditer(pattern, java, re.M))[occ]
    i = match.end()
    level = 1
    for j in range(i, len(java)):
        level += (java[j] == "{") - (java[j] == "}")
        if level == 0:
            return match[1].strip(), match[2], re.sub(r"\s+", " ", java[i:j]).strip()
    raise ValueError(name)


def convert(s):
    replacements = {
        "new LinkedList<>()": "Queue()",
        "new HashSet<>()": "{}",
        "new HashMap<>()": "{}",
        "EnumSet.noneOf(PortSide.class)": "<PortSide>{}",
        "ListMultimap<SelfLoopType, SelfHyperLoop>": "Map<SelfLoopType, List<SelfHyperLoop>>",
        "Collections.reverse(hiddenPorts);": "hiddenPorts = hiddenPorts.reversed.toList();",
        "slPorts.values()": "slPorts.values",
        "slPorts.get(lport)": "slPorts[lport]!",
        "slPorts.put(lport, new SelfLoopPort(lport))": "slPorts[lport] = SelfLoopPort(lport)",
        ".getSLPortsBySide().keySet()": ".portsBySide.keys.toSet()",
        ".getSLPortsBySide(": ".onSide(",
        ".getSLPortMap()": ".portMap",
        ".getSLHolder()": ".holder",
        ".getSLHyperLoops()": ".loops",
        ".getSLPorts()": ".ports",
        ".getSLEdges()": ".edges",
        ".getSLSource()": ".source",
        ".getSLTarget()": ".target",
        ".getSLHyperLoop()": ".loop",
        ".getIncomingSLEdges()": ".incoming",
        ".getOutgoingSLEdges()": ".outgoing",
        ".getSelfLoopType()": ".type",
        ".getOccupiedPortSides()": ".occupied",
        ".getRoutingSlotCount()": ".slotCounts",
        ".getLeftmostPort()": ".leftmost",
        ".getRightmostPort()": ".rightmost",
        ".getSLLabels()": ".labels",
        ".getAlignmentReferenceSLPort()": ".reference",
        ".getAlignment()": ".alignment",
        ".getLabelSide()": ".labelSide",
        ".getLEdge()": ".edge",
        ".getLNode()": ".node",
        ".getLPort()": ".port",
        ".getLLabels()": ".labels",
        ".getOutgoingEdges()": ".outgoingEdges",
        ".getIncomingEdges()": ".incomingEdges",
        ".getConnectedEdges()": ".connectedEdges",
        ".getLayerlessNodes()": ".layerlessNodes",
        ".getPorts()": ".ports",
        ".getLayers()": ".layers",
        ".getNodes()": ".nodes",
        ".getLabels()": ".labels",
        ".getPosition()": ".position",
        ".getSize()": ".size",
        ".getAnchor()": ".anchor",
        ".getGraph()": ".graph",
        ".getMargin()": ".margin",
        ".getBendPoints()": ".bendPoints.points",
        ".getSide()": ".side",
        ".getNetFlow()": ".netFlow",
        ".getSLNetFlow()": ".netFlow",
        ".isHidden()": ".hidden",
        ".arePortsHidden()": ".portsHidden",
        ".hadOnlySelfLoops()": ".hadOnlySelfLoops",
        ".getType()": ".type",
        ".isSelfLoop()": ".isSelfLoop",
        ".getSource()": ".source!",
        ".getTarget()": ".target!",
        ".getNestedGraph()": ".nestedGraph",
        ".isOrderFixed()": ".isOrderFixed",
        ".isSideFixed()": ".isSideFixed",
        ".hasSLPortsOnSide(": ".portsBySide.containsKey(",
        ".subList(": ".sublist(",
        ".right()": ".clockwise",
        ".left()": ".counterClockwise",
        ".opposed()": ".opposite",
        ".ordinal()": ".index",
        ".iterator().next()": ".first",
        ".iterator().hasNext()": ".isNotEmpty",
        ".collect(Collectors.toList())": ".toList()",
        ".collect(Collectors.toSet())": ".toSet()",
        ".stream()": "",
        ".flatMap(": ".expand(",
        ".filter(": ".where(",
        ".size()": ".length",
        ".isEmpty()": ".isEmpty",
        ".poll()": ".removeFirst()",
        ".values()": ".values",
        "Collection<": "Iterable<",
        "Stream<": "Iterable<",
        "Integer.MAX_VALUE": "2147483647",
        "Integer.MIN_VALUE": "-2147483648",
        "Math.": "math.",
        "Integer.compare(": "_compare(",
        " new ": " ",
        "new ArrayList<>()": "[]",
        "boolean": "bool",
        "Integer": "int",
        "IllegalArgumentException": "ArgumentError",
        "InternalProperties.SELF_LOOP_HOLDER": "selfLoopHolder",
        "InternalProperties.PORT_DUMMY": "portDummy",
        "InternalProperties.ORIGIN": "northSouthOriginPort",
        "InternalProperties.ORIGINAL_PORT_CONSTRAINTS": "loopPortConstraints",
        "LayeredOptions.PORT_CONSTRAINTS": "portConstraints",
        "LayeredOptions.EDGE_ROUTING_SELF_LOOP_ORDERING": "loopOrdering",
        "LayeredOptions.EDGE_ROUTING_SELF_LOOP_DISTRIBUTION": "loopDistribution",
        "LayeredOptions.EDGE_LABELS_INLINE": "loopInlineLabel",
        " / 2;": " / 2;",
        "NodeType.NORMAL": "NodeType.normal",
        "Predicate<LPort>": "bool Function(LPort)",
        "condition.test(": "condition(",
        "isInline()": "isInline",
        " / 2;": " / 2;",
        "->": "=>",
    }
    # Keep Java allocation expressions intact until collection lowering.
    replacements.pop(" new ")
    for a, b in sorted(replacements.items(), key=lambda item: -len(item[0])):
        s = s.replace(a, b)
    for enum, values in TYPES.items():
        for value in values.split():
            s = re.sub(
                r"\b" + enum + r"\." + value + r"\b", enum + "." + camel(value), s
            )
    s = s.replace(" new ", " ").replace("new ", "")
    s = re.sub(r"\bfor \((?:final )?[\w<>]+ (\w+) : ", r"for (final \1 in ", s)
    s = re.sub(r"\bassert (.*?);", r"assert(\1);", s)
    s = re.sub(r"\.get\(([^(),]+)\)", r"[\1]", s)
    s = re.sub(r"(?<![.\w])(\w+) =>", r"(\1) =>", s)
    for java, dart in {
        "LeftmostPort": "leftmost",
        "RightmostPort": "rightmost",
        "AlignmentReferenceSLPort": "reference",
        "SLHyperLoop": "loop",
        "Alignment": "alignment",
        "Side": "side",
        "Source": "source",
        "Target": "target",
        "Hidden": "hidden",
        "PortsHidden": "portsHidden",
    }.items():
        s = re.sub(
            r"\.set" + java + r"\(([^;]*?)\)(?=;|\)\s*;)", r"." + dart + r" = \1", s
        )
    return s


class Translator:
    def __init__(self, src):
        self.src = src

    def method(self, cls, name, *, extra=None, signature=None, occ=0, cases=None):
        typ, params, body = extract(self.src[cls], name, occ)
        if extra:
            for a, b in extra.items():
                if a not in body:
                    raise ValueError((cls, name, a, body))
                body = body.replace(a, b)
        if cases:
            for value, enum in cases.items():
                body = re.sub(
                    r"case " + value + r":", "case " + enum + "." + value + ":", body
                )
        if cases and (
            set(cases) == set(TYPES["SelfLoopType"].split())
            or set(cases) == set(TYPES["SelfLoopOrderingStrategy"].split())
            or set(cases) == set(TYPES["Alignment"].split())
            or set(cases) == set(TYPES["SelfLoopDistributionStrategy"].split())
        ):
            body = body.replace("default: assert false;", "")
        return (
            convert(
                signature
                or (typ + " " + name + "(" + params.replace("final ", "") + ")")
            )
            + " {\n"
            + convert(body)
            + "\n}\n"
        )

    def group(self, cls, header, methods, extras=None):
        result = header + "\n"
        for method in methods.split():
            result += self.method(cls, method, **(extras or {}).get(method, {}))
        return result + "}\n"


def enum_cases(*types):
    return {value: typ for typ in types for value in TYPES[typ].split()}


def build(src):
    t = Translator(src)
    m = t.method
    result = "part of '../intermediate_selfloops.dart';\n"
    result += t.group(
        "SelfLoopHolder",
        """
class SelfLoopHolder {
  SelfLoopHolder(this.node);
  final LNode node;
  final List<SelfHyperLoop> loops=[];
  final Map<LPort,SelfLoopPort> portMap={};
  final slotCounts=List.filled(PortSide.values.length,0);
  bool portsHidden=false;
""",
        "install needsSelfLoopProcessing initialize selfLoopPortFor initializeHyperLoop",
        {
            "install": {"signature": "static SelfLoopHolder install(LNode lNode)"},
            "needsSelfLoopProcessing": {
                "signature": "static bool needsSelfLoopProcessing(LNode lNode)",
                "extra": {
                    "StreamSupport.stream(lNode.getOutgoingEdges().spliterator(), false).anyMatch": "lNode.getOutgoingEdges().any"
                },
            },
            "initialize": {
                "extra": {
                    "lNode.": "node.",
                    "slHyperLoops.": "loops.",
                    "slPorts.values()": "portMap.values",
                    "UNVISITED": "0",
                }
            },
            "selfLoopPortFor": {
                "extra": {
                    "slPorts.containsKey": "portMap.containsKey",
                    "slPorts.put(lport, new SelfLoopPort(lport));": "portMap[lport]=SelfLoopPort(lport);",
                    "slPorts.get(lport)": "portMap[lport]!",
                }
            },
            "initializeHyperLoop": {"extra": {"UNVISITED": "0", "VISITED": "1"}},
        },
    )
    result += m(
        "SelfLoopType",
        "fromPortSides",
        signature="SelfLoopType _loopType(Set<PortSide> portSides)",
        extra={
            **{
                "return " + x + ";": "return SelfLoopType." + x + ";"
                for x in TYPES["SelfLoopType"].split()
            },
            "return null;": 'throw StateError("Self-loop has no ports");',
        },
    )
    result += t.group(
        "SelfHyperLoop",
        """
class SelfHyperLoop {
  SelfHyperLoop(this.holder);
  final SelfLoopHolder holder;
  final List<SelfLoopPort> ports=[];
  final Set<SelfLoopEdge> edges={};
  SelfHyperLoopLabels? labels;
  late SelfLoopType type;
  final Map<PortSide,List<SelfLoopPort>> portsBySide={};
  List<SelfLoopPort> onSide(PortSide side)=>portsBySide[side]??[];
  late SelfLoopPort leftmost,rightmost;
  final occupied=<PortSide>{};
  final routingSlot=List.filled(PortSide.values.length,0);
  int getRoutingSlot(PortSide side)=>routingSlot[side.index];
""",
        "addSelfLoopEdge computePortsPerSide setRoutingSlot",
        {
            "computePortsPerSide": {
                "extra": {
                    "assert slPortsBySide == null;": "assert(portsBySide.isEmpty);",
                    "slPortsBySide = ArrayListMultimap.create(PortSide.values().length, slPorts.size());": "",
                    "slPortsBySide.put(portSide, slPort);": "portsBySide.putIfAbsent(portSide,()=>[]).add(slPort);",
                    "slPorts)": "ports)",
                    "selfLoopType = SelfLoopType.fromPortSides(slPortsBySide.keySet());": "type=_loopType(portsBySide.keys.toSet());",
                }
            },
            "addSelfLoopEdge": {
                "extra": {
                    "slEdges.add": "edges.add",
                    "slPorts.": "ports.",
                    "slLabels == null": "labels == null",
                    "slLabels =": "labels =",
                    "slLabels.addLLabels": "labels!.addLLabels",
                }
            },
            "setRoutingSlot": {
                "extra": {
                    "int[] slotCount = slHolder.getRoutingSlotCount();": "final slotCount=holder.slotCounts;"
                }
            },
        },
    )
    return result + ordering(t) + routing(t)


def ordering(t):
    m = t.method
    result = t.group(
        "PortSideAssigner",
        "class PortSideAssigner {",
        "assignPortSides assignToNorthSide assignToNorthOrSouthSide assignToAllSides assignToTarget hiddenSelfLoopPortStream",
        {
            "assignPortSides": {
                "cases": enum_cases("SelfLoopDistributionStrategy"),
                "extra": {
                    ".keySet().stream().noneMatch(": ".keys.every(",
                    "lPort -> lPort.getSide() == PortSide.UNDEFINED": "lPort -> lPort.getSide() != PortSide.UNDEFINED",
                },
            },
            "assignToNorthOrSouthSide": {
                "extra": {"PortSide newPortSide = null;": "late PortSide newPortSide;"}
            },
            "assignToAllSides": {
                "extra": {
                    "new ArrayList<>(slHolder.getSLHyperLoops())": "slHolder.getSLHyperLoops().toList()",
                    "Target[] assignmentTargets = Target.values();": "final assignmentTargets=_distributionTargets;",
                    "Target currTarget": "final currTarget",
                }
            },
            "assignToTarget": {
                "signature": "void assignToTarget(SelfHyperLoop slLoop,(PortSide,PortSide) target)",
                "extra": {
                    "target.isCornerTarget()": "target.$1 != target.$2",
                    "target.firstSide": "target.$1",
                    "target.secondSide": "target.$2",
                    " / 2;": " ~/ 2;",
                },
            },
        },
    )
    # The target order is defined in the Java enum; it determines round-robin placement.
    targets = re.findall(
        r"\b[A-Z_]+\(PortSide\.(\w+), PortSide\.(\w+)\)", t.src["PortSideAssigner"]
    )
    result += (
        "final _distributionTargets=["
        + ",".join(
            "(PortSide." + camel(a) + ",PortSide." + camel(b) + ")" for a, b in targets
        )
        + "];\n"
    )
    result += "class PortRestorer { final targetAreas=<(PortSide,PortSideArea),List<SelfLoopPort>>{}; late Map<SelfLoopType,List<SelfHyperLoop>> slLoopsByType;\n"
    result += m(
        "PortRestorer",
        "restorePorts",
        signature="void restorePorts(SelfLoopHolder slHolder)",
        extra={
            "restorePorts(slHolder);": "mergePorts(slHolder);",
            "targetAreas.values()": "targetAreas.values",
            "slLoopsByType = null;": "slLoopsByType.clear();",
        },
    )
    result += m(
        "PortRestorer",
        "initTargetAreas",
        extra={
            "targetAreas = ArrayTable.create(Arrays.asList(PortSide.values()), Arrays.asList(PortSideArea.values()));": "targetAreas.clear();",
            "targetAreas.put(side, area, new ArrayList<>());": "targetAreas[(side,area)]=[];",
        },
    )
    result += m(
        "PortRestorer",
        "gatherSelfLoopsByType",
        extra={
            "ArrayListMultimap.create()": "{for(final type in SelfLoopType.values) type:[]}",
            "loops.put(slLoop.getSelfLoopType(), slLoop)": "loops[slLoop.getSelfLoopType()]!.add(slLoop)",
        },
    )
    for name in "processOneSideLoops computePortListSplitIndex processTwoSideCornerLoops processTwoSideOpposingLoops sortedTwoSideLoopPortSides processThreeSideLoops determineLoopConstellation processFourSideLoops".split():
        args = {}
        if name == "processOneSideLoops":
            args = {
                "cases": enum_cases("SelfLoopOrderingStrategy"),
                "extra": {
                    "Collections.reverse(slLoopsByType.get(SelfLoopType.ONE_SIDE));": "slLoopsByType[SelfLoopType.ONE_SIDE] = slLoopsByType[SelfLoopType.ONE_SIDE]!.reversed.toList();",
                    "new ArrayList<>(slLoop.getSLPorts())": "slLoop.getSLPorts().toList()",
                },
            }
        if name == "computePortListSplitIndex":
            args = {"extra": {" / 2;": " ~/ 2;"}}
        if name == "sortedTwoSideLoopPortSides":
            args = {
                "signature": "static List<PortSide> sortedTwoSideLoopPortSides(SelfHyperLoop slLoop)",
                "extra": {
                    ".toArray(new PortSide[2])": ".toList()",
                    "Arrays.sort(sides)": "sides.sort((a,b)=>a.index.compareTo(b.index))",
                },
            }
        if name == "determineLoopConstellation":
            constellations = re.findall(
                r"PortSide\[\] (\w+) = \{ ([^}]+) \}", t.src["PortRestorer"]
            )
            args = {
                "extra": {
                    **{
                        "return " + k + ";": "return [" + v + "];"
                        for k, v in constellations
                    },
                    "return null;": 'throw StateError("Expected three occupied sides");',
                }
            }
        frag = m("PortRestorer", name, **args).replace("PortSide[]", "List<PortSide>")
        frag = re.sub(
            r"slLoopsByType\[(SelfLoopType\.\w+)\](?=\))", r"slLoopsByType[\1]!", frag
        )
        frag = re.sub(
            r"addToTargetArea\(\s*sortedPorts", "addHiddenPorts(sortedPorts", frag
        )
        result += frag
    result += m(
        "PortRestorer",
        "addToTargetArea",
        extra={
            "addToTargetArea(slLoop.getSLPortsBySide": "addHiddenPorts(slLoop.getSLPortsBySide"
        },
    )
    result += m(
        "PortRestorer",
        "addToTargetArea",
        occ=1,
        signature="void addHiddenPorts(Iterable<SelfLoopPort> slPorts,PortSide portSide,PortSideArea area,AddMode addMode)",
        extra={
            "targetAreas.get(portSide, area)": "targetAreas[(portSide,area)]!",
            "targetArea.addAll(0, hiddenPorts)": "targetArea.insertAll(0, hiddenPorts)",
        },
    )
    f = m(
        "PortRestorer",
        "restorePorts",
        occ=1,
        signature="void mergePorts(SelfLoopHolder slHolder)",
        extra={"new ArrayList<>(lNode.getPorts())": "lNode.getPorts().toList()"},
    )
    result += re.sub(
        r"targetAreas.get\((PortSide\.\w+), (PortSideArea\.\w+)\)",
        r"targetAreas[(\1,\2)]!",
        f,
    )
    result += m(
        "PortRestorer",
        "addAll",
        extra={"lPort.setNode(lNode)": "lNode.ports.add(lPort)"},
    )
    for name in "addAllThat isNorthSouthPortWithWestOrWestEastConnections isNorthSouthPortWithEastConnections northSouthPortConnectionSides".split():
        result += (
            m("PortRestorer", name)
            .replace(
                "LNode portDummy = lPort.getProperty(portDummy);",
                "final dummy = lPort.getProperty(portDummy);",
            )
            .replace("portDummy != null", "dummy != null")
            .replace("portDummy.ports", "dummy.ports")
        )
    return result + "}\n"


def routing(t):
    m = t.method
    result = "class RoutingDirector { List<int>? portPenalties;\n"
    for name in "determineLoopRoutes assignPortIds sortHyperLoopPortLists computeOccupiedPortSides determineOneSideLoopRoutes determineTwoSideCornerLoopRoutes determineTwoSideOpposingLoopRoutes determineThreeSideLoopRoutes computeMissingPortSide determineFourSideLoopRoutes assignLeftmostRightmostPorts lowestPortOnSide highestPortOnSide computeEdgePenalty computePenalties".split():
        args = {}
        if name == "determineLoopRoutes":
            args = {"cases": enum_cases("SelfLoopType")}
        if name == "sortHyperLoopPortLists":
            args = {"extra": {"COMPARE_BY_ID": "(a,b)=>a.port.id.compareTo(b.port.id)"}}
        if name == "determineThreeSideLoopRoutes":
            args = {
                "cases": enum_cases("PortSide"),
                "extra": {
                    "PortSide leftmostSide = null;": "late PortSide leftmostSide;",
                    "PortSide rightmostSide = null;": "late PortSide rightmostSide;",
                },
            }
        if name == "computeMissingPortSide":
            args = {
                "extra": {
                    "return null;": 'throw StateError("All four sides occupied");'
                }
            }
        if name in ["lowestPortOnSide", "highestPortOnSide"]:
            op = "<" if name.startswith("lowest") else ">"
            args = {
                "extra": {
                    (".stream().min" if op == "<" else ".stream().max")
                    + "(COMPARE_BY_ID).get()": ".reduce((a,b)=>a.port.id "
                    + op
                    + " b.port.id?a:b)"
                }
            }
        if name == "computePenalties":
            args = {
                "extra": {
                    "new int[ports.size()]": "List.filled(ports.size(),0)",
                    "UNCONNECTED_PORT_PENALTY": "1",
                    "CONNECTED_PORT_PENALTY": "3",
                }
            }
        result += (
            m("RoutingDirector", name, **args)
            .replace("PortSide[]", "List<PortSide>")
            .replace("portPenalties[", "portPenalties![")
        )
    return result + "}\n" + labels(t) + slots(t) + orthogonal(t) + phases(t)


def labels(t):
    m = t.method
    result = t.group(
        "SelfHyperLoopLabels",
        """
class SelfHyperLoopLabels {
  SelfHyperLoopLabels(SelfHyperLoop loop): horizontal=!loop.holder.node.graph.getProperty(labelTranspose),
    labelLabelSpacing=_spacing(loop.holder.node,labelStackSpacing);
  bool horizontal;
  double labelLabelSpacing;
  final labels=<LLabel>[];
  int id=0;
  final size=KVector(),position=KVector();
  late PortSide side;
  late Alignment alignment;
  SelfLoopPort? reference;
""",
        "addLLabels updateSize applyPlacement applyPlacementForHorizontalLayout applyPlacementVerticalForVerticalLayout",
        {
            "addLLabels": {"extra": {"lLabels.add": "labels.add"}},
            "updateSize": {
                "extra": {
                    "lLabels.": "labels.",
                    "layoutDirection.isHorizontal()": "horizontal",
                }
            },
            "applyPlacement": {
                "extra": {"layoutDirection.isHorizontal()": "horizontal"}
            },
            "applyPlacementForHorizontalLayout": {
                "extra": {" : lLabels)": " : labels)"}
            },
            "applyPlacementVerticalForVerticalLayout": {
                "extra": {" : lLabels)": " : labels)"}
            },
        },
    )
    result += "class LabelPlacer {\n"
    for name in "placeLabels assignSideAndAlignment assignOneSidedSimpleSideAndAlignment assignOneSidedSequencedSideAndAlignment assignTwoSidesCornerSideAndAlignment assignTwoSidesOpposingAndThreeSidesSideAndAlignment assignFourSidesSideAndAlignment computeCoordinates".split():
        args = {}
        if name == "placeLabels":
            args = {
                "signature": "void placeLabels(SelfLoopHolder slHolder)",
                "extra": {
                    "if (labelManager != null) { manageLabels(slLoop, labelManager); }": ""
                },
            }
        if name == "assignSideAndAlignment":
            args = {
                "cases": enum_cases("SelfLoopType"),
                "extra": {
                    "List<SelfHyperLoop> northernOneSidedSLLoops = null;": "List<SelfHyperLoop>? northernOneSidedSLLoops;",
                    "List<SelfHyperLoop> southernOneSidedSLLoops = null;": "List<SelfHyperLoop>? southernOneSidedSLLoops;",
                    "northernOneSidedSLLoops.add": "northernOneSidedSLLoops!.add",
                    "southernOneSidedSLLoops.add": "southernOneSidedSLLoops!.add",
                    "!southernOneSidedSLLoops.isEmpty()": "!southernOneSidedSLLoops!.isEmpty()",
                },
            }
        if name == "assignOneSidedSimpleSideAndAlignment":
            args = {"cases": enum_cases("PortSide")}
        if name == "computeCoordinates":
            args = {"cases": enum_cases("Alignment")}
        f = m("LabelPlacer", name, **args)
        f = (
            f.replace("assignSideAndAlignment(slLoop,", "setSideAndAlignment(slLoop,")
            .replace("assignSideAndAlignment(slLoops[", "setSideAndAlignment(slLoops[")
            .replace(
                "assignSideAndAlignment(leftSlLoop,", "setSideAndAlignment(leftSlLoop,"
            )
            .replace(
                "assignSideAndAlignment(rightSlLoop,",
                "setSideAndAlignment(rightSlLoop,",
            )
        )
        f = (
            f.replace(
                "label.setProperty(loopInlineLabel, null)",
                "label.setProperty(loopInlineLabel, false)",
            )
            .replace("slLoop.labels.labels", "slLoop.labels!.labels")
            .replace(
                "SelfHyperLoopLabels slLabels = slLoop.labels;",
                "final slLabels = slLoop.labels;",
            )
        )
        if name == "computeCoordinates":
            f = (
                f.replace("slLoop.labels;", "slLoop.labels!;")
                .replace("SelfLoopPort alignRef", "final alignRef")
                .replace("= alignRef.port", "= alignRef!.port")
            )
        result += f
    result += m(
        "LabelPlacer",
        "assignSideAndAlignment",
        occ=1,
        signature="void setSideAndAlignment(SelfHyperLoop slLoop,PortSide side,Alignment alignment,SelfLoopPort? alignmentReference)",
    ).replace("slLoop.labels;", "slLoop.labels!;")
    return result + "}\n"


def slots(t):
    m = t.method
    result = """class RoutingSlotAssigner {
 late List<LoopRoutingSegment> hyperEdgeSegments;
 late Map<SelfHyperLoop,LoopRoutingSegment> slLoopToSegmentMap;
 late Map<SelfHyperLoop,List<bool>> slLoopActivityOverPorts;
"""
    for name in "assignRoutingSlots computeLabelCrossingMatrix labelsOverlap createCrossingGraph computeLoopActivity createDependencies countCrossings doAssignRoutingSlots assignRawRoutingSlotsToSegments assignRawRoutingSlotsToLoops shiftTowardsNode shiftTowardsNodeOnSide".split():
        args = {}
        if name == "assignRoutingSlots":
            args = {
                "extra": {
                    "OrthogonalRoutingGenerator.breakNonCriticalCycles(hyperEdgeSegments, slHolder.getLNode().getGraph().getProperty(InternalProperties.RANDOM))": "breakLoopRoutingCycles(hyperEdgeSegments,slHolder.node.graph)",
                    "hyperEdgeSegments = null; slLoopToSegmentMap = null; slLoopActivityOverPorts = null;": "",
                }
            }
        if name == "computeLabelCrossingMatrix":
            args = {
                "extra": {
                    "new boolean[labelID][labelID]": "List.generate(labelID,(_)=>List.filled(labelID,false))"
                }
            }
        if name == "createCrossingGraph":
            args = {
                "extra": {
                    "new ArrayList<>(slLoops.size())": "[]",
                    "new HyperEdgeSegment(null)": "LoopRoutingSegment()",
                    "slLoopToSegmentMap.put(slLoop, segment)": "slLoopToSegmentMap[slLoop]=segment",
                }
            }
        if name == "computeLoopActivity":
            args = {
                "extra": {
                    "new boolean[lPorts.size()]": "List.filled(lPorts.size(),false)",
                    "slLoopActivityOverPorts.put(slLoop, loopActivity)": "slLoopActivityOverPorts[slLoop]=loopActivity",
                }
            }
        if name == "createDependencies":
            args = {
                "extra": {
                    "labelsOverlap(slLoop1, slLoop2, labelCrossingMatrix)": "matrixOverlap(slLoop1,slLoop2,labelCrossingMatrix)"
                }
            }
        if name == "shiftTowardsNode":
            args = {
                "extra": {
                    "new int[slHolder.getLNode().getPorts().size()]": "List.filled(slHolder.getLNode().getPorts().size(),0)"
                }
            }
        if name == "shiftTowardsNodeOnSide":
            args = {
                "extra": {
                    "new int[labelCrossingMatrix.length]": "List.filled(labelCrossingMatrix.length,-1)",
                    "Arrays.fill(slotAssignedToLabel, -1);": "",
                    ".sorted((sl1, sl2) -> Integer.compare(sl1.getRoutingSlot(side), sl2.getRoutingSlot(side))) .collect(Collectors.toList())": ".toList()..sort((sl1,sl2)=>sl1.getRoutingSlot(side).compareTo(sl2.getRoutingSlot(side)))",
                }
            }
        frag = m("RoutingSlotAssigner", name, **args)
        frag = (
            frag.replace("bool[][]", "List<List<bool>>")
            .replace("bool[]", "List<bool>")
            .replace("int[]", "List<int>")
            .replace(
                "HyperEdgeSegmentDependency.createAndAddRegular",
                "LoopRoutingSegment.link",
            )
            .replace("HyperEdgeSegmentDependency inDependency", "final inDependency")
            .replace("HyperEdgeSegment", "LoopRoutingSegment")
        )
        frag = (
            frag.replace(".getIncomingSegmentDependencies()", ".incoming")
            .replace(".getOutgoingSegmentDependencies()", ".outgoing")
            .replace("inDependency.source!", "inDependency")
            .replace("segment.setInWeight", "segment.setInWeight")
            .replace("slLoop.labels.id", "slLoop.labels!.id")
            .replace("slLoop1.labels.id", "slLoop1.labels!.id")
            .replace("slLoop2.labels.id", "slLoop2.labels!.id")
        )
        frag = frag.replace("SelfHyperLoopLabels slLabels1", "final slLabels1").replace(
            "SelfHyperLoopLabels slLabels2", "final slLabels2"
        )
        frag = re.sub(
            r"(slLoopToSegmentMap|slLoopActivityOverPorts)\[(\w+)\](?!\s*=)",
            r"\1[\2]!",
            frag,
        )
        result += frag
    result += m(
        "RoutingSlotAssigner",
        "labelsOverlap",
        occ=1,
        signature="bool matrixOverlap(SelfHyperLoop slLoop1,SelfHyperLoop slLoop2,List<List<bool>> labelCrossingMatrix)",
    ).replace(".labels.id", ".labels!.id")
    return result + "}\n"


def orthogonal(t):
    m = t.method
    result = "class OrthogonalSelfLoopRouter {\n"
    for name in "routeSelfLoops computeEdgeRoutingDirection placeLabels updateNewNodeMargins computeRoutingSlotPositions initializeWithMaxLabelHeight computePositions computeBaselinePosition computeOrthogonalBendPoints modifyBendPoints addOuterBendPoint addCornerBendPoints getBaseVector adjustVectorForLabelSide".split():
        args = {}
        if name == "routeSelfLoops":
            args = {
                "extra": {
                    "LGraphUtil.getIndividualOrInherited(lNode, LayeredOptions.SPACING_EDGE_EDGE)": "_spacing(lNode,selfLoopEdgeSpacing)",
                    "LGraphUtil.getIndividualOrInherited(lNode, LayeredOptions.SPACING_EDGE_LABEL)": "_spacing(lNode,edgeLabelSpacing)",
                    "LGraphUtil.getIndividualOrInherited(lNode, LayeredOptions.SPACING_NODE_SELF_LOOP)": "_spacing(lNode,selfLoopNodeSpacing)",
                    "updateNewNodeMargins(nodeSize, newNodeMargins, slLabels)": "updateLabelMargins(nodeSize,newNodeMargins,slLabels)",
                }
            }
        if name in [
            "placeLabels",
            "computeBaselinePosition",
            "addOuterBendPoint",
            "getBaseVector",
            "adjustVectorForLabelSide",
        ]:
            args = {"cases": enum_cases("PortSide")}
        if name == "getBaseVector":
            args["extra"] = {
                "return null;": 'throw StateError("Unknown self-loop port side");'
            }
        if name == "computeRoutingSlotPositions":
            args = {
                "extra": {
                    "new double[PortSide.values().length][]": "List.generate(PortSide.values().length,(_)=><double>[])",
                    "new double[slHolder.getRoutingSlotCount()[portSide.ordinal()]]": "List.filled(slHolder.getRoutingSlotCount()[portSide.ordinal()],0)",
                }
            }
        if name == "addCornerBendPoints":
            args = {
                "extra": {
                    "PortSide labelSide = null;": "PortSide? labelSide;",
                    "KVector lSize = null;": "KVector? lSize;",
                    "PortSide nextPortSide = null;": "late PortSide nextPortSide;",
                }
            }
        f = (
            m("OrthogonalSelfLoopRouter", name, **args)
            .replace("double[][]", "List<List<double>>")
            .replace("double[]", "List<double>")
            .replace("LMargin", "LInsets")
            .replace("KVectorChain()", "<KVector>[]")
            .replace("KVectorChain", "List<KVector>")
            .replace(
                "SelfHyperLoopLabels slLabels = slLoop.labels;",
                "final slLabels=slLoop.labels;",
            )
            .replace("slLoop.labels.size", "slLoop.labels!.size")
            .replace("slLoop.labels.labels", "slLoop.labels!.labels")
        )
        if name == "adjustVectorForLabelSide":
            f = f.replace(" break; }", " break; case PortSide.undefined: break; }")
        result += f
    result += m(
        "OrthogonalSelfLoopRouter",
        "updateNewNodeMargins",
        occ=1,
        signature="void updateLabelMargins(KVector nodeSize,LInsets newNodeMargins,SelfHyperLoopLabels slLabels)",
        extra={"new KVector(slLabels.getPosition())": "slLabels.getPosition().clone()"},
    )
    return result + "}\n"


def phases(t):
    m = t.method
    result = ""
    for cls in [
        "SelfLoopPreProcessor",
        "SelfLoopPortRestorer",
        "SelfLoopRouter",
        "SelfLoopPostProcessor",
    ]:
        result += "class " + cls + " implements ILayoutProcessor {\n"
        _, _, body = extract(t.src[cls], "process")
        extra = {
            a: ""
            for a in re.findall(r"progressMonitor\.(?:begin\([^;]+?\)|done\(\));", body)
        }
        if cls == "SelfLoopPreProcessor":
            result += m(
                cls, "process", signature="void process(LGraph graph)", extra=extra
            )
            result += m(cls, "hideSelfLoops") + m(cls, "hideSelfLoop")
            result += (
                m(
                    cls,
                    "hidePorts",
                    extra={
                        "nestedGraph != null && nestedGraph.getProperty(InternalProperties.GRAPH_PROPERTIES) .contains(GraphProperties.EXTERNAL_PORTS)": "nestedGraph != null && nestedGraph.layerlessNodes.any((node)=>node.type==NodeType.externalPort)",
                        "lPort.setNode(null)": "lNode.ports.remove(lPort)",
                    },
                )
                .replace("LGraph nestedGraph", "final nestedGraph")
                .replace(
                    "lNode.getProperty(portConstraints)",
                    "lNode.getProperty(loopPortConstraints)",
                )
            )
        elif cls == "SelfLoopPortRestorer":
            result += "final portSideAssigner=PortSideAssigner(); final portRestorer=PortRestorer();\n"
            extra["processNode(slHolder, progressMonitor)"] = "processNode(slHolder!)"
            result += m(
                cls, "process", signature="void process(LGraph graph)", extra=extra
            )
            result += m(
                cls,
                "processNode",
                signature="void processNode(SelfLoopHolder slHolder)",
                cases=enum_cases("PortConstraints"),
                extra={
                    "case UNDEFINED:": "case PortConstraints.undefined:",
                    "portSideAssigner.assignPortSides(slHolder);": "portSideAssigner.assignPortSides(slHolder); continue restore;",
                    "case FIXED_SIDE:": "restore: case FIXED_SIDE:",
                    "slHolder, monitor": "slHolder",
                },
            )
            result += m(cls, "computeSelfLoopTypes")
        elif cls == "SelfLoopRouter":
            result += "SelfLoopRouter([OrthogonalSelfLoopRouter? router]):router=router??OrthogonalSelfLoopRouter(); final OrthogonalSelfLoopRouter router;\n"
            result += "final routingDirector=RoutingDirector(); final labelPlacer=LabelPlacer(); final routingSlotAssigner=RoutingSlotAssigner();\n"
            extra.update(
                {
                    "AbstractSelfLoopRouter router = routerForGraph(graph);": "",
                    "ILabelManager labelManager = graph.getProperty(LabelManagementOptions.LABEL_MANAGER);": "",
                    "processNode(slHolder, labelManager, router, progressMonitor)": "processNode(slHolder!,router)",
                }
            )
            result += m(
                cls, "process", signature="void process(LGraph graph)", extra=extra
            )
            result += m(
                cls,
                "processNode",
                signature="void processNode(SelfLoopHolder slHolder,OrthogonalSelfLoopRouter slRouter)",
                extra={
                    "labelPlacer.placeLabels(slHolder, labelManager, monitor);": "labelPlacer.placeLabels(slHolder);"
                },
            )
        else:
            result += m(
                cls, "process", signature="void process(LGraph graph)", extra=extra
            )
            result += (
                m(cls, "processNode")
                .replace(
                    "lNode.getProperty(selfLoopHolder);",
                    "lNode.getProperty(selfLoopHolder)!;",
                )
                .replace(
                    "slLoop.labels.applyPlacement", "slLoop.labels!.applyPlacement"
                )
            )
            result += m(
                cls,
                "restoreEdge",
                extra={
                    ".getBendPoints().offset(lNode.getPosition());": ".getBendPoints().forEach((point)=>point.add(lNode.getPosition()));"
                },
            )
        result += "}\n"
    return result


def render(jar):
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
    code = build(src).replace(".sort(", ".stableSort(")
    code = re.sub(r"(lPort|slPort\.port)\.side = ([\w.$]+)", r"\1.setSide(\2)", code)
    return (
        "// SPDX-License-Identifier: EPL-2.0 OR GPL-3.0-or-later\n// Generated from Eclipse Layout Kernel 0.12.2.\n"
        + code
    )


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("jar", type=Path)
    parser.add_argument("--check", action="store_true")
    parser.add_argument(
        "--output",
        type=Path,
        default=HERE.parents[3]
        / "packages/elk/lib/src/layered/generated/self_loops.dart",
    )
    args = parser.parse_args()
    code = render(args.jar)
    with tempfile.TemporaryDirectory() as tmp:
        f = Path(tmp) / "self_loops.dart"
        f.write_text(code)
        subprocess.run(
            ["dart", "format", "--language-version=3.12", str(f)], check=True
        )
        if args.check:
            if args.output.read_text() != f.read_text():
                raise SystemExit("Generated self-loop sources differ")
        else:
            args.output.write_text(f.read_text())
