import 'dart:async';
import 'package:flutify_app/models/appearance.dart';
import 'package:flutify_app/theme/flutify_tokens.dart';
import 'package:flutify_app/ui/widgets/app_button.dart';
import 'package:flutify_app/ui/widgets/app_modal.dart';
import 'package:flutify_app/ui/widgets/app_switch.dart';
import 'package:flutify_app/ui/widgets/flutify_dialog.dart';
import 'package:flutify_app/ui/widgets/hyper_surface.dart';
import 'package:flutify_app/ui/widgets/toast/app_toast.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_glass/hyper_ui.dart' show HySwitch, Pressable;
import 'package:material_3_expressive/material_3_expressive.dart';

/// Runs the same set of entry points under both materials: MD3E must be
/// unchanged, and soft glass replaces everything with blended blur
/// surfaces.
void main() {
  Future<BuildContext> pump(WidgetTester tester, GlassMaterial material) async {
    late BuildContext captured;
    final tokens = FlutifyTokens.from(
      AppearanceSettings(glassMaterial: material),
      const Color(0xFF1ED760),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: [tokens]),
        home: Scaffold(
          body: Builder(
            builder: (context) {
              captured = context;
              return Center(child: AppSwitch(value: true, onChanged: (_) {}));
            },
          ),
        ),
      ),
    );
    return captured;
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Widget dialog(BuildContext context) => FlutifyDialog(
    title: 'title',
    actions: [
      AppButton.text(
        onPressed: () => Navigator.pop(context, 'cancel'),
        child: const Text('cancel'),
      ),
      AppButton.filled(
        onPressed: () => Navigator.pop(context, 'ok'),
        child: const Text('ok'),
      ),
    ],
  );

  testWidgets('MD3E 保持原来的控件', (tester) async {
    final context = await pump(tester, GlassMaterial.liquid);
    expect(find.byType(M3ESwitch), findsOneWidget);

    unawaited(showAppDialog<String>(context: context, builder: dialog));
    await settle(tester);
    expect(find.byType(HyperBlendSurface), findsNothing);
    expect(find.byType(M3EButton), findsNWidgets(2));
    Navigator.of(context, rootNavigator: true).pop();
    await settle(tester);

    unawaited(
      showAppBottomSheet<void>(
        context: context,
        builder: (_) => const Text('sheet'),
      ),
    );
    await settle(tester);
    expect(find.text('sheet'), findsOneWidget);
    expect(find.byType(HyperBlendSurface), findsNothing);
    Navigator.of(context, rootNavigator: true).pop();
    await settle(tester);

    AppToast.show(context, 'toast');
    await settle(tester);
    expect(find.byType(ToastContent), findsOneWidget);
    expect(find.byType(HyperBlendSurface), findsNothing);
  });

  // Fork: glass is removed app-wide, so FlutifyTokens.from ignores the
  // stored glass material (hyperMaterial is always false) and even a
  // "hyper" preference gets the MD3E controls.
  testWidgets('fork: 选了柔光玻璃也回退到 MD3E 控件', (tester) async {
    final context = await pump(tester, GlassMaterial.hyper);
    expect(find.byType(HySwitch), findsNothing);
    expect(find.byType(M3ESwitch), findsOneWidget);

    final result = showAppDialog<String>(context: context, builder: dialog);
    await settle(tester);
    expect(find.byType(HyperBlendSurface), findsNothing);
    expect(find.byType(Pressable), findsNothing);
    expect(find.byType(M3EButton), findsNWidgets(2));
    await tester.tap(find.text('ok'));
    await settle(tester);
    expect(await result, 'ok');
    expect(find.byType(HyperBlendSurface), findsNothing);

    unawaited(
      showAppBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (_) => const Text('sheet'),
      ),
    );
    await settle(tester);
    expect(find.text('sheet'), findsOneWidget);
    expect(find.byType(HyperBlendSurface), findsNothing);
    Navigator.of(context, rootNavigator: true).pop();
    await settle(tester);

    var acted = false;
    AppToast.show(
      context,
      'toast',
      actionLabel: 'act',
      onAction: () => acted = true,
    );
    await settle(tester);
    expect(find.byType(ToastContent), findsOneWidget);
    expect(find.byType(HyperBlendSurface), findsNothing);
    await tester.tap(find.text('act'));
    await settle(tester);
    expect(acted, isTrue);
  });

  // Fork: with no glass there is no primary promotion either; both dialog
  // actions stay ordinary M3E text buttons.
  testWidgets('fork: 没有实色按钮时确认按钮也不提成主按钮', (tester) async {
    final context = await pump(tester, GlassMaterial.hyper);
    unawaited(
      showAppDialog<void>(
        context: context,
        builder: (_) => FlutifyDialog(
          title: 'title',
          actions: [
            AppButton.text(onPressed: () {}, child: const Text('cancel')),
            AppButton.text(onPressed: () {}, child: const Text('sign out')),
          ],
        ),
      ),
    );
    await settle(tester);
    expect(find.byType(Pressable), findsNothing);
    expect(find.byType(M3EButton), findsNWidgets(2));
    expect(
      find.widgetWithText(M3EButton, 'sign out'),
      findsOneWidget,
      reason: 'confirm stays an M3EButton, not a promoted Pressable',
    );
    expect(find.widgetWithText(M3EButton, 'cancel'), findsOneWidget);
  });
}
