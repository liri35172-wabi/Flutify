import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../../l10n/formatters.dart';
import '../../../l10n/l10n.dart';
import '../../../models/artist.dart';
import '../../../models/playback_context.dart';
import '../../../models/track.dart';
import '../../navigation/app_routes.dart';
import '../../widgets/cover_image.dart';
import 'player_scene_chrome.dart';

/// Android fork song-info page: only fields the current track already
/// carries. Nothing here issues a request, and anything the track model
/// did not bring along (credits, label, audio format, ...) is simply
/// left out instead of being filled in.
class PlayerSongInfo extends StatelessWidget {
  final SpotifyTrack track;
  final PlaybackContext? playbackContext;

  const PlayerSongInfo({super.key, required this.track, this.playbackContext});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final album = track.album;
    final children = <Widget>[
      Text(
        l10n.playerInfoTitle,
        style: Theme.of(context).textTheme.titleLarge?.copyWith(
          color: Colors.white,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 20),
    ];

    var firstSection = true;
    void section(Widget widget) {
      if (!firstSection) {
        children.addAll(const [
          SizedBox(height: 24),
          Divider(height: 1, color: Colors.white12),
          SizedBox(height: 24),
        ]);
      }
      firstSection = false;
      children.add(widget);
    }

    if (album != null && (album.name.isNotEmpty || album.coverUrl.isNotEmpty)) {
      final subtitle = [
        l10n.albumType(album),
        if (album.totalTracks > 0)
          l10n.playerInfoAlbumTracks(album.totalTracks.toString()),
      ].join(' · ');
      section(
        _InfoSection(
          title: l10n.typeAlbum,
          child: _InfoMediaRow(
            imageUrl: album.coverUrl,
            title: album.name,
            subtitle: subtitle,
            circular: false,
            onTap: album.id.isNotEmpty
                ? () => AppRoutes.openAlbum(context, album, focusTrack: track)
                : null,
          ),
        ),
      );
    }

    if (track.artists.isNotEmpty) {
      section(
        _InfoSection(
          title: l10n.playerInfoArtists,
          child: Column(
            children: [
              for (final (index, artist) in track.artists.indexed) ...[
                if (index > 0) const SizedBox(height: 12),
                _InfoMediaRow(
                  imageUrl: artist.avatarUrl,
                  avatar: _ArtistAvatar(artist: artist),
                  title: artist.name,
                  subtitle: [
                    if (artist.genres.isNotEmpty) artist.genres.join(', '),
                    if (artist.followers != null)
                      l10n.playerInfoFollowers(
                        Formatters.formatCompactNumber(l10n, artist.followers),
                      ),
                  ].join(' · '),
                  circular: true,
                  onTap: artist.id.isNotEmpty
                      ? () => AppRoutes.openArtist(context, artist)
                      : null,
                ),
              ],
            ],
          ),
        ),
      );
    }

    final details = <Widget>[
      if (album != null && album.releaseDate.isNotEmpty)
        _InfoDetailRow(
          label: l10n.playerInfoReleaseDate,
          value: Formatters.formatReleaseDate(l10n, album.releaseDate),
        ),
      if (track.durationMs > 0)
        _InfoDetailRow(
          label: l10n.trackColumnDuration,
          value: Formatters.formatDurationMs(track.durationMs),
        ),
      if (track.explicit)
        _InfoDetailRow(
          label: l10n.playerInfoExplicit,
          value: l10n.playerInfoExplicitValue,
        ),
    ];
    final source = _sourceText(context);
    if (source != null) {
      details.add(_InfoDetailRow(label: l10n.playerInfoSource, value: source));
    }
    if (details.isNotEmpty) {
      section(
        _InfoSection(
          title: l10n.playerInfoDetails,
          child: Column(
            children: [
              for (final (index, row) in details.indexed) ...[
                if (index > 0) const SizedBox(height: 12),
                row,
              ],
            ],
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      children: children,
    );
  }

  String? _sourceText(BuildContext context) {
    final playbackContext = this.playbackContext;
    if (playbackContext == null) return null;
    final l10n = context.l10n;
    final name = PlayerContextHeader.secondLine(playbackContext, track);
    if (playbackContext.kind == PlaybackContextKind.none && name.isEmpty) {
      return null;
    }
    final label = l10n.playingFrom(playbackContext);
    return name.isEmpty ? label : '$label · $name';
  }
}

class _InfoSection extends StatelessWidget {
  final String title;
  final Widget child;

  const _InfoSection({required this.title, required this.child});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
          color: Colors.white70,
          fontWeight: FontWeight.w600,
        ),
      ),
      const SizedBox(height: 12),
      child,
    ],
  );
}

class _InfoMediaRow extends StatelessWidget {
  final String imageUrl;
  final Widget? avatar;
  final String title;
  final String subtitle;
  final bool circular;
  final VoidCallback? onTap;

  const _InfoMediaRow({
    required this.imageUrl,
    this.avatar,
    required this.title,
    required this.subtitle,
    required this.circular,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final row = Row(
      children: [
        avatar ??
            CoverImage(
              url: imageUrl,
              size: 44,
              circular: circular,
              borderRadius: circular ? null : BorderRadius.circular(10),
            ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (subtitle.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(color: Colors.white60),
                ),
              ],
            ],
          ),
        ),
      ],
    );
    if (onTap == null) return row;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: row,
    );
  }
}

/// Artist avatar for the info page: the real artist image when the track
/// carries one, otherwise a clean initial-letter placeholder in the page's
/// light-on-dark tones. The generic cover placeholder (a dark box with a
/// music note) reads as a broken black circle here, so it is never used
/// for artists; a failed image load falls back to the initial too.
class _ArtistAvatar extends StatelessWidget {
  final SpotifyArtist artist;

  const _ArtistAvatar({required this.artist});

  static const double _size = 44;

  String get _initial {
    final trimmed = artist.name.trim();
    if (trimmed.isEmpty) return '?';
    return String.fromCharCode(trimmed.runes.first).toUpperCase();
  }

  Widget _fallback() => Container(
    width: _size,
    height: _size,
    decoration: const BoxDecoration(
      color: Colors.white12,
      shape: BoxShape.circle,
    ),
    alignment: Alignment.center,
    child: Text(
      _initial,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 18,
        fontWeight: FontWeight.w600,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final url = artist.avatarUrl.trim();
    if (url.isEmpty) return _fallback();
    return ClipOval(
      child: SizedBox(
        width: _size,
        height: _size,
        child: CachedNetworkImage(
          imageUrl: url,
          fit: BoxFit.cover,
          placeholder: (_, _) => _fallback(),
          errorWidget: (_, _, _) => _fallback(),
        ),
      ),
    );
  }
}

class _InfoDetailRow extends StatelessWidget {
  final String label;
  final String value;

  const _InfoDetailRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        width: 96,
        child: Text(
          label,
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: Colors.white60),
        ),
      ),
      Expanded(
        child: Text(
          value,
          style: Theme.of(
            context,
          ).textTheme.bodyLarge?.copyWith(color: Colors.white),
        ),
      ),
    ],
  );
}
