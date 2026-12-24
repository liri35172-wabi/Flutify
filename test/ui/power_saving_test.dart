import 'package:flutify_app/models/appearance.dart';
import 'package:flutify_app/theme/flutify_tokens.dart';
import 'package:flutify_app/ui/widgets/liquid_glass.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AppearanceSettings performance fields', () {
    test('default to full effects', () {
      const d = AppearanceSettings.defaults;
      expect(d.powerSaving, isFalse);
    });

    test('round-trip through JSON keeps every setting', () {
      const s = AppearanceSettings(
        powerSaving: true,
        reduceMotion: true,
        increaseContrast: true,
        fontScale: 1.1,
      );
      final back = AppearanceSettings.fromJson(s.toJson());
      expect(back, s);
      expect(back.toJson(), isNot(contains('frameRateLimit')));
    });

    test('an old saved frame rate cap migrates away, others stay', () {
      // Saved by the removed frame-rate setting, in every shape it took:
      // a preset, a slider value, an out-of-range number, even a bad type.
      // Loading must not fail, the stale key must not come back, and the
      // settings saved alongside it must survive untouched.
      for (final stale in [0, 60, 97, 999, '60']) {
        final back = AppearanceSettings.fromJson({
          'frameRateLimit': stale,
          'powerSaving': true,
          'reduceMotion': true,
          'increaseContrast': true,
          'fontScale': 1.1,
        });
        expect(
          back,
          const AppearanceSettings(
            powerSaving: true,
            reduceMotion: true,
            increaseContrast: true,
            fontScale: 1.1,
          ),
          reason: 'stale frameRateLimit=$stale',
        );
        expect(back.toJson(), isNot(contains('frameRateLimit')));
      }
      expect(
        AppearanceSettings.fromJson({'powerSaving': 1}).powerSaving,
        isFalse,
      );
    });
  });

  testWidgets(
    'power saving glass skips the backdrop blur but keeps its shape',
    (tester) async {
      final tokens = FlutifyTokens.from(
        const AppearanceSettings(powerSaving: true),
        const Color(0xFF1ED760),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: [tokens]),
          home: const Center(
            child: LiquidGlass(child: SizedBox(width: 120, height: 48)),
          ),
        ),
      );
      expect(find.byType(BackdropFilter), findsNothing);
      expect(tester.getSize(find.byType(LiquidGlass)), const Size(120, 48));
    },
  );
}
