import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/utils/frame_stats.dart';
import '../../../l10n/l10n.dart';
import '../../../models/playback_context.dart';
import '../../../models/track.dart';
import '../../../providers/connect_provider.dart';
import '../../../theme/flutify_tokens.dart';
import '../../widgets/cover_image.dart';
import '../../widgets/lyrics_keep_awake.dart';
import '../../widgets/menu/desktop_menu.dart';
import '../../widgets/playback_scrubber.dart';
import 'android_player_scene.dart';
import 'immersive_lyrics_screen.dart';
import 'lyrics/glass_icon_button.dart';
import 'lyrics/current_lyrics_preview.dart';
import 'lyrics/lyrics_backdrop.dart';
import 'lyrics/lyrics_translation_controls.dart';
import 'lyrics/lyrics_view.dart';
import 'player_destinations_sheet.dart';
import 'player_expansion.dart';
import 'player_scene_chrome.dart';
import 'player_song_info.dart';
import 'queue_list.dart';
import 'widgets/canvas_artwork.dart';
import 'widgets/swipeable_artwork.dart';

export 'player_scene_chrome.dart' show PlayerView;

/// The player scene shared by all platforms: artwork / lyrics / queue switch
/// within one layout and set of animations.
///
/// [AndroidPlayerScene] picks the portrait (narrow window) or landscape (wide
/// window) layout based on size; the full-screen player route, the desktop
/// dialog and the desktop immersive lyrics page all use it, differing only in
/// the shell (top bar, volume, etc.).
class PlayerSceneView extends StatefulWidget {
  const PlayerSceneView({
    super.key,
    required this.track,
    this.playbackContext,
    required this.remote,
    this.expansionAnimation,
    this.initialView = PlayerView.artwork,
    this.topBar,
    this.controlsFooter,
    this.maxLandscapeWidth = 960,
    this.immersiveEntry = true,
    this.fullBackdrop = false,
    this.lyricsLineCursor,
    this.controlsOnLeft = false,
    this.titleTrailing,
    this.activity,
    this.onControlsVisibleChanged,
    this.hideFooterWhenIdle = false,
    this.expandControlsOnArtworkTap = false,
    this.miniWhenIdle = false,
    this.devicesOpen,
    this.pinned = false,
    this.onPinnedChanged,
    this.initiallyExpanded = false,
  }) : assert(topBar != null || playbackContext != null);

  final SpotifyTrack track;

  /// The playback source shown in the default top bar; can be omitted when a
  /// custom [topBar] is provided.
  final PlaybackContext? playbackContext;
  final bool remote;
  final Animation<double>? expansionAnimation;
  final PlayerView initialView;

  /// Replaces the default top bar (close, playback source, more). Its height
  /// determines the scene's top inset.
  final Widget? topBar;

  /// An extra row below the playback buttons (e.g. the desktop volume bar),
  /// aligned to the width of the progress bar.
  final Widget? controlsFooter;

  /// Maximum width of the scene content in landscape.
  final double maxLandscapeWidth;

  /// Whether the lyrics toolbar offers an "Immersive lyrics" entry (the
  /// immersive page itself doesn't need one).
  final bool immersiveEntry;

  /// Keeps the full flowing background effect in every view (the immersive page
  /// always shows lyrics).
  final bool fullBackdrop;

  /// Mouse cursor for lyric lines; the immersive page passes
  /// [MouseCursor.defer] to keep idle cursor hiding.
  final MouseCursor? lyricsLineCursor;

  /// In landscape, the control card is on the left and lyrics / artwork / queue
  /// on the right.
  final bool controlsOnLeft;

  /// Extra action next to the heart button in the title row, shown / hidden
  /// with the controls; defaults to the "Connect" device button (expands the
  /// device list in place).
  final Widget? titleTrailing;

  /// Fires when buttons the host draws outside the scene are hovered, keeping
  /// the controls visible.
  final Listenable? activity;

  /// Called when the controls are shown / hidden, so the host can hide its own
  /// floating buttons in sync.
  final ValueChanged<bool>? onControlsVisibleChanged;

  /// When idle, hides the bottom bar (device / lyrics / queue buttons) too.
  final bool hideFooterWhenIdle;

  /// In landscape, tapping the artwork in the card enlarges / restores the
  /// controls (instead of returning to the artwork view). Portrait still
  /// returns to the artwork.
  final bool expandControlsOnArtworkTap;

  /// When the controls collapse from being idle, leaves a mini bar at the
  /// bottom (artwork, title, common buttons, as on phones).
  final bool miniWhenIdle;

  /// Whether the device list (Connect) is expanded; the host (e.g. "Connect" in
  /// the top "⋯" menu) can control it through this. If omitted, the scene
  /// manages it itself.
  final ValueNotifier<bool>? devicesOpen;

  /// Pins the controls: they no longer collapse into the bottom mini bar when
  /// idle.
  final bool pinned;

  /// When non-null, the bottom bar offers a "Pin" button (pinning the card view
  /// open is supported in both portrait and landscape), called back with the
  /// new state on tap.
  final ValueChanged<bool>? onPinnedChanged;

  /// In landscape with [controlsOnLeft], start with the enlarged control card
  /// (big artwork).
  final bool initiallyExpanded;

  /// Expands / collapses the device list (refreshing the devices at the same
  /// time).
  static void toggleDevices(BuildContext context, ValueNotifier<bool> open) {
    context.read<ConnectProvider?>()?.refresh();
    open.value = !open.value;
  }

  static _PlayerSceneViewState? _findStateIn(BuildContext context) {
    _PlayerSceneViewState? found;
    void visit(Element element) {
      if (found != null) return;
      if (element is StatefulElement) {
        final state = element.state;
        if (state is _PlayerSceneViewState) {
          found = state;
          return;
        }
      }
      element.visitChildElements(visit);
    }

    context.visitChildElements(visit);
    return found;
  }

  /// Finds the player scene in [context]'s subtree and reads its current view
  /// (artwork, lyrics or queue).
  ///
  /// When the player screen changes presentation (wide-screen dialog to
  /// full-screen page), this is used to keep showing the same view.
  static PlayerView? currentViewIn(BuildContext context) =>
      _findStateIn(context)?._view;

  /// Leaves the queue page for the page that opened it, if it is open.
  /// Returns whether it did. Hosts use this to consume a back press on
  /// the queue page instead of popping the player route.
  static bool exitQueueIfOpen(BuildContext context) =>
      _findStateIn(context)?._exitQueue() ?? false;

  @override
  State<PlayerSceneView> createState() => _PlayerSceneViewState();
}

class _PlayerSceneViewState extends State<PlayerSceneView> {
  late PlayerView _view;

  /// The page showing when the queue page was entered (artwork by
  /// default, e.g. when the scene starts on the queue). Leaving the
  /// queue by any route returns here, never to a fixed page.
  PlayerView _viewBeforeQueue = PlayerView.artwork;
  bool _destinationsOpen = false;
  bool _canvasPlaying = false;
  bool _hoveringArtwork = false;

  /// Control card enlargement progress (0–1): the text in the card grows along
  /// with it.
  final ValueNotifier<double> _expandN = ValueNotifier<double>(0);

  /// Whether the device list (Connect) is expanded inline at the bottom of the
  /// control card; used instead of a popup in both portrait and landscape.
  final ValueNotifier<bool> _ownDevicesOpen = ValueNotifier<bool>(false);
  ValueNotifier<bool> get _devicesOpen => widget.devicesOpen ?? _ownDevicesOpen;

  /// Actions on the mini bar use this to wake the collapsed controls.
  final ValueNotifier<int> _wake = ValueNotifier<int>(0);
  late final Listenable _sceneActivity = Listenable.merge([
    ?widget.activity,
    _wake,
  ]);

  @override
  void initState() {
    super.initState();
    // The info page only exists in the Android fork's page mode; hosts on
    // other platforms asking for it start on the artwork instead.
    _view =
        widget.initialView == PlayerView.info &&
            !(defaultTargetPlatform == TargetPlatform.android &&
                !widget.controlsOnLeft)
        ? PlayerView.artwork
        : widget.initialView;
  }

  @override
  void dispose() {
    _expandN.dispose();
    _ownDevicesOpen.dispose();
    _wake.dispose();
    super.dispose();
  }

  Object? _lyricsInputs;
  Widget? _lyricsView;

  /// Reuses the same lyrics widget instance for the same track and parameters:
  /// when the pin button, a view switch and so on rebuild this widget, Flutter
  /// sees the same instance and skips rebuilding the whole song's lyrics.
  Widget _lyrics() {
    final inputs = (widget.track, widget.remote, widget.lyricsLineCursor);
    if (_lyricsView != null && _lyricsInputs == inputs) return _lyricsView!;
    _lyricsInputs = inputs;
    return _lyricsView = LyricsKeepAwake(
      child: LyricsView(
        appleMusicStyle: true,
        key: ValueKey((widget.track.id, widget.remote)),
        track: widget.track,
        remote: widget.remote,
        bottomInset: 8,
        lineCursor: widget.lyricsLineCursor ?? SystemMouseCursors.click,
      ),
    );
  }

  Widget _scaled(Widget child, {double gain = 0.14}) =>
      PlayerSceneExpandScale(scale: _expandN, gain: gain, child: child);

  void _toggle(PlayerView view) {
    final PlayerView next;
    if (_view == view) {
      // Toggling the queue off returns to the page that opened it,
      // instead of always landing on the artwork page.
      next = view == PlayerView.queue ? _viewBeforeQueue : PlayerView.artwork;
    } else {
      if (view == PlayerView.queue) _viewBeforeQueue = _view;
      next = view;
    }
    FrameStats.watch('播放页切到 ${next.name}');
    setState(() => _view = next);
  }

  /// Leaves the queue page for the page that opened it. Returns whether
  /// the queue was open.
  bool _exitQueue() {
    if (_view != PlayerView.queue) return false;
    final target = _viewBeforeQueue;
    FrameStats.watch('播放页切到 ${target.name}');
    setState(() => _view = target);
    return true;
  }

  /// Top-bar close button: on the queue page it only leaves the queue;
  /// anywhere else it pops the route as before (the full player route
  /// collapses interruptibly to the mini bar).
  void _handleClose() {
    if (!_exitQueue()) Navigator.maybePop(context);
  }

  /// Android fork page order, left to right: info — artwork — lyrics. A
  /// leftward swipe ([towardNext] true) moves to the next page in that order
  /// and a rightward swipe to the previous one, so from the artwork a left
  /// swipe opens lyrics and a right swipe opens song info, and each of those
  /// pages swipes back to the artwork. The queue page is outside this cycle
  /// and paging never changes tracks.
  void _swipeToAdjacentPage({required bool towardNext}) {
    final PlayerView? next;
    if (towardNext) {
      next = switch (_view) {
        PlayerView.info => PlayerView.artwork,
        PlayerView.artwork => PlayerView.lyrics,
        _ => null,
      };
    } else {
      next = switch (_view) {
        PlayerView.lyrics => PlayerView.artwork,
        PlayerView.artwork => PlayerView.info,
        _ => null,
      };
    }
    // The queue sits outside the page cycle: any sideways swipe on it
    // returns to the page that opened it (its footer toggle is hidden
    // there).
    if (_view == PlayerView.queue) {
      _exitQueue();
      return;
    }
    final target = next;
    if (target == null || target == _view) return;
    FrameStats.watch('播放页切到 ${target.name}');
    setState(() => _view = target);
  }

  Future<void> _showDestinations(BuildContext context) async {
    if (_destinationsOpen) return;
    setState(() => _destinationsOpen = true);
    try {
      await PlayerDestinationsSheet.show(context, widget.track);
    } finally {
      if (mounted) setState(() => _destinationsOpen = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final track = widget.track;
    final remote = widget.remote;
    final expansion = widget.expansionAnimation;
    // Android portrait (fork #152): lyric preview under the cover opens the
    // lyrics page, the small cover returns, and translation lives in the
    // bottom bar instead of the floating chip beside the lyrics.
    final androidPortrait =
        defaultTargetPlatform == TargetPlatform.android &&
        !widget.controlsOnLeft;
    final translationInBar =
        widget.controlsOnLeft ||
        (androidPortrait && _view == PlayerView.lyrics);
    // The fork's sideways paging is not limited to the cover: a translucent
    // horizontal-drag layer around the whole scene pages between
    // info — artwork — lyrics from anywhere on the player page. Descendant
    // recognizers (the cover drag, the progress slider, vertical lyric
    // scrolling and control taps) still win their own gestures in the arena,
    // so paging only claims a mostly-horizontal swipe, including rightward
    // swipes that start on the lyrics pane and return to the artwork.
    // The wrapper stays mounted in every Android view so entering/leaving
    // any page never remounts the scene underneath it. On the queue page
    // a sideways swipe returns to the artwork; the list's own vertical
    // scroll, row dismiss and reorder gestures are descendants and keep
    // winning their gestures in the arena.
    Widget wrapScene(Widget child) => androidPortrait
        ? _HorizontalPageSwipe(
            enabled: true,
            onSwipeTowardNext: () => _swipeToAdjacentPage(towardNext: true),
            onSwipeTowardPrevious: () =>
                _swipeToAdjacentPage(towardNext: false),
            child: child,
          )
        : child;
    return GlassMenuScope(
      child: LyricsTranslationScope(
        child: wrapScene(
          AndroidPlayerScene(
            lyricsMode: _view == PlayerView.lyrics,
            queueMode: _view == PlayerView.queue,
            queueFullHeight: androidPortrait,
            infoMode: _view == PlayerView.info,
            maxLandscapeWidth: widget.maxLandscapeWidth,
            controlsOnLeft: widget.controlsOnLeft,
            activity: _sceneActivity,
            onControlsVisibleChanged: (visible) {
              // Collapse the device list together with the controls so it doesn't
              // stretch the mini bar
              if (!visible) _devicesOpen.value = false;
              widget.onControlsVisibleChanged?.call(visible);
            },
            hideFooterWhenIdle: widget.hideFooterWhenIdle,
            expandControlsOnArtworkTap: widget.expandControlsOnArtworkTap,
            expandOut: _expandN,
            pinned: widget.pinned,
            initiallyExpanded: widget.initiallyExpanded,
            idleMini: widget.miniWhenIdle
                ? PlayerSceneMiniBar(
                    track: track,
                    remote: remote,
                    onDevices: () {
                      _devicesOpen.value = true;
                      _wake.value++;
                    },
                  )
                : null,
            onArtworkTap: () => setState(() => _view = PlayerView.artwork),
            artworkPreview: androidPortrait
                ? CurrentLyricsPreview(
                    key: ValueKey((track.id, remote)),
                    track: track,
                    remote: remote,
                    onTap: () => _toggle(PlayerView.lyrics),
                  )
                : null,
            interactionSuspended: _destinationsOpen,
            background: PlayerExpansionReveal(
              animation: expansion,
              rise: 0,
              // Mini bar color → player screen artwork color: the blend spans
              // almost the whole travel
              progress: PlayerExpansionMotion.backdrop,
              child: LyricsBackdrop(
                imageUrl: track.coverUrl,
                reducedEffects:
                    !widget.fullBackdrop && _view != PlayerView.lyrics,
              ),
            ),
            // The same native texture keeps flowing across artwork/lyrics/queue.
            lyricsBackground: const SizedBox.expand(),
            topBar:
                widget.topBar ??
                PlayerExpansionReveal(
                  animation: expansion,
                  start: 0.04,
                  rise: 0.25,
                  child: PlayerSceneTopBar(
                    track: track,
                    playbackContext: widget.playbackContext!,
                    onClose: _handleClose,
                    onConnect: () =>
                        PlayerSceneView.toggleDevices(context, _devicesOpen),
                  ),
                ),
            titleBuilder: (context, progress) => PlayerExpansionReveal(
              animation: expansion,
              // Only enlarge the title / artist text; button tooltips keep their
              // normal size
              child: PlayerSceneTitleRow(
                track: track,
                compact: true,
                lyricsProgress: progress,
                trailing: widget.titleTrailing,
                textScale: _expandN,
                textScaleGain: 0.6,
                onTap: _view != PlayerView.artwork
                    ? () => _showDestinations(context)
                    : null,
              ),
            ),
            controlsHeightReduction: remote
                ? 0
                : PlaybackScrubber.expandedLabelHeight(context) + 8,
            footerHeightReduction: 12,
            controlsBuilder: (context, progress) => PlayerExpansionReveal(
              animation: expansion,
              opacityKey: const ValueKey('player-expansion-controls'),
              child: _scaled(
                PlayerSceneControlsGroup(
                  track: track,
                  glass: false,
                  remote: remote,
                  showTitle: false,
                  lyricsProgress: progress,
                  footer: widget.controlsFooter,
                ),
              ),
            ),
            footerBuilder: (context, progress) => PlayerExpansionReveal(
              animation: expansion,
              child: PlayerSceneBottomBar(
                view: _view,
                onToggle: _toggle,
                lyricsProgress: progress,
                devicesOpen: _devicesOpen,
                // The pin sits in the card's bottom bar, left of the lyrics
                // button, closest to the card it pins; in portrait it appears
                // only in the lyrics / queue views (when the card collapses
                // automatically)
                pin:
                    widget.onPinnedChanged != null &&
                        (widget.controlsOnLeft || _view != PlayerView.artwork)
                    ? PlayerScenePinButton(
                        pinned: widget.pinned,
                        onChanged: widget.onPinnedChanged!,
                      )
                    : null,
                // With the control card on the left, the translation toggle moves
                // into the bottom bar (lyrics view only) instead of floating
                // beside the lyrics
                showLyrics: !androidPortrait,
                translation: translationInBar
                    ? const LyricsTranslationToggle()
                    : null,
              ),
            ),
            artworkBuilder: (context, size, progress) => PlayerArtworkHero(
              imageUrl: track.coverUrl,
              child: ValueListenableBuilder<double>(
                valueListenable: _expandN,
                builder: (context, expandVal, _) {
                  // Whether it's the big artwork inside the expanded card or the
                  // artwork view after leaving lyrics / queue, the Canvas doesn't
                  // autoplay; instead a play / stop Canvas button that shows only
                  // on mouse hover is provided in the bottom-right corner of the
                  // enlarged artwork
                  final isEnlarged =
                      (progress == 0 && _view == PlayerView.artwork) ||
                      (widget.controlsOnLeft && expandVal > 0.5);
                  final canvasActive = _canvasPlaying;
                  return MouseRegion(
                    onEnter: (_) {
                      if (!_hoveringArtwork) {
                        setState(() => _hoveringArtwork = true);
                      }
                    },
                    onExit: (_) {
                      if (_hoveringArtwork) {
                        setState(() => _hoveringArtwork = false);
                      }
                    },
                    child: ClipRRect(
                      borderRadius: context.tokens.radius(28 - 18 * progress),
                      child: SizedBox.square(
                        dimension: size,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            SwipeableArtwork(
                              url: track.coverUrl,
                              size: size,
                              // Fork page mode: sideways swipes on the cover
                              // move between lyrics / artwork / info pages
                              // instead of changing tracks.
                              onSwipeLeft: androidPortrait
                                  ? () => setState(
                                      () => _view = PlayerView.lyrics,
                                    )
                                  : null,
                              onSwipeRight: androidPortrait
                                  ? () =>
                                        setState(() => _view = PlayerView.info)
                                  : null,
                              semanticHint: androidPortrait
                                  ? context.l10n.playerSwipePagesHint
                                  : null,
                              child: canvasActive
                                  ? TickerMode(
                                      // Only used to pause / resume the Canvas
                                      // video (CanvasArtwork reads it to decide
                                      // active); it must never wrap
                                      // SwipeableArtwork, or it would freeze the
                                      // swipe bounce-back and the artwork fade-in
                                      // animation
                                      enabled: isEnlarged,
                                      child: CanvasArtwork(
                                        track: track,
                                        size: size,
                                        remote: remote,
                                        borderRadius: BorderRadius.zero,
                                      ),
                                    )
                                  : CoverImage(
                                      url: track.coverUrl,
                                      size: size,
                                      cacheSize: 400,
                                      filterQuality: progress == 0
                                          ? FilterQuality.high
                                          : FilterQuality.medium,
                                      borderRadius: BorderRadius.zero,
                                    ),
                            ),
                            if (isEnlarged)
                              Positioned(
                                right: 12,
                                bottom: 12,
                                child: AnimatedOpacity(
                                  opacity: _hoveringArtwork ? 1.0 : 0.0,
                                  duration: context.motion(
                                    const Duration(milliseconds: 180),
                                  ),
                                  child: IgnorePointer(
                                    ignoring: !_hoveringArtwork,
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: () {},
                                      child: GlassIconButton(
                                        icon: _canvasPlaying
                                            ? Icons.motion_photos_pause_rounded
                                            : Icons.motion_photos_on_rounded,
                                        size: 38,
                                        selected: _canvasPlaying,
                                        tooltip: _canvasPlaying
                                            ? context.l10n.playerCanvasStop
                                            : context.l10n.playerCanvasPlay,
                                        onPressed: () => setState(
                                          () =>
                                              _canvasPlaying = !_canvasPlaying,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            // Sideways paging (including returning from lyrics / info to the
            // artwork) is handled for the whole page by _HorizontalPageSwipe
            // above; the panes keep owning their vertical scrolling.
            lyrics: _lyrics(),
            info: androidPortrait
                ? PlayerSongInfo(
                    track: track,
                    playbackContext: widget.playbackContext,
                  )
                : null,
            // Android portrait never mounts the old floating chip — not
            // even mid-transition. The toggle already lives in the bottom
            // bar in the lyrics view; mounting the chip here the instant
            // the view leaves lyrics is what left it lingering over the
            // incoming page while the toolbar presence animated out.
            translation: translationInBar || androidPortrait
                ? const SizedBox.shrink()
                // The scene aligns this box with the card; nudge it by the touch
                // ring so the *visible* chip edge lines up instead.
                : Transform.translate(
                    offset: const Offset(
                      LyricsTranslationButton.playerTapInset,
                      LyricsTranslationButton.playerTapInset,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const LyricsTranslationButton.player(),
                        // The desktop dialog also offers an entry to immersive
                        // full-screen lyrics. Both buttons carry 4 of transparent
                        // touch margin, so the visible gap is still 8.
                        if (widget.immersiveEntry &&
                            MediaQuery.sizeOf(context).width >= 800) ...[
                          GlassIconButton(
                            icon: Icons.open_in_full_rounded,
                            size: 36,
                            tapSize:
                                36 + 2 * LyricsTranslationButton.playerTapInset,
                            tooltip: context.l10n.lyricsImmersive,
                            onPressed: () =>
                                ImmersiveLyricsScreen.open(context),
                          ),
                        ],
                      ],
                    ),
                  ),
            queue: const QueueList(horizontalPadding: 16),
          ),
        ),
      ),
    );
  }
}

/// Whole-page sideways paging for the Android fork (info — artwork —
/// lyrics). This layer is translucent and sits above the scene, so pointers
/// still reach every control; it only wins the gesture arena for a mostly
/// horizontal drag. The cover's own drag, the progress slider's drag, the
/// lyrics/info vertical scrollers and plain taps are descendant recognizers
/// and keep winning their gestures, while a rightward swipe starting on the
/// lyrics pane (or a leftward one on the info pane) reaches this layer and
/// pages back to the artwork.
class _HorizontalPageSwipe extends StatefulWidget {
  const _HorizontalPageSwipe({
    required this.child,
    required this.enabled,
    required this.onSwipeTowardNext,
    required this.onSwipeTowardPrevious,
  });

  final Widget child;

  /// Kept mounted in every Android view; on the queue page swipes route
  /// back to the artwork instead of paging between info/artwork/lyrics.
  final bool enabled;

  /// Finger moved left: go to the next page (info → artwork → lyrics).
  final VoidCallback onSwipeTowardNext;

  /// Finger moved right: go to the previous page (lyrics → artwork → info).
  final VoidCallback onSwipeTowardPrevious;

  static const double _distanceThreshold = 72;
  static const double _velocityThreshold = 450;

  @override
  State<_HorizontalPageSwipe> createState() => _HorizontalPageSwipeState();
}

class _HorizontalPageSwipeState extends State<_HorizontalPageSwipe> {
  double _dx = 0;

  void _reset() => _dx = 0;

  void _onEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    final dx = _dx;
    _dx = 0;
    if (dx <= -_HorizontalPageSwipe._distanceThreshold ||
        velocity < -_HorizontalPageSwipe._velocityThreshold) {
      widget.onSwipeTowardNext();
    } else if (dx >= _HorizontalPageSwipe._distanceThreshold ||
        velocity > _HorizontalPageSwipe._velocityThreshold) {
      widget.onSwipeTowardPrevious();
    }
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    // The detector widget stays mounted even while disabled (callbacks
    // null), so toggling [enabled] never remounts the scene below it.
    behavior: HitTestBehavior.translucent,
    onHorizontalDragStart: widget.enabled ? (_) => _reset() : null,
    onHorizontalDragUpdate: widget.enabled
        ? (details) => _dx += details.delta.dx
        : null,
    onHorizontalDragEnd: widget.enabled ? _onEnd : null,
    onHorizontalDragCancel: widget.enabled ? _reset : null,
    child: widget.child,
  );
}
