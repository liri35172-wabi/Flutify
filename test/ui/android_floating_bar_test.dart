import 'package:flutify_app/core/utils/artwork_palette.dart';
import 'package:flutify_app/main.dart';
import 'package:flutify_app/models/appearance.dart';
import 'package:flutify_app/models/playback_context.dart';
import 'package:flutify_app/models/track.dart';
import 'package:flutify_app/providers/appearance_provider.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/services/eme/eme_player.dart';
import 'package:flutify_app/services/spotify_api_service.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/ui/screens/main_shell.dart';
import 'package:flutify_app/ui/shell/mobile/android_floating_bar.dart';
import 'package:flutify_app/ui/shell/mobile/mobile_bottom_bar.dart';
import 'package:flutify_app/ui/widgets/mini_player.dart';
import 'package:flutify_app/ui/widgets/player_controls.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_glass/hyper_ui.dart' show HyperBottomBar;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_audio_player_service.dart';
import '../fakes/fake_track_audio_source.dart';

/// Fork: glass is removed app-wide, so FlutifyTokens.from forces
/// hyperMaterial off. AndroidFloatingBar.enabled is therefore false on
/// every platform and MobileBottomBar always falls back to the solid
/// navigation pill + mini player, whatever glass material was stored.
/// The FloatingBarFold scroll logic below is upstream's and is kept.
void main() {
  const tracks = [
    SpotifyTrack(id: 'synthetic-1', name: 'Synthetic One', durationMs: 180000),
    SpotifyTrack(id: 'synthetic-2', name: 'Synthetic Two', durationMs: 200000),
  ];

  // The platform override must be reset before the test body ends, or the
  // framework reports an unrestored debug variable
  void shellTest(String description, Future<void> Function(WidgetTester) body) {
    testWidgets(description, (tester) async {
      try {
        await body(tester);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> pumpShell(
    WidgetTester tester, {
    TargetPlatform platform = TargetPlatform.android,
    bool playing = true,
  }) async {
    debugDefaultTargetPlatformOverride = platform;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    tester.view.padding = const FakeViewPadding(bottom: 34);
    tester.view.viewPadding = const FakeViewPadding(bottom: 34);
    addTearDown(tester.view.reset);
    ArtworkPalette.enabled = false;

    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.init();
    await tester.pumpWidget(
      FlutifyApp(
        storageService: storage,
        audioEngine: FakeAudioPlayerService(),
        emePlayer: EmePlayer(),
        spotifyApiService: SpotifyApiService(storage.auth),
        trackAudioLoader: FakeTrackAudioSource(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    final shell = tester.element(find.byType(MainShell));
    final appearance = shell.read<AppearanceProvider>();
    appearance.update(
      appearance.settings.copyWith(glassMaterial: GlassMaterial.hyper),
    );
    await tester.pump();
    if (playing) {
      await shell.read<PlaybackProvider>().playTrack(
        tracks.first,
        contextQueue: tracks,
        context: const PlaybackContext.playlist(
          'Synthetic Mix',
          uri: 'spotify:playlist:synthetic',
        ),
      );
    }
    await settle(tester);
  }

  FloatingBarFold fold(WidgetTester tester) =>
      tester.widget<MobileBottomBar>(find.byType(MobileBottomBar)).fold!;

  Rect rectOf(WidgetTester tester, String key) =>
      tester.getRect(find.byKey(ValueKey(key)));

  // The spring settles within tolerance of the target, not exactly on it
  void expectRect(Rect actual, Rect expected) {
    for (final (a, e) in [
      (actual.left, expected.left),
      (actual.top, expected.top),
      (actual.right, expected.right),
      (actual.bottom, expected.bottom),
    ]) {
      expect(a, closeTo(e, 0.5), reason: '$actual vs $expected');
    }
  }

  Finder heart() => find.descendant(
    of: find.byType(MiniPlayer),
    matching: find.byType(LikeButton),
  );

  Rect navRect(WidgetTester tester) =>
      tester.getRect(find.byType(NavigationBar));

  int selectedIndex(WidgetTester tester) => tester
      .widget<MobileBottomBar>(find.byType(MobileBottomBar))
      .selectedIndex;

  Finder navDestination(String label) => find.descendant(
    of: find.byType(NavigationBar),
    matching: find.text(label),
  );

  shellTest('fork: 选柔光玻璃也回退实色底栏，迷你播放器在导航药丸之上', (tester) async {
    await pumpShell(tester);
    expect(find.byType(AndroidFloatingBar), findsNothing);
    expect(find.byType(HyperBottomBar), findsNothing);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(MiniPlayer), findsOneWidget);
    expect(find.byKey(const ValueKey('floating-bar-nav')), findsNothing);
    expect(find.byKey(const ValueKey('floating-bar-player')), findsNothing);
    expect(find.byKey(const ValueKey('floating-bar-search')), findsNothing);
    expect(
      find.descendant(
        of: find.byType(MobileBottomBar),
        matching: find.byType(BackdropFilter),
      ),
      findsNothing,
      reason: 'the fork bottom bar has no glass blur',
    );

    final nav = navRect(tester);
    expect(nav.left, closeTo(20, 0.5));
    expect(nav.right, closeTo(390 - 20, 0.5));
    expect(nav.height, closeTo(64, 0.5));
    expect(nav.bottom, closeTo(844 - 46, 0.5));
    final player = rectOf(tester, 'mini-player-pill');
    expect(player.height, greaterThan(40));
    expect(player.bottom, lessThan(nav.top));
    expect(
      find.byKey(const ValueKey('mini-player-expansion-source')),
      findsOneWidget,
    );
    for (final label in ['主页', '搜索', '音乐库']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(heart(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  shellTest('fork: fold 置真也不收起底栏，标签和爱心都还在', (tester) async {
    await pumpShell(tester);
    final navBefore = navRect(tester);
    final playerBefore = rectOf(tester, 'mini-player-pill');

    fold(tester).value = true;
    await settle(tester);
    expectRect(navRect(tester), navBefore);
    expectRect(rectOf(tester, 'mini-player-pill'), playerBefore);
    expect(find.text('主页'), findsOneWidget);
    expect(find.byKey(const ValueKey('floating-bar-search')), findsNothing);
    expect(heart(), findsOneWidget);

    fold(tester).value = false;
    await settle(tester);
    expectRect(navRect(tester), navBefore);
    expect(find.text('主页'), findsOneWidget);
    expect(heart(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  shellTest('fork: 点导航直接切 Tab', (tester) async {
    await pumpShell(tester);
    expect(selectedIndex(tester), 0);

    await tester.tap(navDestination('音乐库'));
    await settle(tester);
    expect(selectedIndex(tester), 2);

    await tester.tap(navDestination('搜索'));
    await settle(tester);
    expect(selectedIndex(tester), 1);

    await tester.tap(navDestination('主页'));
    await settle(tester);
    expect(selectedIndex(tester), 0);
    expect(tester.takeException(), isNull);
  });

  shellTest('fork: 横向拖动导航不切换 Tab，也没有胶囊浮起动画', (tester) async {
    await pumpShell(tester);
    await tester.tap(navDestination('音乐库'));
    await settle(tester);
    expect(selectedIndex(tester), 2);
    expect(find.byKey(const ValueKey('floating-bar-lens')), findsNothing);

    final nav = navRect(tester);
    final gesture = await tester.startGesture(
      nav.centerRight - const Offset(40, 0),
    );
    await gesture.moveBy(const Offset(-120, 0));
    await tester.pump();
    expect(find.byKey(const ValueKey('floating-bar-lens')), findsNothing);
    await gesture.up();
    await settle(tester);
    expect(selectedIndex(tester), 2);
    expect(tester.takeException(), isNull);
  });

  shellTest('fork: 没有曲目时只有导航药丸', (tester) async {
    await pumpShell(tester, playing: false);
    expect(find.byType(AndroidFloatingBar), findsNothing);
    expect(find.byType(HyperBottomBar), findsNothing);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byKey(const ValueKey('mini-player-pill')), findsNothing);
    expect(find.byKey(const ValueKey('floating-bar-player')), findsNothing);
    expect(navRect(tester).bottom, closeTo(844 - 46, 0.5));
    for (final label in ['主页', '搜索', '音乐库']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  shellTest('fork: 系统字体调大时迷你播放器里的歌名和艺人不出胶囊', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpShell(tester);
    expect(tester.takeException(), isNull);

    final player = rectOf(tester, 'mini-player-pill');
    final texts = find.descendant(
      of: find.byKey(const ValueKey('mini-player-pill')),
      matching: find.byType(RichText),
    );
    expect(texts, findsWidgets);
    for (final e in texts.evaluate()) {
      final r = tester.getRect(find.byWidget(e.widget).first);
      expect(r.bottom, lessThanOrEqualTo(player.bottom + 0.5), reason: '$r');
      expect(r.top, greaterThanOrEqualTo(player.top - 0.5), reason: '$r');
    }
  });

  shellTest('fork: iOS 也用实色导航药丸', (tester) async {
    await pumpShell(tester, platform: TargetPlatform.iOS);
    expect(find.byType(AndroidFloatingBar), findsNothing);
    expect(find.byType(HyperBottomBar), findsNothing);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final platform in [
    TargetPlatform.windows,
    TargetPlatform.macOS,
    TargetPlatform.linux,
  ]) {
    shellTest('$platform 窄窗口也回退实色底栏：无悬浮收放，点按切 Tab', (tester) async {
      await pumpShell(tester, platform: platform);
      expect(find.byType(AndroidFloatingBar), findsNothing);
      expect(find.byType(HyperBottomBar), findsNothing);
      expect(find.byType(NavigationBar), findsOneWidget);

      final openNav = navRect(tester);
      fold(tester).value = true;
      await settle(tester);
      expectRect(navRect(tester), openNav);
      expect(find.byKey(const ValueKey('floating-bar-search')), findsNothing);
      expect(find.byKey(const ValueKey('floating-bar-lens')), findsNothing);

      fold(tester).value = false;
      await settle(tester);
      expectRect(navRect(tester), openNav);

      await tester.tap(navDestination('音乐库'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(selectedIndex(tester), 2);
      expect(find.byKey(const ValueKey('floating-bar-lens')), findsNothing);
      await settle(tester);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('桌面鼠标滚轮多次小步向下滚动也能累积触发收起，回到顶部展开', (tester) async {
    final fold = FloatingBarFold();
    addTearDown(fold.dispose);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: NotificationListener<ScrollNotification>(
          onNotification: fold.handle,
          child: ListView.builder(
            controller: controller,
            itemCount: 100,
            itemBuilder: (_, i) => SizedBox(height: 60, child: Text('$i')),
          ),
        ),
      ),
    );
    final center = tester.getCenter(find.byType(ListView));
    for (var i = 0; i < 3; i++) {
      tester.binding.handlePointerEvent(
        PointerScrollEvent(position: center, scrollDelta: const Offset(0, 15)),
      );
      await tester.pump();
    }
    expect(fold.value, isTrue);

    controller.jumpTo(0);
    await tester.pump();
    expect(fold.value, isFalse);
  });

  testWidgets('滚动驱动收放：往下读收起，往回滚保持收起，回到顶部才展开', (tester) async {
    final fold = FloatingBarFold();
    addTearDown(fold.dispose);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: NotificationListener<ScrollNotification>(
          onNotification: fold.handle,
          child: ListView.builder(
            controller: controller,
            itemCount: 100,
            itemBuilder: (_, i) => SizedBox(height: 60, child: Text('$i')),
          ),
        ),
      ),
    );
    await tester.drag(find.byType(ListView), const Offset(0, -10));
    await tester.pump();
    expect(fold.value, isFalse, reason: '抖动不收起');
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pump();
    expect(fold.value, isTrue);
    await tester.drag(find.byType(ListView), const Offset(0, 100));
    await tester.pump();
    expect(fold.value, isTrue, reason: '往回滚但没到顶，保持收起');
    controller.jumpTo(0);
    await tester.pump();
    expect(fold.value, isFalse);
  });

  testWidgets('惯性滚动中手动展开，这次滚动不再收回去；下一次往下滚才收起', (tester) async {
    final fold = FloatingBarFold();
    addTearDown(fold.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: NotificationListener<ScrollNotification>(
          onNotification: fold.handle,
          child: ListView.builder(
            itemCount: 500,
            itemBuilder: (_, i) => SizedBox(height: 60, child: Text('$i')),
          ),
        ),
      ),
    );
    await tester.fling(find.byType(ListView), const Offset(0, -400), 4000);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(fold.value, isTrue);

    fold.expand();
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(fold.value, isFalse, reason: '惯性还在走，但不再收起');
    await tester.pumpAndSettle();

    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pump();
    expect(fold.value, isTrue);
  });
}
