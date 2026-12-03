"""Canonical public ELK output in root coordinates."""
import math
import re


def rectangle(shape):
    return [shape.get(key, 0) for key in ("x", "y", "width", "height")]


def canonical(graph, *, computed_options=False, section_metadata=False):
    result = {
        field: {}
        for field in (
            "nodes",
            "ports",
            "edges",
            "junctions",
            "nodeLabels",
            "portLabels",
            "edgeLabels",
        )
    }
    result["bounds"] = [graph.get("width", 0), graph.get("height", 0)]
    offsets = {}
    if section_metadata:
        result["sectionMetadata"] = {}

    def labels(owner, key, dx=0, dy=0):
        if owner.get("labels"):
            entries = []
            for label in owner["labels"]:
                x, y, w, h = rectangle(label)
                entries.append([x + dx, y + dy, w, h])
            result[key][owner["id"]] = entries

    def visit(parent, dx, dy):
        offsets[parent["id"]] = (dx, dy)
        for node in parent.get("children", []):
            x, y, w, h = rectangle(node)
            result["nodes"][node["id"]] = [x + dx, y + dy, w, h]
            if computed_options:
                aliases = {
                    "layering.layerId": "layered.layering.layerId",
                    "crossingMinimization.positionId": "layered.crossingMinimization.positionId",
                    "currentPosition": "rectpacking.currentPosition",
                    "rotation.targetAngle": "radial.rotation.targetAngle",
                    "orderId": "radial.orderId",
                }
                computed = {}
                for key, value in node.get("layoutOptions", {}).items():
                    for short, full in aliases.items():
                        if key == short or key.removeprefix("org.eclipse.elk.").removeprefix("elk.") == full:
                            computed[full] = float(value)
                if computed:
                    result.setdefault("computedNodeOptions", {})[node["id"]] = computed
            labels(node, "nodeLabels")
            for port in node.get("ports", []):
                result["ports"][port["id"]] = rectangle(port)
                labels(port, "portLabels")
            visit(node, x + dx, y + dy)

    def visit_edges(parent):
        for edge in parent.get("edges", []):
            ox, oy = offsets[edge.get("container", parent["id"])]

            def point(p):
                return [p.get("x", 0) + ox, p.get("y", 0) + oy]

            result["edges"][edge["id"]] = [
                [
                    point(p)
                    for p in [s["startPoint"], *s.get("bendPoints", []), s["endPoint"]]
                ]
                for s in edge.get("sections", [])
            ]
            if section_metadata and edge.get("sections"):
                result["sectionMetadata"][edge["id"]] = [
                    {k: s[k] for k in ("id", "incomingShape", "outgoingShape") if k in s}
                    for s in edge["sections"]
                ]
            options = edge.get("layoutOptions", {})
            junctions = edge.get("junctionPoints") or options.get("org.eclipse.elk.junctionPoints") or options.get("elk.junctionPoints") or options.get("junctionPoints")
            if isinstance(junctions, str):
                numbers = [float(v) for v in re.findall(r"[-+]?(?:\d*\.\d+|\d+)(?:[Ee][-+]?\d+)?", junctions)]
                junctions = [{"x":x, "y":y} for x, y in zip(numbers[::2], numbers[1::2], strict=True)]
            if junctions:
                result["junctions"][edge["id"]] = [point(p) for p in junctions]
            labels(edge, "edgeLabels", ox, oy)
        for child in parent.get("children", []):
            visit_edges(child)

    if graph.get("labels"):
        result["rootLabels"] = [rectangle(label) for label in graph["labels"]]
    for port in graph.get("ports", []):
        result["ports"][port["id"]] = rectangle(port)
        labels(port, "portLabels")
    visit(graph, 0, 0)
    visit_edges(graph)
    return result


def same(a, b):
    if isinstance(a, dict):
        return (
            isinstance(b, dict)
            and a.keys() == b.keys()
            and all(same(v, b[k]) for k, v in a.items())
        )
    if isinstance(a, list):
        return (
            isinstance(b, list)
            and len(a) == len(b)
            and all(same(x, y) for x, y in zip(a, b))
        )
    if isinstance(a, (int, float)) and isinstance(b, (int, float)):
        return math.isclose(a, b, abs_tol=1e-6, rel_tol=0)
    return a == b
