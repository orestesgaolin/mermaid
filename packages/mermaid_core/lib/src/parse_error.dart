class MermaidParseException implements Exception {
  const MermaidParseException(this.message, {this.line});

  final String message;

  /// 1-based line in the diagram source, when known.
  final int? line;

  @override
  String toString() {
    final loc = line != null ? ' at line $line' : '';
    return 'MermaidParseException$loc: $message';
  }
}
