import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/api_client.dart';
import '../core/app_services.dart';
import '../core/models.dart';
import '../theme/cinema_theme.dart';
import 'widgets.dart';

const _kindOptions = <String, String>{
  '': 'Any',
  'movie': 'Movie',
  'series': 'Series',
};

class ResourceDownloadsPanel extends StatefulWidget {
  const ResourceDownloadsPanel({
    super.key,
    required this.services,
    required this.title,
    this.year = 0,
    this.kind = '',
    this.season = 0,
    this.episode = 0,
  });

  final AppServices services;
  final String title;
  final int year;
  final String kind;
  final int season;
  final int episode;

  @override
  State<ResourceDownloadsPanel> createState() => _ResourceDownloadsPanelState();
}

class _ResourceDownloadsPanelState extends State<ResourceDownloadsPanel> {
  bool _loaded = false;
  bool _loading = false;
  String? _error;
  List<ResourceDetector> _items = const [];

  Future<void> _find() async {
    setState(() {
      _loading = true;
      _error = null;
      _loaded = true;
    });
    try {
      final items = await widget.services.api.resources(
        title: widget.title,
        year: widget.year,
        season: widget.season,
        episode: widget.episode,
        kind: widget.kind,
      );
      if (!mounted) return;
      setState(() {
        _items = items.where((r) => r.isDownload).toList(growable: false);
        _loading = false;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'The download search failed. Try again.';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.services.settings.resourceDetectorsEnabled;
    if (!enabled) {
      return _PanelShell(
        child: Text(
          'Download finding is off. Turn on “Find third-party downloads” in Settings to use it.',
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: CinemaColors.textSecondary,
              ),
        ),
      );
    }
    return _PanelShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.download, size: 18, color: CinemaColors.textSecondary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Download files for this title',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              OutlinedButton.icon(
                onPressed: _loading ? null : _find,
                icon: const Icon(LucideIcons.search, size: 16),
                label: Text(_loaded ? 'Search again' : 'Find downloads'),
              ),
            ],
          ),
          if (_loading) ...[
            const SizedBox(height: 16),
            const LinearProgressIndicator(minHeight: 2),
            const SizedBox(height: 8),
            Text(
              'Searching download sources…',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.error,
                  ),
            ),
          ],
          if (_loaded && !_loading && _error == null) ...[
            const SizedBox(height: 12),
            if (_items.isEmpty)
              Text(
                'No download files were found for this title.',
                style: Theme.of(context).textTheme.bodySmall,
              )
            else
              for (final item in _items)
                _ResourceRow(services: widget.services, resource: item, title: widget.title),
          ],
        ],
      ),
    );
  }
}

class FindDownloadsForm extends StatefulWidget {
  const FindDownloadsForm({super.key, required this.services});

  final AppServices services;

  @override
  State<FindDownloadsForm> createState() => _FindDownloadsFormState();
}

class _FindDownloadsFormState extends State<FindDownloadsForm> {
  final _title = TextEditingController();
  final _year = TextEditingController();
  final _season = TextEditingController();
  final _episode = TextEditingController();
  String _kind = '';
  bool _loading = false;
  String? _error;
  List<ResourceDetector> _items = const [];
  bool _searched = false;

  @override
  void dispose() {
    _title.dispose();
    _year.dispose();
    _season.dispose();
    _episode.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _error = 'Enter a title to search download files.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _searched = true;
    });
    try {
      final items = await widget.services.api.resources(
        title: title,
        year: int.tryParse(_year.text.trim()) ?? 0,
        season: int.tryParse(_season.text.trim()) ?? 0,
        episode: int.tryParse(_episode.text.trim()) ?? 0,
        kind: _kind,
      );
      if (!mounted) return;
      setState(() {
        _items = items.where((r) => r.isDownload).toList(growable: false);
        _loading = false;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'The download search failed. Try again.';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return _PanelShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.search, size: 18, color: CinemaColors.textSecondary),
              const SizedBox(width: 8),
              Text('Find downloads', style: Theme.of(context).textTheme.titleMedium),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 260,
                child: TextField(
                  controller: _title,
                  onSubmitted: (_) => _search(),
                  decoration: const InputDecoration(
                    labelText: 'Title',
                    isDense: true,
                  ),
                ),
              ),
              SizedBox(
                width: 90,
                child: TextField(
                  controller: _year,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Year', isDense: true),
                ),
              ),
              SizedBox(
                width: 100,
                child: TextField(
                  controller: _season,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Season', isDense: true),
                ),
              ),
              SizedBox(
                width: 100,
                child: TextField(
                  controller: _episode,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Episode', isDense: true),
                ),
              ),
              SizedBox(
                width: 120,
                child: DropdownButtonFormField<String>(
                  initialValue: _kind,
                  isDense: true,
                  decoration: const InputDecoration(labelText: 'Kind', isDense: true),
                  items: [
                    for (final entry in _kindOptions.entries)
                      DropdownMenuItem(value: entry.key, child: Text(entry.value)),
                  ],
                  onChanged: (value) => setState(() => _kind = value ?? ''),
                ),
              ),
              FilledButton.icon(
                onPressed: _loading ? null : _search,
                icon: const Icon(LucideIcons.search, size: 16),
                label: const Text('Search'),
              ),
            ],
          ),
          if (_loading) ...[
            const SizedBox(height: 14),
            const LinearProgressIndicator(minHeight: 2),
          ],
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(
              _error!,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.error,
                  ),
            ),
          ],
          if (_searched && !_loading && _error == null) ...[
            const SizedBox(height: 10),
            if (_items.isEmpty)
              Text(
                'No download files were found. Try a shorter title or a different year.',
                style: Theme.of(context).textTheme.bodySmall,
              )
            else
              for (final item in _items)
                _ResourceRow(
                  services: widget.services,
                  resource: item,
                  title: _title.text.trim(),
                ),
          ],
        ],
      ),
    );
  }
}

class _PanelShell extends StatelessWidget {
  const _PanelShell({required this.child});

  final Widget child;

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
      child: child,
    );
  }
}

class _ResourceRow extends StatelessWidget {
  const _ResourceRow({
    required this.services,
    required this.resource,
    required this.title,
  });

  final AppServices services;
  final ResourceDetector resource;
  final String title;

  @override
  Widget build(BuildContext context) {
    final details = <String>[
      if (resource.provider.isNotEmpty) resource.provider,
      if (resource.quality.isNotEmpty) resource.quality,
      if (resource.size.isNotEmpty) resource.size,
      if (resource.season > 0)
        'S${resource.season}${resource.episode > 0 ? ' E${resource.episode}' : ''}',
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          const Icon(LucideIcons.fileVideo, size: 18, color: CinemaColors.textSecondary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  resource.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                if (details.isNotEmpty)
                  Text(details.join('  ·  '), style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
          const SizedBox(width: 12),
          OutlinedButton.icon(
            onPressed: () async {
              await services.downloads.enqueueResource(
                resource,
                title: title.isNotEmpty ? title : resource.name,
              );
              if (context.mounted) {
                showAppSnackBar(context, 'Download queued — see Downloads.');
              }
            },
            icon: const Icon(LucideIcons.download, size: 16),
            label: const Text('Download'),
          ),
        ],
      ),
    );
  }
}
