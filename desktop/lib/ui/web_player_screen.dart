import 'dart:async';
import 'dart:io';

import 'package:desktop_webview_window/desktop_webview_window.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/app_services.dart';
import '../core/web_ad_block.dart' as ad_block;
import '../theme/cinema_theme.dart';
import 'widgets.dart';

/// Opens a `web`-kind rendition in a hardened native WebView window.
///
/// The embed owns the clock and quality. The injected document-start script
/// stubs pop-unders, blocks the known ad endpoints and reports progress, and
/// the navigation callback denies ad hosts and off-site redirects after
/// playback has started.
class WebPlayerScreen extends StatefulWidget {
  const WebPlayerScreen({
    super.key,
    required this.services,
    required this.url,
    required this.title,
    this.subjectId = '',
    this.poster = '',
    this.season = 0,
    this.episode = 0,
    this.initialPosition = 0,
  });

  final AppServices services;
  final String url;
  final String title;
  final String subjectId;
  final String poster;
  final int season;
  final int episode;
  final double initialPosition;

  @override
  State<WebPlayerScreen> createState() => _WebPlayerScreenState();
}

class _WebPlayerScreenState extends State<WebPlayerScreen> {
  Webview? _webview;
  bool _opening = true;
  bool _playbackStarted = false;
  String? _error;
  DateTime _lastSave = DateTime.fromMillisecondsSinceEpoch(0);
  StreamSubscription<WebviewLoadError>? _loadErrorSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _open());
  }

  Future<void> _open() async {
    setState(() {
      _opening = true;
      _error = null;
    });
    try {
      final webview = await WebviewWindow.create(
        configuration: CreateConfiguration(
          title: widget.title,
          windowWidth: 1440,
          windowHeight: 810,
        ),
      );
      _webview = webview;
      await webview.addScriptToExecuteOnDocumentCreated(
        ad_block.webAdBlockScript(
          startAt: widget.initialPosition > 0 ? widget.initialPosition : null,
        ),
      );
      webview.addJavaScriptHandler('playing', (data, origin) {
        _playbackStarted = true;
      });
      webview.addJavaScriptHandler('progress', (data, origin) {
        if (data is! Map) return;
        final p = (data['p'] as num?)?.toDouble() ?? 0;
        final d = (data['d'] as num?)?.toDouble() ?? 0;
        if (widget.subjectId.isEmpty || d <= 0) return;
        final now = DateTime.now();
        if (now.difference(_lastSave).inSeconds < 4) return;
        _lastSave = now;
        widget.services.settings.recordResume(
          subjectId: widget.subjectId,
          title: widget.title,
          poster: widget.poster,
          season: widget.season,
          episode: widget.episode,
          position: p,
          duration: d,
        );
      });
      await webview.setOnUrlRequestCallback(
        (target) => ad_block.allowWebNavigation(
          target,
          embedUrl: widget.url,
          playbackStarted: _playbackStarted,
        ),
      );
      _loadErrorSub = webview.onLoadError.listen((error) {
        if (!mounted) return;
        if (error.kind == WebviewLoadErrorKind.connection ||
            error.kind == WebviewLoadErrorKind.hostLookup ||
            error.kind == WebviewLoadErrorKind.timeout) {
          setState(() => _error = 'The web player could not be reached. Check your connection.');
        }
      });
      await webview.launch(widget.url);
      if (!mounted) return;
      setState(() => _opening = false);
      unawaited(webview.onClose.then((_) {
        if (!mounted) return;
        setState(() => _webview = null);
        Navigator.of(context).maybePop();
      }));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _opening = false;
        _error = 'The embedded web player is not available on this system.';
      });
    }
  }

  Future<void> _openInBrowser() async {
    try {
      if (Platform.isWindows) {
        await Process.start('cmd', ['/c', 'start', '', widget.url], mode: ProcessStartMode.detached);
      } else if (Platform.isMacOS) {
        await Process.start('open', [widget.url], mode: ProcessStartMode.detached);
      } else {
        await Process.start('xdg-open', [widget.url], mode: ProcessStartMode.detached);
      }
    } catch (_) {
      if (mounted) showAppSnackBar(context, 'Could not open the browser.');
    }
  }

  Future<void> _close() async {
    final webview = _webview;
    _webview = null;
    if (webview != null) {
      try {
        await webview.close();
      } catch (_) {}
    }
    if (mounted) Navigator.of(context).maybePop();
  }

  @override
  void dispose() {
    _loadErrorSub?.cancel();
    final webview = _webview;
    if (webview != null) {
      webview.close().catchError((_) {});
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: CinemaColors.canvas,
      body: Column(
        children: [
          Container(
            height: 60,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: CinemaColors.separator)),
            ),
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Back (Esc)',
                  onPressed: _close,
                  icon: const Icon(LucideIcons.arrowLeft),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(
                          color: CinemaColors.surface,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: CinemaColors.separator),
                        ),
                        child: Icon(
                          _error != null ? LucideIcons.circleAlert : LucideIcons.globe,
                          size: 28,
                          color: _error != null
                              ? Theme.of(context).colorScheme.error
                              : CinemaColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        _error ?? (_opening ? 'Opening web player…' : 'Web player is open'),
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _error != null
                            ? 'Try opening the embed in your system browser as a fallback. Ad blocking is applied only inside the app web player.'
                            : 'This title plays in a separate hardened WebView window. Pop-ups and known ad hosts are blocked. Playback position is remembered when the page reports it.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: CinemaColors.textSecondary,
                            ),
                      ),
                      const SizedBox(height: 20),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        alignment: WrapAlignment.center,
                        children: [
                          FilledButton.icon(
                            onPressed: _opening ? null : _open,
                            icon: const Icon(LucideIcons.refreshCw, size: 16),
                            label: const Text('Reopen web player'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _openInBrowser,
                            icon: const Icon(LucideIcons.externalLink, size: 16),
                            label: const Text('Open in browser'),
                          ),
                          OutlinedButton(
                            onPressed: _close,
                            child: const Text('Close'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
