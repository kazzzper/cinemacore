import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/app_services.dart';
import '../core/models.dart';
import 'player_view.dart';
import 'web_player_screen.dart';

const String mediaUserAgent = 'MovieBoxPro/16.2.1 (Android 14; com.community.mbox.in)';

StreamRendition pickStream(List<StreamRendition> streams, String preference) {
  if (streams.isEmpty) {
    throw const ApiException(pickStreamEmptyMessage);
  }
  if (preference != 'auto') {
    for (final stream in streams) {
      if (!stream.isWeb && stream.quality.contains(preference)) return stream;
    }
  }
  for (final stream in streams) {
    if (!stream.isWeb) {
      if (preference == 'auto') {
        final label = stream.quality.toLowerCase();
        if (label.contains('1080')) return stream;
      }
    }
  }
  for (final stream in streams) {
    if (!stream.isWeb) return stream;
  }
  return streams.first;
}

const String pickStreamEmptyMessage =
    'No playable source was found for this title. Try another title or source.';

Map<String, String> mediaHeaders(StreamRendition stream) => {
      'User-Agent': mediaUserAgent,
      if (stream.cookie.isNotEmpty) 'Cookie': stream.cookie,
      if (stream.referer.isNotEmpty) 'Referer': stream.referer,
    };

/// Resolves play-info and opens the native player or the KindWeb web player.
Future<void> launchSubjectPlayback(
  BuildContext context,
  AppServices services, {
  required Subject subject,
  String? playSubjectId,
  int season = 0,
  int episode = 0,
  String? displayTitle,
  double? initialPosition,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const Center(
      child: CircularProgressIndicator(),
    ),
  );
  PlayInfo info;
  try {
    info = await services.api.play(
      playSubjectId ?? subject.id,
      season: season,
      episode: episode,
    );
  } on ApiException catch (error) {
    if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
    if (messenger != null) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(error.message)));
    }
    return;
  } catch (_) {
    if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
    if (messenger != null) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('The stream could not be resolved. Try again.')),
        );
    }
    return;
  }
  if (!context.mounted) return;
  Navigator.of(context, rootNavigator: true).pop();

  final StreamRendition picked;
  try {
    picked = pickStream(info.streams, services.settings.defaultQuality);
  } on ApiException catch (error) {
    if (messenger != null) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(error.message)));
    }
    return;
  }

  final title = displayTitle ?? subject.title;
  final resume = services.settings.resumeFor(subject.id, season, episode);
  final startAt = initialPosition ?? resume?.position ?? 0;

  if (picked.isWeb) {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => WebPlayerScreen(
          services: services,
          url: picked.url,
          title: title,
          subjectId: subject.id,
          poster: subject.poster,
          season: season,
          episode: episode,
          initialPosition: startAt,
        ),
      ),
    );
    return;
  }

  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => PlayerScreen(
        services: services,
        title: title,
        streamUrl: picked.url,
        httpHeaders: mediaHeaders(picked),
        subtitles: info.subtitles,
        subjectId: subject.id,
        poster: subject.poster,
        season: season,
        episode: episode,
        initialPosition: startAt,
      ),
    ),
  );
}

bool _isManifestUrl(String url) {
  final lower = url.toLowerCase();
  return lower.contains('.m3u8') || lower.contains('.mpd');
}

/// Resolves play-info and queues a direct progressive file into [DownloadManager].
Future<void> launchSubjectDownload(
  BuildContext context,
  AppServices services, {
  required Subject subject,
  String? playSubjectId,
  int season = 0,
  int episode = 0,
  String? displayTitle,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  void toast(String message) {
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const Center(child: CircularProgressIndicator()),
  );
  PlayInfo info;
  try {
    info = await services.api.play(
      playSubjectId ?? subject.id,
      season: season,
      episode: episode,
    );
  } on ApiException catch (error) {
    if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
    toast(error.message);
    return;
  } catch (_) {
    if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
    toast('The download source could not be resolved. Try again.');
    return;
  }
  if (!context.mounted) return;
  Navigator.of(context, rootNavigator: true).pop();

  final directStreams = info.streams
      .where((s) => !s.isWeb && s.url.isNotEmpty && !_isManifestUrl(s.url))
      .toList(growable: false);
  if (directStreams.isEmpty) {
    toast('Only streaming embeds or playlists are available for this title.');
    return;
  }

  final picked = pickStream(directStreams, services.settings.defaultQuality);
  final title = displayTitle ?? subject.title;
  await services.downloads.enqueueDirect(
    title: title,
    url: picked.url,
    referer: picked.referer,
  );
  toast('Queued download: $title (${picked.quality})');
}
