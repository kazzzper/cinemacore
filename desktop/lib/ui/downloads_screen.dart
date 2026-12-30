import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/app_services.dart';
import '../core/download_manager.dart';
import '../theme/cinema_theme.dart';
import 'layout.dart';
import 'player_view.dart';
import 'resource_downloads.dart';
import 'widgets.dart';

class DownloadsScreen extends StatelessWidget {
  const DownloadsScreen({super.key, required this.services});

  final AppServices services;

  Future<void> _chooseFolder(BuildContext context) async {
    final folder = await getDirectoryPath(confirmButtonText: 'Use this folder');
    if (folder == null || folder.isEmpty) return;
    services.settings.setDownloadFolder(folder);
    if (context.mounted) {
      showAppSnackBar(context, 'Downloads will be saved to $folder');
    }
  }

  void _playLocal(BuildContext context, DownloadTask task) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlayerScreen(
          services: services,
          title: task.title,
          streamUrl: task.savePath,
          httpHeaders: const {},
          subtitles: const [],
          subjectId: 'download:${task.id}',
          poster: '',
          localFile: true,
        ),
      ),
    );
  }

  Future<void> _saveCopy(BuildContext context, DownloadTask task) async {
    final location = await getSaveLocation(
      suggestedName: task.fileName.isEmpty ? 'cinemacore-download.mkv' : task.fileName,
      acceptedTypeGroups: const [],
    );
    if (location == null || location.path.isEmpty) return;
    try {
      if (File(location.path).absolute.path == File(task.savePath).absolute.path) return;
      await File(task.savePath).copy(location.path);
      if (context.mounted) showAppSnackBar(context, 'Saved a copy to ${location.path}');
    } catch (_) {
      if (context.mounted) showAppSnackBar(context, 'Could not save the copy.');
    }
  }

  Future<void> _showInFolder(DownloadTask task) async {
    final dir = Directory(task.savePath).parent.path;
    try {
      if (Platform.isWindows) {
        await Process.run('explorer.exe', [dir]);
      } else if (Platform.isMacOS) {
        await Process.run('open', [dir]);
      } else {
        await Process.run('xdg-open', [dir]);
      }
    } catch (_) {
      // Opening a file manager is best-effort.
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final metrics = LayoutMetrics(constraints.maxWidth);
        return ListenableBuilder(
          listenable: Listenable.merge([services.downloads, services.settings]),
          builder: (context, _) {
            final tasks = services.downloads.tasks;
            final active = tasks.where((t) => t.isActive).length;
            final done = tasks.where((t) => t.status == DownloadStatus.completed).length;
            return SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(metrics.gutter, 8, metrics.gutter, 40),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: CinemaColors.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: CinemaColors.separator),
                    ),
                    child: Row(
                      children: [
                        const Icon(LucideIcons.folderDown, color: CinemaColors.textSecondary),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                services.settings.downloadFolder,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '$active in progress · $done finished',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        OutlinedButton.icon(
                          onPressed: () => _chooseFolder(context),
                          icon: const Icon(LucideIcons.folderOpen, size: 16),
                          label: const Text('Change folder'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (services.settings.resourceDetectorsEnabled)
                    FindDownloadsForm(services: services)
                  else
                    Text(
                      'Find third-party downloads is off in Settings.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Text('Your downloads', style: Theme.of(context).textTheme.titleLarge),
                      const Spacer(),
                      if (tasks.isNotEmpty)
                        Text(
                          '${tasks.length} ${tasks.length == 1 ? 'item' : 'items'}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (tasks.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 28),
                      child: StateMessage(
                        icon: LucideIcons.download,
                        title: 'No downloads yet',
                        message:
                            'Use Find downloads above or the download panel on a title to queue a file.',
                      ),
                    )
                  else
                    for (final task in tasks)
                      _TaskTile(
                        task: task,
                        onPause: () => services.downloads.pause(task),
                        onResume: () => services.downloads.resume(task),
                        onCancel: () => services.downloads.cancel(task),
                        onRemove: () => services.downloads.remove(task),
                        onPlay: task.status == DownloadStatus.completed
                            ? () => _playLocal(context, task)
                            : null,
                        onSaveCopy: task.status == DownloadStatus.completed
                            ? () => _saveCopy(context, task)
                            : null,
                        onShowInFolder: task.status == DownloadStatus.completed
                            ? () => _showInFolder(task)
                            : null,
                      ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _TaskTile extends StatelessWidget {
  const _TaskTile({
    required this.task,
    required this.onPause,
    required this.onResume,
    required this.onCancel,
    required this.onRemove,
    this.onPlay,
    this.onSaveCopy,
    this.onShowInFolder,
  });

  final DownloadTask task;
  final VoidCallback onPause;
  final VoidCallback onResume;
  final VoidCallback onCancel;
  final VoidCallback onRemove;
  final VoidCallback? onPlay;
  final VoidCallback? onSaveCopy;
  final VoidCallback? onShowInFolder;

  String get _statusLabel {
    switch (task.status) {
      case DownloadStatus.resolving:
        return 'Resolving the download page…';
      case DownloadStatus.downloading:
        final pct = task.totalBytes > 0 ? '${(task.progress * 100).toStringAsFixed(0)}%' : '';
        final speed = task.speedBps > 0 ? '  ·  ${formatBytes(task.speedBps.round())}/s' : '';
        if (task.totalBytes > 0) {
          return '$pct  ·  ${formatBytes(task.receivedBytes)} of ${formatBytes(task.totalBytes)}$speed';
        }
        return '${formatBytes(task.receivedBytes)}$speed';
      case DownloadStatus.paused:
        return 'Paused  ·  ${formatBytes(task.receivedBytes)} downloaded';
      case DownloadStatus.completed:
        return 'Ready  ·  ${formatBytes(task.receivedBytes)}  ·  ${task.savePath}';
      case DownloadStatus.failed:
        return task.error ?? 'The download failed.';
      case DownloadStatus.cancelled:
        return 'Cancelled';
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = task.isActive;
    final errorColor = Theme.of(context).colorScheme.error;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: CinemaColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: CinemaColors.separator),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                task.status == DownloadStatus.completed
                    ? LucideIcons.circleCheck
                    : task.status == DownloadStatus.failed
                        ? LucideIcons.circleAlert
                        : LucideIcons.download,
                size: 20,
                color: task.status == DownloadStatus.completed
                    ? CinemaColors.accentGreen
                    : task.status == DownloadStatus.failed
                        ? errorColor
                        : CinemaColors.textSecondary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      task.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _statusLabel,
                      maxLines: task.status == DownloadStatus.completed ? 1 : 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: task.status == DownloadStatus.failed ? errorColor : null,
                          ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (task.status == DownloadStatus.downloading ||
              task.status == DownloadStatus.resolving) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: task.status == DownloadStatus.resolving
                    ? null
                    : (task.totalBytes > 0 ? task.progress : null),
                minHeight: 4,
                backgroundColor: CinemaColors.separator,
              ),
            ),
          ] else if (task.status == DownloadStatus.paused &&
              task.receivedBytes > 0 &&
              task.totalBytes > 0) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: task.progress,
                minHeight: 4,
                backgroundColor: CinemaColors.separator,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (task.status == DownloadStatus.downloading)
                OutlinedButton.icon(
                  onPressed: onPause,
                  icon: const Icon(LucideIcons.pause, size: 15),
                  label: const Text('Pause'),
                ),
              if (task.status == DownloadStatus.paused ||
                  task.status == DownloadStatus.failed ||
                  task.status == DownloadStatus.cancelled)
                OutlinedButton.icon(
                  onPressed: onResume,
                  icon: const Icon(LucideIcons.play, size: 15),
                  label: Text(task.status == DownloadStatus.failed ? 'Retry' : 'Resume'),
                ),
              if (active)
                TextButton.icon(
                  onPressed: onCancel,
                  icon: const Icon(LucideIcons.x, size: 15),
                  label: const Text('Cancel'),
                ),
              if (onPlay != null)
                FilledButton.icon(
                  onPressed: onPlay,
                  icon: const Icon(LucideIcons.play, size: 15),
                  label: const Text('Play'),
                ),
              if (onSaveCopy != null)
                OutlinedButton.icon(
                  onPressed: onSaveCopy,
                  icon: const Icon(LucideIcons.save, size: 15),
                  label: const Text('Save a copy…'),
                ),
              if (onShowInFolder != null)
                TextButton.icon(
                  onPressed: onShowInFolder,
                  icon: const Icon(LucideIcons.folderOpen, size: 15),
                  label: const Text('Show in folder'),
                ),
              TextButton.icon(
                onPressed: onRemove,
                icon: const Icon(LucideIcons.trash2, size: 15),
                label: const Text('Remove'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
