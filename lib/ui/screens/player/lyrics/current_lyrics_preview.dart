import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../l10n/l10n.dart';
import '../../../../models/app_preferences.dart';
import '../../../../models/lyrics.dart';
import '../../../../models/lyrics_query.dart';
import '../../../../models/track.dart';
import '../../../../providers/connect_provider.dart';
import '../../../../providers/playback_provider.dart';
import '../../../../providers/preferences_provider.dart';
import '../../../../providers/spotify_provider.dart';
import '../../../../theme/flutify_tokens.dart';
import '../../../widgets/text_metrics.dart';
import 'lyric_line_view.dart';

/// A few lyric lines under the large artwork on the Android player screen:
/// the previous line, the line being sung in the middle, and the next one.
/// Tapping it opens the lyrics view, so it is always there to tap: without
/// lyrics it says so.
///
/// The rows scroll continuously (upstream #156 `PlayerLyricsPreview`):
/// a [TweenAnimationBuilder] moves the window one line at a time and lines
/// entering or leaving fade with how far outside the window they are, plus
/// a soft vertical edge fade on the whole stack. Unlike upstream, the
/// centred order is kept: the scroll target is `active - 1` clamped to the
/// valid range, so the sung line sits in the middle except where the song
/// start / end clamping leaves no room for a neighbour on one side.
///
/// Create it with a key made of the track and [remote]: both are fixed for
/// the lifetime of the state.
class CurrentLyricsPreview extends StatefulWidget {
  const CurrentLyricsPreview({
    super.key,
    required this.track,
    required this.remote,
    required this.onTap,
  });

  final SpotifyTrack track;

  /// Follow the remote device's position instead of local playback.
  final bool remote;
  final VoidCallback onTap;

  static const int maxLines = 3;

  /// Inset of the text from the edges of the tappable area. The fork used
  /// 22 px horizontally; keep that look.
  static const double horizontalInset = 22;
  static const double _verticalInset = 4;
  static const double _lineGap = 4;
  static const double minHeight = 48;

  @override
  State<CurrentLyricsPreview> createState() => _CurrentLyricsPreviewState();
}

class _CurrentLyricsPreviewState extends State<CurrentLyricsPreview> {
  /// Same lead as the lyrics view: position updates come about every
  /// 200 ms, and the move to the next line takes time too.
  static const int _leadMs = 300;
  static const Duration _moveDuration = Duration(milliseconds: 420);

  late final ValueListenable<Duration> _position;
  bool _initialized = false;

  /// Null while loading.
  SpotifyLyrics? _lyrics;

  /// Lines with words; interludes are skipped.
  List<LyricLine> _lines = const [];

  /// Index into [_lines] of the line being sung; -1 before the first one.
  /// Unsynced lyrics have no timing, so they stay on the first line.
  int _active = -1;

  /// The last change of [_active] was a seek: don't scroll through every
  /// line in between.
  bool _jumped = false;
  int _generation = 0;
  int _revision = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    _position = widget.remote
        ? context.read<ConnectProvider>().position
        : context.read<PlaybackProvider>().positionNotifier;
    _position.addListener(_onPosition);
    _load();
  }

  @override
  void dispose() {
    if (_initialized) _position.removeListener(_onPosition);
    super.dispose();
  }

  void _load() {
    final spotify = context.read<SpotifyProvider>();
    final trackId = widget.track.id;
    final revision = ++_revision;
    _generation = spotify.lyricsGenerationFor(trackId);
    final cached = spotify.cachedLyrics(trackId);
    if (cached != null) {
      _apply(cached);
      return;
    }
    unawaited(_fetch(spotify, revision));
  }

  Future<void> _fetch(SpotifyProvider spotify, int revision) async {
    try {
      final lyrics = await spotify.fetchLyrics(
        LyricsQuery.fromTrack(widget.track),
      );
      if (!mounted || revision != _revision) return;
      setState(() => _apply(lyrics));
    } catch (_) {
      // The preview is optional; a failed lyric lookup must not destabilize
      // artwork paging or surface an unhandled asynchronous error.
      if (!mounted || revision != _revision) return;
      setState(() => _applyEmpty());
    }
  }

  void _applyEmpty() {
    _lyrics = null;
    _lines = const [];
    _active = -1;
    _jumped = true;
  }

  void _apply(SpotifyLyrics lyrics) {
    _lyrics = lyrics;
    _lines = [
      for (final line in lyrics.lines)
        if (_hasWords(line.words)) line,
    ];
    _active = _activeAt(_position.value);
    _jumped = true;
  }

  static bool _hasWords(String words) {
    final text = words.trim();
    return text.isNotEmpty && text != '♪';
  }

  int _activeAt(Duration position) {
    if (_lines.isEmpty) return -1;
    if (!(_lyrics?.isSynced ?? false)) return 0;
    final remoteLead = widget.remote
        ? context.read<PreferencesProvider?>()?.prefs.remoteLyricsLeadMs ?? 0
        : 0;
    final ms = position.inMilliseconds + _leadMs + remoteLead;
    var low = 0, high = _lines.length - 1, found = -1;
    while (low <= high) {
      final middle = (low + high) >> 1;
      if (_lines[middle].startTimeMs <= ms) {
        found = middle;
        low = middle + 1;
      } else {
        high = middle - 1;
      }
    }
    return found;
  }

  void _onPosition() {
    if (!mounted || _lines.isEmpty) return;
    final next = _activeAt(_position.value);
    if (next == _active) return;
    setState(() {
      _jumped = (next - _active).abs() > 2;
      _active = next;
    });
  }

  /// Scroll offset (in lines) that centres the sung line: `active - 1`,
  /// clamped so the window never runs past either end of the song.
  double _targetTop(int count) {
    final maxTop = math.max(0, _lines.length - count);
    return (_active - 1).clamp(0, maxTop).toDouble();
  }

  @override
  Widget build(BuildContext context) {
    final trackId = widget.track.id;
    final generation = context.select<SpotifyProvider, int>(
      (s) => s.lyricsGenerationFor(trackId),
    );
    if (generation != _generation) {
      // Another source was picked, or better lyrics arrived in the
      // background: the old lines stay until the new ones are there.
      _generation = generation;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(_load);
      });
    }
    final centered = context.select<PreferencesProvider?, bool>(
      (p) => p?.prefs.lyricsAlign == LyricsAlign.center,
    );
    final style = Theme.of(context).textTheme.bodyLarge!.copyWith(
      fontSize: 13,
      height: 1.3,
      fontWeight: FontWeight.w600,
      color: Colors.white,
    );

    final label = _lines.isEmpty
        ? context.l10n.lyricsUnavailableTitle
        : _lines[_active.clamp(0, _lines.length - 1)].words;

    return MergeSemantics(
      child: Semantics(
        button: true,
        label: label,
        hint: context.l10n.lyricsTitle,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: widget.onTap,
            borderRadius: context.tokens.radius(14),
            mouseCursor: SystemMouseCursors.click,
            child: LayoutBuilder(
              builder: (context, box) {
                const inset = CurrentLyricsPreview._verticalInset;
                final lineHeight = TextMetrics.lineHeight(context, style);
                final rowHeight = lineHeight + CurrentLyricsPreview._lineGap;
                final available = math.max(0.0, box.maxHeight - 2 * inset);
                var count = (available / rowHeight).floor().clamp(
                  1,
                  CurrentLyricsPreview.maxLines,
                );
                var effectiveRowHeight = rowHeight;
                // Keep the centred three rows whenever the allocated height
                // can hold three text lines: squeeze only the gap between
                // rows, never the line height itself.
                if (count < CurrentLyricsPreview.maxLines &&
                    _lines.isNotEmpty) {
                  final fit = available / CurrentLyricsPreview.maxLines;
                  if (fit >= lineHeight) {
                    count = CurrentLyricsPreview.maxLines;
                    effectiveRowHeight = fit;
                  }
                }
                final height = math.min(
                  box.maxHeight,
                  math.max(
                    CurrentLyricsPreview.minHeight,
                    count * effectiveRowHeight + 2 * inset,
                  ),
                );
                return SizedBox(
                  width: double.infinity,
                  height: height,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: CurrentLyricsPreview.horizontalInset,
                    ),
                    child: _lines.isEmpty
                        ? _placeholder(context, style, centered)
                        : _rows(
                            context,
                            style,
                            centered,
                            effectiveRowHeight,
                            count,
                          ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  /// Loading, or no lyrics for this track.
  Widget _placeholder(BuildContext context, TextStyle style, bool centered) {
    final l10n = context.l10n;
    final color = Colors.white.withValues(alpha: 0.6);
    return Row(
      mainAxisAlignment: centered
          ? MainAxisAlignment.center
          : MainAxisAlignment.start,
      children: [
        Icon(Icons.lyrics_outlined, size: 16, color: color),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            _lyrics == null ? l10n.lyricsTitle : l10n.lyricsUnavailableTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style.copyWith(color: color),
          ),
        ),
      ],
    );
  }

  Widget _rows(
    BuildContext context,
    TextStyle style,
    bool centered,
    double rowHeight,
    int count,
  ) {
    // Centred order: the window aims at active - 1 so the sung line is the
    // middle row; only the first / last lines are pushed off-centre by
    // clamping, exactly where a neighbour does not exist.
    final top = _targetTop(count);
    final duration = _jumped ? Duration.zero : context.motion(_moveDuration);
    return Center(
      child: SizedBox(
        height: count * rowHeight,
        // Soft vertical edge fade: lines crossing the top / bottom rim
        // dissolve into the background instead of being cut by the clip.
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (rect) => LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.transparent,
              Colors.white,
              Colors.white,
              Colors.transparent,
            ],
            stops: const [0.0, 0.18, 0.82, 1.0],
          ).createShader(rect),
          child: ClipRect(
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: top),
              duration: duration,
              curve: Curves.easeOutCubic,
              builder: (context, scroll, _) {
                final first = math.max(0, scroll.floor());
                final last = math.min(
                  _lines.length - 1,
                  (scroll + count - 1).ceil(),
                );
                return Stack(
                  children: [
                    for (var i = first; i <= last; i++)
                      Positioned(
                        key: ValueKey(i),
                        left: 0,
                        right: 0,
                        top: (i - scroll) * rowHeight,
                        height: rowHeight,
                        child: _row(
                          style,
                          centered,
                          i,
                          // Lines leaving at the top and entering at the
                          // bottom fade with how far they are outside.
                          visibility:
                              1 -
                              math
                                  .max(scroll - i, i - (scroll + count - 1))
                                  .clamp(0.0, 1.0),
                          duration: duration,
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _row(
    TextStyle style,
    bool centered,
    int index, {
    required double visibility,
    required Duration duration,
  }) {
    final isActive = index == _active;
    final alpha = isActive ? 1.0 : 0.5;
    final rowStyle = style.copyWith(
      color: Colors.white.withValues(alpha: alpha),
    );
    return Align(
      alignment: centered ? Alignment.center : AlignmentDirectional.centerStart,
      child: AnimatedDefaultTextStyle(
        duration: duration,
        curve: Curves.easeOutCubic,
        style: rowStyle,
        child: Opacity(
          opacity: visibility,
          // Keep the fork behaviour for the sung line: a line too long for
          // the width scrolls past once instead of being cut off.
          child: isActive
              ? OnePassLyricTicker(
                  text: _lines[index].words.trim(),
                  textAlign: centered ? TextAlign.center : TextAlign.start,
                  style: rowStyle.copyWith(
                    shadows: const [
                      Shadow(
                        color: Colors.black45,
                        blurRadius: 5,
                        offset: Offset(0, 1),
                      ),
                    ],
                  ),
                )
              : Text(
                  _lines[index].words.trim(),
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                ),
        ),
      ),
    );
  }
}
