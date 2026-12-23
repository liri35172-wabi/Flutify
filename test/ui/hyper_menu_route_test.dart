import 'package:flutify_app/models/appearance.dart';
import 'package:flutify_app/theme/flutify_tokens.dart';
import 'package:flutify_app/ui/widgets/hyper_surface.dart';
import 'package:flutify_app/ui/widgets/menu/desktop_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Soft glass popup menu: the selected value is returned as usual; when it
/// doesn't fit, it sticks to the bottom or flips above the anchor per
/// miuix's rules.
void main() {
  Future<void> pump(
    WidgetTester tester, {
    required Alignment alignment,
    required ValueChanged<int?> onResult,
  }) async {
    await tester.binding.setSurfaceSize(const Size(800, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final tokens = FlutifyTokens.from(
      const AppearanceSettings(glassMaterial: GlassMaterial.hyper),
      const Color(0xFF1ED760),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: [tokens]),
        home: Scaffold(
          body: Align(
            alignment: alignment,
            child: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  onResult(
                    await DesktopMenu.show<int>(
                      context,
                      DesktopMenu.anchorOf(context),
                      [
                        for (var i = 0; i < 6; i++)
                          DesktopMenu.item(i, Icons.star, 'item $i'),
                      ],
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  // Fork de-glass: tokens force hyperMaterial off, so DesktopMenu now uses
  // the Material popup menu instead of HyperMenuRoute. The menu surface is
  // the smallest Material ancestor of the first item that also contains
  // the last item.
  Rect menuRect(WidgetTester tester) {
    final last = tester.getCenter(find.text('item 5'));
    final candidates =
        tester
            .widgetList<Material>(
              find.ancestor(
                of: find.text('item 0'),
                matching: find.byType(Material),
              ),
            )
            .map((m) => tester.getRect(find.byWidget(m)))
            .where((rect) => rect.contains(last))
            .toList()
          ..sort((a, b) => (a.width * a.height).compareTo(b.width * b.height));
    expect(candidates, isNotEmpty);
    return candidates.first;
  }

  testWidgets('selecting an item returns its value and closes the menu', (
    tester,
  ) async {
    int? result;
    await pump(
      tester,
      alignment: Alignment.topLeft,
      onResult: (v) => result = v,
    );
    await tester.tap(find.text('open'));
    await settle(tester);
    expect(find.text('item 3'), findsOneWidget);

    await tester.tap(find.text('item 3'));
    await settle(tester);
    expect(result, 3);
    expect(find.text('item 3'), findsNothing);
  });

  testWidgets('opens inside the screen from the top-left anchor', (
    tester,
  ) async {
    await pump(tester, alignment: Alignment.topLeft, onResult: (_) {});
    await tester.tap(find.text('open'));
    await settle(tester);
    final surface = menuRect(tester);
    expect(surface.left, greaterThanOrEqualTo(0));
    expect(surface.top, greaterThanOrEqualTo(0));
    expect(surface.right, lessThanOrEqualTo(800));
    expect(surface.bottom, lessThanOrEqualTo(600));
    expect(surface.contains(tester.getCenter(find.text('item 0'))), isTrue);
    expect(surface.contains(tester.getCenter(find.text('item 5'))), isTrue);
  });

  testWidgets('stays inside the screen from the bottom-right anchor', (
    tester,
  ) async {
    await pump(tester, alignment: Alignment.bottomRight, onResult: (_) {});
    await tester.tap(find.text('open'));
    await settle(tester);
    final surface = menuRect(tester);
    expect(surface.left, greaterThanOrEqualTo(0));
    expect(surface.top, greaterThanOrEqualTo(0));
    expect(surface.right, lessThanOrEqualTo(800));
    expect(surface.bottom, lessThanOrEqualTo(600));
    expect(surface.contains(tester.getCenter(find.text('item 0'))), isTrue);
    expect(surface.contains(tester.getCenter(find.text('item 5'))), isTrue);
  });

  test('blur values are LM radii, not gaussian sigmas', () {
    expect(HyperBlendSurface.blurSigma(60), moreOrLessEquals(6.75));
    expect(HyperBlendSurface.blurSigma(100), moreOrLessEquals(11.25));
  });
}
