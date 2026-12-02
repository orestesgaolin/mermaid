"""Generate the routing dependency cycle detector from ELK's pinned Java source."""
import argparse
import hashlib
from pathlib import Path
import re
import subprocess
import tempfile
import zipfile

here = Path(__file__).resolve().parent
target = here.parents[3] / "packages/elk/lib/src/layered/generated/routing_cycles.dart"
source_path = "org/eclipse/elk/alg/layered/p5edges/orthogonal/HyperEdgeCycleDetector.java"


def generate(java):
    license = "\n".join(line.rstrip() for line in java[:java.index("*/") + 2].splitlines())
    java = re.sub(r"/\*.*?\*/|//[^\n]*", "", java, flags=re.S)
    code = java[java.index("public static List<HyperEdgeSegmentDependency> detectCycles"):java.rindex("}")]
    for original, dart in {
        "public static": "static", "private static": "static",
        "final List<HyperEdgeSegment> sources": "ListQueue<HyperEdgeSegment> sources",
        "final List<HyperEdgeSegment> sinks": "ListQueue<HyperEdgeSegment> sinks",
        "final boolean": "bool", "final Random": "JavaRandom", "final List<": "List<",
        "final LinkedList<": "ListQueue<", "LinkedList<": "ListQueue<",
        "final HyperEdgeSegment": "HyperEdgeSegment", "Lists.newLinkedList()": "ListQueue()",
        "new ArrayList<>()": "[]", "new ArrayList<HyperEdgeSegment>()": "[]",
        "Set<HyperEdgeSegment> unprocessed = Sets.newTreeSet(segments)":
            "final unprocessed = LinkedHashSet<HyperEdgeSegment>.of(segments.reversed)",
        "source.getOutgoingSegmentDependencies()": "source.outgoingDeps",
        ".getOutgoingSegmentDependencies()": ".outgoingDeps", ".getIncomingSegmentDependencies()": ".incomingDeps",
        ".getTarget()": ".target!", ".getSource()": ".source!", ".getType()": ".type",
        "DependencyType.CRITICAL": "_DependencyType.critical", ".getWeight()": ".weight",
        ".getInWeight()": ".inWeight", ".getOutWeight()": ".outWeight",
        ".getCriticalInWeight()": ".criticalInWeight", ".getCriticalOutWeight()": ".criticalOutWeight",
        "Integer.MIN_VALUE": "-0x80000000", ".size()": ".length",
        "maxSegments.get(random.nextInt(maxSegments.length))": "maxSegments[random.nextInt(maxSegments.length)]",
        "!unprocessed.isEmpty()": "unprocessed.isNotEmpty", "!maxSegments.isEmpty()": "maxSegments.isNotEmpty",
        "!sources.isEmpty()": "sources.isNotEmpty", "!sinks.isEmpty()": "sinks.isNotEmpty",
        "HyperEdgeSegment": "_HyperEdgeSegment",
    }.items():
        code = code.replace(original, dart)
    code = re.sub(r"for \(_HyperEdgeSegment(?:Dependency)? (\w+) : ", r"for (final \1 in ", code)
    code = re.sub(r"\.stream\(\)\s*\.filter\(dep -> (.*?)\)", r".where((dep) => \1)", code)
    code = re.sub(r"(?:\.stream\(\))?\s*\.mapToInt\(dep -> dep.weight\)\s*\.sum\(\)",
                  ".fold<int>(0, (total, dep) => (total + dep.weight).toSigned(32))", code)
    for name in ("InWeight", "OutWeight", "CriticalInWeight", "CriticalOutWeight"):
        field = name[0].lower() + name[1:]
        code = re.sub(r"\.set" + name + r"\(([^;]+)\);", lambda m: f".{field} = ({m[1]}).toSigned(32);", code)
    code = code.replace("int outflow = segment.outWeight - segment.inWeight;",
                        "int outflow = (segment.outWeight - segment.inWeight).toSigned(32);")
    # Java's TreeSet keeps the unprocessed nodes in ascending initial mark order.
    # Initial marks are -1,-2,... and only change after a node is removed.
    return license + "\n// Generated from ELK 0.12.2 HyperEdgeCycleDetector.java.\n" + \
        "part of '../p5_orthogonal_routing.dart';\n\nclass _GeneratedRoutingCycles {\n" + code + "}\n"


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("sources", type=Path)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    with zipfile.ZipFile(args.sources) as jar:
        raw = jar.read(source_path)
    if hashlib.sha256(raw).hexdigest() != "40dcb2c814e8b255472bbaf8a1380c312ae0340a99b610b29b75d843f909eedf":
        raise ValueError("Unexpected routing cycle detector source")
    with tempfile.TemporaryDirectory() as work:
        result = Path(work) / target.name
        result.write_text(generate(raw.decode()))
        subprocess.run(["dart", "format", "--language-version=3.12", result], check=True)
        if args.check:
            if result.read_bytes() != target.read_bytes():
                raise ValueError(f"{target} differs from regenerated code")
        else:
            target.write_bytes(result.read_bytes())
