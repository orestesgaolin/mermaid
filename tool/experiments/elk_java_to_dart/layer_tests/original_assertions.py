"""Encode a native layer assignment for ELK's three original Java assertions."""

def topology(output):
    parts = [len(output["nodeIds"]), len(output["layers"])]
    for layer in output["layers"]:
        parts.extend([len(layer), *layer])
    parts.extend([len(output["layerless"]), *output["layerless"]])
    for edge in output["edges"]:
        parts.extend(output["ports"][p][0] for p in edge[:2])
    return " ".join(map(str, parts))
