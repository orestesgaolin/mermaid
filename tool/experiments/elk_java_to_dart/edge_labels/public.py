"""Public stock Java and native Dart layout comparisons for center and end labels."""

import json
import shutil
import subprocess
import sys

sys.dont_write_bytecode = True


def compare(here, work, cp):
    sys.path.insert(0, str(here.parent / "public_layout"))
    from geometry import canonical, same

    inputs = work / "public-input"
    inputs.mkdir(exist_ok=True)
    native = work / "public-output"
    cases = {}

    def label(i, place, opts=None):
        return {
            "id": f"label{i}",
            "text": f"Text {i}",
            "width": 16 + 3 * i,
            "height": 7 + i,
            "layoutOptions": {"elk.edgeLabels.placement": place, **(opts or {})},
        }

    for direction in ("RIGHT", "LEFT", "UP", "DOWN"):
        for index, strategy in enumerate(
            (
                "MEDIAN_LAYER",
                "TAIL_LAYER",
                "HEAD_LAYER",
                "SPACE_EFFICIENT_LAYER",
                "WIDEST_LAYER",
                "CENTER_LAYER",
            )
        ):
            for kind in ("center", "ends", "shared", "northSouth", "cycle"):
                root = {
                    "id": "root",
                    "layoutOptions": {
                        "elk.algorithm": "layered",
                        "elk.direction": direction,
                        "elk.layered.edgeLabels.centerLabelPlacementStrategy": strategy,
                        "elk.layered.edgeLabels.sideSelection": (
                            "SMART_UP",
                            "ALWAYS_DOWN",
                            "DIRECTION_UP",
                            "DIRECTION_DOWN",
                            "ALWAYS_UP",
                            "SMART_DOWN",
                        )[index],
                    },
                }
                nodes = [
                    {"id": f"n{i}", "width": 40 + i * 3, "height": 30 + i}
                    for i in range(5)
                ]

                def edge(i, source, target, labels=None):
                    return {
                        "id": f"e{i}",
                        "sources": [source],
                        "targets": [target],
                        **({"labels": labels} if labels else {}),
                    }

                edges = [edge(i, f"n{i}", f"n{i + 1}") for i in range(4)]
                if kind == "center":
                    edges.append(
                        edge(
                            4,
                            "n0",
                            "n4",
                            [
                                label(
                                    0,
                                    "CENTER",
                                    {
                                        "elk.edgeLabels.inline": str(
                                            index % 2 == 1
                                        ).lower()
                                    },
                                ),
                                label(
                                    1,
                                    "CENTER",
                                    {
                                        "elk.edgeLabels.inline": str(
                                            index % 2 == 1
                                        ).lower()
                                    },
                                ),
                            ],
                        )
                    )
                if kind == "ends" or kind == "cycle":
                    edges.append(
                        edge(
                            4,
                            "n4" if kind == "cycle" else "n0",
                            "n0" if kind == "cycle" else "n4",
                            [
                                label(0, "TAIL"),
                                label(1, "HEAD"),
                                label(2, "HEAD"),
                                label(3, "TAIL"),
                            ],
                        )
                    )
                if kind == "shared" or kind == "northSouth":
                    side = "EAST" if kind == "shared" else "SOUTH"
                    nodes[0].update(
                        ports=[
                            {
                                "id": "p",
                                "width": 4,
                                "height": 3,
                                "layoutOptions": {"elk.port.side": side},
                            }
                        ],
                        layoutOptions={"elk.portConstraints": "FIXED_SIDE"},
                    )
                    edges[0] = edge(0, "p", "n1", [label(0, "TAIL"), label(1, "HEAD")])
                    edges.append(
                        edge(4, "p", "n4", [label(2, "TAIL"), label(3, "HEAD")])
                    )
                root.update(children=nodes, edges=edges)
                name = f"{direction.lower()}-{index}-{kind}.json"
                cases[name] = root
        for child_direction in ("RIGHT", "LEFT", "UP", "DOWN"):

            def node(id):
                return {"id": id, "width": 40, "height": 20}

            def link(id, source, target):
                return {"id": id, "sources": [source], "targets": [target]}

            cross = link("cross", "b", "outside")
            cross["labels"] = [label(0, "TAIL"), label(1, "HEAD")]
            cases[f"nested-{direction}-{child_direction}.json"] = {
                "id": "root",
                "layoutOptions": {
                    "elk.algorithm": "layered",
                    "elk.direction": direction,
                    "elk.hierarchyHandling": "INCLUDE_CHILDREN",
                    "elk.spacing.edgeLabel": 2,
                    "elk.padding": "[top=0,right=0,bottom=0,left=0]",
                    "elk.separateConnectedComponents": False,
                },
                "children": [
                    {
                        "id": "cluster",
                        "layoutOptions": {"elk.direction": child_direction},
                        "children": [node("a"), node("b")],
                        "edges": [link("ab", "a", "b")],
                    },
                    node("outside"),
                ],
                "edges": [cross],
            }
    for name, graph in cases.items():
        (inputs / name).write_text(json.dumps(graph))
    classes = work / "public-classes"
    classes.mkdir(exist_ok=True)
    subprocess.run(
        [
            "javac",
            "-cp",
            cp,
            "-d",
            classes,
            here.parent / "public_layout/JsonLayout.java",
        ],
        check=True,
    )
    oracle = subprocess.check_output(
        ["java", "-cp", str(classes) + ":" + cp, "comparison.JsonLayout"],
        text=True,
        input="".join(json.dumps(g) + "\n" for g in cases.values()),
    )
    shutil.copyfile(here.parent / "public_layout/bridge.dart.in", work / "public.dart")
    subprocess.run(["dart", work / "public.dart", inputs, native], check=True)
    errors = {}
    for name, row in zip(cases, oracle.splitlines(), strict=True):
        expected = canonical(json.loads(row))
        actual = json.loads((native / name).read_text())
        if not same(expected, actual):
            errors[name] = {"expected": expected, "actual": actual}
    (work / "public-differences.json").write_text(json.dumps(errors, indent=2))
    print(
        f"{len(cases) - len(errors)}/{len(cases)} complete public label layouts match stock ELK",
        flush=True,
    )
    if errors:
        raise AssertionError(
            f"First mismatches: {list(errors)[:8]}. See {work}/public-differences.json"
        )
