import 'package:flutter/material.dart';

import '../../../../theme/flutify_tokens.dart';
import '../../../widgets/connect/now_playing_source.dart';
import '../../../widgets/connect/remote_progress.dart';
import '../../../widgets/connect/remote_transport_controls.dart';
import '../../../widgets/liquid_glass.dart';
import '../../../widgets/playback_scrubber.dart';
import '../../../widgets/player_controls.dart';

/// Liquid-glass control panel at the bottom of the lyrics screen: progress
/// bar + playback controls.
///
/// - Default (phone full-screen lyrics): previous / play-pause / next;
/// - When [full] is true (desktop immersive, the full-screen player's lyrics
///   view): shuffle and repeat are added;
/// - When [bottom] is non-null it goes below the playback controls, inside the
///   glass (the volume bar in desktop immersive mode, similar to the Apple lock
///   screen);
/// - When driving a remote device ([NowPlayingSource.isRemote]) the progress
///   and buttons act on the remote device; the look is unchanged.
class LyricsGlassControls extends StatelessWidget {
  final bool full;
  final double maxWidth;
  final Widget? bottom;
  final Widget? translation;

  /// See [LiquidGlass.backdrop]: pass false when no lyrics scroll underneath
  /// (the left column of wide immersive mode).
  final bool backdrop;

  const LyricsGlassControls({
    super.key,
    this.full = false,
    this.maxWidth = 520,
    this.bottom,
    this.translation,
    this.backdrop = true,
  });

  @override
  Widget build(BuildContext context) {
    final remote = NowPlayingSource.isRemote(context);
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: LiquidGlass(
          backdrop: backdrop,
          borderRadius: context.tokens.radius(30),
          padding: EdgeInsets.fromLTRB(16, 6, 16, bottom == null ? 12 : 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ...(remote ? _remote() : _local()),
              if (bottom != null) ...[const SizedBox(height: 4), bottom!],
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _local() {
    final gap = translation != null ? 16.0 : (full ? 20.0 : 28.0);
    final transport = Row(
      mainAxisAlignment: full
          ? MainAxisAlignment.spaceEvenly
          : MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (full) const ShuffleButton(),
        const SkipButton(next: false, size: 32),
        SizedBox(width: full ? 0 : gap),
        const PlayPauseButton(size: 56, iconSize: 32),
        SizedBox(width: full ? 0 : gap),
        const SkipButton(next: true, size: 32),
        if (full) const RepeatButton(),
      ],
    );
    return [
      const PlaybackScrubber(
        compact: true,
        activeColor: Colors.white,
        inactiveColor: Colors.white24,
        labelColor: Colors.white60,
      ),
      const SizedBox(height: 2),
      _withTranslation(transport),
    ];
  }

  List<Widget> _remote() => [
    const RemoteScrubber(
      activeColor: Colors.white,
      inactiveColor: Colors.white24,
      labelColor: Colors.white60,
    ),
    const SizedBox(height: 2),
    _withTranslation(
      RemoteTransportControls(
        showModes: full,
        style: full
            ? RemoteControlsStyle.glassFull
            : translation == null
            ? RemoteControlsStyle.glass
            : const RemoteControlsStyle(
                foreground: Colors.white,
                muted: Colors.white60,
                playBackground: Colors.white,
                playForeground: Colors.black,
                skipSize: 22,
                modeSize: 18,
                playSize: 56,
                playIconSize: 32,
                gap: 16,
              ),
      ),
    ),
  ];

  Widget _withTranslation(Widget transport) {
    final toggle = translation;
    if (toggle == null) return transport;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        transport,
        const SizedBox(width: 8),
        SizedBox.square(dimension: 44, child: toggle),
      ],
    );
  }
}
