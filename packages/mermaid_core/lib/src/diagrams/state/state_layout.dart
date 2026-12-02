/// State diagram layout: dagre-positioned states with start/end/choice/
/// fork/join pseudo-state shapes and composite clusters, ported (simplified)
/// from upstream stateRenderer-v3-unified.
library;

import 'dart:math' as math;

import 'package:elk/elk.dart' as elk;

import '../../color.dart';
import '../../config_values.dart';
import '../../directives.dart';
import '../../edge_geometry.dart';
import '../../geometry.dart';
import '../../ir/scene.dart';
import '../../ir/scene_utils.dart';
import '../../line_jumps.dart';
import '../../text/markdown_label.dart';
import '../../text/text_measurer.dart';
import '../../text/text_style.dart';
import '../../theme/neo.dart';
import '../../theme/theme.dart';
import '../../vendor/dagre/dart_dagre.dart' as dagre;
import '../flowchart/elk_adapter.dart';
import '../flowchart/flow_model.dart' show FlowDirection;
import 'state_model.dart';

const double _clusterPadding = 10;

/// Layout values resolved from `config.state`.
class StateConfig {
  const StateConfig({
    this.padding = 8,
    this.minNodeWidth = 120,
    this.wrappingWidth = 120,
    this.noteMargin = 10,
    this.forkWidth = 70,
    this.forkHeight = 7,
    this.radius = 5,
    this.titleTopMargin = 25,
    double? nodeSpacing,
    double? rankSpacing,
  }) : nodeSpacing = nodeSpacing ?? 50,
       rankSpacing = rankSpacing ?? 50,
       _nodeSpacingOverride = nodeSpacing,
       _rankSpacingOverride = rankSpacing;

  final double padding;
  final double minNodeWidth;
  final double wrappingWidth;
  final double noteMargin;
  final double forkWidth;
  final double forkHeight;
  final double radius;
  final double titleTopMargin;
  final double nodeSpacing;
  final double rankSpacing;
  final double? _nodeSpacingOverride;
  final double? _rankSpacingOverride;

  factory StateConfig.fromSource(String source) {
    final values = resolveDiagramConfig(source, 'state');
    return StateConfig(
      padding: nonNegativeDouble(values, 'padding', 8),
      minNodeWidth: nonNegativeDouble(values, 'minNodeWidth', 120),
      wrappingWidth: positiveDouble(values, 'wrappingWidth', 120),
      noteMargin: nonNegativeDouble(values, 'noteMargin', 10),
      forkWidth: positiveDouble(values, 'forkWidth', 70),
      forkHeight: positiveDouble(values, 'forkHeight', 7),
      radius: nonNegativeDouble(values, 'radius', 5),
      titleTopMargin: nonNegativeDouble(values, 'titleTopMargin', 25),
      nodeSpacing: nonNegativeDoubleOrNull(values, 'nodeSpacing'),
      rankSpacing: nonNegativeDoubleOrNull(values, 'rankSpacing'),
    );
  }
}

RenderScene layoutStateDiagram(
  StateDiagram diagram, {
  required TextMeasurer measurer,
  required MermaidTheme theme,
  String engine = 'elk',
  elk.ElkLayoutOptions? elkOptions,
  bool straightenElkEdges = true,
  bool orientFeedbackEdges = true,
  StateConfig config = const StateConfig(),
  ElkLineHops lineHops = ElkLineHops.arc,
}) {
  final options = elkOptions ?? resolveElkConfig('');
  return _scopeLayout(
    diagram,
    engine == 'elk' ? const <String>{} : _externalComposites(diagram),
    measurer: measurer,
    theme: theme,
    engine: engine,
    config: config,
    elkOptions: options,
    straightenElkEdges: straightenElkEdges,
    orientFeedbackEdges: orientFeedbackEdges,
    lineHops: lineHops,
    slots: _compositeSlots(diagram, theme),
  ).run();
}

/// Whether the author styled [s] with `class`/`classDef` or `style`
/// (upstream `dataFetcher` `userStyled`).
bool _userStyled(StateNode s) => s.cssClasses.isNotEmpty || s.styles.isNotEmpty;

/// Palette slot of each composite under the `neo` look with a per-item
/// palette (upstream `dataFetcher` `colorSlotFor`). Slots are handed out once
/// for the whole diagram, in a pre-order walk of the containment tree, so a
/// composite that is laid out on its own keeps its colour. A styled composite
/// spends its slot but maps to null (no palette colour). Concurrency regions
/// use the slot of their composite and spend none.
Map<String, int?> _compositeSlots(StateDiagram d, MermaidTheme theme) {
  if (theme.look != MermaidLook.neo || !theme.hasItemPalette) return const {};
  final order = <String>[...d.compositeOrder];
  if (order.isEmpty) {
    void walk(String id) {
      final s = d.states[id];
      if (s == null) return;
      if (s.kind == StateKind.composite) order.add(id);
      for (final child in s.children) {
        walk(child);
      }
    }

    for (final s in d.states.values) {
      if (s.parent == null) walk(s.id);
    }
  }
  final slots = <String, int?>{};
  var next = 0;
  for (final id in order) {
    final s = d.states[id];
    if (s == null || s.kind != StateKind.composite || slots.containsKey(id)) {
      continue;
    }
    final slot = next++;
    slots[id] = _userStyled(s) ? null : slot;
  }
  return slots;
}

/// A composite laid out on its own: its scene nodes and their bounds, before
/// they are moved into the box the parent layout gives the composite.
typedef _SubLayout = ({List<SceneNode> nodes, Rect bounds});

/// Composites that upstream mermaid-graphlib `adjustClustersAndEdges` marks
/// with `externalConnections`: a transition has exactly one end inside the
/// composite (a transition to the composite itself does not count), or a
/// transition to an externally connected composite is anchored on a state
/// directly inside it.
Set<String> _externalComposites(StateDiagram d) {
  bool isCluster(String id) {
    final s = d.states[id];
    return s != null && s.kind == StateKind.composite && s.children.isNotEmpty;
  }

  bool inside(String id, String cluster) {
    for (var p = d.states[id]?.parent; p != null; p = d.states[p]?.parent) {
      if (p == cluster) return true;
    }
    return false;
  }

  final clusters = [
    for (final s in d.states.values)
      if (isCluster(s.id)) s.id,
  ];
  final external = <String>{
    for (final c in clusters)
      if (d.transitions.any((t) => inside(t.from, c) != inside(t.to, c))) c,
  };

  // findNonClusterChild: the first leaf, depth first.
  String? firstLeaf(String cluster) {
    for (final child in d.states[cluster]!.children) {
      if (!d.states.containsKey(child)) continue;
      if (!isCluster(child)) return child;
      final nested = firstLeaf(child);
      if (nested != null) return nested;
    }
    return null;
  }

  final anchors = <String, String>{};
  for (final c in clusters) {
    var anchor = firstLeaf(c);
    if (anchor == null) continue;
    final parent = d.states[anchor]!.parent;
    if (parent != null && parent != c && !external.contains(parent)) {
      anchor = parent;
    }
    anchors[c] = anchor;
  }
  for (final t in d.transitions) {
    for (final end in [t.from, t.to]) {
      if (!external.contains(end)) continue;
      final parent = d.states[anchors[end]]?.parent;
      if (parent != null) external.add(parent);
    }
  }
  return external;
}

/// Lays out [diagram] the way upstream mermaid-graphlib `extractor` and
/// `recursiveRender` do for dagre: every outermost composite without external
/// connections is laid out on its own (its direction, rank spacing + 25) and
/// placed in this layout as one box. [frameId] is the composite this scope
/// was extracted for; it stays a cluster here.
_StateLayout _scopeLayout(
  StateDiagram diagram,
  Set<String> external, {
  required TextMeasurer measurer,
  required MermaidTheme theme,
  required String engine,
  required StateConfig config,
  required elk.ElkLayoutOptions elkOptions,
  required bool straightenElkEdges,
  required bool orientFeedbackEdges,
  required ElkLineHops lineHops,
  required Map<String, int?> slots,
  String? frameId,
  int depthOffset = 0,
  double rankSpacingDelta = 0,
  List<int>? transitionIndices,
  List<int>? noteIndices,
}) {
  int transitionId(int i) => transitionIndices?[i] ?? i;
  int noteId(int i) => noteIndices?[i] ?? i;
  int depthOf(String id) {
    var depth = 0;
    for (
      var p = diagram.states[id]?.parent;
      p != null;
      p = diagram.states[p]?.parent
    ) {
      depth++;
    }
    return depth;
  }

  bool extractable(StateNode s) =>
      s.kind == StateKind.composite &&
      s.children.isNotEmpty &&
      s.id != frameId &&
      !external.contains(s.id);

  final roots = <String>[];
  // ELK lays out the hierarchy itself, like upstream's ELK renderer, which
  // does not extract clusters.
  if (engine != 'elk') {
    for (final s in diagram.states.values) {
      if (!extractable(s)) continue;
      var outermost = true;
      for (var p = s.parent; p != null; p = diagram.states[p]?.parent) {
        final ancestor = diagram.states[p];
        if (ancestor != null && extractable(ancestor)) outermost = false;
      }
      if (outermost) roots.add(s.id);
    }
  }

  final extracted = <String, _SubLayout>{};
  final removed = <String>{};
  for (final root in roots) {
    final members = <String>{root};
    void collect(String id) {
      for (final child in diagram.states[id]?.children ?? const <String>[]) {
        if (members.add(child)) collect(child);
      }
    }

    collect(root);
    removed.addAll(members..remove(root));
    members.add(root);
    final subTransitions = [
      for (var i = 0; i < diagram.transitions.length; i++)
        if (members.contains(diagram.transitions[i].from) &&
            members.contains(diagram.transitions[i].to))
          i,
    ];
    final subNotes = [
      for (var i = 0; i < diagram.notes.length; i++)
        if (members.contains(diagram.notes[i].target) &&
            diagram.notes[i].target != root)
          i,
    ];
    final sub = StateDiagram(
      states: {
        for (final e in diagram.states.entries)
          if (members.contains(e.key))
            e.key: e.key == root ? e.value.reparent(null) : e.value,
      },
      transitions: [for (final i in subTransitions) diagram.transitions[i]],
      notes: [for (final i in subNotes) diagram.notes[i]],
      classDefs: diagram.classDefs,
      direction: diagram.compositeDirections[root] ?? FlowDirection.tb,
      compositeDirections: diagram.compositeDirections,
    );
    extracted[root] = _scopeLayout(
      sub,
      external,
      measurer: measurer,
      theme: theme,
      engine: engine,
      config: config,
      elkOptions: elkOptions,
      straightenElkEdges: straightenElkEdges,
      orientFeedbackEdges: orientFeedbackEdges,
      lineHops: lineHops,
      slots: slots,
      frameId: root,
      depthOffset: depthOffset + depthOf(root),
      rankSpacingDelta: rankSpacingDelta + 25,
      transitionIndices: [for (final i in subTransitions) transitionId(i)],
      noteIndices: [for (final i in subNotes) noteId(i)],
    ).build();
  }

  final keptTransitions = [
    for (var i = 0; i < diagram.transitions.length; i++)
      if (!removed.contains(diagram.transitions[i].from) &&
          !removed.contains(diagram.transitions[i].to))
        i,
  ];
  final keptNotes = [
    for (var i = 0; i < diagram.notes.length; i++)
      if (!removed.contains(diagram.notes[i].target)) i,
  ];
  final scoped = roots.isEmpty
      ? diagram
      : StateDiagram(
          states: {
            for (final e in diagram.states.entries)
              if (!removed.contains(e.key))
                e.key: extracted.containsKey(e.key)
                    ? e.value.copyWith(children: const [], regions: const [])
                    : e.value,
          },
          transitions: [
            for (final i in keptTransitions) diagram.transitions[i],
          ],
          notes: [for (final i in keptNotes) diagram.notes[i]],
          classDefs: diagram.classDefs,
          direction: diagram.direction,
          compositeDirections: diagram.compositeDirections,
          title: diagram.title,
        );
  return _StateLayout(
    scoped,
    measurer,
    theme,
    engine,
    config,
    elkOptions,
    straightenElkEdges,
    orientFeedbackEdges,
    lineHops: lineHops,
    slots: slots,
    extracted: extracted,
    depthOffset: depthOffset,
    rankSpacingDelta: rankSpacingDelta,
    transitionIndices: [for (final i in keptTransitions) transitionId(i)],
    noteIndices: [for (final i in keptNotes) noteId(i)],
  );
}

class _Placed {
  _Placed(this.node, this.width, this.height, this.labelSize);

  final StateNode node;
  final double width;
  final double height;
  final Size labelSize;
  Point center = Point.zero;

  Rect get rect => Rect.fromCenter(center, width, height);
}

class _StateLayout {
  _StateLayout(
    this.diagram,
    this.measurer,
    this.theme,
    this.engine,
    this.config,
    this.elkOptions,
    this.straightenElkEdges,
    this.orientFeedbackEdges, {
    this.lineHops = ElkLineHops.arc,
    this.slots = const {},
    this.extracted = const {},
    this.depthOffset = 0,
    this.rankSpacingDelta = 0,
    this.transitionIndices,
    this.noteIndices,
  }) : baseStyle = themeTextStyle(theme);

  final StateDiagram diagram;
  final TextMeasurer measurer;
  final MermaidTheme theme;
  final String engine;
  final StateConfig config;
  final elk.ElkLayoutOptions elkOptions;
  final bool straightenElkEdges;
  final bool orientFeedbackEdges;
  final TextStyleSpec baseStyle;

  /// How ELK transitions hop over each other under the `neo` look.
  final ElkLineHops lineHops;

  /// Palette slot of each composite (see [_compositeSlots]); null for a
  /// styled composite. Empty without a per-item palette.
  final Map<String, int?> slots;

  /// The mermaid.js 12 `neo` look: 2 px borders, rounded states, drop
  /// shadows and palette-coloured composites.
  bool get _neo => theme.look == MermaidLook.neo;

  /// Composite corner radius: the theme `radius` (12) in neo. Plain states
  /// keep `state.radius` (5): upstream's `rect.basic{rx:5px}` rule wins over
  /// the neo attribute.
  double get _compositeRadius =>
      _neo && theme.nodeRadius > 0 ? theme.nodeRadius : config.radius;

  /// Fork and join bar thickness (upstream `forkJoin` shape draws 10 in neo).
  double get _forkThickness => _neo ? 10 : config.forkHeight;

  /// State outline width: the theme's `strokeWidth` (2) in neo.
  double get _nodeStrokeWidth => _neo ? theme.strokeWidth : 1;

  /// Note padding (upstream `note` shape: 15 in neo).
  double get _notePadding => _neo ? 15 : config.noteMargin;

  /// Composites laid out on their own (see [_scopeLayout]); each is one box
  /// here.
  final Map<String, _SubLayout> extracted;

  /// Nesting depth of this scope's root in the whole diagram, for the
  /// alternating composite body colour.
  final int depthOffset;

  /// Added rank spacing: upstream gives each extracted level `ranksep + 25`.
  final double rankSpacingDelta;

  /// Index in the whole diagram of each transition and note of this scope,
  /// so scene ids (`trans_<from>_<to>_<index>`) do not change when a
  /// composite is laid out on its own. Null means the indices are the same.
  final List<int>? transitionIndices;
  final List<int>? noteIndices;

  int _transitionId(int i) => transitionIndices?[i] ?? i;
  int _noteId(int i) => noteIndices?[i] ?? i;

  /// State, note, title and transition labels, with `<b>`/`<i>` runs.
  late final labels = RichLabels(measurer);

  double get _padding => config.padding;
  double get _nodeSpacing => config.nodeSpacing;
  double get _rankSpacing => config.rankSpacing + rankSpacingDelta;

  // An extracted composite has no children here: it is one box, not a
  // nested cluster.
  bool get hasNestedComposite => diagram.states.values.any((state) {
    if (state.kind != StateKind.composite ||
        state.parent == null ||
        _isEmptyComposite(state)) {
      return false;
    }
    return diagram.states[state.parent]?.kind == StateKind.composite;
  });

  // Dagre's compound layout flattens the ranks of nested clusters through the
  // representative leaf nodes used for cross-cluster transitions. That places
  // sibling states beside nested composites and produces indirect curves.
  // The legacy explicit 'auto' option uses ELK for these composites.
  bool get useElk =>
      engine == 'elk' || (engine == 'auto' && hasNestedComposite);

  final placed = <String, _Placed>{};
  final clusterRects = <String, Rect>{};

  bool get horizontal =>
      diagram.direction == FlowDirection.lr ||
      diagram.direction == FlowDirection.rl;

  /// A composite declared with an empty body (`state B { }`) has nothing to
  /// wrap, so it is laid out and drawn as an ordinary box instead of a
  /// cluster. Upstream does the same: `dataFetcher` marks it a group, but the
  /// renderer has no children to place inside it.
  bool _isEmptyComposite(StateNode s) =>
      s.kind == StateKind.composite && s.children.isEmpty;

  _SubLayout build() {
    for (final s in diagram.states.values) {
      if (s.kind == StateKind.composite && !_isEmptyComposite(s)) continue;
      final sub = extracted[s.id];
      placed[s.id] = sub != null
          ? _Placed(s, sub.bounds.width, sub.bounds.height, Size.zero)
          : _measure(s);
    }
    final noteBoxes = <int, _Placed>{};
    for (var i = 0; i < diagram.notes.length; i++) {
      final n = diagram.notes[i];
      final size = labels.measure(n.text, baseStyle, maxWidth: 200);
      noteBoxes[i] = _Placed(
        StateNode(id: '__note$i', label: LabelText(n.text.text)),
        (_neo ? math.max(config.minNodeWidth, size.width) : size.width) +
            2 * _notePadding,
        size.height + 2 * _notePadding,
        size,
      );
    }

    // --- dagre ----------------------------------------------------------------
    // Order matters for the vendored compound support: member nodes first,
    // cluster nodes after (mirrors flow_layout).
    // Upstream dataFetcher inserts states in document order, composites at
    // their own position; dagre breaks ordering ties by insertion order.
    final g = dagre.DagreGraph();
    for (final s in diagram.states.values) {
      final p = placed[s.id];
      g.addNode(
        p != null
            ? dagre.DagreNode(
                s.id,
                width: p.width,
                height: p.height,
                parent: s.parent,
              )
            : dagre.DagreNode(s.id, parent: s.parent),
      );
    }
    // ELK: upstream wraps each note in a root-level `noteGroup` cluster
    // (titled with the note text, drawn as nothing), so the note gets the
    // cluster padding and title band around it.
    noteBoxes.forEach((i, b) {
      g.addNode(
        dagre.DagreNode(
          b.node.id,
          width: b.width,
          height: b.height,
          parent: useElk ? _noteGroupId(i) : null,
        ),
      );
      if (useElk) g.addNode(dagre.DagreNode(_noteGroupId(i)));
    });

    String? representativeOf(String compositeId) {
      final children = diagram.states[compositeId]?.children ?? const [];
      for (final c in children) {
        if (placed.containsKey(c)) return c;
        final nested = representativeOf(c);
        if (nested != null) return nested;
      }
      return null;
    }

    (String, String?) endpoint(String id) {
      if (placed.containsKey(id)) return (id, null);
      final rep = representativeOf(id);
      return rep != null ? (rep, id) : (id, null);
    }

    final labelSizes = <int, Size>{};
    for (var i = 0; i < diagram.transitions.length; i++) {
      final t = diagram.transitions[i];
      Size? size;
      if (t.label != null && t.label!.isNotEmpty) {
        size = labels.measure(t.label!, baseStyle, maxWidth: 200);
        labelSizes[i] = size;
      }
      final from = useElk ? t.from : endpoint(t.from).$1;
      final to = useElk ? t.to : endpoint(t.to).$1;
      // ELK can route directly to a composite. Dagre uses a representative
      // leaf, then clips the route to the composite border. Self-transitions
      // are drawn after layout.
      if (from == to) continue;
      g.addEdge(
        dagre.DagreEdge(
          from,
          to,
          id: 'e$i',
          minLen: 1,
          width: size == null ? 0 : size.width + (useElk ? 4 : 0),
          height: size == null ? 0 : size.height + (useElk ? 4 : 0),
          labelPos: dagre.LabelPosition.center,
        ),
      );
    }
    // Note links run from the state to a note on its right and from a note
    // on its left to the state (upstream dataFetcher), so the layout places
    // a right note after the state and a left note before it.
    for (var i = 0; i < diagram.notes.length; i++) {
      final note = diagram.notes[i];
      if (!placed.containsKey(note.target)) continue;
      final left = note.position == StateNotePosition.leftOf;
      g.addEdge(
        dagre.DagreEdge(
          left ? '__note$i' : note.target,
          left ? note.target : '__note$i',
          id: 'n$i',
          minLen: 1,
        ),
      );
    }

    // `elk` runs the standalone ELK layered engine (orthogonal routing,
    // genuinely different placement); everything else uses dagre.
    dagre.DagreResult? result;
    ElkLayoutResult? elkResult;
    if (useElk) {
      final effectiveElkOptions = elkOptions.copyWith(
        spacingNodeNode:
            elkOptions.spacingNodeNode ?? config._nodeSpacingOverride,
        spacingNodeNodeBetweenLayers:
            elkOptions.spacingNodeNodeBetweenLayers ??
            config._rankSpacingOverride,
      );
      elkResult = layoutWithElk(
        g,
        direction: diagram.direction,
        options: effectiveElkOptions,
        clusterOptions: _elkClusterOptions(effectiveElkOptions),
        clusterLabels: {
          for (final s in diagram.states.values)
            if (s.kind == StateKind.composite && !_isEmptyComposite(s))
              s.id: (s.label.text, labels.measure(s.label, baseStyle)),
          for (final i in noteBoxes.keys)
            _noteGroupId(i): (
              diagram.notes[i].text.text,
              labels.measure(diagram.notes[i].text, baseStyle, maxWidth: 200),
            ),
        },
        edgeLabelText: {
          for (final i in labelSizes.keys)
            'e$i': diagram.transitions[i].label!.text,
        },
        straightenEdges: straightenElkEdges,
        orientFeedbackEdges: orientFeedbackEdges,
      );
      for (final p in [...placed.values, ...noteBoxes.values]) {
        final c = elkResult.center(p.node.id);
        if (c != null) p.center = c;
      }
    } else {
      result = dagre.layout(
        g,
        dagre.DagreConfig(
          rankDir: switch (diagram.direction) {
            FlowDirection.tb => dagre.RankDir.ttb,
            FlowDirection.bt => dagre.RankDir.btt,
            FlowDirection.lr => dagre.RankDir.ltr,
            FlowDirection.rl => dagre.RankDir.rtl,
          },
          nodeSep: _nodeSpacing,
          rankSep: _rankSpacing,
        ),
      );
      for (final p in [...placed.values, ...noteBoxes.values]) {
        p.center = result.graph.nodeMap[p.node.id]!.position!.center;
      }
    }

    late Rect? Function(String id) compositeBounds;

    Rect? descendantBounds(String id) {
      Rect? acc;
      for (final childId in diagram.states[id]?.children ?? const <String>[]) {
        final child = diagram.states[childId];
        final b =
            placed[childId]?.rect ??
            (child?.kind == StateKind.composite
                ? compositeBounds(childId)
                : null);
        if (b == null) continue;
        acc = acc == null ? b : acc.union(b);
      }
      return acc;
    }

    compositeBounds = (String id) {
      if (elkResult != null) return elkResult.rect(id);
      final pos = descendantBounds(id);
      if (pos == null) return null;
      final state = diagram.states[id]!;
      final titleSize = labels.measure(state.label, baseStyle);
      final members = Rect.fromLTRB(
        math.min(
              pos.left,
              pos.center.x - titleSize.width / 2 - _clusterPadding,
            ) -
            _clusterPadding,
        pos.top - _clusterPadding - titleSize.height - 6,
        math.max(
              pos.right,
              pos.center.x + titleSize.width / 2 + _clusterPadding,
            ) +
            _clusterPadding,
        pos.bottom + _clusterPadding,
      );
      // mermaid.js draws a composite at dagre's compound size, which also
      // holds the label and dummy nodes of the transitions routed through it.
      // Without it a wide transition label or a long transition leaving the
      // composite ends up outside the drawn box.
      final compound = result?.graph.nodeMap[id]?.position;
      if (compound == null || compound.width <= 0 || compound.height <= 0) {
        return members;
      }
      return members.union(compound);
    };

    // --- scene ------------------------------------------------------------------
    final clusterNodes = <SceneNode>[];
    final edgeNodes = <SceneNode>[];
    final labelNodes = <SceneNode>[];
    final stateNodes = <SceneNode>[];

    // Draw outer composites first. ELK supplies their bounds. For Dagre,
    // use descendant bounds when an edge crosses the cluster border.

    for (final s in diagram.states.values) {
      if (s.kind != StateKind.composite || _isEmptyComposite(s)) continue;
      final rect = compositeBounds(s.id);
      if (rect == null) continue;
      final titleSize = labels.measure(s.label, baseStyle);
      clusterRects[s.id] = rect;
      final titleY = rect.top + 4;
      final dividerY = titleY + titleSize.height + 4;
      final neoColors = _neo ? _neoCompositeColors(s) : null;
      if (neoColors != null) {
        // upstream `roundedWithTitle`: the outer rect shows as the tinted
        // title band, the inner (body) rect starts 2 px below the title and
        // ends 4 px above the outer bottom edge.
        final bodyTop = rect.top + titleSize.height + 2;
        final bodyBottom = math.max(bodyTop, rect.bottom - 4);
        clusterNodes.add(
          SceneGroup(
            id: s.id,
            role: SceneGroupRole.cluster,
            semanticLabel: s.label.text,
            children: [
              SceneShape(
                geometry: RectGeometry(
                  rect,
                  rx: _compositeRadius,
                  ry: _compositeRadius,
                ),
                fill: Fill(neoColors.title),
                stroke: Stroke(
                  color: neoColors.border,
                  width: theme.strokeWidth,
                ),
                shadow: neoNodeShadow(theme),
              ),
              SceneShape(
                geometry: RectGeometry(
                  Rect.fromLTRB(rect.left, bodyTop, rect.right, bodyBottom),
                ),
                fill: Fill(neoColors.body),
                stroke: Stroke(
                  color: neoColors.border,
                  width: theme.strokeWidth,
                ),
              ),
              ...labels.paint(
                s.label,
                bounds: Rect.fromLTWH(
                  rect.center.x - titleSize.width / 2,
                  rect.top + 1,
                  titleSize.width,
                  titleSize.height,
                ),
                style: baseStyle,
                color: neoColors.text,
              ),
            ],
          ),
        );
      }
      if (neoColors == null) {
        clusterNodes.add(
          SceneGroup(
            id: s.id,
            role: SceneGroupRole.cluster,
            semanticLabel: s.label.text,
            children: [
              // Outer rect uses compositeTitleBackground (= mainBkg) so the title
              // band is tinted; inner region below the divider uses the background.
              SceneShape(
                geometry: RectGeometry(rect, rx: 5, ry: 5),
                fill: Fill(theme.mainBkg),
                stroke: Stroke(color: theme.nodeBorder),
              ),
              SceneShape(
                geometry: RectGeometry(
                  Rect.fromLTRB(rect.left, dividerY, rect.right, rect.bottom),
                ),
                fill: Fill(_compositeBodyColor(s)),
              ),
              // Title band.
              ...labels.paint(
                s.label,
                bounds: Rect.fromLTWH(
                  rect.center.x - titleSize.width / 2,
                  titleY,
                  titleSize.width,
                  titleSize.height,
                ),
                style: baseStyle,
                color: theme.textColor,
              ),
              SceneShape(
                geometry: PathGeometry([
                  MoveTo(Point(rect.left, dividerY)),
                  LineTo(Point(rect.right, dividerY)),
                ]),
                stroke: Stroke(color: theme.nodeBorder),
              ),
            ],
          ),
        );
      }

      // Concurrency regions: dashed dividers in the gaps between region
      // groups. Under neo they take the composite's colour and upstream's
      // `rect.divider` stroke (2 px, dashed 10,10).
      final dividerStroke = neoColors != null
          ? Stroke(
              color: neoColors.border,
              width: theme.strokeWidth,
              dash: const [10, 10],
            )
          : Stroke(color: theme.nodeBorder, width: 1, dash: const [4, 3]);
      if (s.regions.length > 1) {
        Rect? regionBounds(List<String> ids) {
          Rect? b;
          for (final id in ids) {
            final r = placed[id]?.rect;
            if (r != null) b = b == null ? r : b.union(r);
          }
          return b;
        }

        final bands = <Rect>[];
        for (final g in s.regions) {
          final b = regionBounds(g);
          if (b != null) bands.add(b);
        }
        for (var i = 1; i < bands.length; i++) {
          final a = bands[i - 1], b = bands[i];
          // Orient the divider by how dagre actually placed the two regions:
          // a horizontal x-gap ⇒ vertical divider, else a horizontal one.
          final xGap = b.left - a.right;
          final yGap = b.top - a.bottom;
          if (xGap >= yGap) {
            final x = (a.right + b.left) / 2;
            clusterNodes.add(
              SceneShape(
                geometry: PathGeometry([
                  MoveTo(Point(x, titleY + titleSize.height + 4)),
                  LineTo(Point(x, rect.bottom)),
                ]),
                stroke: dividerStroke,
              ),
            );
          } else {
            final y = (a.bottom + b.top) / 2;
            clusterNodes.add(
              SceneShape(
                geometry: PathGeometry([
                  MoveTo(Point(rect.left, y)),
                  LineTo(Point(rect.right, y)),
                ]),
                stroke: dividerStroke,
              ),
            );
          }
        }
      }
    }

    final selfLoopCount = <String, int>{};
    // Index in [edgeNodes] → ELK route, for the neo rounded paths.
    final roundedRoutes = <int, LineJumpEdge>{};
    for (var i = 0; i < diagram.transitions.length; i++) {
      final t = diagram.transitions[i];
      final (fromId, clusterFrom) = endpoint(t.from);
      final (toId, clusterTo) = endpoint(t.to);

      if (useElk ? t.from == t.to : fromId == toId) {
        final anchor = clusterFrom != null
            ? clusterRects[clusterFrom]!
            : placed[fromId]!.rect;
        final idx = selfLoopCount[fromId] ?? 0;
        selfLoopCount[fromId] = idx + 1;
        final labelSize = labelSizes[i];
        final ext = 36.0 + idx * 16;
        final start = Point(anchor.right, anchor.center.y - anchor.height / 4);
        final end = Point(anchor.right, anchor.center.y + anchor.height / 4);
        final c1 = Point(start.x + ext, start.y - ext * 0.3);
        final c2 = Point(end.x + ext, end.y + ext * 0.3);
        final endDir = direction(c2, end);
        final tip = _neo ? end - endDir * _barbGap : end;
        final children = <SceneNode>[
          SceneShape(
            geometry: PathGeometry([
              MoveTo(start),
              CubicTo(c1, c2, tip - endDir * (_neo ? _barbOverhang : 8)),
            ]),
            stroke: _transitionStroke,
          ),
          _arrowHead(tip, endDir),
          if (labelSize != null)
            ...labels.paint(
              t.label!,
              bounds: Rect.fromLTWH(
                anchor.right + ext * 0.78 + 6,
                anchor.center.y - labelSize.height / 2,
                labelSize.width,
                labelSize.height,
              ),
              style: baseStyle,
              color: theme.textColor,
              maxWidth: 200,
              align: TextAlignH.left,
            ),
        ];
        edgeNodes.add(
          SceneGroup(
            id: 'trans_${t.from}_${t.to}_${_transitionId(i)}',
            role: SceneGroupRole.edge,
            semanticLabel: t.label?.text,
            children: children,
          ),
        );
        continue;
      }

      dagre.DagreEdge? dagreEdge;
      List<Point> points;
      if (useElk) {
        points =
            elkResult!.edgePoints('e$i') ??
            [placed[fromId]!.center, placed[toId]!.center];
      } else {
        dagreEdge = result!.graph.findEdgeById('e$i')!;
        points = List<Point>.from(dagreEdge.points);
      }
      if (points.length < 2) {
        points = [placed[fromId]!.center, placed[toId]!.center];
      }
      if (!useElk && clusterTo != null) {
        points = _dropInsideRect(
          points,
          clusterRects[clusterTo]!,
          fromEnd: true,
        );
      }
      if (!useElk && clusterFrom != null) {
        points = _dropInsideRect(
          points,
          clusterRects[clusterFrom]!,
          fromEnd: false,
        );
      }
      final sourceRect = clusterFrom != null
          ? clusterRects[clusterFrom]!
          : _transitionRect(placed[fromId]!);
      final targetRect = clusterTo != null
          ? clusterRects[clusterTo]!
          : _transitionRect(placed[toId]!);
      final source = placed[fromId]!.node;
      final target = placed[toId]!.node;
      bool isPseudoState(StateNode node) =>
          node.kind == StateKind.start || node.kind == StateKind.end;
      final corridorX = sourceRect.center.x;
      final corridorTop = math.min(sourceRect.center.y, targetRect.center.y);
      final corridorBottom = math.max(sourceRect.center.y, targetRect.center.y);
      final directCorridorClear = placed.entries
          .where((entry) => entry.key != fromId && entry.key != toId)
          .where((entry) => entry.value.node.parent == source.parent)
          .every((entry) {
            final rect = _transitionRect(entry.value);
            final crossesX = rect.left <= corridorX && corridorX <= rect.right;
            final overlapsY =
                rect.bottom > corridorTop && rect.top < corridorBottom;
            return !crossesX || !overlapsY;
          });
      final alignedSiblingRoute =
          useElk &&
          clusterFrom == null &&
          clusterTo == null &&
          source.parent == target.parent &&
          (isPseudoState(source) || isPseudoState(target)) &&
          directCorridorClear &&
          (sourceRect.center.x - targetRect.center.x).abs() < 0.001;
      if (alignedSiblingRoute) {
        // ELK can move a bend to the edge of a circular pseudo-state even when
        // two sibling states have the same centre line. Use the direct axis so
        // initial/final arrows meet both the marker and state cleanly.
        points = [sourceRect.center, targetRect.center];
      }

      if (useElk) {
        points[0] = _clipRectPerp(sourceRect, points[0], points[1]);
        points[points.length - 1] = _clipRectPerp(
          targetRect,
          points[points.length - 1],
          points[points.length - 2],
        );
      } else {
        points[0] = intersectRect(sourceRect, points[1]);
        points[points.length - 1] = intersectRect(
          targetRect,
          points[points.length - 2],
        );
      }

      // The route before marker shortening; line hops are found on it.
      final route = List<Point>.of(points);
      var endTip = points.last;
      final endDir = direction(points[points.length - 2], endTip);
      if (_neo) {
        // upstream `barbEnd-margin`: the barb tip stops 3.5 px before the
        // target and the line ends 2 px behind the tip.
        endTip = endTip - endDir * _barbGap;
        points[points.length - 1] = endTip - endDir * _barbOverhang;
      } else {
        points[points.length - 1] = endTip - endDir * 8;
      }
      if (_neo && useElk) {
        roundedRoutes[edgeNodes.length] = LineJumpEdge(
          points: route,
          drawPoints: points,
        );
      }

      edgeNodes.add(
        SceneGroup(
          id: 'trans_${t.from}_${t.to}_${_transitionId(i)}',
          role: SceneGroupRole.edge,
          semanticLabel: t.label?.text,
          children: [
            SceneShape(
              geometry: PathGeometry(
                useElk ? _linearPath(points) : curveBasis(points),
              ),
              stroke: _transitionStroke,
            ),
            _arrowHead(endTip, endDir),
          ],
        ),
      );

      final labelSize = labelSizes[i];
      if (labelSize != null) {
        final c = useElk
            ? elkResult!.labelCenter('e$i') ?? polylineMidpoint(points)
            : (dagreEdge?.labelX != null && dagreEdge?.labelY != null
                  ? Point(dagreEdge!.labelX!, dagreEdge.labelY!)
                  : polylineMidpoint(points));
        labelNodes.add(
          SceneGroup(
            id: 'translabel_${_transitionId(i)}',
            role: SceneGroupRole.edgeLabel,
            children: [
              SceneShape(
                // neo: the label background is the text box itself, with no
                // padding and square corners (upstream `.edgeLabel p`).
                geometry: _neo
                    ? RectGeometry(
                        Rect.fromCenter(c, labelSize.width, labelSize.height),
                      )
                    : RectGeometry(
                        Rect.fromCenter(
                          c,
                          labelSize.width + 4,
                          labelSize.height + 4,
                        ),
                        rx: 2,
                        ry: 2,
                      ),
                // Opaque background (the theme colour already carries its alpha) so
                // the edge line doesn't show through the label.
                fill: Fill(theme.edgeLabelBackground.withOpacity(1)),
              ),
              ...labels.paint(
                t.label!,
                bounds: Rect.fromCenter(c, labelSize.width, labelSize.height),
                style: baseStyle,
                color: theme.textColor,
                maxWidth: 200,
              ),
            ],
          ),
        );
      }
    }

    // Notes + dashed links along the route the layout gave them (upstream
    // draws the note link as an ordinary edge without markers).
    for (var i = 0; i < diagram.notes.length; i++) {
      final b = noteBoxes[i]!;
      final target = placed[diagram.notes[i].target];
      if (target != null) {
        final noteFirst = diagram.notes[i].position == StateNotePosition.leftOf;
        final fromRect = noteFirst ? b.rect : _transitionRect(target);
        final toRect = noteFirst ? _transitionRect(target) : b.rect;
        var points = useElk
            ? elkResult!.edgePoints('n$i')
            : result!.graph.findEdgeById('n$i')?.points;
        if (points == null || points.length < 2) {
          points = [fromRect.center, toRect.center];
        }
        points = List<Point>.of(points);
        final last = points.length - 1;
        if (useElk) {
          points[0] = _clipRectPerp(fromRect, points[0], points[1]);
          points[last] = _clipRectPerp(toRect, points[last], points[last - 1]);
        } else {
          points[0] = intersectRect(fromRect, points[1]);
          points[last] = intersectRect(toRect, points[last - 1]);
        }
        if (_neo && useElk) {
          roundedRoutes[edgeNodes.length] = LineJumpEdge(
            points: points,
            drawPoints: points,
          );
        }
        edgeNodes.add(
          SceneGroup(
            id: '__notelink${_noteId(i)}',
            role: SceneGroupRole.edge,
            children: [
              SceneShape(
                geometry: PathGeometry(
                  useElk ? _linearPath(points) : curveBasis(points),
                ),
                stroke: Stroke(
                  color: theme.lineColor,
                  width: _neo ? theme.strokeWidth : 1,
                  dash: const [2, 2],
                ),
              ),
            ],
          ),
        );
      }
      stateNodes.add(
        SceneGroup(
          id: '__note${_noteId(i)}',
          role: SceneGroupRole.annotation,
          children: [
            // neo: the note outline is the node border colour, not
            // `noteBorderColor` (upstream `[data-look="neo"].node path`
            // wins over the attribute).
            SceneShape(
              geometry: RectGeometry(b.rect),
              fill: Fill(theme.noteBkgColor),
              stroke: _neo
                  ? Stroke(color: theme.nodeBorder, width: theme.strokeWidth)
                  : Stroke(color: theme.noteBorderColor),
              shadow: neoNodeShadow(theme),
            ),
            ...labels.paint(
              diagram.notes[i].text,
              bounds: b.rect.inflate(-(_neo ? _notePadding : _padding)),
              style: baseStyle,
              color: theme.noteTextColor,
              maxWidth: 200,
            ),
          ],
        ),
      );
    }

    // neo: ELK routes get rounded bends and hops where they cross.
    if (roundedRoutes.isNotEmpty) {
      final at = roundedRoutes.keys.toList();
      final paths = roundedEdgePathsWithJumps([
        for (final k in at) roundedRoutes[k]!,
      ], hops: lineHops);
      for (var j = 0; j < at.length; j++) {
        final group = edgeNodes[at[j]] as SceneGroup;
        final line = group.children.first as SceneShape;
        edgeNodes[at[j]] = SceneGroup(
          id: group.id,
          role: group.role,
          semanticLabel: group.semanticLabel,
          children: [
            SceneShape(geometry: PathGeometry(paths[j]), stroke: line.stroke),
            ...group.children.skip(1),
          ],
        );
      }
    }

    for (final p in placed.values) {
      stateNodes.add(_buildState(p));
    }

    final nodes = <SceneNode>[
      ...clusterNodes,
      ...edgeNodes,
      ...labelNodes,
      ...stateNodes,
    ];
    return (
      nodes: nodes,
      bounds: sceneBounds(nodes) ?? const Rect.fromLTWH(0, 0, 100, 100),
    );
  }

  RenderScene run() {
    final built = build();
    var nodes = built.nodes;
    var bounds = built.bounds;

    final title = diagram.title;
    if (title != null && title.isNotEmpty) {
      final style = baseStyle.copyWith(fontWeight: 700, fontSize: 18);
      final size = measurer.measure(title, style);
      final node = SceneText(
        text: title,
        bounds: Rect.fromLTWH(
          bounds.center.x - size.width / 2,
          bounds.top - size.height - config.titleTopMargin,
          size.width,
          size.height,
        ),
        style: style,
        color: theme.titleColor,
      );
      nodes = [...nodes, node];
      bounds = bounds.union(node.bounds);
    }

    const diagramPadding = 8.0;
    final dx = diagramPadding - bounds.left;
    final dy = diagramPadding - bounds.top;
    return RenderScene(
      size: Size(
        bounds.width + 2 * diagramPadding,
        bounds.height + 2 * diagramPadding,
      ),
      background: theme.background,
      nodes: [for (final n in nodes) translateSceneNode(n, dx, dy)],
    );
  }

  /// Gap between the neo barb tip and the target border, and how far the
  /// line runs behind the tip (upstream `barbEnd-margin`, refX 17 on a barb
  /// that reaches x 19, with the path shortened 5.5 px).
  static const double _barbGap = 3.5;
  static const double _barbOverhang = 2;

  Stroke get _transitionStroke =>
      Stroke(color: theme.lineColor, width: _neo ? theme.strokeWidth : 1);

  /// The transition arrow head with its tip at [tip], pointing along [dir].
  /// Neo draws upstream's barb (`M 19,7 L11,14 L13,7 L11,0 Z`: 8 long,
  /// 14 wide, notched 6 behind the tip); classic a 10 × 10 triangle.
  SceneShape _arrowHead(Point tip, Point dir) {
    final normal = Point(-dir.y, dir.x);
    return SceneShape(
      geometry: PolygonGeometry(
        _neo
            ? [
                tip,
                tip - dir * 8 + normal * 7,
                tip - dir * 6,
                tip - dir * 8 - normal * 7,
              ]
            : [tip, tip - dir * 10 + normal * 5, tip - dir * 10 - normal * 5],
      ),
      fill: Fill(theme.arrowheadColor),
    );
  }

  /// Outline, title band, body and title colours of composite [s] under the
  /// neo look (upstream `state/styles.js`): its palette slot when it has
  /// one, else the uncoloured composite (white band, dark outline). A
  /// `classDef`/`style` on the composite paints the body and outline.
  ({Color border, Color title, Color body, Color text}) _neoCompositeColors(
    StateNode s,
  ) {
    final slot = slots[s.id];
    var border =
        (slot == null ? null : paletteBorder(theme, slot)) ??
        theme.compositeBorder ??
        theme.nodeBorder;
    final title =
        (slot == null ? null : paletteBackground(theme, slot)) ??
        theme.compositeBackground ??
        theme.mainBkg;
    var body = _depth(s).isEven
        ? theme.compositeBackground ?? theme.background
        : theme.compositeTitleBackground ?? _compositeBodyColor(s);
    var text = theme.textColor;
    for (final styles in [
      for (final c in s.cssClasses) diagram.classDefs[c],
      s.styles,
    ]) {
      if (styles == null) continue;
      body = Color.tryParse(styles['fill'] ?? '') ?? body;
      border = Color.tryParse(styles['stroke'] ?? '') ?? border;
      text = Color.tryParse(styles['color'] ?? '') ?? text;
    }
    return (border: border, title: title, body: body, text: text);
  }

  /// Nesting depth of [state] in the whole diagram.
  int _depth(StateNode state) {
    var depth = depthOffset;
    var parentId = state.parent;
    while (parentId != null) {
      depth++;
      parentId = diagram.states[parentId]?.parent;
    }
    return depth;
  }

  Color _compositeBodyColor(StateNode state) {
    final depth = _depth(state);
    if (depth.isEven) return theme.background;

    // Mermaid alternates nested composite bodies with altBackground. The core
    // theme does not expose that token yet, so derive its default 6% contrast
    // from the active background instead of hard-coding a light-only colour.
    final background = theme.background.alpha == 0
        ? theme.mainBkg
        : theme.background;
    final darkBackground =
        background.red + background.green + background.blue < 384;
    final target = darkBackground ? 255 : 0;
    const amount = 0.06;
    int channel(int value) =>
        (value + (target - value) * amount).round().clamp(0, 255);
    return Color.fromARGB(
      background.alpha,
      channel(background.red),
      channel(background.green),
      channel(background.blue),
    );
  }

  Map<String, elk.ElkLayoutOptions> _elkClusterOptions(
    elk.ElkLayoutOptions root,
  ) {
    // Match configureCrossHierarchyEdges in Mermaid's ELK adapter. The
    // endpoints and their ancestors through the lowest common ancestor must
    // take part in the same layout for an edge to cross a composite border.
    List<String> ancestors(String id) => [
      for (String? p = id; p != null; p = diagram.states[p]?.parent) p,
    ];
    final included = <String>{};
    // A note link crosses into the note's group from the target's scope.
    for (var i = 0; i < diagram.notes.length; i++) {
      included.add(_noteGroupId(i));
      if (diagram.states[diagram.notes[i].target]?.parent != null) {
        included.addAll(ancestors(diagram.notes[i].target));
      }
    }
    for (final t in diagram.transitions) {
      if (diagram.states[t.from]?.parent == diagram.states[t.to]?.parent) {
        continue;
      }
      final from = ancestors(t.from);
      final to = ancestors(t.to);
      final common = from.where(to.contains).firstOrNull;
      for (final path in [from, to]) {
        for (final id in path) {
          included.add(id);
          if (id == common) break;
        }
      }
    }
    return {
      for (var i = 0; i < diagram.notes.length; i++)
        _noteGroupId(i): mermaidElkClusterOptions(
          root,
          direction: FlowDirection.tb,
          hierarchy: elk.ElkHierarchyHandling.includeChildren,
        ),
      for (final s in diagram.states.values)
        if (s.kind == StateKind.composite && !_isEmptyComposite(s))
          s.id: mermaidElkClusterOptions(
            root,
            direction: diagram.compositeDirections[s.id] ?? FlowDirection.tb,
            hierarchy: included.contains(s.id)
                ? elk.ElkHierarchyHandling.includeChildren
                : elk.ElkHierarchyHandling.separateChildren,
          ),
    };
  }

  /// The invisible ELK cluster around note [i] (upstream `noteGroup`).
  static String _noteGroupId(int i) => '__notegroup$i';

  Rect _transitionRect(_Placed state) {
    // End markers reserve an 18 px layout box but draw a 14 px outer circle.
    // Connect the transition to the visible circle instead of the invisible
    // layout padding.
    if (state.node.kind == StateKind.end) {
      return Rect.fromCenter(state.center, 14, 14);
    }
    return state.rect;
  }

  _Placed _measure(StateNode s) {
    switch (s.kind) {
      case StateKind.start:
        return _Placed(s, 14, 14, Size.zero);
      case StateKind.end:
        return _Placed(s, 18, 18, Size.zero);
      case StateKind.choice:
        return _Placed(s, 28, 28, Size.zero);
      case StateKind.fork || StateKind.join:
        return horizontal
            ? _Placed(s, _forkThickness, config.forkWidth, Size.zero)
            : _Placed(s, config.forkWidth, _forkThickness, Size.zero);
      case StateKind.history || StateKind.historyDeep:
        return _Placed(s, 26, 26, Size.zero);
      case StateKind.normal || StateKind.composite:
        final size = labels.measure(
          s.label,
          baseStyle,
          maxWidth: useElk ? config.wrappingWidth : 200,
        );
        return _Placed(
          s,
          (useElk ? math.max(config.minNodeWidth, size.width) : size.width) +
              2 * _padding,
          size.height + 2 * _padding,
          size,
        );
    }
  }

  SceneGroup _buildState(_Placed p) {
    final s = p.node;
    final sub = extracted[s.id];
    if (sub != null) {
      final dx = p.center.x - sub.bounds.center.x;
      final dy = p.center.y - sub.bounds.center.y;
      return SceneGroup(
        id: '${s.id}__extracted',
        children: [for (final n in sub.nodes) translateSceneNode(n, dx, dy)],
      );
    }
    var fill = theme.mainBkg;
    var stroke = theme.nodeBorder;
    var textColor = theme.textColor;
    void apply(Map<String, String>? styles) {
      if (styles == null) return;
      fill = Color.tryParse(styles['fill'] ?? '') ?? fill;
      stroke = Color.tryParse(styles['stroke'] ?? '') ?? stroke;
      // neo: a classDef/style `color` paints the label (upstream compiles
      // it to the label's CSS `color`).
      if (_neo) textColor = Color.tryParse(styles['color'] ?? '') ?? textColor;
    }

    apply(diagram.classDefs['default']);
    for (final c in s.cssClasses) {
      apply(diagram.classDefs[c]);
    }
    apply(s.styles);

    final children = <SceneNode>[];
    switch (s.kind) {
      case StateKind.start:
        children.add(
          SceneShape(
            geometry: CircleGeometry(p.center, 7),
            fill: Fill(theme.lineColor),
            stroke: _neo ? Stroke(color: theme.nodeBorder) : null,
            shadow: neoSmallShadow(theme),
          ),
        );
      case StateKind.end:
        children.addAll([
          SceneShape(
            geometry: CircleGeometry(p.center, 7),
            fill: Fill(theme.background),
            stroke: Stroke(
              color: _neo ? theme.nodeBorder : theme.lineColor,
              width: 2,
            ),
            shadow: neoSmallShadow(theme),
          ),
          SceneShape(
            geometry: CircleGeometry(p.center, 2.5),
            fill: Fill(theme.nodeBorder),
          ),
        ]);
      case StateKind.choice:
        children.add(
          SceneShape(
            geometry: PolygonGeometry([
              p.center + const Point(0, -14),
              p.center + const Point(14, 0),
              p.center + const Point(0, 14),
              p.center + const Point(-14, 0),
            ]),
            fill: Fill(fill),
            stroke: Stroke(color: stroke, width: _nodeStrokeWidth),
          ),
        );
      case StateKind.fork || StateKind.join:
        children.add(
          SceneShape(
            geometry: RectGeometry(p.rect),
            fill: Fill(theme.lineColor),
            stroke: _neo
                ? Stroke(color: theme.nodeBorder, width: theme.strokeWidth)
                : Stroke(color: theme.lineColor),
          ),
        );
      case StateKind.history || StateKind.historyDeep:
        // A circle with "H" (shallow) or "H*" (deep), like upstream.
        children.add(
          SceneShape(
            geometry: CircleGeometry(p.center, 13),
            fill: Fill(fill),
            stroke: Stroke(color: stroke, width: _nodeStrokeWidth),
            shadow: neoNodeShadow(theme),
          ),
        );
        children.add(
          SceneText(
            text: s.kind == StateKind.historyDeep ? 'H*' : 'H',
            bounds: Rect.fromCenter(p.center, 26, 18),
            style: baseStyle,
            color: textColor,
          ),
        );
      case StateKind.normal || StateKind.composite:
        children.addAll([
          SceneShape(
            geometry: RectGeometry(
              p.rect,
              rx: config.radius,
              ry: config.radius,
            ),
            fill: Fill(fill),
            stroke: Stroke(color: stroke, width: _nodeStrokeWidth),
            shadow: neoNodeShadow(theme),
          ),
          ...labels.paint(
            s.label,
            bounds: Rect.fromCenter(
              p.center,
              p.labelSize.width,
              p.labelSize.height,
            ),
            style: baseStyle,
            color: textColor,
            maxWidth: useElk ? config.wrappingWidth : 200,
          ),
        ]);
    }
    return SceneGroup(
      id: s.id,
      semanticLabel: s.label.isEmpty ? null : s.label.text,
      children: children,
    );
  }
}

// --- helpers (private ports, same shapes as class_layout) --------------------

/// Straight polyline through [pts] — used for elk's orthogonal edge routes
/// (the points are already axis-aligned, so no smoothing is applied).
List<PathCommand> _linearPath(List<Point> pts) {
  if (pts.isEmpty) return const [];
  return [
    MoveTo(pts.first),
    for (var i = 1; i < pts.length; i++) LineTo(pts[i]),
  ];
}

/// Clips an orthogonal edge end to [rect]'s border while keeping the last
/// segment axis-aligned: probes along the segment's own axis (same x for a
/// vertical approach, same y for a horizontal one) instead of from the centre,
/// so a near-vertical stub doesn't tilt. [end] is ELK's boundary point, [next]
/// the adjacent bend.
Point _clipRectPerp(Rect rect, Point end, Point next) {
  final vertical = (next.x - end.x).abs() <= (next.y - end.y).abs();
  if (vertical) {
    final x = next.x.clamp(rect.left, rect.right).toDouble();
    return Point(x, next.y < rect.center.y ? rect.top : rect.bottom);
  }
  final y = next.y.clamp(rect.top, rect.bottom).toDouble();
  return Point(next.x < rect.center.x ? rect.left : rect.right, y);
}

List<Point> _dropInsideRect(
  List<Point> pts,
  Rect rect, {
  required bool fromEnd,
}) {
  final list = List<Point>.from(pts);
  if (fromEnd) {
    while (list.length > 2 && rect.contains(list[list.length - 2])) {
      list.removeLast();
    }
  } else {
    while (list.length > 2 && rect.contains(list[1])) {
      list.removeAt(0);
    }
  }
  return list;
}
