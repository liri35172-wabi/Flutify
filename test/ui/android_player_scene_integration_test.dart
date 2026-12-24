import 'package:flutify_app/core/utils/artwork_palette.dart';
import 'package:flutify_app/main.dart';
import 'package:flutify_app/models/album.dart';
import 'package:flutify_app/models/artist.dart';
import 'package:flutify_app/models/lyrics.dart';
import 'package:flutify_app/models/track.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/providers/preferences_provider.dart';
import 'package:flutify_app/services/eme/eme_player.dart';
import 'package:flutify_app/services/lyrics/lyrics_translation.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/ui/screens/detail/album_detail_screen.dart';
import 'package:flutify_app/ui/screens/detail/artist_detail_screen.dart';
import 'package:flutify_app/ui/screens/main_shell.dart';
import 'package:flutify_app/ui/screens/player/android_player_scene.dart';
import 'package:flutify_app/ui/screens/player/full_player_sheet.dart';
import 'package:flutify_app/ui/screens/player/lyrics/current_lyrics_preview.dart';
import 'package:flutify_app/ui/screens/player/lyrics/lyric_line_view.dart';
import 'package:flutify_app/ui/screens/player/lyrics/lyrics_translation_controls.dart';
import 'package:flutify_app/ui/screens/player/lyrics/lyrics_view.dart';
import 'package:flutify_app/ui/screens/player/player_expansion.dart';
import 'package:flutify_app/ui/screens/player/player_song_info.dart';
import 'package:flutify_app/ui/screens/player/widgets/swipeable_artwork.dart';
import 'package:flutify_app/ui/widgets/mini_player.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_audio_player_service.dart';
import '../fakes/fake_spotify_api_service.dart';
import '../fakes/fake_track_audio_source.dart';

const _track = SpotifyTrack(
  id: 'scene-track',
  name: 'A Long Song Name For The New Lyrics Control Card',
  artists: [SpotifyArtist(id: 'scene-artist', name: 'A Realistic Artist Name')],
  durationMs: 180000,
);

const _trackWithAlbum = SpotifyTrack(
  id: 'scene-track',
  name: 'A Long Song Name For The New Lyrics Control Card',
  artists: [SpotifyArtist(id: 'scene-artist', name: 'A Realistic Artist Name')],
  album: SpotifyAlbum(
    id: 'scene-album',
    name: 'A Test Album',
    albumType: 'album',
    totalTracks: 9,
  ),
  durationMs: 180000,
);

Future<void> _frames(WidgetTester tester, [int count = 8]) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<PlaybackProvider> _open(
  WidgetTester tester, {
  double width = 390,
  bool withTranslation = false,
  SpotifyTrack track = _track,
}) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.android;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  final palette = ArtworkPalette.enabled;
  ArtworkPalette.enabled = false;
  addTearDown(() => ArtworkPalette.enabled = palette);
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final storage = await StorageService.init();
  await tester.pumpWidget(
    FlutifyApp(
      storageService: storage,
      audioEngine: FakeAudioPlayerService(),
      emePlayer: EmePlayer(),
      spotifyApiService: FakeSpotifyApiService(
        storage.auth,
        lyricsById: {
          track.id: SpotifyLyrics(
            language: 'en',
            lines: List.generate(
              30,
              (i) => LyricLine(
                startTimeMs: i * 4000,
                words: 'A line of lyrics number $i',
                translation: withTranslation ? '第 $i 行歌词译文' : '',
              ),
            ),
          ),
        },
      ),
      trackAudioLoader: FakeTrackAudioSource(),
    ),
  );
  await _frames(tester);
  final playback = tester
      .element(find.byType(MainShell))
      .read<PlaybackProvider>();
  await playback.playTrack(track, contextQueue: [track]);
  await _frames(tester);
  await tester.tap(find.byType(MiniPlayer));
  await _frames(tester);
  return playback;
}

void main() {
  for (final autoTranslate in [true, false]) {
    testWidgets('Android restores translated lyrics after artwork round trips '
        '(auto: $autoTranslate)', (tester) async {
      await _open(tester, withTranslation: true);
      final player = find.byType(FullPlayerSheet);
      final preferences = tester.element(player).read<PreferencesProvider>();
      preferences.update(
        preferences.prefs.copyWith(lyricsAutoTranslate: autoTranslate),
      );
      await _frames(tester);
      // Fork: the cover preview enters lyrics; translation lives in the
      // bottom bar as a toggle with no on/off indication.
      final lyricsPreview = find.descendant(
        of: player,
        matching: find.byType(CurrentLyricsPreview),
      );
      final translationButton = find.byType(LyricsTranslationToggle);
      final translationIcon = find.descendant(
        of: translationButton,
        matching: find.byType(IconButton),
      );
      await tester.tap(lyricsPreview);
      await _frames(tester);
      if (!autoTranslate) {
        expect(find.text('第 0 行歌词译文'), findsNothing);
        await tester.tap(translationButton);
        await _frames(tester);
      }
      final controller = tester
          .element(translationButton)
          .read<LyricsTranslationController>();
      final translations = controller.lines;
      expect(find.text('第 0 行歌词译文'), findsOneWidget);

      // Round-trip through the small cover twice (a second remount with an
      // unchanged shared translation controller); the fork has no footer
      // lyrics toggle, so re-entry is through the cover preview.
      for (var roundTrip = 0; roundTrip < 2; roundTrip++) {
        final cover = find.descendant(
          of: player,
          matching: find.byType(PlayerArtworkHero),
        );
        await tester.tapAt(tester.getCenter(cover));
        await _frames(tester);
        expect(find.byType(LyricsView), findsNothing);
        await tester.tap(lyricsPreview);
        await _frames(tester);

        expect(controller.lines, same(translations));
        // Fork: the translation toggle never shows an on/off indication.
        expect(tester.widget<IconButton>(translationIcon).isSelected, isFalse);
        expect(find.text('第 0 行歌词译文'), findsOneWidget);
        expect(
          tester
              .widget<LyricLineView>(find.byType(LyricLineView).first)
              .translationProgress,
          1,
        );
      }

      // An explicit cancellation must also survive a round trip, even when
      // automatic translation is enabled in preferences.
      await tester.tap(translationButton);
      await _frames(tester);
      await tester.tapAt(
        tester.getCenter(
          find.descendant(of: player, matching: find.byType(PlayerArtworkHero)),
        ),
      );
      await _frames(tester);
      expect(find.byType(LyricsView), findsNothing);
      await tester.tap(lyricsPreview);
      await _frames(tester);
      expect(tester.widget<IconButton>(translationIcon).isSelected, isFalse);
      expect(find.text('第 0 行歌词译文'), findsNothing);
      await tester.tap(translationButton);
      await _frames(tester);
      expect(find.text('第 0 行歌词译文'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await _frames(tester);
      debugDefaultTargetPlatformOverride = null;
    });
  }

  testWidgets(
    'Android never mounts the old floating translation chip while leaving lyrics',
    (tester) async {
      await _open(tester, withTranslation: true);
      final player = find.byType(FullPlayerSheet);
      await tester.tap(
        find.descendant(
          of: player,
          matching: find.byType(CurrentLyricsPreview),
        ),
      );
      await _frames(tester);
      expect(find.byType(LyricsTranslationToggle), findsOneWidget);
      expect(find.byType(LyricsTranslationButton), findsNothing);
      final cover = find.descendant(
        of: player,
        matching: find.byType(PlayerArtworkHero),
      );
      await tester.tapAt(tester.getCenter(cover));
      // Mid-transition (well inside the 640ms toolbar flight): the old
      // floating chip must not remount over the incoming artwork page.
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(LyricsTranslationButton), findsNothing);
      await _frames(tester);
      expect(find.byType(LyricsView), findsNothing);
      expect(find.byType(LyricsTranslationButton), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await _frames(tester);
      debugDefaultTargetPlatformOverride = null;
    },
  );

  for (final width in [320.0, 390.0, 430.0]) {
    testWidgets('Android lyrics share the cover and keep the card low at $width', (
      tester,
    ) async {
      final playback = await _open(tester, width: width);
      final player = find.byType(FullPlayerSheet);
      await tester.tap(
        find.descendant(
          of: player,
          matching: find.byType(CurrentLyricsPreview),
        ),
      );
      await _frames(tester);
      final hero = find.descendant(
        of: player,
        matching: find.byType(PlayerArtworkHero),
      );
      expect(hero, findsOneWidget);
      expect(tester.getSize(hero).width, inInclusiveRange(56, 64));
      final card = tester.getRect(
        find.byKey(const ValueKey('lyrics-control-card')),
      );
      final translation = tester.getRect(find.byType(LyricsTranslationToggle));
      expect(card.bottom, greaterThan(800));
      // Fork: translation sits in the footer row, not on a floating chip.
      expect(translation.center.dy, greaterThan(card.center.dy));
      expect(find.byType(LyricsTranslationButton), findsNothing);
      final lyricsState = tester.state(find.byType(LyricsView));
      final translationController = tester
          .element(find.byType(LyricsTranslationToggle))
          .read<LyricsTranslationController>();
      await tester.pump(const Duration(seconds: 4));
      await _frames(tester, 5);
      expect(
        find.byType(LyricsTranslationToggle).hitTestable(),
        findsOneWidget,
      );
      expect(
        find.descendant(of: player, matching: find.byTooltip('歌词')),
        findsNothing,
        reason: 'the redundant lyrics-page footer entry stays absent',
      );
      expect(
        find
            .descendant(of: player, matching: find.byTooltip('队列'))
            .hitTestable(),
        findsOneWidget,
        reason: 'the queue control survives folding',
      );
      // Probe the blank strip after the last footer button (queue) instead
      // of the old device-to-lyrics gap, which the fork footer fills.
      final queueButton = tester.getRect(
        find.descendant(of: player, matching: find.byTooltip('队列')),
      );
      final footerRight = tester.getRect(player).right - 12;
      expect(footerRight, greaterThan(queueButton.right + 1));
      await tester.tapAt(Offset(queueButton.right + 6, queueButton.center.dy));
      await _frames(tester, 4);
      expect(
        tester.getRect(find.byKey(const ValueKey('lyrics-control-card'))),
        card,
      );
      expect(tester.state(find.byType(LyricsView)), same(lyricsState));
      expect(
        find.byType(LyricsTranslationToggle).hitTestable(),
        findsOneWidget,
        reason: 'the folded footer blank space still reveals the card',
      );
      await tester.pump(const Duration(seconds: 4));
      await _frames(tester, 5);
      playback.positionNotifier.value = const Duration(seconds: 24);
      await _frames(tester, 4);
      expect(
        find.byType(LyricsTranslationToggle).hitTestable(),
        findsOneWidget,
      );
      final scrollable = tester.state<ScrollableState>(
        find.descendant(
          of: find.byType(LyricsView),
          matching: find.byType(Scrollable),
        ),
      );
      final beforeUpwardSwipe = scrollable.position.pixels;
      await tester.dragFrom(const Offset(100, 300), const Offset(0, -60));
      await _frames(tester, 4);
      expect(scrollable.position.pixels, greaterThan(beforeUpwardSwipe));
      expect(
        find.byType(LyricsTranslationToggle).hitTestable(),
        findsOneWidget,
        reason:
            'the footer translation toggle remains available while browsing',
      );
      final beforeDownwardSwipe = scrollable.position.pixels;
      await tester.dragFrom(const Offset(100, 300), const Offset(0, 60));
      await _frames(tester, 4);
      expect(scrollable.position.pixels, lessThan(beforeDownwardSwipe));
      expect(
        find.byType(LyricsTranslationToggle).hitTestable(),
        findsOneWidget,
      );
      expect(tester.state(find.byType(LyricsView)), lyricsState);
      expect(
        tester
            .element(find.byType(LyricsTranslationToggle))
            .read<LyricsTranslationController>(),
        same(translationController),
      );
      final beforeActiveUpwardSwipe = scrollable.position.pixels;
      await tester.dragFrom(const Offset(100, 300), const Offset(0, -60));
      await _frames(tester, 5);
      expect(scrollable.position.pixels, greaterThan(beforeActiveUpwardSwipe));
      final foldedCard = tester.getRect(
        find.byKey(const ValueKey('lyrics-control-card')),
      );
      expect(foldedCard.top, greaterThan(card.top));
      expect(foldedCard.bottom, closeTo(card.bottom, 0.01));
      expect(
        find.byType(LyricsTranslationToggle).hitTestable(),
        findsOneWidget,
        reason:
            'the lower translation control remains available while the lyric card folds',
      );
      expect(tester.state(find.byType(LyricsView)), lyricsState);
      await tester.dragFrom(const Offset(100, 300), const Offset(0, 60));
      await _frames(tester, 4);
      expect(
        find.byType(LyricsTranslationToggle).hitTestable(),
        findsOneWidget,
      );
      expect(tester.state(find.byType(LyricsView)), lyricsState);
      expect(
        tester
            .element(find.byType(LyricsTranslationToggle))
            .read<LyricsTranslationController>(),
        same(translationController),
      );
      await tester.pump(const Duration(milliseconds: 3500));
      await _frames(tester, 5);
      expect(
        find.byType(LyricsTranslationToggle).hitTestable(),
        findsOneWidget,
        reason:
            'manual lyric browsing re-arms the next idle cycle without hiding the footer control',
      );
      playback.positionNotifier.value = const Duration(seconds: 32);
      await _frames(tester, 4);
      expect(
        find.byType(LyricsTranslationToggle).hitTestable(),
        findsOneWidget,
        reason: 'later playback updates must not wake the folded card',
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await _frames(tester);
      debugDefaultTargetPlatformOverride = null;
    });
  }

  testWidgets('large text and landscape keep lyrics and controls usable', (
    tester,
  ) async {
    await _open(tester);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
    tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 24);
    await tester.tap(find.byType(CurrentLyricsPreview));
    await _frames(tester);
    for (final size in [const Size(320, 560), const Size(844, 390)]) {
      tester.view.physicalSize = size;
      await _frames(tester);
      final card = tester.getRect(
        find.byKey(const ValueKey('lyrics-control-card')),
      );
      expect(card.bottom, lessThanOrEqualTo(size.height - 24));
      expect(tester.getSize(find.byType(LyricsView)).height, greaterThan(60));
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await _frames(tester);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets(
    'scene width cap follows the layout orientation, not the window',
    (tester) async {
      await _open(tester);
      await tester.tap(find.byType(CurrentLyricsPreview));
      await _frames(tester);
      final card = find.byKey(const ValueKey('lyrics-control-card'));

      // The window is wider than tall, but after capping at 960 it is narrower
      // than its height: the layout goes portrait, and content must still be
      // limited to 480 wide.
      tester.view.physicalSize = const Size(1100, 1000);
      await _frames(tester);
      expect(tester.getRect(card).width, lessThanOrEqualTo(480));
      expect(
        tester.getSize(find.byType(LyricsView)).width,
        lessThanOrEqualTo(480),
      );

      // True landscape: split left/right within the capped width, with the
      // control card narrowed on the right and lyrics on the left.
      tester.view.physicalSize = const Size(1100, 700);
      await _frames(tester);
      final landscapeCard = tester.getRect(card);
      final lyrics = tester.getRect(find.byType(LyricsView));
      expect(landscapeCard.width, lessThanOrEqualTo(360));
      expect(lyrics.right, lessThanOrEqualTo(landscapeCard.left));
      expect(landscapeCard.right, lessThanOrEqualTo(1100));

      // Back to narrow portrait: fills up to 480 again
      tester.view.physicalSize = const Size(390, 844);
      await _frames(tester);
      expect(tester.getRect(card).width, lessThanOrEqualTo(390));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await _frames(tester);
      debugDefaultTargetPlatformOverride = null;
    },
  );

  testWidgets('cover lyric preview shows three lines', (tester) async {
    await _open(tester);
    final preview = find.byType(CurrentLyricsPreview);
    expect(preview, findsOneWidget);
    // The centred window is previous / current / next: with the first line
    // active, rows 0-2 are in the window, so the third row must be present.
    for (final i in [1, 2]) {
      expect(
        find.descendant(
          of: preview,
          matching: find.text('A line of lyrics number $i'),
        ),
        findsOneWidget,
      );
    }
    // The fork preview type was turned down from 15 to 13.
    final secondLine = find.descendant(
      of: preview,
      matching: find.text('A line of lyrics number 2'),
    );
    expect(DefaultTextStyle.of(tester.element(secondLine)).style.fontSize, 13);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await _frames(tester);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('song info artist row opens the artist page', (tester) async {
    await _open(tester);
    // Fork page mode: swiping the cover right opens the song info page.
    await tester.drag(find.byType(SwipeableArtwork), const Offset(220, 0));
    await _frames(tester, 12);
    expect(find.byType(PlayerSongInfo), findsOneWidget);
    final artistRow = find.descendant(
      of: find.byType(PlayerSongInfo),
      matching: find.text('A Realistic Artist Name'),
    );
    expect(artistRow, findsOneWidget);
    // The track carries no artist image, so the avatar is the clean
    // initial-letter placeholder, never the dark music-note cover art.
    expect(
      find.descendant(
        of: find.byType(PlayerSongInfo),
        matching: find.text('A'),
      ),
      findsOneWidget,
    );
    await tester.tap(artistRow);
    await _frames(tester, 12);
    expect(find.byType(ArtistDetailScreen), findsOneWidget);
    expect(
      tester
          .widget<ArtistDetailScreen>(find.byType(ArtistDetailScreen))
          .artist
          .id,
      'scene-artist',
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await _frames(tester);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('song info album row opens the album page', (tester) async {
    await _open(tester, track: _trackWithAlbum);
    await tester.drag(find.byType(SwipeableArtwork), const Offset(220, 0));
    await _frames(tester, 12);
    expect(find.byType(PlayerSongInfo), findsOneWidget);
    final albumRow = find.descendant(
      of: find.byType(PlayerSongInfo),
      matching: find.text('A Test Album'),
    );
    expect(albumRow, findsOneWidget);
    await tester.tap(albumRow);
    await _frames(tester, 12);
    expect(find.byType(AlbumDetailScreen), findsOneWidget);
    expect(
      tester.widget<AlbumDetailScreen>(find.byType(AlbumDetailScreen)).album.id,
      'scene-album',
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await _frames(tester);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('leaving lyrics slides inside its clip then settles invisible', (
    tester,
  ) async {
    await _open(tester);
    AndroidPlayerScene scene() =>
        tester.widget<AndroidPlayerScene>(find.byType(AndroidPlayerScene));
    await tester.flingFrom(const Offset(24, 300), const Offset(-260, 0), 1000);
    await _frames(tester, 12);
    expect(scene().lyricsMode, isTrue);

    // Finger right on the lyrics pane starts the exit flight; shortly
    // after, the pane must still be sliding inside its own rect (a
    // downward transform under its opacity key), not painted at its
    // settled position behind the controls.
    await tester.fling(find.byType(LyricsView), const Offset(260, 0), 1000);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final opacityFinder = find.byKey(const ValueKey('player-lyrics-opacity'));
    final midOpacity = tester.widget<Opacity>(opacityFinder).opacity;
    expect(midOpacity, greaterThan(0));
    expect(midOpacity, lessThan(1));
    final transforms = find.descendant(
      of: opacityFinder,
      matching: find.byType(Transform),
    );
    expect(transforms, findsWidgets);
    final dyValues = [
      for (final element in transforms.evaluate())
        (element.widget as Transform).transform.getTranslation().y,
    ];
    expect(
      dyValues.any((dy) => dy > 0),
      isTrue,
      reason: 'the exiting lyrics slide inside their clipped pane',
    );

    await _frames(tester, 12);
    expect(scene().lyricsMode, isFalse);
    // Settled: the pane is offstage, so it may be unmounted entirely or
    // still present at opacity 0; either way nothing of it is visible.
    final settled = find.byKey(
      const ValueKey('player-lyrics-opacity'),
      skipOffstage: false,
    );
    if (settled.evaluate().isNotEmpty) {
      expect(tester.widget<Opacity>(settled).opacity, 0);
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await _frames(tester);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets(
    'sideways swipes page from anywhere without breaking scrub or lyric scroll',
    (tester) async {
      final playback = await _open(tester);
      AndroidPlayerScene scene() =>
          tester.widget<AndroidPlayerScene>(find.byType(AndroidPlayerScene));
      expect(scene().lyricsMode, isFalse);
      expect(scene().infoMode, isFalse);

      // Finger left in the margin beside the cover (not on the cover
      // itself) opens the lyrics page.
      await tester.flingFrom(
        const Offset(24, 300),
        const Offset(-260, 0),
        1000,
      );
      await _frames(tester, 12);
      expect(scene().lyricsMode, isTrue);
      expect(scene().infoMode, isFalse);

      // A vertical drag on the lyrics pane still scrolls it and does not
      // turn the page.
      final scrollable = find
          .descendant(
            of: find.byType(LyricsView),
            matching: find.byType(Scrollable),
          )
          .first;
      final pixelsBefore = tester
          .state<ScrollableState>(scrollable)
          .position
          .pixels;
      await tester.drag(find.byType(LyricsView), const Offset(0, -160));
      await _frames(tester, 4);
      expect(scene().lyricsMode, isTrue);
      expect(
        tester.state<ScrollableState>(scrollable).position.pixels,
        greaterThan(pixelsBefore),
      );

      // Finger right starting on the lyrics pane returns to the artwork.
      await tester.fling(find.byType(LyricsView), const Offset(260, 0), 1000);
      await _frames(tester, 12);
      expect(scene().lyricsMode, isFalse);
      expect(scene().infoMode, isFalse);

      // Dragging the progress slider still scrubs instead of paging.
      final slider = find.descendant(
        of: find.byType(FullPlayerSheet),
        matching: find.byType(Slider),
      );
      await tester.drag(slider, const Offset(120, 0));
      await _frames(tester, 8);
      expect(scene().infoMode, isFalse);
      expect(scene().lyricsMode, isFalse);

      // Finger right in the margin beside the cover opens song info, and a
      // leftward fling on the info pane returns to the artwork.
      await tester.flingFrom(
        const Offset(366, 300),
        const Offset(260, 0),
        1000,
      );
      await _frames(tester, 12);
      expect(scene().infoMode, isTrue);
      await tester.fling(
        find.byType(PlayerSongInfo),
        const Offset(-260, 0),
        1000,
      );
      await _frames(tester, 12);
      expect(scene().infoMode, isFalse);

      expect(playback.currentTrack?.id, _track.id);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await _frames(tester);
      debugDefaultTargetPlatformOverride = null;
    },
  );

  for (final width in [320.0, 360.0, 390.0, 480.0]) {
    testWidgets(
      'the pin sits in the card footer left of the queue button ($width wide)',
      (tester) async {
        await _open(tester, width: width);
        // The cover view needs no pinning, so the pin does not appear
        expect(find.byIcon(Icons.push_pin_outlined), findsNothing);
        await tester.tap(find.byType(CurrentLyricsPreview));
        await _frames(tester);
        final card = find.byKey(const ValueKey('lyrics-control-card'));
        final pin = find.byIcon(Icons.push_pin_outlined);
        expect(pin, findsOneWidget);
        final pinRect = tester.getRect(pin);
        final queueRect = tester.getRect(
          find.byIcon(Icons.queue_music_rounded),
        );
        // Fork page mode: the bottom bar has no info toggle (the info page
        // is reached by swiping the cover), so the pin sits directly left
        // of the queue button.
        expect(find.byIcon(Icons.info_outline_rounded), findsNothing);
        expect(pinRect.center.dy, closeTo(queueRect.center.dy, 1));
        expect(pinRect.right, lessThan(queueRect.left));
        expect(queueRect.left - pinRect.right, lessThan(70));
        expect(tester.getRect(card).contains(pinRect.center), isTrue);
        // The device capsule on the left still has room for its text
        final device = tester.getRect(find.byIcon(Icons.devices_rounded));
        expect(device.right, lessThan(pinRect.left));

        await tester.tap(pin);
        await _frames(tester);
        final storage = tester.element(card).read<PreferencesStore>();
        expect(storage.immersivePinned, isTrue);
        expect(find.byIcon(Icons.push_pin_rounded), findsOneWidget);
        // Once pinned, it stays expanded beyond the idle collapse time
        final expanded = tester.getRect(card);
        await _frames(tester, 60);
        expect(tester.getRect(card), expanded);
        // Long-pressing the card no longer pins / unpins
        await tester.longPressAt(expanded.topRight + const Offset(-20, 10));
        await _frames(tester);
        expect(storage.immersivePinned, isTrue);

        await tester.tap(find.byIcon(Icons.push_pin_rounded));
        await _frames(tester);
        expect(storage.immersivePinned, isFalse);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await _frames(tester);
        debugDefaultTargetPlatformOverride = null;
      },
    );
  }
}
