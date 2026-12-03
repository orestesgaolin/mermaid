import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

/// Read an independent provider reference relative to the installed package.
dynamic providerFixture(String name) {
  final library = Isolate.resolvePackageUriSync(
    Uri.parse('package:elk/elk.dart'),
  )!;
  final uri = library.resolve('../test/fixtures/$name.json');
  return jsonDecode(File.fromUri(uri).readAsStringSync());
}
