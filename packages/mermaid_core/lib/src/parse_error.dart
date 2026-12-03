/// Thrown when diagram source cannot be parsed.
class MermaidParseException implements Exception {
  /// Creates an exception with [message] and the optional source [line].
  const MermaidParseException(this.message, {this.line});

  /// Description of the problem.
  final String message;

  /// 1-based line in the diagram source, when known.
  final int? line;

  @override
  String toString() {
    final loc = line != null ? ' at line $line' : '';
    return 'MermaidParseException$loc: $message';
  }
}
