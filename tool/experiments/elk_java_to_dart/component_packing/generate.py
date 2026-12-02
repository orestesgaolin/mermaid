"""Generate ELK 0.12.2 component group constraints and row placement."""

import argparse
import hashlib
from pathlib import Path
import re
import subprocess
import tempfile
import zipfile

HERE = Path(__file__).resolve().parent
TARGET = (
    HERE.parents[3] / "packages/elk/lib/src/layered/generated/component_packing.dart"
)
HASHES = {
    "ComponentsProcessor": "b9cc5ad46e4bf6e3249799d5d2d784a0eef5a164ad1ace265892b98565253639",
    "ComponentGroup": "01b4187eee2540e4036a5fff93e4979b34f67dde348e5de39edf8d6db703cbf5",
    "ComponentGroupGraphPlacer": "5d1ec180c73ec919d9ebb04f290b31e0b685e98b0bb0959b72809db5cd0641ff",
    "SimpleRowGraphPlacer": "fb369de1055f969fdbb39dd4a2a0f22a2e243c206b8dd641335ecb66e04fb2d3",
}


def body(source, name):
    marker = re.search(r"(?:protected|private|public) [^\n]*?\b" + name + r"\(", source)
    start = source.index("{", marker.end()) + 1
    depth = 1
    for i in range(start, len(source)):
        depth += (source[i] == "{") - (source[i] == "}")
        if depth == 0:
            return re.sub(r"/\*.*?\*/|//[^\n]*", "", source[start:i], flags=re.S)
    raise ValueError(name)


def side_mask(value):
    bits = {"NONE": 0, "NORTH": 1, "EAST": 2, "SOUTH": 4, "WEST": 8}
    return sum(bits[k] for k in value.removeprefix("SIDES_").split("_"))


def translate(s):
    s = re.sub(r"SIDES_[A-Z_]+", lambda m: str(side_mask(m[0])), s)
    s = re.sub(r"for \(LGraph (\w+) : ([^)]+)\)", r"for (final \1 in \2)", s)
    s = re.sub(
        r"group.getComponents\((\d+)\)", r"(group[\1] ?? const <ComponentBox>[])", s
    )
    s = re.sub(r"ElkMath.maxd\(([^)]+)\)", r"<double>[\1].reduce(math.max)", s)
    s = s.replace(
        "components.iterator().next().getProperty(LayeredOptions.ASPECT_RATIO)",
        "aspectRatio",
    )
    s = re.sub(
        r"\(float\) Math.sqrt\(totalArea\)\s*\* aspectRatio",
        "f32(f32(math.sqrt(totalArea)) * f32(aspectRatio))",
        s,
    )
    s = (
        s.replace("Math.max", "math.max")
        .replace("0.0f", "0.0")
        .replace("new KVector", "KVector")
    )
    return s.replace(".isEmpty()", ".isEmpty").replace(".getSize()", ".size")


def generate(sources):
    gp = sources["ComponentGroupGraphPlacer"]
    constraints = {}
    for a, b in re.findall(
        r"CONSTRAINTS.put\((SIDES_[A-Z_]+), (SIDES_[A-Z_]+)\)",
        sources["ComponentGroup"],
    ):
        constraints.setdefault(side_mask(a), []).append(side_mask(b))
    result = (
        "\n".join(line.rstrip() for line in gp[: gp.index("*/") + 2].splitlines())
        + """
// Generated from the ELK Layered 0.12.2 connected component placers.
import 'dart:math' as math;
import 'dart:typed_data';

import '../lgraph.dart';

class ComponentBox {
  ComponentBox(this.graph,this.size,this.sides,this.priority,this.inputOrder);
  final LGraph graph;
  final KVector size;
  final int sides, priority, inputOrder;
  final offset = KVector();
}
"""
    )
    result += (
        "const _incompatible = <int,Set<int>>{\n"
        + "\n".join(
            f"{k}: {{{', '.join(map(str, v))}}}," for k, v in constraints.items()
        )
        + "\n};\n"
    )
    add = body(sources["ComponentGroup"], "canAdd")
    add = re.sub(
        r"Set<PortSide> candidateSides = .*?;",
        "final candidateSides=component.sides;",
        add,
    )
    add = re.sub(
        r"Collection<Set<PortSide>> constraints = .*?;",
        "final constraints=_incompatible[candidateSides] ?? const <int>{};",
        add,
    )
    add = add.replace(
        "for (Set<PortSide> constraint : constraints)",
        "for(final constraint in constraints)",
    ).replace("!components.get(constraint).isEmpty()", "group.containsKey(constraint)")
    result += (
        """
class ComponentPacking {
  ComponentPacking(this.aspectRatio);
  final double aspectRatio;
  final _single = Float32List(1);
  double f32(double n) => (_single..[0]=n)[0];
  void offsetGraph(ComponentBox c,double x,double y) {c.offset..x+=x..y+=y;}
  void offsetGraphs(Iterable<ComponentBox> cs,double x,double y) {
    for(final c in cs) {offsetGraph(c,x,y);}
  }
  bool canAdd(Map<int,List<ComponentBox>> group,ComponentBox component) {"""
        + add
        + "}\n"
    )
    for name in (
        "placeComponents",
        "placeComponentsHorizontally",
        "placeComponentsVertically",
        "placeComponentsInRows",
    ):
        args = (
            "Map<int,List<ComponentBox>> group"
            if name == "placeComponents"
            else "List<ComponentBox> components"
        )
        result += (
            f"KVector {name}({args},double spacing){{"
            + translate(body(gp, name))
            + "}\n"
        )
    simple = body(sources["SimpleRowGraphPlacer"], "combine")
    limit = simple[
        simple.index("double maxRowWidth") : simple.index("double componentSpacing")
    ].replace("target.getProperty(LayeredOptions.ASPECT_RATIO)", "aspectRatio")
    rows = (
        body(sources["SimpleRowGraphPlacer"], "placeComponents")
        .replace("KVector offset = graph.getOffset();", "")
        .replace("xpos + offset.x, ypos + offset.y", "xpos,ypos")
        .replace("offset.reset();", "")
        .replace("target.getSize().x = broadestRow;", "")
        .replace(
            "target.getSize().y = ypos + highestBox;",
            "return KVector(broadestRow,ypos+highestBox);",
        )
    )
    result += (
        "KVector simpleRows(List<ComponentBox> components,double componentSpacing){"
    )
    result += (
        """
    components.sort((a,b) {
      final priority=b.priority.compareTo(a.priority);
      if(priority!=0)return priority;
      final size=(a.size.x*a.size.y).compareTo(b.size.x*b.size.y);
      return size!=0 ? size : a.inputOrder.compareTo(b.inputOrder);
    });
"""
        + translate(limit)
        + translate(rows)
        + "}\n"
    )
    groups = body(gp, "combine")
    start = groups.index("for (ComponentGroup group")
    end = groups.index("if (firstComponent", start)
    core = (
        groups[start:end]
        .replace(
            "for (ComponentGroup group : componentGroups)", "for(final group in groups)"
        )
        .replace("group.getComponents()", "group.values.expand((values)=>values)")
        .replace("target.getSize().x = offset.x - componentSpacing;", "")
        .replace(
            "target.getSize().y = offset.y - componentSpacing;",
            "return KVector(offset.x-componentSpacing,offset.y-componentSpacing);",
        )
    )
    result += (
        """
  KVector externalGroups(List<ComponentBox> boxes,double componentSpacing) {
    final groups = <Map<int,List<ComponentBox>>>[];
    for(final component in boxes) {
      final group=groups.firstWhere((g)=>canAdd(g,component),orElse:(){
        final g=<int,List<ComponentBox>>{}; groups.add(g); return g;
      });
      (group[component.sides] ??= []).add(component);
    }
    final offset=KVector();
"""
        + translate(core)
        + "}\n}\n"
    )
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("sources", type=Path)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    with zipfile.ZipFile(args.sources) as jar:
        sources = {}
        for name, expected in HASHES.items():
            raw = jar.read(f"org/eclipse/elk/alg/layered/components/{name}.java")
            if hashlib.sha256(raw).hexdigest() != expected:
                raise ValueError(name)
            sources[name] = raw.decode()
    with tempfile.TemporaryDirectory() as work:
        path = Path(work) / TARGET.name
        path.write_text(generate(sources))
        subprocess.run(
            ["dart", "format", "--language-version", "3.12", path], check=True
        )
        if args.check:
            if path.read_bytes() != TARGET.read_bytes():
                raise ValueError("Component packing regeneration differs")
        else:
            TARGET.write_bytes(path.read_bytes())


if __name__ == "__main__":
    main()
