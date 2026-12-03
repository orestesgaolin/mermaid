import 'dart:convert';
import 'dart:io';
import 'package:elk/elk.dart';
import 'package:test/test.dart';

import 'support/public_geometry.dart';

dynamic coordinates(dynamic expected) => switch (expected) {
  num value => closeTo(value, 1e-6),
  List values => values.map(coordinates).toList(),
  Map values => values.map((k, v) => MapEntry(k, coordinates(v))),
  _ => throw StateError('Unexpected fixture value $expected'),
};

void main() {
  const relative = 'test/fixtures/public_options_jvm.jsonl';
  final file = File(relative).existsSync()
      ? File(relative)
      : File('packages/elk/$relative');
  for (final line in file.readAsLinesSync()) {
    final sample = jsonDecode(line);
    test(sample['name'], () {
      ElkResult layout() =>
          const Elk().layout(ElkGraph.fromJson(sample['input']));
      if (sample.containsKey('error')) {
        expect(layout, throwsA(anything));
      } else {
        expect(
          publicGeometry(
            layout(),
            withOptionsFrom: ElkGraph.fromJson(sample['input']),
          ),
          coordinates(sample['geometry']),
        );
      }
    });
  }
}
