"""Generate ELK 0.12.2's Forster constraint resolver for Dart's layered graph."""
import argparse
import hashlib
from pathlib import Path
import re
import subprocess
import tempfile
import zipfile


TARGET = (Path(__file__).resolve().parents[4] /
          "packages/elk/lib/src/layered/generated/forster_constraint_resolver.dart")
SOURCE = "org/eclipse/elk/alg/layered/p3order/ForsterConstraintResolver.java"
SHA256 = "70629b787ecc9912b3dbc5d1852413c4703218855ea581ead3bc1b0f6f4b2171"

ADAPTER = """
import 'dart:typed_data';

import '../barycenter_calculation.dart';
import '../lgraph.dart';
import '../property.dart';

const inLayerSuccessors = Property<List<LNode>?>('inLayerSuccessors');
const inLayerLayoutUnit = Property<LNode?>('inLayerLayoutUnit');
const betweenNonDummyNodes = Property<bool>('inLayerSuccessorConstraintBetweenNonDummies', false);

class ForsterConstraintResolver {
  ForsterConstraintResolver(List<List<LNode>> order, this._states,
      {required this.constraintsBetweenNonDummies}) {
    for (final layer in order) {
      for (final node in layer) {
        final unit = node.getProperty(inLayerLayoutUnit);
        if (unit != null) {
          (_layoutUnits[unit] ??= <LNode>[]).add(node);
          _constrainedLayers.add(node.layer);
        }
        if (node.getProperty(inLayerSuccessors)?.isNotEmpty ?? false) {
          _constrainedLayers.add(node.layer);
        }
      }
    }
  }

  final List<List<BarycenterState>> _states;
  final bool constraintsBetweenNonDummies;
  final _layoutUnits = <LNode,List<LNode>>{};
  final _constrainedLayers = <Layer?>{};
  final _groups = <LNode, _ConstraintGroup>{};
  final _binary32 = Float32List(1);
  double _float32(double value) {
    _binary32[0] = value;
    return _binary32[0];
  }
  BarycenterState _stateOf(LNode node) => _states[node.layer!.index][node.id];
  _ConstraintGroup _groupOf(LNode node) => _groups[node]!;
  // Dart's public node-ID references can name nodes outside the current layer.
  Iterable<LNode> _successors(LNode node) =>
      (node.getProperty(inLayerSuccessors) ?? const <LNode>[])
          .where((other) => other.layer == node.layer);
"""

GROUP = """
class _ConstraintGroup {
  _ConstraintGroup.single(this.resolver, LNode node) : nodes = [node];
  final ForsterConstraintResolver resolver;
  final List<LNode> nodes;
  // Java initializes singleton groups with zero weight and degree, separately
  // from the node’s edge-weight state. Merged groups inherit the group values.
  double summedWeight = 0;
  int degree = 0;
  int incomingConstraintsCount = 0;
  List<_ConstraintGroup>? outgoingConstraints;
  List<_ConstraintGroup>? incomingConstraints;
  List<_ConstraintGroup> getOutgoingConstraints() => outgoingConstraints ??= [];
  List<_ConstraintGroup> getIncomingConstraints() => incomingConstraints ??= [];
  bool hasOutgoingConstraints() => outgoingConstraints?.isNotEmpty ?? false;
  bool hasIncomingConstraints() => incomingConstraints?.isNotEmpty ?? false;
  double? getBarycenter() => resolver._stateOf(nodes.first).barycenter;
"""


def body(java, signature):
    start = java.index("{", java.index(signature)) + 1
    depth = 1
    for brace in re.finditer(r"[{}]", java[start:]):
        depth += 1 if brace.group() == "{" else -1
        if not depth:
            return java[start:start + brace.start()]
    raise ValueError(f"Unclosed Java body: {signature}")


def translate(source):
    source = re.sub(r"\bfinal |\bnew (?=ConstraintGroup\()", "", source)
    source = re.sub(r"for \(([\w<>]+) (\w+) : ", r"for (final \2 in ", source)
    source = re.sub(r"assert [^;]*;|double lastValue = Short.MIN_VALUE;|lastValue = group.getBarycenter\(\);", "",
                    source)
    replacements = {
        "nodes.stream().forEach(node -> initAtNodeLevel(node, false));":
            "for (final node in nodes) { _groups[node] = _ConstraintGroup.single(this, node); }",
        "processConstraints(nodes,": "_process(nodes,",
        "new ArrayList<>(nodes.size())": "[]",
        "constraintGroups[node.getLayer().id][node.id]": "_groupOf(node)",
        "Pair<ConstraintGroup, ConstraintGroup> violatedConstraint = null":
            "(ConstraintGroup, ConstraintGroup)? violatedConstraint",
        "violatedConstraint.getFirst()": "violatedConstraint!.$1",
        "violatedConstraint.getSecond()": "violatedConstraint.$2",
        "group.getNodes()": "group.nodes",
        "group.getNode()": "group.nodes.single",
        "group.resetOutgoingConstraints()": "group.outgoingConstraints = null",
        "group.resetIncomingConstraints()": "group.incomingConstraints = null",
        "List<ConstraintGroup> activeGroups = null;": "List<ConstraintGroup>? activeGroups;",
        "LNode lastNonDummyNode = null": "LNode? lastNonDummyNode",
        "node.getProperty(InternalProperties.IN_LAYER_SUCCESSOR_CONSTRAINTS)": "_successors(node)",
        ".getType()": ".type",
        "NodeType.NORMAL": "NodeType.normal",
        "layoutUnits.get(lastNonDummyNode)": "(_layoutUnits[lastNonDummyNode] ?? const <LNode>[])",
        "layoutUnits.get(node)": "(_layoutUnits[node] ?? const <LNode>[])",
        "Lists.newArrayList()": "[]",
        "!activeGroups.isEmpty()": "activeGroups.isNotEmpty",
        "activeGroups.remove(0)": "activeGroups.removeAt(0)",
        "Pair.of(predecessor, group)": "(predecessor, group)",
        "successorIncomingList.add(0, group)": "successorIncomingList.insert(0, group)",
        ".size()": ".length",
        "boolean ": "bool ",
        "ConstraintGroup(firstNodeGroup, secondNodeGroup)": "ConstraintGroup.merge(this, firstNodeGroup, secondNodeGroup)",
        "ListIterator<ConstraintGroup> nodeGroupIterator = nodeGroups.listIterator()": "int position = 0",
        "nodeGroupIterator.hasNext()": "position < nodeGroups.length",
        "nodeGroupIterator.next()": "nodeGroups[position++]",
        "nodeGroupIterator.remove()": "nodeGroups.removeAt(--position)",
        "nodeGroupIterator.previous();\n                nodeGroupIterator.add(newNodeGroup);":
            "nodeGroups.insert(position - 1, newNodeGroup);",
        "this.outgoingConstraints = Lists.newLinkedList(nodeGroup1.outgoingConstraints)":
            "outgoingConstraints = List.of(nodeGroup1.outgoingConstraints!)",
        "this.outgoingConstraints = Lists.newLinkedList(nodeGroup2.outgoingConstraints)":
            "outgoingConstraints = List.of(nodeGroup2.outgoingConstraints!)",
        "this.outgoingConstraints.remove": "outgoingConstraints!.remove",
        "in nodeGroup2.outgoingConstraints)": "in nodeGroup2.outgoingConstraints!)",
        "outgoingConstraints.contains": "outgoingConstraints!.contains",
        "outgoingConstraints.add": "outgoingConstraints!.add",
        "stateOf(node).barycenter = barycenter": "resolver._stateOf(node).barycenter = barycenter",
    }
    for old, new in replacements.items():
        source = source.replace(old, new)
    source = re.sub(r"(\w+)\.getBarycenter\(\)\.floatValue\(\)", r"_float32(\1.getBarycenter()!)", source)
    source = re.sub(r"getBarycenter\(\)(?= [><+]|\) / 2)", "getBarycenter()!", source)
    source = re.sub(r"(> \w+\.getBarycenter\(\))(?=\))", r"\1!", source)
    source = re.sub(r"\b(ConstraintGroup|groupOf|stateOf|buildConstraintsGraph|findViolatedConstraint|handleViolatedConstraint)\b",
                    lambda m: "_" + m.group(), source)
    return source


def generate(raw):
    if hashlib.sha256(raw).hexdigest() != SHA256:
        raise ValueError("Unexpected ForsterConstraintResolver source")
    text = raw.decode()
    license = "\n".join(line.rstrip() for line in text[:text.index("*/") + 2].splitlines())
    java = re.sub(r"/\*.*?\*/|//[^\n]*", "", text, flags=re.S)
    methods = [
        ("void processConstraints(final List<LNode> nodes)", "void processConstraints(List<LNode> nodes)"),
        ("void processConstraints(final List<LNode> nodes,", "void _process(List<LNode> nodes, bool onlyBetweenNormalNodes)"),
        ("void buildConstraintsGraph(", "void _buildConstraintsGraph(List<_ConstraintGroup> groups, bool onlyBetweenNormalNodes)"),
        ("ConstraintGroup> findViolatedConstraint(", "(_ConstraintGroup, _ConstraintGroup)? _findViolatedConstraint(List<_ConstraintGroup> groups)"),
        ("void handleViolatedConstraint(", "void _handleViolatedConstraint(_ConstraintGroup firstNodeGroup, _ConstraintGroup secondNodeGroup, List<_ConstraintGroup> nodeGroups)"),
    ]
    output = [license, "// Generated from ELK Layered 0.12.2 ForsterConstraintResolver.java.", ADAPTER]
    for signature, declaration in methods:
        output.append(declaration + " {")
        if declaration.startswith("void processConstraints("):
            # Unconstrained layers preserve both the sorted list and all states.
            # Singleton groups share the live barycenter state across sweeps.
            output.append("""if (nodes.isEmpty || !_constrainedLayers.contains(nodes.first.layer)) { return; }
                for (final node in nodes) { _groups[node] = _ConstraintGroup.single(this, node); }""")
        output.extend([translate(body(java, signature)), "}"])
    output.extend(["}", GROUP])
    merged = body(java, "ConstraintGroup(final ConstraintGroup nodeGroup1,")
    combined = merged.index("if (nodeGroup1.outgoingConstraints")
    output.extend(["_ConstraintGroup.merge(this.resolver, _ConstraintGroup nodeGroup1, _ConstraintGroup nodeGroup2)"
                   " : nodes = [...nodeGroup1.nodes, ...nodeGroup2.nodes] {",
                   translate(merged[combined:]), "}",
                   "void setBarycenter(double? barycenter) {",
                   translate(body(java, "void setBarycenter(")), "}", "}"])
    return "\n".join(output) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("sources_jar", type=Path)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    with zipfile.ZipFile(args.sources_jar) as archive, tempfile.TemporaryDirectory() as work:
        result = Path(work) / TARGET.name
        result.write_text(generate(archive.read(SOURCE)))
        subprocess.run(["dart", "format", "--language-version=3.12", result], check=True)
        generated = result.read_bytes()
    if args.check:
        if TARGET.read_bytes() != generated:
            raise SystemExit(f"Generated output differs from {TARGET}")
    else:
        TARGET.write_bytes(generated)


if __name__ == "__main__":
    main()
