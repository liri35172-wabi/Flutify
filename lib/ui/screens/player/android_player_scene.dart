import 'dart:math' as math;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:hyper_glass/hyper_glass.dart';

import '../../../theme/flutify_tokens.dart';
import '../../widgets/freeze_when_covered.dart';
import 'player_lyrics_layout.dart';
import 'player_lyrics_motion.dart';

/// Explicit interaction from a scene descendant that pointer tracking misses,
/// such as keyboard activation or a menu in the root overlay. The nearest
/// [AndroidPlayerScene] reveals its controls and restarts the idle fold.
class PlayerSceneActivityNotification extends Notification {
  const PlayerSceneActivityNotification();
}

/// Shared player composition for every platform. Each slot keeps its identity as its bounds move;
/// playback and translation remain owned by the existing player widgets.
class AndroidPlayerScene extends StatefulWidget {
  const AndroidPlayerScene({
    super.key,
    required this.lyricsMode,
    required this.queueMode,
    this.infoMode = false,
    required this.background,
    required this.lyricsBackground,
    required this.topBar,
    this.title,
    this.titleBuilder,
    this.controls,
    this.controlsBuilder,
    this.footer,
    this.footerBuilder,
    this.controlsHeightReduction = 0,
    this.footerHeightReduction = 0,
    required this.artworkBuilder,
    required this.lyrics,
    required this.translation,
    required this.queue,
    this.info,
    this.onArtworkTap,
    this.artworkPreview,
    this.interactionSuspended = false,
    this.maxLandscapeWidth = 960,
    this.controlsOnLeft = false,
    this.activity,
    this.onControlsVisibleChanged,
    this.hideFooterWhenIdle = false,
    this.expandControlsOnArtworkTap = false,
    this.idleMini,
    this.expandOut,
    this.pinned = false,
    this.initiallyExpanded = false,
    this.queueFullHeight = false,
  }) : assert((title == null) != (titleBuilder == null)),
       assert((controls == null) != (controlsBuilder == null)),
       assert((footer == null) != (footerBuilder == null));

  final bool lyricsMode;
  final bool queueMode;

  /// Android fork: the song-info page, shown beside lyrics / queue.
  final bool infoMode;
  final Widget background;
  final Widget lyricsBackground;
  final Widget topBar;

  final Widget? title;

  /// Alternative to [title], using the artwork's already-eased progress (0–1).
  final Widget Function(BuildContext context, double progress)? titleBuilder;
  final Widget? controls;
  final Widget Function(BuildContext context, double progress)? controlsBuilder;
  final Widget? footer;
  final Widget Function(BuildContext context, double progress)? footerBuilder;

  /// Expanded minus compact height, keeping flight endpoints fixed while
  /// controls reflow. Builders must interpolate their heights with progress.
  final double controlsHeightReduction;
  final double footerHeightReduction;
  final Widget Function(BuildContext context, double size, double progress)
  artworkBuilder;
  final Widget lyrics;
  final Widget translation;
  final Widget queue;

  /// Song-info page content; omitted on platforms without the info page.
  final Widget? info;
  final VoidCallback? onArtworkTap;

  /// Few lyric lines under the large artwork, shown only in the artwork view.
  final Widget? artworkPreview;
  final bool interactionSuspended;

  /// Content width cap when the scene is laid out in landscape.
  final double maxLandscapeWidth;

  /// Landscape only: controls card on the left, lyrics / artwork / queue on the right.
  final bool controlsOnLeft;

  /// External pointer activity (e.g. hovering a button the host draws above the
  /// scene) that keeps the controls awake without tapping into this scene.
  final Listenable? activity;

  /// Reports whether the auto-hiding chrome is currently shown, so a host can
  /// hide its own floating buttons together with the scene's controls.
  final ValueChanged<bool>? onControlsVisibleChanged;

  /// Also hide the footer (device / lyrics / queue buttons) while idle.
  final bool hideFooterWhenIdle;

  /// Landscape + [controlsOnLeft]: tapping the card's cover enlarges / restores
  /// the controls card instead of returning to the artwork view.
  final bool expandControlsOnArtworkTap;

  /// Compact bar (cover, title, a few buttons) shown in the footer while the
  /// controls card is folded away by inactivity; replaces the hidden footer.
  final Widget? idleMini;

  /// Mirrors the controls-card expansion (0–1) so the host can scale text.
  final ValueNotifier<double>? expandOut;

  /// Pinned control area: does not collapse into the bottom mini bar
  /// automatically.
  final bool pinned;

  /// In landscape with [controlsOnLeft], starts directly with the enlarged
  /// control card (large cover).
  final bool initiallyExpanded;

  /// Android fork portrait queue: hide the title / controls / footer card
  /// and let the queue list fill the page. Off by default so the desktop
  /// and landscape queue keep their control card.
  final bool queueFullHeight;
  @override
  State<AndroidPlayerScene> createState() => _AndroidPlayerSceneState();
}

class _AndroidPlayerSceneState extends State<AndroidPlayerScene>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late final PlayerLyricsController _motion;
  final PlayerLyricsGeometry _geometry = PlayerLyricsGeometry();
  bool _tickerEnabled = true;
  bool _appActive = true;
  bool _queueMounted = false;
  bool _lyricsMounted = false;

  static bool get _android => defaultTargetPlatform == TargetPlatform.android;
  bool? _reportedVisible;
  Offset? _lastHover;
  final GlobalKey _miniKey = GlobalKey();
  late final AnimationController _expand;

  bool _expanded = false;
  bool _initialExpandDone = false;
  bool get _cardMode =>
      widget.lyricsMode || widget.queueMode || widget.infoMode;

  @override
  void initState() {
    super.initState();
    _motion = PlayerLyricsController(vsync: this);
    _expand = AnimationController(vsync: this);
    _expand.addListener(_publishExpand);
    _queueMounted = widget.queueMode;
    _lyricsMounted = widget.lyricsMode;
    _appActive =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_releasePointer);
    widget.activity?.addListener(_externalActivity);
    _motion.addListener(_reportChrome);
    _motion.setPinned(widget.pinned);
  }

  void _toggleExpand() {
    _expanded = !_expanded;
    _motion.activity();
    _expand.animateTo(
      _expanded ? 1 : 0,
      duration: context.motion(PlayerLyricsMotion.foldDuration),
      curve: PlayerLyricsMotion.foldCurve,
    );
  }

  void _externalActivity() => _motion.activity();

  void _publishExpand() => widget.expandOut?.value = _expand.value;

  // The controller notifies from inside build (setView); defer the host callback.
  void _reportChrome() {
    final visible = _motion.controlsVisible;
    if (visible == (_reportedVisible ?? true)) return;
    _reportedVisible = visible;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onControlsVisibleChanged?.call(visible);
    });
  }

  // Hover events can be re-sent while the content under a still cursor moves
  // (auto-scrolling lyrics); only real pointer movement counts as activity.
  void _hover(PointerHoverEvent event) {
    if (event.position == _lastHover) return;
    _lastHover = event.position;
    // A still-folded mini bar stays folded while the pointer is on it, so its
    // buttons can be clicked without the card unfolding underneath the cursor.
    if (widget.idleMini != null && !_motion.controlsVisible) {
      final box = _miniKey.currentContext?.findRenderObject();
      if (box is RenderBox && box.attached && box.hasSize) {
        final local = box.globalToLocal(event.position);
        if ((Offset.zero & box.size).contains(local)) return;
      }
    }
    _motion.passiveActivity();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _motion.configure(
      reduceMotion: context.reduceMotion,
      accessibleNavigation: MediaQuery.accessibleNavigationOf(context),
    );
    _motion.setView(
      lyrics: widget.lyricsMode,
      queue: widget.queueMode,
      info: widget.infoMode,
    );
    _motion.setInteractionSuspended(widget.interactionSuspended);
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    _motion.setActive(_appActive && _tickerEnabled);
  }

  @override
  void didUpdateWidget(AndroidPlayerScene oldWidget) {
    super.didUpdateWidget(oldWidget);
    _queueMounted = _queueMounted || widget.queueMode;
    _lyricsMounted = _lyricsMounted || widget.lyricsMode;
    _motion.setView(
      lyrics: widget.lyricsMode,
      queue: widget.queueMode,
      info: widget.infoMode,
    );
    _motion.setInteractionSuspended(widget.interactionSuspended);
    _motion.setPinned(widget.pinned);
    if (!_cardMode && _expanded) {
      _expanded = false;
      _expand.animateTo(
        0,
        duration: PlayerLyricsMotion.foldDuration,
        curve: PlayerLyricsMotion.foldCurve,
      );
    }
    if (oldWidget.activity != widget.activity) {
      oldWidget.activity?.removeListener(_externalActivity);
      widget.activity?.addListener(_externalActivity);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Desktop: an unfocused window reports `inactive` while still on screen,
    // and the controls must keep auto-hiding there. On mobile `inactive` is a
    // real interruption (call, system sheet) and still pauses the timer.
    final desktop = const {
      TargetPlatform.windows,
      TargetPlatform.linux,
      TargetPlatform.macOS,
    }.contains(defaultTargetPlatform);
    _appActive =
        state == AppLifecycleState.resumed ||
        (desktop && state == AppLifecycleState.inactive);
    _motion.setActive(_appActive && _tickerEnabled);
  }

  void _releasePointer(PointerEvent event) {
    // A reveal, modal, or route transition may change the original hit tree.
    // Complete only pointers this scene enrolled, even if local up is lost.
    if (event is PointerUpEvent || event is PointerCancelEvent) {
      _motion.pointerUp(event.pointer);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.activity?.removeListener(_externalActivity);
    _motion.removeListener(_reportChrome);
    _expand.dispose();
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_releasePointer);
    _motion.dispose();
    super.dispose();
  }

  /// Lyrics flight and the idle fold share this chip. Folding eases [chrome]
  /// most of the way down immediately; [PlayerLyricsMotion.chipFold] keeps the
  /// chip readable while it rides the card, then settles it away.
  double get _translationPresence =>
      (_motion.translationReveal.value *
              PlayerLyricsMotion.chipFold(_motion.chrome.value))
          .clamp(0.0, 1.0);

  Widget _chrome(Widget child, {double factor = 1, double? opacity}) {
    final fade = (opacity ?? _motion.chrome.value * factor).clamp(0.0, 1.0);
    final blocked = !_motion.controlsVisible || fade == 0;
    return ExcludeFocus(
      excluding: blocked,
      child: ExcludeSemantics(
        excluding: blocked,
        child: IgnorePointer(
          ignoring: blocked,
          child: Opacity(opacity: fade, child: child),
        ),
      ),
    );
  }

  /// Queue full-height mode: slots laid out by the delegate but neither
  /// painted, focused nor hit while the queue owns the page.
  Widget _offstageWhen(bool hidden, Widget child) => hidden
      ? Offstage(
          offstage: true,
          child: ExcludeFocus(excluding: true, child: child),
        )
      : child;

  Widget _cardHitRegion(Widget child) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    excludeFromSemantics: true,
    onTap: _cardMode ? _motion.activity : null,
    onVerticalDragUpdate: _cardMode ? (_) {} : null,
    child: child,
  );

  Widget _body(PlayerSceneSlot slot, Widget child) => ExcludeFocus(
    excluding: !_motion.controlsVisible,
    child: ExcludeSemantics(
      excluding: !_motion.controlsVisible,
      child: IgnorePointer(
        // Keep the artwork hit target alive while the lyrics/queue card
        // chrome is folded, so tapping the small cover still returns.
        ignoring: !_motion.controlsVisible && !_cardMode,
        child: ClipRect(
          clipper: PlayerCardBodyClipper(geometry: _geometry, slot: slot),
          child: child,
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) =>
      NotificationListener<PlayerSceneActivityNotification>(
        onNotification: (_) {
          _motion.activity();
          return true;
        },
        child: _scene(context),
      );

  Widget _scene(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: (event) => _motion.pointerDown(event.pointer),
    onPointerMove: (event) => _motion.pointerMove(event.pointer, event.delta),
    onPointerUp: (event) => _motion.pointerUp(event.pointer),
    onPointerCancel: (event) => _motion.pointerUp(event.pointer),
    onPointerSignal: (_) => _motion.passiveActivity(),
    child: MouseRegion(
      onHover: _hover,
      child: AnimatedBuilder(
        animation: Listenable.merge([_motion, _expand]),
        builder: (context, _) {
          final progress = _motion.transition.value;
          final lyricsProgress = _motion.lyricsProgress;
          final queueProgress = _motion.queueTransition.value;
          final infoProgress = _motion.infoTransition.value;
          final hasLyrics = widget.lyricsMode || lyricsProgress > 0;
          final hasInfo =
              widget.info != null && (widget.infoMode || infoProgress > 0);
          // Neither pane owns gestures/accessibility during the crossfade:
          // a tap on an outgoing row must not play or seek the incoming pane.
          final lyricsInteractive = widget.lyricsMode && lyricsProgress == 1;
          final queueInteractive = widget.queueMode && queueProgress == 1;
          final infoInteractive = widget.infoMode && infoProgress == 1;
          Widget slot(PlayerSceneSlot id, Widget child) =>
              LayoutId(id: id, child: child);
          final background = Stack(
            fit: StackFit.expand,
            children: [
              widget.background,
              if (hasLyrics)
                IgnorePointer(
                  child: Opacity(
                    key: const ValueKey('lyrics-background-blend'),
                    opacity: lyricsProgress,
                    child: widget.lyricsBackground,
                  ),
                ),
            ],
          );
          return _withBackground(
            context,
            background,
            SafeArea(
              child: LayoutBuilder(
                builder: (context, box) {
                  // Same landscape check as PlayerLyricsLayout: the capped
                  // width >= 600 and greater than the height; otherwise
                  // limit the width as portrait (no longer relying on the
                  // whole window's MediaQuery orientation, which let wide
                  // windows take the portrait layout without a width limit)
                  final capped = math.min(
                    box.maxWidth,
                    widget.maxLandscapeWidth,
                  );
                  final landscape = capped >= 600 && capped > box.maxHeight;
                  // The collapsed mini bar is only used in landscape; in
                  // portrait it collapses entirely
                  final idleMini = landscape && widget.controlsOnLeft
                      ? widget.idleMini
                      : null;
                  // Fork portrait queue replaces the control card: it is
                  // hidden from the moment the queue opens until the exit
                  // flight passes its midpoint.
                  final hideQueueChrome =
                      widget.queueFullHeight &&
                      !landscape &&
                      (widget.queueMode || queueProgress > 0.5);
                  if (widget.initiallyExpanded &&
                      !_initialExpandDone &&
                      landscape &&
                      widget.controlsOnLeft &&
                      _cardMode) {
                    _initialExpandDone = true;
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (!mounted || _expanded) return;
                      _expanded = true;
                      _expand.value = 1;
                    });
                  }
                  return Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: landscape ? widget.maxLandscapeWidth : 480,
                      ),
                      child: ClipRect(
                        child: CustomMultiChildLayout(
                          delegate: PlayerLyricsLayout(
                            progress: progress,
                            chrome: _motion.chrome.value,
                            geometry: _geometry,
                            lyricsProgress: lyricsProgress,
                            queueProgress: queueProgress,
                            infoProgress: infoProgress,
                            controlsOnLeft: widget.controlsOnLeft,
                            expand: _expand.value * _motion.chrome.value,
                            queueFullHeight: hideQueueChrome,
                            controlsHeightReduction:
                                widget.controlsHeightReduction,
                            footerHeightReduction: widget.footerHeightReduction,
                          ),
                          children: [
                            // Android: once opened, lyrics stay resident
                            // (Offstage + TickerMode, like the queue), so
                            // tapping "Lyrics" again does not have to build
                            // and lay out the whole song's lyrics from scratch
                            // on the first transition frame
                            if (hasLyrics || (_android && _lyricsMounted))
                              slot(
                                PlayerSceneSlot.lyrics,
                                Offstage(
                                  offstage: !hasLyrics,
                                  child: TickerMode(
                                    enabled: hasLyrics,
                                    child: ExcludeFocus(
                                      excluding: !lyricsInteractive,
                                      child: ExcludeSemantics(
                                        excluding: !lyricsInteractive,
                                        child: IgnorePointer(
                                          ignoring: !lyricsInteractive,
                                          child: ClipRect(
                                            child: Opacity(
                                              key: const ValueKey(
                                                'player-lyrics-opacity',
                                              ),
                                              opacity: lyricsProgress,
                                              // The pane slot stays fixed;
                                              // the slide is an inner
                                              // translation clipped to the
                                              // pane rect, so leaving lyrics
                                              // never paint through the
                                              // title / controls area below.
                                              child: LayoutBuilder(
                                                builder: (context, box) =>
                                                    Transform.translate(
                                                      offset: Offset(
                                                        0,
                                                        (1 - lyricsProgress) *
                                                            box.maxHeight,
                                                      ),
                                                      child: widget.lyrics,
                                                    ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            if (hasInfo)
                              slot(
                                PlayerSceneSlot.info,
                                ExcludeFocus(
                                  excluding: !infoInteractive,
                                  child: ExcludeSemantics(
                                    excluding: !infoInteractive,
                                    child: IgnorePointer(
                                      ignoring: !infoInteractive,
                                      child: Opacity(
                                        key: const ValueKey(
                                          'player-info-opacity',
                                        ),
                                        opacity: infoProgress,
                                        // Same fixed-slot + inner slide as
                                        // the lyrics pane: the entering page
                                        // is clipped to its own rect.
                                        child: ClipRect(
                                          child: LayoutBuilder(
                                            builder: (context, box) =>
                                                Transform.translate(
                                                  offset: Offset(
                                                    -(1 - infoProgress) *
                                                        box.maxWidth,
                                                    0,
                                                  ),
                                                  child: widget.info!,
                                                ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            slot(
                              PlayerSceneSlot.queue,
                              Offstage(
                                offstage:
                                    !widget.queueMode && queueProgress == 0,
                                child: TickerMode(
                                  enabled: widget.queueMode,
                                  child: ExcludeFocus(
                                    excluding: !queueInteractive,
                                    child: ExcludeSemantics(
                                      excluding: !queueInteractive,
                                      child: IgnorePointer(
                                        ignoring: !queueInteractive,
                                        child: Opacity(
                                          key: const ValueKey(
                                            'player-queue-opacity',
                                          ),
                                          opacity: queueProgress,
                                          // Clip the rising list to its own
                                          // rect so entering rows cannot
                                          // paint above the pane top.
                                          child: ClipRect(
                                            child: _queueMounted
                                                ? widget.queue
                                                : const SizedBox.expand(),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            slot(
                              PlayerSceneSlot.surface,
                              // Fork: no card box, border or mask plate. The
                              // controls sit flat on the same background as
                              // the artwork page; this transparent hit region
                              // only keeps tap-to-wake on the empty area.
                              // Hidden in the full-height queue so its hit
                              // region cannot sit over the list rows.
                              _offstageWhen(
                                hideQueueChrome,
                                _cardHitRegion(
                                  const SizedBox.expand(
                                    key: ValueKey('lyrics-control-card'),
                                  ),
                                ),
                              ),
                            ),
                            slot(
                              PlayerSceneSlot.title,
                              _offstageWhen(
                                hideQueueChrome,
                                _body(
                                  PlayerSceneSlot.title,
                                  _cardHitRegion(
                                    widget.titleBuilder?.call(
                                          context,
                                          progress,
                                        ) ??
                                        widget.title!,
                                  ),
                                ),
                              ),
                            ),
                            slot(
                              PlayerSceneSlot.controls,
                              _offstageWhen(
                                hideQueueChrome,
                                _body(
                                  PlayerSceneSlot.controls,
                                  _cardHitRegion(
                                    widget.controlsBuilder?.call(
                                          context,
                                          progress,
                                        ) ??
                                        widget.controls!,
                                  ),
                                ),
                              ),
                            ),
                            slot(
                              PlayerSceneSlot.footer,
                              _offstageWhen(
                                hideQueueChrome,
                                idleMini != null
                                    ? Stack(
                                        children: [
                                          _chrome(
                                            _cardHitRegion(
                                              widget.footerBuilder?.call(
                                                    context,
                                                    progress,
                                                  ) ??
                                                  widget.footer!,
                                            ),
                                          ),
                                          // Do not mount the mini bar while the
                                          // control area is fully shown, to
                                          // avoid duplicate title text
                                          if (!_motion.controlsVisible ||
                                              _motion.chrome.value < 1)
                                            Positioned.fill(
                                              child: ExcludeFocus(
                                                excluding:
                                                    _motion.controlsVisible,
                                                child: ExcludeSemantics(
                                                  excluding:
                                                      _motion.controlsVisible,
                                                  child: IgnorePointer(
                                                    ignoring:
                                                        _motion.controlsVisible,
                                                    child: Opacity(
                                                      key: _miniKey,
                                                      opacity:
                                                          (1 -
                                                              _motion
                                                                  .chrome
                                                                  .value) *
                                                          progress,
                                                      // The folded pill is exactly the footer rect.
                                                      child: Center(
                                                        child: idleMini,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                        ],
                                      )
                                    : widget.hideFooterWhenIdle
                                    ? _chrome(
                                        _cardHitRegion(
                                          widget.footerBuilder?.call(
                                                context,
                                                progress,
                                              ) ??
                                              widget.footer!,
                                        ),
                                      )
                                    : _cardHitRegion(
                                        widget.footerBuilder?.call(
                                              context,
                                              progress,
                                            ) ??
                                            widget.footer!,
                                      ),
                              ),
                            ),
                            slot(
                              PlayerSceneSlot.artwork,
                              _offstageWhen(
                                hideQueueChrome,
                                _body(
                                  PlayerSceneSlot.artwork,
                                  Semantics(
                                    label: _cardMode
                                        ? MaterialLocalizations.of(
                                            context,
                                          ).backButtonTooltip
                                        : null,
                                    button:
                                        _cardMode &&
                                        widget.onArtworkTap != null,
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: _cardMode
                                          ? (widget.expandControlsOnArtworkTap &&
                                                    landscape &&
                                                    widget.controlsOnLeft
                                                ? _toggleExpand
                                                : widget.onArtworkTap)
                                          : null,
                                      onVerticalDragUpdate: _cardMode
                                          ? (_) {}
                                          : null,
                                      child: IgnorePointer(
                                        ignoring:
                                            (widget.lyricsMode ||
                                                widget.queueMode ||
                                                widget.infoMode) &&
                                            !(widget.controlsOnLeft &&
                                                landscape),
                                        child: ExcludeSemantics(
                                          excluding: _cardMode,
                                          child: LayoutBuilder(
                                            builder: (context, box) =>
                                                widget.artworkBuilder(
                                                  context,
                                                  box.maxWidth,
                                                  progress,
                                                ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            slot(
                              PlayerSceneSlot.artworkPreview,
                              ExcludeFocus(
                                excluding: progress != 0,
                                child: ExcludeSemantics(
                                  excluding: progress != 0,
                                  child: IgnorePointer(
                                    ignoring: progress != 0,
                                    child: Opacity(
                                      opacity: (1 - progress).clamp(0.0, 1.0),
                                      // Clip the preview to its slot so
                                      // scrolling rows never spill below it
                                      // into the title area.
                                      child: ClipRect(
                                        child:
                                            widget.artworkPreview ??
                                            const SizedBox.shrink(),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            slot(
                              PlayerSceneSlot.toolbar,
                              ExcludeFocus(
                                excluding: !lyricsInteractive,
                                child: ExcludeSemantics(
                                  excluding: !lyricsInteractive,
                                  child: IgnorePointer(
                                    ignoring: !lyricsInteractive,
                                    child: _chrome(
                                      _TranslationPop(
                                        t: _translationPresence,
                                        child: widget.translation,
                                      ),
                                      opacity: _translationPresence,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            slot(PlayerSceneSlot.top, widget.topBar),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          );
        },
      ),
    ),
  );

  /// With the "Soft glass" material, the whole background (flowing cover
  /// background + lyrics background) is used as the sampling source of a
  /// [HyperGlassScene], so the LiquidGlass controls on top render as real
  /// soft glass; no scene is built in power saving mode.
  Widget _withBackground(
    BuildContext context,
    Widget background,
    Widget foreground,
  ) {
    final tokens = context.tokens;
    if (tokens.hyperMaterial && !tokens.powerSaving) {
      // The background is the flowing cover already blurred at σ70, with no
      // detail: capture it at 1/4 resolution (1/16 of the pixels); the glass
      // refraction looks the same while the per-frame capture and sampling
      // cost drops sharply
      // While the "⋯" menu or share panel covers it, the whole page is
      // frozen into an image: the overlay's background blur no longer
      // repaints the glass and lyrics every frame
      return FreezeWhenCovered(
        enabled: _android,
        child: _PlayerGlassScene(
          android: _android,
          // Android (Impeller): when switching lyrics / queue or while the
          // card expands or collapses, the background is not recaptured and
          // each glass's refraction texture is not recomputed every frame;
          // the glass reuses one full-screen capture taken when the
          // transition starts
          paused: _android && _motion.isAnimating,
          background: background,
          child: foreground,
        ),
      );
    }
    return FreezeWhenCovered(
      enabled: _android,
      child: Stack(fit: StackFit.expand, children: [background, foreground]),
    );
  }
}

/// Soft glass scene for the player screen. "Whether a popup covers it" is
/// read only at this level: when tapping "⋯" opens the menu or the menu
/// closes, only this rebuilds, [background] and [child] are the same
/// instances, and the whole player screen (title, controls, cover, lyrics)
/// no longer rebuilds on the menu's first frame.
class _PlayerGlassScene extends StatelessWidget {
  const _PlayerGlassScene({
    required this.android,
    required this.paused,
    required this.background,
    required this.child,
  });

  final bool android;
  final bool paused;
  final Widget background;
  final Widget child;

  @override
  Widget build(BuildContext context) => HyperGlassScene(
    background: background,
    captureScale: 0.25,
    // Android (Impeller): while a menu or other popup covers it, just stop
    // capturing and keep the current image; unlike transitions, do not take
    // an extra full-screen capture and recompute each glass's refraction
    // texture, or the first frame after tapping "⋯" would stutter
    animate: !android || (ModalRoute.isCurrentOf(context) ?? true),
    paused: paused,
    // Android's flowing background only produces a frame every 42ms (every
    // 33ms while it follows the beat, too soft for the glass to show the
    // difference), so the glass capturing every 42ms is enough; otherwise a
    // 120Hz screen would take full-screen captures and recompute every
    // glass's refraction texture 120 times a second, making the phone hotter
    // and slower over time
    minCaptureInterval: android
        ? const Duration(milliseconds: 42)
        : Duration.zero,
    // The background is the heavily blurred flowing cover: when tapping the
    // capsule to expand the player screen, the content moves up and fades in
    // frame by frame; the glass no longer repaints every frame but reuses
    // the result from a few frames earlier, repainting at the current
    // position once a new capture lands
    smoothBackground: android,
    child: child,
  );
}

/// Translation chip pops in and back on the same flight as the lyrics frame.
class _TranslationPop extends StatelessWidget {
  const _TranslationPop({required this.t, required this.child});

  final double t;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final reveal = t.clamp(0.0, 1.0);
    // Settled: draw the chip untouched so the glyph matches upstream exactly.
    if (reveal >= 1) return child;
    // No filterQuality: keep the glyph as vector paths instead of a
    // low-quality raster while it scales.
    return Transform.scale(
      scale: 0.86 + 0.14 * reveal,
      alignment: Alignment.bottomRight,
      child: child,
    );
  }
}
