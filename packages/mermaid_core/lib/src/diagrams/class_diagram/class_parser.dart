/// Hand-written parser for mermaid class diagrams.
///
/// Grammar reference: upstream `class/parser/classDiagram.jison` and
/// semantics in `classDb.ts`; validated against cases ported from
/// `classDiagram.spec.ts`.
library;

import '../../detect.dart';
import '../../parse_error.dart';
import '../../text/html_tags.dart';
import '../flowchart/flow_model.dart' show FlowDirection;
import 'class_model.dart';

// Hoisted so each pattern compiles once instead of on every call.
final _classHeader = RegExp(r'^classDiagram(-v2)?\b');
final _annotationLine = RegExp(r'^<<\s*(.+?)\s*>>$');
final _namespaceOpen = RegExp(r'^namespace\s+([^\s{\[]+)\s*(?:\["([^"]*)"\])?\s*\{$');
final _classDecl = RegExp(r'^class\s+([^{:\[]+?)\s*(\["([^"]*)"\])?\s*(\{)?\s*$');
final _classCssShorthand = RegExp(r'^class\s+([^:]+?):::(\S+)\s*$');
final _whitespace = RegExp(r'\s+');
final _directionLine = RegExp(r'^direction\s+(TB|TD|BT|LR|RL)\s*$');
final _annotationFor = RegExp(r'^<<\s*(.+?)\s*>>\s+(\S+)\s*$');
final _noteForClass = RegExp(r'^note\s+for\s+(\S+)\s+"([^"]*)"\s*$');
final _noteLine = RegExp(r'^note\s+"([^"]*)"\s*$');
final _classDefLine = RegExp(r'^classDef\s+(\S+)\s+(.+)$');
final _cssClassLine = RegExp(r'^cssClass\s+"([^"]*)"\s+(\S+)\s*$');
final _styleLine = RegExp(r'^style\s+(\S+)\s+(.+)$');
final _clickLinkLine = RegExp(r'^(click|link)\s+(\S+)\s+(.*)$');
final _quotedString = RegExp(r'"([^"]*)"');
final _hrefCallPrefix = RegExp(r'^(href|call)\s+');
final _callbackPrefix = RegExp(r'^callback\s+');
final _accessibilityLine = RegExp(r'^acc(Title|Descr)\s*[:{]');
final _titleLine = RegExp(r'^title\s+(.*)$');
final _memberLabelLine = RegExp(r'^([^\s:]+)\s*:\s*(.+)$');
final _annotationText = RegExp(r'^<<.*>>$');
final _visibilityChar = RegExp(r'[+\-#~]');
final _identChar = RegExp(r'[A-Za-z0-9_]');

ClassDiagram parseClassDiagram(String source) {
  final title = frontmatterTitle(source);
  return _ClassParser(stripMetadata(source), title).parse();
}

class _ClassParser {
  _ClassParser(this.text, this.frontTitle);

  final String text;
  final String? frontTitle;

  final classes = <String, ClassNode>{};
  final relations = <ClassRelation>[];
  final namespaces = <ClassNamespace>[];
  final notes = <ClassNote>[];
  final classDefs = <String, Map<String, String>>{};
  var direction = FlowDirection.tb;
  String? title;

  /// Non-null while inside `class X { ... }`.
  String? _openClass;

  /// Open `namespace N { ... }` blocks (nesting allowed); each entry is
  /// (id, label, members).
  final _namespaceStack = <(String, LabelText, List<String>)>[];

  ClassDiagram parse() {
    title = frontTitle;
    final lines = text.split('\n');
    var seenHeader = false;
    for (var i = 0; i < lines.length; i++) {
      var line = lines[i].trim();
      final comment = line.indexOf('%%');
      if (comment >= 0) line = line.substring(0, comment).trim();
      if (line.isEmpty) continue;
      if (!seenHeader) {
        if (!_classHeader.hasMatch(line)) {
          throw MermaidParseException('expected "classDiagram" header',
              line: i + 1);
        }
        seenHeader = true;
        continue;
      }
      _parseStatement(line, i + 1);
    }
    if (!seenHeader) {
      throw const MermaidParseException('empty class diagram source');
    }
    if (_openClass != null || _namespaceStack.isNotEmpty) {
      throw const MermaidParseException('unclosed "{" block');
    }
    return ClassDiagram(
      classes: classes,
      relations: relations,
      namespaces: namespaces,
      notes: notes,
      classDefs: classDefs,
      direction: direction,
      title: title,
    );
  }

  void _parseStatement(String line, int n) {
    // Inside a class body: members, annotations, closing brace.
    if (_openClass != null) {
      if (line == '}') {
        _openClass = null;
        return;
      }
      final annotation = _annotationLine.firstMatch(line);
      if (annotation != null) {
        _annotate(_openClass!, annotation.group(1)!);
        return;
      }
      _addMember(_openClass!, line);
      return;
    }

    if (_namespaceStack.isNotEmpty && line == '}') {
      final (id, label, members) = _namespaceStack.removeLast();
      namespaces.add(
          ClassNamespace(id: id, label: label, classIds: List.of(members)));
      // A nested namespace's classes also belong to the enclosing one for
      // cluster sizing purposes.
      if (_namespaceStack.isNotEmpty) {
        _namespaceStack.last.$3.addAll(members);
      }
      return;
    }

    Match? m;

    m = _namespaceOpen.firstMatch(line);
    if (m != null) {
      _namespaceStack.add(
          (m.group(1)!, _normalize(m.group(2) ?? m.group(1)!), []));
      return;
    }

    // `class X:::cssClass`
    m = _classCssShorthand.firstMatch(line);
    if (m != null) {
      final node = _ensure(_joinClassName(m.group(1)!));
      classes[node.id] =
          node.copyWith(cssClasses: [...node.cssClasses, m.group(2)!]);
      if (_namespaceStack.isNotEmpty) _namespaceStack.last.$3.add(node.id);
      return;
    }

    m = _classDecl.firstMatch(line);
    if (m != null) {
      final rawName = m.group(1)!;
      final words = rawName.split(_whitespace);
      final String id;
      if (words.length > 1 && '~'.allMatches(rawName).length > 2) {
        // `class People List~List~Person~~`: mermaid.js rejects nested
        // generics after a space; keep the first word as the id and show
        // the full converted text.
        id = _stripGenerics(words.first);
        final node = _ensure(words.first);
        classes[id] = node.copyWith(
            label: LabelText(_convertGenerics(words.join(' '))));
      } else {
        // mermaid.js skips whitespace between the tokens of a class name:
        // `class C3 hot` declares the class `C3hot`.
        final name = words.join();
        id = _stripGenerics(name);
        _ensure(name);
      }
      if (m.group(3) != null) {
        classes[id] = classes[id]!.copyWith(label: _normalize(m.group(3)!));
      }
      if (m.group(4) != null) _openClass = id;
      if (_namespaceStack.isNotEmpty) _namespaceStack.last.$3.add(id);
      return;
    }

    m = _directionLine.firstMatch(line);
    if (m != null) {
      direction = switch (m.group(1)!) {
        'BT' => FlowDirection.bt,
        'LR' => FlowDirection.lr,
        'RL' => FlowDirection.rl,
        _ => FlowDirection.tb,
      };
      return;
    }

    m = _annotationFor.firstMatch(line);
    if (m != null) {
      _annotate(_stripGenerics(m.group(2)!), m.group(1)!);
      return;
    }

    m = _noteForClass.firstMatch(line);
    if (m != null) {
      notes.add(ClassNote(
          text: _normalize(m.group(2)!),
          forClass: _stripGenerics(m.group(1)!)));
      return;
    }
    m = _noteLine.firstMatch(line);
    if (m != null) {
      notes.add(ClassNote(text: _normalize(m.group(1)!)));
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

    m = _cssClassLine.firstMatch(line);
    if (m != null) {
      for (final id in m.group(1)!.split(',')) {
        final node = _ensure(id.trim());
        classes[node.id] =
            node.copyWith(cssClasses: [...node.cssClasses, m.group(2)!]);
      }
      return;
    }

    m = _styleLine.firstMatch(line);
    if (m != null) {
      final node = _ensure(m.group(1)!);
      classes[node.id] = node.copyWith(
          styles: {...node.styles, ..._parseStyles(m.group(2)!)});
      return;
    }

    // click/link/callback: keep the URL when present, otherwise discard.
    m = _clickLinkLine.firstMatch(line);
    if (m != null) {
      final node = _ensure(m.group(2)!);
      final url = _quotedString.firstMatch(
          m.group(3)!.replaceFirst(_hrefCallPrefix, ''));
      if (url != null && m.group(3)!.contains('href') ||
          m.group(1) == 'link') {
        classes[node.id] = node.copyWith(link: url?.group(1));
      }
      return;
    }
    if (_callbackPrefix.hasMatch(line)) return;
    if (_accessibilityLine.hasMatch(line)) return;

    m = _titleLine.firstMatch(line);
    if (m != null) {
      title = m.group(1)!.trim();
      return;
    }

    if (_parseRelation(line, n)) return;

    // `X : +member` colon syntax.
    m = _memberLabelLine.firstMatch(line);
    if (m != null) {
      _addMember(_stripGenerics(m.group(1)!), m.group(2)!);
      if (_namespaceStack.isNotEmpty) {
        _namespaceStack.last.$3.add(_stripGenerics(m.group(1)!));
      }
      return;
    }

    throw MermaidParseException('unrecognized statement "$line"', line: n);
  }

  // --- relations -------------------------------------------------------------

  /// `A "card" <relation> "card" B : label` where relation is
  /// [type1]line[type2], line `--` or `..`.
  static final _relationRe = RegExp(
      r'^(\S+)\s*(?:"([^"]*)")?\s*' // from + optional cardinality
      r'(<\||[*o<]|\(\))?(--|\.\.)(\|>|[*o>]|\(\))?' // relation token
      r'\s*(?:"([^"]*)")?\s*(\S+?)\s*(?::\s*(.+))?$' // cardinality + to + label
      );

  bool _parseRelation(String line, int n) {
    final m = _relationRe.firstMatch(line);
    if (m == null) return false;
    if (m.group(3) == null && m.group(5) == null && m.group(4) == null) {
      return false;
    }
    final endFrom = switch (m.group(3)) {
      '<|' => RelationEnd.extension,
      '*' => RelationEnd.composition,
      'o' => RelationEnd.aggregation,
      '<' => RelationEnd.arrow,
      '()' => RelationEnd.lollipop,
      _ => RelationEnd.none,
    };
    final endTo = switch (m.group(5)) {
      '|>' => RelationEnd.extension,
      '*' => RelationEnd.composition,
      'o' => RelationEnd.aggregation,
      '>' => RelationEnd.arrow,
      '()' => RelationEnd.lollipop,
      _ => RelationEnd.none,
    };
    // A lollipop end facing a plain end names an interface, not a class
    // (upstream `classDb.ts` `addRelation`): only the other end is a class.
    final fromInterface =
        endFrom == RelationEnd.lollipop && endTo == RelationEnd.none;
    final toInterface = !fromInterface &&
        endTo == RelationEnd.lollipop &&
        endFrom == RelationEnd.none;
    final from = fromInterface ? m.group(1)! : _ensure(m.group(1)!).id;
    final to = toInterface ? m.group(7)! : _ensure(m.group(7)!).id;
    relations.add(ClassRelation(
      from: from,
      to: to,
      endFrom: endFrom,
      endTo: endTo,
      dotted: m.group(4) == '..',
      cardFrom: m.group(2) == null ? null : _normalize(m.group(2)!),
      cardTo: m.group(6) == null ? null : _normalize(m.group(6)!),
      label: m.group(8) == null ? null : _normalize(m.group(8)!),
    ));
    return true;
  }

  // --- members ----------------------------------------------------------------

  void _addMember(String rawId, String raw) {
    final id = _stripGenerics(rawId);
    final node = _ensure(rawId);
    var text = raw.trim();
    if (_annotationText.hasMatch(text)) {
      _annotate(id, text.substring(2, text.length - 2).trim());
      return;
    }
    var isStatic = false;
    var isAbstract = false;
    if (text.endsWith(r'$')) {
      isStatic = true;
      text = text.substring(0, text.length - 1);
    } else if (text.endsWith('*')) {
      isAbstract = true;
      text = text.substring(0, text.length - 1);
    }
    // Pull the visibility prefix off before generics conversion so the `~`
    // package-visibility marker is not mistaken for a generic bracket.
    var visibility = '';
    var body = text.trim();
    if (body.isNotEmpty && _visibilityChar.hasMatch(body[0])) {
      visibility = body[0];
      body = body.substring(1);
    }
    var display = _convertGenerics(body.trim());
    // Upstream renders trailing method return types as `name() : ret`.
    final closeParen = display.lastIndexOf(')');
    if (closeParen >= 0 && closeParen < display.length - 1) {
      final ret = display.substring(closeParen + 1).trim();
      if (ret.isNotEmpty && !ret.startsWith(':')) {
        display = '${display.substring(0, closeParen + 1)} : $ret';
      }
    }
    final member = ClassMember(
      text: '$visibility$display',
      isStatic: isStatic,
      isAbstract: isAbstract,
    );
    // Upstream rule: anything containing `(` is a method.
    if (text.contains('(')) {
      classes[id] = node.copyWith(methods: [...node.methods, member]);
    } else {
      classes[id] = node.copyWith(attributes: [...node.attributes, member]);
    }
  }

  void _annotate(String id, String annotation) {
    final node = _ensure(id);
    classes[node.id] =
        node.copyWith(annotations: [...node.annotations, annotation]);
  }

  /// A class name as mermaid.js lexes it: whitespace between its tokens is
  /// dropped.
  String _joinClassName(String s) => s.trim().replaceAll(_whitespace, '');

  ClassNode _ensure(String rawId) {
    final id = _stripGenerics(rawId);
    return classes.putIfAbsent(
      id,
      () => ClassNode(id: id, label: LabelText(_convertGenerics(rawId))),
    );
  }

  /// `List~T~` → id `List`; the display label keeps the converted generics.
  String _stripGenerics(String s) {
    final i = s.indexOf('~');
    return i < 0 ? s : s.substring(0, i);
  }

  /// `List~int~` → `List<int>`, nesting included
  /// (`List~List~Person~~` → `List<List<Person>>`): a `~` opens a generic
  /// when followed by an identifier character, otherwise it closes one.
  String _convertGenerics(String s) {
    if (!s.contains('~')) return s;
    final out = StringBuffer();
    var depth = 0;
    for (var i = 0; i < s.length; i++) {
      if (s[i] != '~') {
        out.write(s[i]);
        continue;
      }
      final next = i + 1 < s.length ? s[i + 1] : '';
      final opens = depth == 0 ||
          _identChar.hasMatch(next);
      if (opens && next != '~' && next.isNotEmpty) {
        out.write('<');
        depth++;
      } else if (depth > 0) {
        out.write('>');
        depth--;
      } else {
        out.write('~');
      }
    }
    return out.toString();
  }

  /// Label text as mermaid.js shows it in an HTML label: `<br>` becomes a
  /// line break and the other tags are reduced to `<b>`/`<i>` emphasis runs.
  /// Members and methods do not use it: upstream escapes their `<` and `>`,
  /// so their tags show as text.
  LabelText _normalize(String s) => parseHtmlLabel(s, trim: true);

  Map<String, String> _parseStyles(String text) {
    final styles = <String, String>{};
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
      styles[part.substring(0, i).trim()] = part.substring(i + 1).trim();
    }
    return styles;
  }
}
