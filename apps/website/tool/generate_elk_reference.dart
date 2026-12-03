import 'dart:convert';
import 'dart:io';

import 'package:website/elk_demos.dart';
import 'package:website/elk_reference.dart';

Future<void> main(List<String> args) async {
  if (args.isNotEmpty && (args.length != 2 || args.first != '--json')) {
    throw ArgumentError('Usage: generate_elk_reference.dart [--json OUTPUT]');
  }
  final examples = buildElkExamples();
  final temporary = await Directory.systemTemp.createTemp('elk-reference-');
  try {
    final snapshots = <String, dynamic>{};
    for (final java in [false, true]) {
      final input = File('${temporary.path}/input.json');
      final output = File('${temporary.path}/output.json');
      input.writeAsStringSync(
        jsonEncode([
          for (final example in examples)
            if (java ==
                const {
                  'vertiflex',
                  'topdownpacking',
                }.contains(example.graph.layoutOptions.algorithm))
              {'title': example.title, 'input': elkGraphToJson(example.graph)},
        ]),
      );
      final process = java
          ? await Process.run('python3', [
              '../../tool/experiments/elk_java_to_dart/provider_layout/run.py',
              '${temporary.path}/java',
              '--reference-inputs',
              input.path,
              '--reference-output',
              output.path,
            ])
          : await Process.run('node', [
              'tool/generate_elk_reference.mjs',
              input.path,
              output.path,
            ]);
      stdout.write(process.stdout);
      stderr.write(process.stderr);
      if (process.exitCode != 0) {
        exitCode = process.exitCode;
        return;
      }
      final group =
          jsonDecode(output.readAsStringSync()) as Map<String, dynamic>;
      for (final entry in group.entries) {
        final data = entry.value as Map<String, dynamic>;
        if (java) {
          data['engine'] = 'Java ELK';
          data['version'] = (data['version'] as String).replaceFirst(
            'Java ELK ',
            '',
          );
        }
        snapshots[entry.key] = data;
      }
    }
    final raw = jsonEncode({
      for (final example in examples) example.title: snapshots[example.title],
    });
    if (args.isNotEmpty) File(args.last).writeAsStringSync(raw);
    if (raw.contains("'''")) {
      throw StateError('Generated JSON cannot be embedded in a raw literal');
    }
    final target = File('lib/generated/elk_reference_data.g.dart');
    target.writeAsStringSync('''
// GENERATED FILE. Run `dart run tool/generate_elk_reference.dart`.
import 'dart:convert';

final Map<String, dynamic> elkReferenceData =
    (jsonDecode(r\'\'\'$raw\'\'\') as Map).cast<String, dynamic>();
''');
    stdout.writeln('Wrote ${target.path}.');
  } finally {
    temporary.deleteSync(recursive: true);
  }
}
