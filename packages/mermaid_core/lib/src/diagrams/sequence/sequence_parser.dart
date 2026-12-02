/// Hand-written parser for mermaid sequence diagrams.
///
/// Grammar reference: upstream `sequence/parser/sequenceDiagram.jison` and
/// semantics in `sequenceDb.ts`. Validated against cases ported from
/// `sequenceDiagram.spec.js`.
library;

import '../../detect.dart';
import '../../parse_error.dart';
import '../../text/html_tags.dart';
import 'sequence_model.dart';

SequenceDiagram parseSequence(String source) {
  final title = frontmatterTitle(source);
  return _SequenceParser(stripMetadata(source), title).parse();
}

/// Longest-first so e.g. `-->>` wins over `-->`.
const _arrowTokens = <(String, SeqArrow)>[
  ('<<-->>', SeqArrow.bidirectionalDotted),
  ('<<->>', SeqArrow.bidirectionalSolid),
  ('-->>', SeqArrow.dottedArrow),
  ('->>', SeqArrow.solidArrow),
  ('--x', SeqArrow.dottedCross),
  ('--)', SeqArrow.dottedPoint),
  ('-->', SeqArrow.dottedOpen),
  ('-x', SeqArrow.solidCross),
  ('-)', SeqArrow.solidPoint),
  ('->', SeqArrow.solidOpen),
];

const _blockKeywords = [
  'loop',
  'opt',
  'alt',
  'par',
  'critical',
  'break',
  'rect',
];
const _dividerKeywords = ['else', 'and', 'option'];
const _metadataKeywords = ['link', 'properties', 'details'];

/// Whether [s] has a character that ends a participant name: one of
/// `+ - > : < , ;` (upstream ACTOR token).
bool _hasActorTerminator(String s) {
  for (var i = 0; i < s.length; i++) {
    switch (s.codeUnitAt(i)) {
      case 0x2b || 0x2d || 0x3e || 0x3a || 0x3c || 0x2c || 0x3b:
        return true;
    }
  }
  return false;
}

bool _startsWithAny(String line, List<String> prefixes) {
  for (final p in prefixes) {
    if (line.startsWith(p)) return true;
  }
  return false;
}

// Statement patterns, compiled once.
final _header = RegExp(r'^sequenceDiagram\b');
final _participantDecl = RegExp(r'^(participant|actor)\s+(.+)$');
final _anyArrow = RegExp(r'(<<-->>|<<->>|-->>|->>|--[x)>]|-[x)>])');
final _createDecl = RegExp(r'^create\s+(participant|actor)\s+(.+)$');
final _destroyDecl = RegExp(r'^destroy\s+(.+)$');
final _activationDecl = RegExp(r'^(de)?activate\s+(.+)$');
final _noteDecl = RegExp(
  r'^[Nn]ote\s+(right of|left of|over)\s+([^:]+):\s*(.*)$',
);
final _blockStart = RegExp(
  r'^(loop|opt|alt|par|critical|break|rect)\b\s*(.*)$',
);
final _blockDivider = RegExp(r'^(else|and|option)\b\s*(.*)$');
final _boxStart = RegExp(r'^box\b\s*(.*)$');
final _boxColor = RegExp(
  r'^(rgba?\([^)]*\)|#[0-9a-fA-F]+|transparent|[Aa]qua|[Ll]ightgreen|[Ll]ightblue|[Ll]ightyellow)\s+',
);
final _autonumber = RegExp(r'^autonumber\b\s*(.*)$');
final _number = RegExp(r'\d+');
final _titleDecl = RegExp(r'^title\s*:?\s+(.*)$');
final _accessibility = RegExp(r'^acc(Title|Descr)\s*[:{]');
final _linkMetadata = RegExp(r'^(links?|properties|details)\s+');
final _alias = RegExp(r'^(.+?)\s+as\s+(.+)$');
final _participantMetadata = RegExp(r'^(.+?)\s*@\{(.*)\}$');
final _wrapDirective = RegExp(r'^:?(wrap|nowrap):');

class _SequenceParser {
  _SequenceParser(this.text, this.frontTitle);

  final String text;
  final String? frontTitle;

  final participants = <String, SeqParticipant>{};
  final events = <SeqEvent>[];
  String? title;

  /// Open block kinds, for validating `else`/`and`/`option`/`end`.
  final _blockStack = <SeqBlockKind>[];

  /// Activation depth per participant (deactivating below zero is an error,
  /// matching upstream).
  final _activationDepth = <String, int>{};

  /// Finished participant grouping boxes.
  final _boxes = <SeqBox>[];

  /// Stack of open boxes being filled (label, color, members).
  final _openBoxStack =
      <({String label, String? color, List<String> members})>[];

  SequenceDiagram parse() {
    title = frontTitle;
    final lines = text.split('\n');
    var seenHeader = false;
    for (var i = 0; i < lines.length; i++) {
      var line = lines[i].trim();
      if (line.isEmpty) continue;
      // Strip trailing comment and `;` statement terminator.
      final comment = line.indexOf('%%');
      if (comment >= 0) line = line.substring(0, comment).trim();
      if (line.endsWith(';')) line = line.substring(0, line.length - 1).trim();
      if (line.isEmpty) continue;
      if (!seenHeader) {
        if (!_header.hasMatch(line)) {
          throw MermaidParseException(
            'expected "sequenceDiagram" header',
            line: i + 1,
          );
        }
        seenHeader = true;
        continue;
      }
      _parseStatement(line, i + 1);
    }
    if (!seenHeader) {
      throw const MermaidParseException('empty sequence diagram source');
    }
    if (_blockStack.isNotEmpty) {
      throw MermaidParseException('unclosed "${_blockStack.last.name}" block');
    }
    return SequenceDiagram(
      participants: participants,
      events: events,
      title: title,
      boxes: _boxes,
    );
  }

  void _parseStatement(String line, int n) {
    Match? m;

    // Every statement pattern starts with a keyword, so a cheap prefix check
    // skips the patterns that cannot match (most lines are messages).
    m = line.startsWith('participant') || line.startsWith('actor')
        ? _participantDecl.firstMatch(line)
        : null;
    if (m != null && !line.contains(_anyArrow)) {
      _declareParticipant(m.group(2)!.trim(), keyword: m.group(1)!);
      return;
    }

    // `create participant X` / `create actor X`: declare + mark the lifeline
    // to begin at this point.
    m = line.startsWith('create') ? _createDecl.firstMatch(line) : null;
    if (m != null) {
      final id = _declareParticipant(m.group(2)!.trim(), keyword: m.group(1)!);
      events.add(SeqCreate(id));
      return;
    }
    // `destroy X`: end the lifeline here with an ✗.
    m = line.startsWith('destroy') ? _destroyDecl.firstMatch(line) : null;
    if (m != null) {
      final id = _ensureParticipant(m.group(1)!.trim());
      events.add(SeqDestroy(id));
      return;
    }

    m = line.startsWith('activate') || line.startsWith('deactivate')
        ? _activationDecl.firstMatch(line)
        : null;
    if (m != null) {
      _activation(m.group(2)!.trim(), active: m.group(1) == null, lineNo: n);
      return;
    }

    m = line.startsWith('Note') || line.startsWith('note')
        ? _noteDecl.firstMatch(line)
        : null;
    if (m != null) {
      final placement = switch (m.group(1)!) {
        'right of' => NotePlacement.rightOf,
        'left of' => NotePlacement.leftOf,
        _ => NotePlacement.over,
      };
      final targets = m.group(2)!.split(',').map((s) => s.trim()).toList();
      if (placement != NotePlacement.over && targets.length > 1) {
        throw MermaidParseException(
          'only "Note over" may span two participants',
          line: n,
        );
      }
      for (final t in targets) {
        _ensureParticipant(t);
      }
      final content = _parseWrappedText(m.group(3)!);
      events.add(
        SeqNote(
          placement: placement,
          target: targets[0],
          target2: targets.length > 1 ? targets[1] : null,
          text: content.text,
          wrap: content.wrap,
          wrapSpecified: content.wrapSpecified,
        ),
      );
      return;
    }

    m = _startsWithAny(line, _blockKeywords)
        ? _blockStart.firstMatch(line)
        : null;
    if (m != null) {
      final kind = switch (m.group(1)!) {
        'loop' => SeqBlockKind.loop,
        'opt' => SeqBlockKind.opt,
        'alt' => SeqBlockKind.alt,
        'par' => SeqBlockKind.par,
        'critical' => SeqBlockKind.critical,
        'break' => SeqBlockKind.breakBlock,
        _ => SeqBlockKind.rect,
      };
      final rest = _normalizeText(m.group(2)!);
      _blockStack.add(kind);
      events.add(
        kind == SeqBlockKind.rect
            ? SeqBlockStart(kind, '', color: rest.isEmpty ? null : rest)
            : SeqBlockStart(kind, rest),
      );
      return;
    }

    m = _startsWithAny(line, _dividerKeywords)
        ? _blockDivider.firstMatch(line)
        : null;
    if (m != null) {
      final keyword = m.group(1)!;
      final expected = switch (keyword) {
        'else' => SeqBlockKind.alt,
        'and' => SeqBlockKind.par,
        _ => SeqBlockKind.critical,
      };
      if (_blockStack.isEmpty || _blockStack.last != expected) {
        throw MermaidParseException(
          '"$keyword" outside of ${expected.name} block',
          line: n,
        );
      }
      events.add(SeqBlockDivider(_normalizeText(m.group(2)!)));
      return;
    }

    m = line.startsWith('box') ? _boxStart.firstMatch(line) : null;
    if (m != null) {
      var rest = m.group(1)!.trim();
      String? color;
      final cm = _boxColor.firstMatch(rest);
      if (cm != null) {
        color = cm.group(1);
        rest = rest.substring(cm.end).trim();
      }
      _openBoxStack.add((
        label: _normalizeText(rest),
        color: color,
        members: [],
      ));
      return;
    }

    if (line == 'end') {
      if (_openBoxStack.isNotEmpty) {
        final b = _openBoxStack.removeLast();
        if (b.members.isNotEmpty) {
          _boxes.add(
            SeqBox(label: b.label, members: b.members, color: b.color),
          );
        }
        return;
      }
      if (_blockStack.isEmpty) {
        throw MermaidParseException('"end" without open block', line: n);
      }
      _blockStack.removeLast();
      events.add(const SeqBlockEnd());
      return;
    }

    m = line.startsWith('autonumber') ? _autonumber.firstMatch(line) : null;
    if (m != null) {
      final rest = m.group(1)!.trim();
      if (rest == 'off') {
        events.add(const SeqAutonumber(on: false));
      } else {
        final nums = _number.allMatches(rest).toList();
        events.add(
          SeqAutonumber(
            on: true,
            start: nums.isNotEmpty ? int.parse(nums[0].group(0)!) : null,
            step: nums.length > 1 ? int.parse(nums[1].group(0)!) : null,
          ),
        );
      }
      return;
    }

    m = line.startsWith('title') ? _titleDecl.firstMatch(line) : null;
    if (m != null) {
      title = m.group(1)!.trim();
      return;
    }

    // Accessibility and link metadata: parsed and discarded.
    if (line.startsWith('acc') && _accessibility.hasMatch(line)) return;
    if (_startsWithAny(line, _metadataKeywords) &&
        _linkMetadata.hasMatch(line)) {
      return;
    }

    if (_parseMessage(line, n)) return;

    throw MermaidParseException('unrecognized statement "$line"', line: n);
  }

  bool _parseMessage(String line, int n) {
    // Participant names cannot contain + - > < : , ; (upstream ACTOR token),
    // so the first arrow-ish character terminates the source name.
    for (final (token, arrow) in _arrowTokens) {
      final idx = line.indexOf(token);
      if (idx <= 0) continue;
      final from = line.substring(0, idx).trim();
      if (from.isEmpty || _hasActorTerminator(from)) continue;
      var rest = line.substring(idx + token.length).trim();

      String? suffix;
      if (rest.startsWith('+') || rest.startsWith('-')) {
        suffix = rest[0];
        rest = rest.substring(1).trim();
      }
      String to;
      String msg;
      final colon = rest.indexOf(':');
      if (colon >= 0) {
        to = rest.substring(0, colon).trim();
        msg = rest.substring(colon + 1).trim();
      } else {
        to = rest;
        msg = '';
      }
      if (to.isEmpty || _hasActorTerminator(to)) {
        throw MermaidParseException(
          'expected participant after arrow',
          line: n,
        );
      }
      _ensureParticipant(from);
      _ensureParticipant(to);
      final content = _parseWrappedText(msg);
      events.add(
        SeqMessage(
          from: from,
          to: to,
          arrow: arrow,
          text: content.text,
          wrap: content.wrap,
          wrapSpecified: content.wrapSpecified,
        ),
      );
      // `A->>+B` activates the receiver, `B-->>-A` deactivates the sender
      // (upstream signal rules).
      if (suffix == '+') _activation(to, active: true, lineNo: n);
      if (suffix == '-') _activation(from, active: false, lineNo: n);
      return true;
    }
    return false;
  }

  void _activation(String id, {required bool active, required int lineNo}) {
    _ensureParticipant(id);
    final depth = (_activationDepth[id] ?? 0) + (active ? 1 : -1);
    if (depth < 0) {
      // Mirrors upstream's "Trying to inactivate an inactive participant".
      throw MermaidParseException(
        'trying to deactivate inactive participant "$id"',
        line: lineNo,
      );
    }
    _activationDepth[id] = depth;
    events.add(SeqActivation(id, active: active));
  }

  /// Declares a participant from `participant ...` / `actor ...`: an id,
  /// an optional `@{ ... }` metadata object right after it (upstream
  /// `actor_with_config`) and an optional `as` alias.
  String _declareParticipant(String decl, {required String keyword}) {
    final asMatch = _alias.firstMatch(decl);
    var id = (asMatch != null ? asMatch.group(1)! : decl).trim();
    String? alias = asMatch?.group(2);
    SeqParticipantType? metadataType;
    final metadataMatch = _participantMetadata.firstMatch(id);
    if (metadataMatch != null) {
      id = metadataMatch.group(1)!.trim();
      final metadata = _parseMetadata(metadataMatch.group(2)!);
      // An unknown type falls back to the keyword's shape.
      metadataType = SeqParticipantType.byName(metadata['type'] ?? '');
      alias ??= metadata['alias'];
    }
    final label = _normalizeText((alias ?? id).trim());
    final existing = participants[id];
    final keywordType = keyword == 'actor'
        ? SeqParticipantType.actor
        : SeqParticipantType.participant;
    participants[id] = SeqParticipant(
      id: id,
      label: label,
      type:
          metadataType ??
          (keywordType == SeqParticipantType.actor
              ? keywordType
              : existing?.type ?? keywordType),
    );
    _addToOpenBox(id);
    return id;
  }

  /// Reads the flat `key: value` pairs of a participant metadata object
  /// (the YAML flow mapping between `@{` and `}`). Keys and values may be
  /// quoted with `"` or `'`.
  Map<String, String> _parseMetadata(String body) {
    final pairs = <String>[];
    var current = StringBuffer();
    String? quote;
    for (final ch in body.split('')) {
      if (quote != null) {
        if (ch == quote) quote = null;
        current.write(ch);
      } else if (ch == '"' || ch == "'") {
        quote = ch;
        current.write(ch);
      } else if (ch == ',' || ch == '\n') {
        pairs.add(current.toString());
        current = StringBuffer();
      } else {
        current.write(ch);
      }
    }
    pairs.add(current.toString());
    String unquote(String v) {
      final t = v.trim();
      if (t.length >= 2 &&
          (t.startsWith('"') && t.endsWith('"') ||
              t.startsWith("'") && t.endsWith("'"))) {
        return t.substring(1, t.length - 1);
      }
      return t;
    }

    final out = <String, String>{};
    for (final pair in pairs) {
      // The key ends at the first `:` outside quotes.
      var colon = -1;
      String? q;
      for (var i = 0; i < pair.length; i++) {
        final ch = pair[i];
        if (q != null) {
          if (ch == q) q = null;
        } else if (ch == '"' || ch == "'") {
          q = ch;
        } else if (ch == ':') {
          colon = i;
          break;
        }
      }
      if (colon < 0) continue;
      out[unquote(pair.substring(0, colon))] = unquote(
        pair.substring(colon + 1),
      );
    }
    return out;
  }

  String _ensureParticipant(String id) {
    final isNew = !participants.containsKey(id);
    participants.putIfAbsent(
      id,
      () => SeqParticipant(id: id, label: _normalizeText(id)),
    );
    if (isNew) _addToOpenBox(id);
    return id;
  }

  void _addToOpenBox(String id) {
    if (_openBoxStack.isEmpty) return;
    final members = _openBoxStack.last.members;
    if (!members.contains(id)) members.add(id);
  }

  String _normalizeText(String s) {
    var out = s.trim();
    if (out.length >= 2 && out.startsWith('"') && out.endsWith('"')) {
      out = out.substring(1, out.length - 1);
    }
    if (!out.contains('<')) return out.trim();
    return out.replaceAll(htmlLineBreak, '\n').trim();
  }

  ({String text, bool wrap, bool wrapSpecified}) _parseWrappedText(
    String source,
  ) {
    var text = source.trim();
    final directive = _wrapDirective.firstMatch(text);
    final wrap = directive?.group(1) == 'wrap';
    if (directive != null) text = text.substring(directive.end).trim();
    return (
      text: _normalizeText(text),
      wrap: wrap,
      wrapSpecified: directive != null,
    );
  }
}
