/// Immutable model for a parsed state diagram (stateDiagram-v2), mirroring
/// upstream stateDb.
library;

import '../../text/label_text.dart';
import '../flowchart/flow_model.dart' show FlowDirection;

class StateDiagram {
  const StateDiagram({
    required this.states,
    required this.transitions,
    this.notes = const [],
    this.classDefs = const {},
    this.direction = FlowDirection.tb,
    this.compositeDirections = const {},
    this.compositeOrder = const [],
    this.title,
  });

  /// First-mention order, keyed by id. Includes synthesized `[*]` start/end
  /// pseudo-states (ids `__start_<scope>` / `__end_<scope>`).
  final Map<String, StateNode> states;
  final List<StateTransition> transitions;
  final List<StateNote> notes;
  final Map<String, Map<String, String>> classDefs;
  final FlowDirection direction;

  /// `direction` written inside a composite body, keyed by composite id. A
  /// composite without one lays out top to bottom (upstream
  /// DEFAULT_NESTED_DOC_DIR).
  final Map<String, FlowDirection> compositeDirections;

  /// Composite ids in the order their `state X {` blocks open in the source,
  /// which is a pre-order walk of the containment tree (upstream
  /// `dataFetcher` hands out palette slots in this order).
  final List<String> compositeOrder;
  final String? title;
}

enum StateKind {
  normal,
  start,
  end,
  choice,
  fork,
  join,
  composite,

  /// Port-only extension: upstream stateDb has no history pseudo-state type
  /// (`[H]`/`[H*]` is not parsed/rendered by mermaid.js). Rendered here as a
  /// circle with "H"/"H*" text; will never byte-match upstream output.
  history,
  historyDeep,
}

class StateNode {
  const StateNode({
    required this.id,
    required this.label,
    this.kind = StateKind.normal,
    this.children = const [],
    this.parent,
    this.cssClasses = const [],
    this.styles = const {},
    this.regions = const [],
  });

  final String id;

  /// Display label; `state "Long description" as s1` and `s1 : description`
  /// set it. `<br/>` is a line break.
  final LabelText label;
  final StateKind kind;

  /// Direct child state ids when [kind] is [StateKind.composite].
  final List<String> children;

  /// Enclosing composite state id, if nested.
  final String? parent;
  final List<String> cssClasses;
  final Map<String, String> styles;

  /// Concurrency regions (groups of child ids split by `--`). Empty unless the
  /// composite contains a `--` separator.
  final List<List<String>> regions;

  StateNode copyWith({
    LabelText? label,
    StateKind? kind,
    List<String>? children,
    String? parent,
    List<String>? cssClasses,
    Map<String, String>? styles,
    List<List<String>>? regions,
  }) =>
      StateNode(
        id: id,
        label: label ?? this.label,
        kind: kind ?? this.kind,
        children: children ?? this.children,
        parent: parent ?? this.parent,
        cssClasses: cssClasses ?? this.cssClasses,
        styles: styles ?? this.styles,
        regions: regions ?? this.regions,
      );

  /// Returns this state with a new composite owner, including the root scope.
  StateNode reparent(String? parent) => StateNode(
        id: id,
        label: label,
        kind: kind,
        children: children,
        parent: parent,
        cssClasses: cssClasses,
        styles: styles,
        regions: regions,
      );
}

class StateTransition {
  const StateTransition({required this.from, required this.to, this.label});

  final String from;
  final String to;
  final LabelText? label;
}

enum StateNotePosition { leftOf, rightOf }

class StateNote {
  const StateNote({
    required this.target,
    required this.text,
    this.position = StateNotePosition.rightOf,
  });

  final String target;
  final LabelText text;
  final StateNotePosition position;
}
