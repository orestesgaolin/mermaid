import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mermaid_core/mermaid_core.dart' as core;
import 'package:mermaid_flutter/mermaid_flutter.dart';
import 'package:website/flutter/material_theme_demo.dart';

void main() {
  testWidgets('uses native Mermaid themes until Material bridge is enabled', (
    tester,
  ) async {
    var fullscreenRequested = false;
    await tester.pumpWidget(
      MaterialThemeDemo(
        source: 'flowchart LR\n  A --> B',
        onRequestFullscreen: () => fullscreenRequested = true,
      ),
    );

    final lightView = tester.widget<MermaidView>(find.byType(MermaidView));
    // Native light mode follows mermaid.js 12's per-diagram defaults.
    expect(lightView.theme, isNull);
    expect(
      tester
          .widget<FilterChip>(
            find.byKey(const ValueKey('material-theme-toggle')),
          )
          .selected,
      isFalse,
    );
    expect(find.byTooltip('Use dark theme'), findsOneWidget);
    expect(find.byTooltip('Use Material theme bridge'), findsOneWidget);
    lightView.onRequestFullscreen!();
    expect(fullscreenRequested, isTrue);

    await tester.tap(find.byKey(const ValueKey('brightness-theme-toggle')));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Use light theme'), findsOneWidget);
    expect(
      tester.widget<MermaidView>(find.byType(MermaidView)).theme,
      core.MermaidTheme.darkTheme,
    );

    await tester.tap(find.byKey(const ValueKey('material-theme-toggle')));
    await tester.pumpAndSettle();

    final materialDarkView = tester.widget<MermaidView>(
      find.byType(MermaidView),
    );
    expect(materialDarkView.theme, isNot(core.MermaidTheme.darkTheme));
    expect(
      materialDarkView.theme!.background.value,
      const Color(0xff101214).toARGB32(),
    );
    expect(materialDarkView.theme!.primaryColor.value, 0xff174a7e);
    expect(find.byTooltip('Use native Mermaid theme'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('material-theme-toggle')));
    await tester.pumpAndSettle();

    expect(
      tester.widget<MermaidView>(find.byType(MermaidView)).theme,
      core.MermaidTheme.darkTheme,
    );
    expect(find.byTooltip('Use Material theme bridge'), findsOneWidget);
  });

  testWidgets('a view reset fits a new sample; an edit keeps the zoom', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const first = 'flowchart LR\n  A --> B';
    const edited = 'flowchart LR\n  A --> B --> C';
    const next = 'flowchart TD\n  X --> Y\n  Y --> Z';
    Matrix4 transform() => tester
        .widget<InteractiveViewer>(find.byType(InteractiveViewer))
        .transformationController!
        .value
        .clone();
    Future<void> show(String source, int resets) async {
      await tester.pumpWidget(
        MaterialThemeDemo(source: source, viewResets: resets),
      );
      await tester.pumpAndSettle();
    }

    // The fitted view of [next] in a fresh demo, for comparison.
    await show(next, 0);
    final fittedNext = transform();
    await tester.pumpWidget(const SizedBox());

    await show(first, 0);
    final fittedFirst = transform();
    await tester.tap(find.byTooltip('Zoom in'));
    await tester.pumpAndSettle();
    final zoomed = transform();
    expect(zoomed, isNot(fittedFirst));

    // An edit (no reset) keeps the user's zoom.
    await show(edited, 0);
    expect(transform(), zoomed);

    // Another sample (reset) is fitted as if it were shown first.
    await show(next, 1);
    expect(transform(), fittedNext);
  });
}
