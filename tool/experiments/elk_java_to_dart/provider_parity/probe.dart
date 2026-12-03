import 'dart:convert';
import 'dart:io';
import 'package:elk/elk.dart';

import '../../../../packages/elk/test/support/public_geometry.dart';

void main(List<String> args) {
  String? line;
  while ((line = stdin.readLineSync()) != null) {
    try {
      final input = ElkGraph.fromJson(jsonDecode(line!));
      final result = const Elk().layout(input);
      stdout.writeln(
        jsonEncode(
          publicGeometry(
            result,
            withOptionsFrom: input,
            sectionMetadata: args.contains('--section-metadata'),
          ),
        ),
      );
    } catch (error) {
      stdout.writeln(jsonEncode({'error': error.toString()}));
    }
  }
}
