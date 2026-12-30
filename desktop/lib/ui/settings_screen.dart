import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/app_config.dart';
import '../core/app_services.dart';
import '../core/sidecar_service.dart';
import '../theme/cinema_theme.dart';
import 'layout.dart';
import 'widgets.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.services});

  final AppServices services;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _reconnecting = false;

  Future<void> _reconnect() async {
    setState(() => _reconnecting = true);
    await widget.services.reconnect();
    if (mounted) {
      setState(() => _reconnecting = false);
      showAppSnackBar(
        context,
        widget.services.sidecar.status == SidecarStatus.running
            ? 'Connected to the local server.'
            : 'The local server is still unavailable.',
      );
    }
  }

  Future<void> _chooseFolder() async {
    final folder = await getDirectoryPath(confirmButtonText: 'Use this folder');
    if (folder == null || folder.isEmpty) return;
    widget.services.settings.setDownloadFolder(folder);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final metrics = LayoutMetrics(constraints.maxWidth);
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(metrics.gutter, 8, metrics.gutter, 48),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: ListenableBuilder(
                listenable: Listenable.merge([
                  widget.services.settings,
                  widget.services.sidecar,
                ]),
                builder: (context, _) {
                  final settings = widget.services.settings;
                  final sidecar = widget.services.sidecar;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _SettingsSection(
                        title: 'Server',
                        icon: LucideIcons.server,
                        children: [
                          _InfoRow(
                            label: 'Status',
                            value: switch (sidecar.status) {
                              SidecarStatus.running => 'Connected',
                              SidecarStatus.starting => 'Starting…',
                              SidecarStatus.stopped => 'Stopped',
                              SidecarStatus.unavailable => 'Unavailable',
                            },
                            valueColor: sidecar.status == SidecarStatus.running
                                ? CinemaColors.accentGreen
                                : CinemaColors.textSecondary,
                          ),
                          _InfoRow(
                            label: 'Address',
                            value: sidecar.baseUri?.toString() ?? '—',
                          ),
                          _InfoRow(label: 'App version', value: AppConfig.displayVersion),
                          if (sidecar.lastError != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              sidecar.lastError!,
                              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: Theme.of(context).colorScheme.error,
                                  ),
                            ),
                          ],
                          if (sidecar.logLines.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: CinemaColors.canvas,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: CinemaColors.separator),
                              ),
                              child: Text(
                                sidecar.logLines.reversed.take(6).toList().reversed.join('\n'),
                                maxLines: 8,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 11,
                                  color: CinemaColors.textSecondary,
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            onPressed: _reconnecting ? null : _reconnect,
                            icon: _reconnecting
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : const Icon(LucideIcons.refreshCw, size: 16),
                            label: Text(_reconnecting ? 'Reconnecting…' : 'Retry connection'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      _SettingsSection(
                        title: 'Downloads',
                        icon: LucideIcons.download,
                        children: [
                          Text(
                            'Save to',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  settings.downloadFolder,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.bodyMedium,
                                ),
                              ),
                              const SizedBox(width: 12),
                              OutlinedButton.icon(
                                onPressed: _chooseFolder,
                                icon: const Icon(LucideIcons.folderOpen, size: 16),
                                label: const Text('Choose folder'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('Connections per file',
                                        style: Theme.of(context).textTheme.titleSmall),
                                    Text(
                                      'Segmented range requests used by downloads.',
                                      style: Theme.of(context).textTheme.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                              DropdownButton<int>(
                                value: settings.connections,
                                underline: const SizedBox.shrink(),
                                items: const [1, 2, 3, 4, 6, 8, 10, 16, 32]
                                    .map((n) => DropdownMenuItem(
                                          value: n,
                                          child: Text('$n'),
                                        ))
                                    .toList(growable: false),
                                onChanged: (value) {
                                  if (value != null) settings.setConnections(value);
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('Find third-party downloads',
                                        style: Theme.of(context).textTheme.titleSmall),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Uses the Thenkiri detector to find file downloads. Off sends no detector requests.',
                                      style: Theme.of(context).textTheme.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              Switch(
                                value: settings.resourceDetectorsEnabled,
                                onChanged: settings.setResourceDetectorsEnabled,
                              ),
                            ],
                          ),
                          Text(
                            'Downloaded files carry their direct link only for this session; resume resolves the page again when needed.',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      _SettingsSection(
                        title: 'Playback',
                        icon: LucideIcons.play,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('Default quality',
                                        style: Theme.of(context).textTheme.titleSmall),
                                    Text(
                                      'Auto opens a stream at or below 1080p.',
                                      style: Theme.of(context).textTheme.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                              DropdownButton<String>(
                                value: settings.defaultQuality,
                                underline: const SizedBox.shrink(),
                                items: const [
                                  DropdownMenuItem(value: 'auto', child: Text('Auto')),
                                  DropdownMenuItem(value: '1080', child: Text('1080p')),
                                  DropdownMenuItem(value: '720', child: Text('720p')),
                                  DropdownMenuItem(value: '2160', child: Text('2160p')),
                                  DropdownMenuItem(value: '480', child: Text('480p')),
                                ],
                                onChanged: (value) {
                                  if (value != null) settings.setDefaultQuality(value);
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('Hardware decoding',
                                        style: Theme.of(context).textTheme.titleSmall),
                                    Text(
                                      'Passed to libmpv as hwdec. auto-safe is the default.',
                                      style: Theme.of(context).textTheme.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                              DropdownButton<String>(
                                value: settings.hwdec,
                                underline: const SizedBox.shrink(),
                                items: const [
                                  DropdownMenuItem(value: 'auto-safe', child: Text('auto-safe')),
                                  DropdownMenuItem(value: 'auto', child: Text('auto')),
                                  DropdownMenuItem(value: 'no', child: Text('Off')),
                                ],
                                onChanged: (value) {
                                  if (value != null) settings.setHwdec(value);
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'Subtitle delay and drift corrections are saved per title, language and source. Open the CC panel in the player to adjust them.',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      _SettingsSection(
                        title: 'Library',
                        icon: LucideIcons.bookmark,
                        children: [
                          _InfoRow(
                            label: 'Watchlist',
                            value: '${settings.watchlist.length} ${settings.watchlist.length == 1 ? 'title' : 'titles'}',
                          ),
                          _InfoRow(
                            label: 'Continue Watching',
                            value: '${settings.resumeEntries.length} ${settings.resumeEntries.length == 1 ? 'title' : 'titles'}',
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: [
                              OutlinedButton(
                                onPressed: settings.resumeEntries.isEmpty
                                    ? null
                                    : () {
                                        settings.clearResume();
                                        showAppSnackBar(context, 'Continue Watching cleared.');
                                      },
                                child: const Text('Clear Continue Watching'),
                              ),
                              OutlinedButton(
                                onPressed: settings.watchlist.isEmpty
                                    ? null
                                    : () {
                                        settings.clearWatchlist();
                                        showAppSnackBar(context, 'Watchlist cleared.');
                                      },
                                child: const Text('Clear watchlist'),
                              ),
                              OutlinedButton(
                                onPressed: settings.recentSearches.isEmpty
                                    ? null
                                    : () {
                                        settings.clearRecentSearches();
                                        showAppSnackBar(context, 'Recent searches cleared.');
                                      },
                                child: const Text('Clear recent searches'),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      _SettingsSection(
                        title: 'About',
                        icon: LucideIcons.info,
                        children: [
                          const Text(
                            'Cinemacore Desktop uses the local Go server as its catalogue and provider gateway, libmpv for native playback, and a hardened WebView for web embeds. Provider traffic stays on this device.',
                            style: TextStyle(color: CinemaColors.textSecondary, height: 1.45),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Version ${AppConfig.displayVersion}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({
    required this.title,
    required this.icon,
    required this.children,
  });

  final String title;
  final IconData icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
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
              Icon(icon, size: 18, color: CinemaColors.textSecondary),
              const SizedBox(width: 8),
              Text(title, style: Theme.of(context).textTheme.titleLarge),
            ],
          ),
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value, this.valueColor});

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 130,
            child: Text(label, style: Theme.of(context).textTheme.bodySmall),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: valueColor),
            ),
          ),
        ],
      ),
    );
  }
}
