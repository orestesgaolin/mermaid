/// Compare Mermaid source-to-SVG time with explicit Dagre and ELK layout.
/// Run the AOT executable for rounds 0 through 3 in separate processes.
library;

import 'dart:convert';
import 'dart:io';

import 'package:mermaid_bench/corpus.dart';
import 'package:mermaid_bench/timing.dart';
import 'package:mermaid_samples/mermaid_samples.dart';

void main(List<String> args) {
  final round = int.parse(args.single);
  final cases = {
    for (final sample in samples.where(
      (sample) => const {'flowchart', 'subgraphs', 'state'}.contains(sample.id),
    ))
      sample.id: sample.source,
    'tree50': tree(50, 3),
    'mesh50': mesh(50, 20),
    'mesh150': mesh(150, 60),
    'tree500': tree(500, 3),
    'mesh500': mesh(500, 200),
  };
  final entries = round.isEven
      ? cases.entries
      : cases.entries.toList().reversed;
  for (final entry in entries) {
    final inputs = {
      for (final engine in ['dagre', 'elk'])
        engine: '---\nconfig:\n  layout: $engine\n---\n${entry.value}',
    };
    final reference = <String, String>{};
    final elapsed = {for (final engine in inputs.keys) engine: <int>[]};
    for (var pair = 0; pair < 30; pair++) {
      final order = (round + pair).isEven
          ? inputs.keys
          : inputs.keys.toList().reversed;
      for (final engine in order) {
        final clock = Stopwatch()..start();
        final svg = renderToSvg(inputs[engine]!);
        clock.stop();
        if (reference.putIfAbsent(engine, () => svg) != svg ||
            !svg.contains('<svg')) {
          throw StateError('Unexpected SVG for ${entry.key} with $engine');
        }
        if (pair >= 6) elapsed[engine]!.add(clock.elapsedMicroseconds);
      }
    }
    stdout.writeln(
      jsonEncode({
        'case': entry.key,
        'round': round,
        'us': elapsed,
        'svgBytes': {
          for (final e in reference.entries) e.key: utf8.encode(e.value).length,
        },
        'sameSvg': reference['elk'] == reference['dagre'],
      }),
    );
  }
}
