/// Hand-written parser for mermaid state diagrams (v1 and v2 headers).
///
/// Grammar reference: upstream `state/parser/stateDiagram.jison` and
/// `stateDb.ts`; validated against cases ported from stateDiagram.spec.js.
library;

import '../../detect.dart';
import '../../parse_error.dart';
import '../../text/html_tags.dart';
import '../flowchart/flow_model.dart' show FlowDirection;
import 'state_model.dart';

// Hoisted so each pattern compiles once instead of on every call.
final _stateHeader = RegExp(r'^stateDiagram(-v2)?\b');
final _directionLine = RegExp(r'^direction\s+(TB|TD|BT|LR|RL)\s*$');
final _pseudoState = RegExp(
  r'^state\s+(\S+)\s*(<<(choice|fork|join)>>|\[\[(fork|join)\]\])\s*$',
);
final _stateAlias = RegExp(r'^state\s+"([^"]*)"\s+as\s+(\S+?)\s*(\{)?\s*$');
final _stateDecl = RegExp(r'^state\s+([^\s{]+)\s*(\{)?\s*$');
final _noteLine = RegExp(
  r'^[Nn]ote\s+(left|right)\s+of\s+([^\s:]+)\s*(?::\s*(.*))?$',
);
final _classDefLine = RegExp(r'^classDef\s+(\S+)\s+(.+)$');
final _classAssignLine = RegExp(r'^class\s+([\w,\s]+?)\s+(\S+)\s*$');
final _styleLine = RegExp(r'^style\s+([\w,]+)\s+(.+)$');
final _ignoredLine = RegExp(
  r'^(hide empty description|scale\s|click\s|acc(Title|Descr))',
);
final _transitionLine = RegExp(
  r'^(\[\*\]|[^\s-]\S*?)\s*-->\s*(\[\*\]|[^\s:]+)\s*(?::\s*(.*))?$',
);
final _stateDescLine = RegExp(r'^([^\s:]+)\s*:\s*(.+)$');
final _bareStateId = RegExp(r'^[\w.-]+$');

StateDiagram parseStateDiagram(String source) {
  final title = frontmatterTitle(source);
  return _StateParser(stripMetadata(source), title).parse();
}

class _StateParser {
  _StateParser(this.text, this.frontTitle);

  final String text;
  final String? frontTitle;

  final states = <String, StateNode>{};
  final transitions = <StateTransition>[];
  final notes = <StateNote>[];
  final classDefs = <String, Map<String, String>>{};
  var direction = FlowDirection.tb;
  final compositeDirections = <String, FlowDirection>{};
  final compositeOrder = <String>[];
  String? title;

  /// Stack of open composite state ids ('' = root scope).
  final _scope = <String>[''];

  /// Ids used by a state statement so far (transitions, declarations,
  /// descriptions, notes); `class` and `style` lines do not count.
  final _mentioned = <String>{};

  /// Multiline `note left of X ... end note` accumulation.
  (StateNotePosition, String, StringBuffer)? _openNote;

  StateDiagram parse() {
    title = frontTitle;
    final lines = [
      for (final raw in text.split('\n'))
        () {
          final line = raw.trim();
          final comment = line.indexOf('%%');
          return comment >= 0 ? line.substring(0, comment).trim() : line;
        }(),
    ];
    _lines = lines;
    var seenHeader = false;
    for (var i = 0; i < lines.length; i++) {
      _lineIndex = i;
      final line = lines[i];
      if (line.isEmpty) continue;
      if (!seenHeader) {
        if (!_stateHeader.hasMatch(line)) {
          throw MermaidParseException(
            'expected "stateDiagram" header',
            line: i + 1,
          );
        }
        seenHeader = true;
        continue;
      }
      _parseStatement(line, i + 1);
    }
    if (!seenHeader) {
      throw const MermaidParseException('empty state diagram source');
    }
    if (_scope.length > 1) {
      throw MermaidParseException('unclosed composite state "${_scope.last}"');
    }
    return StateDiagram(
      states: states,
      transitions: transitions,
      notes: notes,
      classDefs: classDefs,
      direction: direction,
      compositeDirections: compositeDirections,
      compositeOrder: compositeOrder,
      title: title,
    );
  }

  void _parseStatement(String line, int n) {
    if (_openNote != null) {
      if (line == 'end note') {
        final (pos, target, buf) = _openNote!;
        notes.add(
          StateNote(
            target: target,
            text: _normalize(buf.toString()),
            position: pos,
          ),
        );
        _openNote = null;
      } else {
        _openNote!.$3.writeln(line);
      }
      return;
    }

    Match? m;

    if (line == '}') {
      if (_scope.length <= 1) {
        throw MermaidParseException(
          '"}" without open composite state',
          line: n,
        );
      }
      if (states[_scope.last]!.isRegion) _closeRegion();
      _scope.removeLast();
      return;
    }

    // Concurrency separator: the composite's next region starts.
    if (line == '--' && _scope.length > 1 && states[_scope.last]!.isRegion) {
      final composite = states[_scope.last]!.parent!;
      _closeRegion();
      _openRegion(composite);
      return;
    }

    m = _directionLine.firstMatch(line);
    if (m != null) {
      final value = switch (m.group(1)!) {
        'BT' => FlowDirection.bt,
        'LR' => FlowDirection.lr,
        'RL' => FlowDirection.rl,
        _ => FlowDirection.tb,
      };
      // Inside a composite, `direction` applies to that composite only
      // (upstream dataFetcher getDir reads the composite's own doc).
      if (_scope.last.isEmpty) {
        direction = value;
      } else {
        compositeDirections[_scope.last] = value;
      }
      return;
    }

    // state <id> <<choice>> / <<fork>> / <<join>>
    m = _pseudoState.firstMatch(line);
    if (m != null) {
      final kind = switch (m.group(3) ?? m.group(4)!) {
        'choice' => StateKind.choice,
        'fork' => StateKind.fork,
        _ => StateKind.join,
      };
      // Upstream dataFetcher picks a state's shape at its first mention in
      // document order, so a `<<choice>>`/`<<fork>>`/`<<join>>` declared
      // after the state is used keeps the plain state shape (mermaid.js
      // 11.17.2 and 12.4.1 agree).
      final firstMention = !_mentioned.contains(m.group(1)!);
      final node = _declare(m.group(1)!);
      if (firstMention) states[node.id] = node.copyWith(kind: kind);
      return;
    }

    // state "description" as id [{]
    m = _stateAlias.firstMatch(line);
    if (m != null) {
      final node = _declare(m.group(2)!);
      states[node.id] = node.copyWith(label: _normalize(m.group(1)!));
      if (m.group(3) != null) _openComposite(node.id);
      return;
    }

    // state id [{]
    m = _stateDecl.firstMatch(line);
    if (m != null) {
      final node = _declare(m.group(1)!);
      if (m.group(2) != null) _openComposite(node.id);
      return;
    }

    // note left of X : text  |  note right of X (multiline until `end note`)
    m = _noteLine.firstMatch(line);
    if (m != null) {
      final pos = m.group(1) == 'left'
          ? StateNotePosition.leftOf
          : StateNotePosition.rightOf;
      _reference(m.group(2)!);
      if (m.group(3) != null) {
        notes.add(
          StateNote(
            target: m.group(2)!,
            text: _normalize(m.group(3)!),
            position: pos,
          ),
        );
      } else {
        _openNote = (pos, m.group(2)!, StringBuffer());
      }
      return;
    }

    m = _classDefLine.firstMatch(line);
    if (m != null) {
      final styles = _parseStyles(m.group(2)!);
      for (final name in m.group(1)!.split(',')) {
        classDefs[name.trim()] = styles;
      }
      return;
    }

    m = _classAssignLine.firstMatch(line);
    if (m != null) {
      for (final id in m.group(1)!.split(',')) {
        final node = _ensure(id.trim());
        states[node.id] = node.copyWith(
          cssClasses: [...node.cssClasses, m.group(2)!],
        );
      }
      return;
    }

    m = _styleLine.firstMatch(line);
    if (m != null) {
      for (final id in m.group(1)!.split(',')) {
        final node = _ensure(id.trim());
        states[node.id] = node.copyWith(
          styles: {...node.styles, ..._parseStyles(m.group(2)!)},
        );
      }
      return;
    }

    if (_ignoredLine.hasMatch(line)) {
      return;
    }

    // Transition: A --> B : label
    m = _transitionLine.firstMatch(line);
    if (m != null) {
      final from = _resolvePseudo(m.group(1)!, isSource: true);
      final to = _resolvePseudo(m.group(2)!, isSource: false);
      transitions.add(
        StateTransition(
          from: from,
          to: to,
          label: m.group(3) == null ? null : _normalize(m.group(3)!),
        ),
      );
      return;
    }

    // `id : description` (appends on repeat, like upstream).
    m = _stateDescLine.firstMatch(line);
    if (m != null) {
      final node = _declare(m.group(1)!);
      final desc = _normalize(m.group(2)!);
      states[node.id] = node.copyWith(
        label: node.label.text == node.id ? desc : node.label.withLines(desc),
      );
      return;
    }

    // Bare state mention (word-ish ids only, per upstream ID token).
    if (_bareStateId.hasMatch(line)) {
      _declare(line);
      return;
    }

    throw MermaidParseException('unrecognized statement "$line"', line: n);
  }

  void _openComposite(String id) {
    states[id] = states[id]!.copyWith(kind: StateKind.composite);
    if (!compositeOrder.contains(id)) compositeOrder.add(id);
    _scope.add(id);
    if (_bodyHasSeparator()) _openRegion(id);
  }

  /// Cleaned source lines and the index of the line being parsed, for the
  /// look-ahead of [_bodyHasSeparator].
  List<String> _lines = const [];
  var _lineIndex = 0;

  /// Regions opened so far per composite, for their ids.
  final _regionCount = <String, int>{};

  /// Whether the composite body that opens on the current line has a `--`
  /// separator of its own (not one of a nested composite or inside a note).
  bool _bodyHasSeparator() {
    var depth = 0;
    var inNote = false;
    for (var i = _lineIndex + 1; i < _lines.length; i++) {
      final line = _lines[i];
      if (inNote) {
        if (line == 'end note') inNote = false;
        continue;
      }
      final note = _noteLine.firstMatch(line);
      if (note != null) {
        inNote = note.group(3) == null;
        continue;
      }
      if (line == '}') {
        if (depth == 0) return false;
        depth--;
      } else if (line.endsWith('{')) {
        depth++;
      } else if (line == '--' && depth == 0) {
        return true;
      }
    }
    return false;
  }

  /// Concurrency regions, as upstream `docTranslator` builds them: when a
  /// composite body has `--`, each part becomes a child state of type
  /// `divider` with its own document, so `[*]`, `direction` and states
  /// written in a part belong to that region. A region is a composite with
  /// [StateNode.isRegion] set and no label.
  void _openRegion(String composite) {
    final index = _regionCount[composite] ?? 0;
    _regionCount[composite] = index + 1;
    final id = '__region_${composite}_$index';
    states[id] = StateNode(
      id: id,
      label: LabelText.empty,
      kind: StateKind.composite,
      parent: composite,
      isRegion: true,
    );
    _attachToScope(id);
    _scope.add(id);
  }

  /// Closes the current region; a region without states is dropped (an empty
  /// last part makes no region upstream).
  void _closeRegion() {
    final id = _scope.removeLast();
    if (states[id]!.children.isNotEmpty) return;
    states.remove(id);
    final parent = states[_scope.last]!;
    states[parent.id] = parent.copyWith(
      children: parent.children.where((child) => child != id).toList(),
    );
  }

  /// `[*]` is a per-scope start (as source) or end (as target) pseudo-state;
  /// `[H]` / `[H*]` are per-scope shallow / deep history pseudo-states.
  String _resolvePseudo(String raw, {required bool isSource}) {
    if (raw == '[H]' || raw == '[H*]') {
      final scope = _scope.last;
      final deep = raw == '[H*]';
      final id = '__history_${deep ? 'deep_' : ''}$scope';
      if (!states.containsKey(id)) {
        states[id] = StateNode(
          id: id,
          label: LabelText.empty,
          kind: deep ? StateKind.historyDeep : StateKind.history,
          parent: scope.isEmpty ? null : scope,
        );
        _attachToScope(id);
      }
      return id;
    }
    if (raw != '[*]') return _reference(raw).id;
    final scope = _scope.last;
    final id = isSource ? '__start_$scope' : '__end_$scope';
    if (!states.containsKey(id)) {
      states[id] = StateNode(
        id: id,
        label: LabelText.empty,
        kind: isSource ? StateKind.start : StateKind.end,
        parent: scope.isEmpty ? null : scope,
      );
      _attachToScope(id);
    }
    return id;
  }

  StateNode _ensure(String id) {
    final existing = states[id];
    if (existing != null) return existing;
    final node = StateNode(
      id: id,
      label: _normalize(id),
      parent: _scope.last.isEmpty ? null : _scope.last,
    );
    states[id] = node;
    _attachToScope(id);
    return node;
  }

  /// A state mentioned inside a composite moves into it, whether it was
  /// created by an earlier reference or declared earlier (`id: text` at the
  /// root, or inside another composite). This matches mermaid.js 11.17.2,
  /// whose dataFetcher merges every occurrence with `Object.assign` in
  /// document order: the last composite that mentions a state owns it, and a
  /// root-level mention never clears the parent.
  StateNode _reference(String id) {
    _mentioned.add(id);
    if (_scope.last.isNotEmpty && states.containsKey(id)) {
      _reparentToCurrentScope(id);
    }
    return _ensure(id);
  }

  StateNode _declare(String id) => _reference(id);

  void _reparentToCurrentScope(String id) {
    final node = states[id]!;
    final newParent = _scope.last.isEmpty ? null : _scope.last;
    if (node.parent == newParent) return;
    for (
      var ancestor = newParent;
      ancestor != null;
      ancestor = states[ancestor]?.parent
    ) {
      if (ancestor == id) return;
    }

    final oldParent = node.parent;
    if (oldParent != null) {
      final parent = states[oldParent];
      if (parent != null) {
        states[oldParent] = parent.copyWith(
          children: parent.children.where((child) => child != id).toList(),
        );
      }
    }

    states[id] = node.reparent(newParent);
    _attachToScope(id);
  }

  void _attachToScope(String id) {
    final scope = _scope.last;
    if (scope.isEmpty) return;
    final parent = states[scope]!;
    if (!parent.children.contains(id)) {
      states[scope] = parent.copyWith(children: [...parent.children, id]);
    }
  }

  /// `<br>` becomes a line break and the other tags are reduced to the
  /// `<b>`/`<i>` emphasis runs that mermaid.js shows in its HTML labels.
  LabelText _normalize(String s) => parseHtmlLabel(s, trim: true);

  Map<String, String> _parseStyles(String text) {
    final out = <String, String>{};
    var depth = 0;
    final parts = <String>[];
    final buf = StringBuffer();
    for (var i = 0; i < text.length; i++) {
      final c = text[i];
      if (c == '(') depth++;
      if (c == ')') depth--;
      if (c == ',' && depth == 0) {
        parts.add(buf.toString());
        buf.clear();
      } else {
        buf.write(c);
      }
    }
    parts.add(buf.toString());
    for (final part in parts) {
      final i = part.indexOf(':');
      if (i <= 0) continue;
      out[part.substring(0, i).trim()] = part.substring(i + 1).trim();
    }
    return out;
  }
}
