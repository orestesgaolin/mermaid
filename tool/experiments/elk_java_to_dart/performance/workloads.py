"""Deterministic public ELK input graphs for the device benchmark."""


def node(name):
    return {"id": str(name), "width": 80, "height": 40}


def graph(nodes, pairs):
    return {
        "id": "root",
        "children": nodes,
        "edges": [
            {"id": f"e{i}", "sources": [str(a)], "targets": [str(b)]}
            for i, (a, b) in enumerate(pairs)
        ],
    }


def chain(count, extra=()):
    return graph([node(i) for i in range(count)],
                 [(i, i + 1) for i in range(count - 1)] + list(extra))


def wide(width):
    nodes = [{"id": f"{layer}_{i}", "width": 40, "height": 20}
             for layer in range(4) for i in range(width)]
    pairs = [(f"{layer}_{i}", f"{layer + 1}_{target}")
             for layer in range(3) for i in range(width)
             for target in [i, (width - 1 - i + layer) % width]]
    return graph(nodes, pairs)


def workloads():
    decision = graph([node(name) for name in
                      ["start", "validate", "approve", "reject", "audit", "end"]],
                     [("start", "validate"), ("validate", "approve"),
                      ("validate", "reject"), ("approve", "audit"),
                      ("reject", "audit"), ("audit", "end")])
    for edge, label in zip(decision["edges"][1:3], ["yes", "no"]):
        edge["labels"] = [{"text": label, "width": 24, "height": 12}]
    groups = []
    for i in range(3):
        group = graph([node(f"{i}_{j}") for j in range(6)],
                      [(f"{i}_{j}", f"{i}_{j + 1}") for j in range(5)])
        group["id"] = f"group{i}"
        for edge in group["edges"]:
            edge["id"] = f"g{i}_{edge['id']}"
        group["labels"] = [{"text": f"Service {i}", "width": 60, "height": 14}]
        groups.append(group)
    nested = graph([node("start"), *groups, node("finish")],
                   [("start", "0_0"), ("0_5", "1_0"), ("1_5", "2_0"),
                    ("2_5", "finish"), ("0_2", "2_3")])
    return {
        "decision6": decision,
        "chain32": chain(32),
        "nested23": nested,
        "feedback50": chain(50, [(i, i - 4) for i in range(6, 50, 7)]),
        "wide64": wide(16),
        "wide100": wide(25),
        "stress100": chain(100, [(i, i + 5) for i in range(0, 95, 3)]),
    }
