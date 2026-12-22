import 'dart:io';

import 'package:mermaid_core/mermaid_core.dart';
import 'package:test/test.dart';

const _renderer = Mermaid(measurer: ApproximateTextMeasurer());

const _cases = <(String, String, String)>[
  (
    'architecture',
    '''architecture-beta
group platform(cloud)[Platform]
service api(server)[API] in platform
service db(database)[Database] in platform
service browser(internet)[Browser]
browser:R--L:api
api:R--L:db''',
    '''%%{init: {"architecture": {"idealEdgeLengthMultiplier": 3.2, "edgeElasticity": 0.9, "numIter": 1200, "seed": 42, "randomize": true}}}%%
architecture-beta
group platform(cloud)[Platform]
service api(server)[API] in platform
service db(database)[Database] in platform
service browser(internet)[Browser]
browser:R--L:api
api:R--L:db''',
  ),
  (
    'treemap',
    '''treemap-beta
  "Products"
    "Editor": 1200
    "Viewer": 800
    "Storage": 450''',
    '''%%{init: {"treemap": {"borderWidth": 12, "valueFontSize": 42, "labelFontSize": 36}}}%%
treemap-beta
  "Products"
    "Editor": 1200
    "Viewer": 800
    "Storage": 450''',
  ),
  (
    'c4',
    '''C4Context
Person(user, "Customer", "Visits the site")
System(web, "Web application", "Serves the customer")
SystemDb(db, "Database", "Stores records")
Rel(user, web, "uses")
Rel(web, db, "reads and writes")''',
    '''%%{init: {"c4": {"wrapPadding": 120}}}%%
C4Context
Person(user, "Customer", "Visits the site")
System(web, "Web application", "Serves the customer")
SystemDb(db, "Database", "Stores records")
Rel(user, web, "uses")
Rel(web, db, "reads and writes")''',
  ),
];

void main() {
  test('issue 118 keys do not alter the rendered scene', () {
    final captureDirectory = Platform.environment['ISSUE118_CAPTURE_DIR'];
    final directory = captureDirectory == null
        ? null
        : (Directory(captureDirectory)..createSync(recursive: true));

    for (final (name, baseline, configured) in _cases) {
      final baselineSvg = renderSceneToSvg(_renderer.render(baseline));
      final configuredSvg = renderSceneToSvg(_renderer.render(configured));

      if (directory != null) {
        File(
          '${directory.path}/$name-default.svg',
        ).writeAsStringSync(baselineSvg);
        File(
          '${directory.path}/$name-issue-config.svg',
        ).writeAsStringSync(configuredSvg);
      }

      expect(
        configuredSvg,
        baselineSvg,
        reason: '$name config values should leave the current scene unchanged',
      );
    }
  });
}
