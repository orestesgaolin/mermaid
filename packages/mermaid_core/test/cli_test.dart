/// The `bin/mermaid.dart` command line tool, run as a process.
@TestOn('vm')
library;

import 'dart:io';
import 'dart:isolate';

import 'package:mermaid_core/mermaid_core.dart';
import 'package:test/test.dart';

const _flowchart = 'flowchart TD\n  A --> B\n';

/// `bin/mermaid.dart`, found from the package so the test also runs from
/// the workspace root (as CI does).
final String _script = File.fromUri(
  Isolate.resolvePackageUriSync(
    Uri.parse('package:mermaid_core/mermaid_core.dart'),
  )!.resolve('../bin/mermaid.dart'),
).path;

Future<String> _cli(List<String> args) async {
  final dir = await Directory.systemTemp.createTemp('mermaid_cli');
  addTearDown(() => dir.delete(recursive: true));
  final input = File('${dir.path}/in.mmd')..writeAsStringSync(_flowchart);
  final output = '${dir.path}/out.svg';
  final result = await Process.run(Platform.resolvedExecutable, [
    'run',
    _script,
    input.path,
    '-o',
    output,
    ...args,
  ]);
  expect(result.exitCode, 0, reason: '${result.stderr}');
  return File(output).readAsStringSync();
}

String _library({MermaidTheme? theme}) => renderSceneToSvg(
  Mermaid(
    measurer: const ApproximateTextMeasurer(),
    theme: theme,
  ).render(_flowchart),
);

void main() {
  test('without --theme, a flowchart gets the mermaid.js 12 default '
      'appearance, as the library does', () async {
    final svg = await _cli([]);
    expect(svg, _library());
    expect(svg, isNot(_library(theme: MermaidTheme.defaultTheme)));
  });

  test('--theme default selects the default theme', () async {
    expect(
      await _cli(['--theme', 'default']),
      _library(theme: MermaidTheme.defaultTheme),
    );
  });
}
