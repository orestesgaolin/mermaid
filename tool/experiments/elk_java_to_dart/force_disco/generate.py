"""Generate force, stress and DisCo numerical kernels from the pinned Java sources.

Pass a local ELK checkout as the first argument. Add --check to verify the
shipping sources without writing to the checkout.
"""
import argparse
import os
import re
import subprocess
import tempfile
from pathlib import Path

PIN = "cd287dc28adc79628ebaaee93d4e47b9e54f4622"
ROOT = Path(__file__).resolve().parents[4]
ENGINE = ROOT / "packages/elk/lib/src/engine"
HEADER = """// Generated from Eclipse ELK 0.12.2 by force_disco/generate.py.
// Copyright (c) Kiel University and others.
// SPDX-License-Identifier: EPL-2.0 OR GPL-3.0-or-later
"""


def method(java, name):
    """These numerical methods have no brace literals or nested Java classes."""
    start = re.search(r"^    (?:private|public) [^\n]*?\b" + name + r"\([^\n]*?\) \{", java, re.M)
    if not start:
        raise ValueError(f"Missing Java method {name}")
    end = java.index("\n    }", start.end())
    return re.sub(r"//[^\n]*", "", java[start.end():end]).strip()


def generate(upstream):
    def source(name):
        [path] = list((upstream / "plugins").glob(f"*/src/**/{name}.java"))
        # Read the object at the exact revision, even in a dirty checkout.
        return subprocess.check_output(
            ["git", "-C", upstream, "show", f"{PIN}:{path.relative_to(upstream)}"], text=True
        )

    force = HEADER + "\npart of 'force_stress.dart';\n"
    for klass, prefix, parameter in [
        ("EadesModel", "eades", ("s", "r")),
        ("FruchtermanReingoldModel", "fr", ("k", "k")),
    ]:
        java = source(klass)
        zero = re.search(r"double ZERO_FACTOR = ([\d.]+);", java)[1]
        for name, argument in zip(("attractive", "repulsive"), parameter):
            body = method(java, name).replace("ZERO_FACTOR", zero).replace("Math.log", "math.log")
            force += f"\ndouble _{prefix}{name.title()}(double d, double {argument}) {{\n{body}\n}}\n"

    java = source("StressMajorization")
    force += "\nbool _stressDone(int count, double prevStress, double curStress, double epsilon, int iterationLimit) {\n"
    force += method(java, "done") + "\n}\n"
    body = method(java, "computeNewPosition")
    for old, new in [
        ("assert graph.getNodes().size() > 1;", "assert(nodes.length > 1);"),
        ("FNode v : graph.getNodes()", "final v in nodes"),
        ("w[u.id][v.id]", "1 / (apsp[u.localIndex][v.localIndex] * apsp[u.localIndex][v.localIndex])"),
        ("u.getPosition().distance(v.getPosition())", "math.sqrt((u.x-v.x)*(u.x-v.x)+(u.y-v.y)*(u.y-v.y))"),
        ("u.id", "u.localIndex"), ("v.id", "v.localIndex"), (".getPosition()", ""),
        ("Dimension.X", "'X'"), ("Dimension.Y", "'Y'"), ("case X:", "case 'X':"),
        ("case Y:", "case 'Y':"), ("new KVector(", "("),
    ]:
        body = body.replace(old, new)
    force += "\n(double,double) _stressPosition(_Particle u, List<_Particle> nodes, List<List<double>> apsp,String dim) {\n"
    force += body + "\n}\n"

    body = method(source("SuccessorLineByLine"), "apply")
    body = body.split("int y = coords.getSecond();", 1)[1]
    body = body.replace("new Pair<Integer, Integer>(", "(")
    body = re.sub(r"Math.abs\(([xy])\)", r"\1.abs()", body)
    disco = HEADER + "\npart of 'disco.dart';\n\n_Cell _successor(int x,int y) {\n" + body + "\n}\n"
    java = source("DisCoPolyominoCompactor")
    upper = re.search(r"double upperBound = ([\d.]+);", java)[1]
    body = method(java, "computeCellSize").split("final double four", 1)[1]
    body = ("const double four" + body).replace("Math.sqrt", "math.sqrt").replace("upperBound", upper)
    disco += "\ndouble _computeCellSize(double sumTerm,double prodTerm,int numOfComps){\n" + body + "\n}\n"
    body = method(source("LeftRightTopDownNodePlacer"), "getPredictedSize")
    body = body[body.index("int cols ="):].replace("(int) Math.ceil(Math.sqrt(numberOfChildren))",
        "math.sqrt(numberOfChildren).ceil()").replace("new KVector(requiredWidth, requiredHeight)",
        "(cols, rows, requiredWidth, requiredHeight)")
    packing = HEADER + "\npart of 'topdownpacking.dart';\n"
    packing += "\n(int,int,double,double) _predictGrid(int numberOfChildren, double nodeNodeSpacing, double hierarchicalNodeWidth, double hierarchicalNodeAspectRatio, ElkPadding padding) {\n" + body + "\n}\n"
    return {"force_stress.g.dart":force, "disco.g.dart":disco,"topdownpacking.g.dart":packing}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("upstream", type=Path)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as work:
        for name, content in generate(args.upstream.resolve()).items():
            temporary = Path(work) / name
            temporary.write_text(content)
            subprocess.run([os.environ.get("DART", "dart"), "format", "--language-version=3.12", temporary], check=True)
            generated = temporary.read_bytes()
            target = ENGINE / name
            if args.check:
                if generated != target.read_bytes():
                    raise SystemExit(f"Generated code differs: {target}")
            else:
                target.write_bytes(generated)
            print(f"{'Verified' if args.check else 'Generated'} {name}")


if __name__ == "__main__":
    main()
