import 'package:flutify_app/l10n/l10n.dart';
import 'package:flutify_app/ui/screens/settings/widgets/frame_rate_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Frame rate tile: discrete presets only (no slider), full labels with
/// the fps unit, and a stored non-preset value kept on Custom untouched.
void main() {
  Widget host({required int value, required ValueChanged<int> onChanged}) {
    return MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: FrameRateTile(value: value, onChanged: onChanged),
      ),
    );
  }

  Future<void> pumpTile(
    WidgetTester tester, {
    required int value,
    required ValueChanged<int> onChanged,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(host(value: value, onChanged: onChanged));
    await tester.pump();
  }

  testWidgets('shows only the discrete presets, with no slider', (
    tester,
  ) async {
    await pumpTile(tester, value: 0, onChanged: (_) {});
    expect(find.byType(Slider), findsNothing);
    // Full labels with the fps unit, nothing truncated away.
    for (final label in [
      '跟随屏幕',
      '165 fps',
      '144 fps',
      '120 fps',
      '90 fps',
      '60 fps',
      '自定义',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping a preset reports that preset value', (tester) async {
    final picked = <int>[];
    await pumpTile(tester, value: 0, onChanged: picked.add);
    await tester.tap(find.text('120 fps'));
    await tester.pump();
    expect(picked, [120]);

    await tester.tap(find.text('跟随屏幕'));
    await tester.pump();
    expect(picked, [120, 0]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a stored non-preset value lands on Custom and is kept', (
    tester,
  ) async {
    final picked = <int>[];
    await pumpTile(tester, value: 97, onChanged: picked.add);
    // The actual stored value is shown under the rows.
    expect(find.text('自定义: 97 fps'), findsOneWidget);
    // Tapping Custom must not overwrite the stored value.
    await tester.tap(find.text('自定义'));
    await tester.pump();
    expect(picked, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
