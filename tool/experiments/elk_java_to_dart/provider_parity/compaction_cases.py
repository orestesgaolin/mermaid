"""Seeded component layouts with measured ports, outside labels and existing routes."""

import random


def _graph(provider, seed):
    rng = random.Random(seed)
    nodes = []
    for i in range(7):
        x, y = rng.randrange(130) - 20, rng.randrange(120) - 12
        width, height = rng.randrange(14, 65), rng.randrange(12, 56)
        port = dict(
            id=f"p{i}",
            x=width - 2,
            y=height // 2,
            width=6,
            height=4,
            labels=[dict(id=f"pl{i}", text="P", x=0, y=-8, width=11, height=8)],
        )
        nodes.append(
            dict(
                id=f"n{i}",
                x=x,
                y=y,
                width=width,
                height=height,
                ports=[port],
                layoutOptions={"elk.margins": "[top=3,left=5,bottom=11,right=8]"},
                labels=[dict(id=f"l{i}", text="N", x=-5, y=6, width=22, height=13)],
            )
        )

    edges = []
    for i, (a, b) in enumerate([(0, 2), (2, 3), (1, 4), (1, 6)]):
        source, target = nodes[a], nodes[b]
        start = dict(
            x=source["x"] + source["width"], y=source["y"] + source["height"] // 2
        )
        end = dict(x=target["x"], y=target["y"] + target["height"] // 2)
        mid_x = (start["x"] + end["x"]) // 2
        section = dict(
            id=f"s{i}",
            startPoint=start,
            endPoint=end,
            bendPoints=[dict(x=mid_x, y=start["y"]), dict(x=mid_x, y=end["y"])],
        )
        edges.append(
            dict(
                id=f"e{i}",
                sources=[f"p{a}"],
                targets=[f"p{b}"],
                sections=[section],
                labels=[
                    dict(
                        id=f"el{i}",
                        text="E",
                        x=start["x"],
                        y=start["y"] - 8,
                        width=12,
                        height=8,
                    )
                ],
            )
        )
    return dict(
        id="g",
        layoutOptions={"elk.algorithm": provider, "elk.randomSeed": "7"},
        children=nodes,
        edges=edges,
        width=154,
        height=129,
    )


def compaction_cases(provider, count, options):
    if provider not in ("disco", "sporeOverlap", "sporeCompaction"):
        return
    sample_values = {
        "spacing.componentComponent": ["9", "32"],
        "spacing.nodeNode": ["5", "18"],
        "underlyingLayoutAlgorithm": ["fixed", "box"],
        "disco.componentCompaction.componentLayoutAlgorithm": ["fixed", "box"],
        "overlapRemoval.maxIterations": ["2"],
        "processingOrder.preferredRoot": ["n4"],
        "edge.thickness": ["5"],
        "randomSeed": ["17"],
        "aspectRatio": ["0.6", "1.8"],
        "padding": ["[top=3,left=6,bottom=12,right=13]"],
    }
    for seed in range(count):
        yield f"seed-{seed}-base", _graph(provider, seed)
        for option, meta in options.items():
            key = option.removeprefix("org.eclipse.elk.")
            if "debug" in key:  # These options write debug files.
                continue
            for value in meta["choices"] or sample_values.get(key, []):
                g = _graph(provider, seed)
                target = g["edges"][0] if key == "edge.thickness" else g
                target.setdefault("layoutOptions", {})[option] = value
                yield f"seed-{seed}-{key}-{value}", g
