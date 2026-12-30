import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:window_manager/window_manager.dart';

import '../core/app_services.dart';
import '../core/sidecar_service.dart';
import '../theme/cinema_theme.dart';
import 'downloads_screen.dart';
import 'home_screen.dart';
import 'layout.dart';
import 'rankings_screen.dart';
import 'search_screen.dart';
import 'settings_screen.dart';
import 'watchlist_screen.dart';
import 'widgets.dart';

enum _NavTab { home, search, watchlist, rankings, downloads, settings }

/// Desktop shell with integrated dark titlebar controls (minimize / maximize /
/// close), collapsible sidebar with the bundled brand icon, subtle ambient
/// backdrop, and non-intrusive keyboard shortcuts.
class DesktopShell extends StatefulWidget {
  const DesktopShell({super.key, required this.services});

  final AppServices services;

  @override
  State<DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends State<DesktopShell> {
  _NavTab _tab = _NavTab.home;
  bool? _sidebarExpandedOverride;
  final FocusNode _searchFocus = FocusNode();
  final GlobalKey<HomeScreenState> _homeKey = GlobalKey<HomeScreenState>();

  @override
  void dispose() {
    _searchFocus.dispose();
    super.dispose();
  }

  void _selectTab(_NavTab tab, {bool focusSearch = false}) {
    setState(() => _tab = tab);
    if (focusSearch) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _searchFocus.requestFocus();
      });
    }
  }

  void _handleFocusSearch() => _selectTab(_NavTab.search, focusSearch: true);

  void _handleRefresh() {
    if (_tab == _NavTab.home) {
      _homeKey.currentState?.reload(forceRefresh: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): _handleFocusSearch,
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): _handleFocusSearch,
        const SingleActivator(LogicalKeyboardKey.f5): _handleRefresh,
        const SingleActivator(LogicalKeyboardKey.keyR, control: true): _handleRefresh,
        const SingleActivator(LogicalKeyboardKey.digit1, control: true): () =>
            _selectTab(_NavTab.home),
        const SingleActivator(LogicalKeyboardKey.digit2, control: true): () =>
            _selectTab(_NavTab.search),
        const SingleActivator(LogicalKeyboardKey.digit3, control: true): () =>
            _selectTab(_NavTab.watchlist),
        const SingleActivator(LogicalKeyboardKey.digit4, control: true): () =>
            _selectTab(_NavTab.rankings),
        const SingleActivator(LogicalKeyboardKey.digit5, control: true): () =>
            _selectTab(_NavTab.downloads),
        const SingleActivator(LogicalKeyboardKey.digit6, control: true): () =>
            _selectTab(_NavTab.settings),
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isCompact = constraints.maxWidth < 700;
          final sidebarExpanded = _sidebarExpandedOverride ?? (constraints.maxWidth >= 1160);

          return Scaffold(
            backgroundColor: CinemaColors.canvas,
            bottomNavigationBar: isCompact ? _buildBottomBar() : null,
            body: Stack(
              fit: StackFit.expand,
              children: [
                const CinemaBackdrop(),
                Row(
                  children: [
                    if (!isCompact)
                      _DesktopSidebar(
                        expanded: sidebarExpanded,
                        selected: _tab,
                        onSelect: _selectTab,
                        onToggleExpand: () => setState(() {
                          _sidebarExpandedOverride = !sidebarExpanded;
                        }),
                      ),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, contentBox) {
                          final metrics = LayoutMetrics(contentBox.maxWidth);
                          return Column(
                            children: [
                              _buildHeader(metrics),
                              Expanded(
                                child: Center(
                                  child: ConstrainedBox(
                                    constraints: BoxConstraints(maxWidth: metrics.contentMaxWidth),
                                    child: IndexedStack(
                                      index: _tab.index,
                                      children: [
                                        HomeScreen(key: _homeKey, services: widget.services),
                                        SearchScreen(
                                          services: widget.services,
                                          focusNode: _searchFocus,
                                        ),
                                        WatchlistScreen(services: widget.services),
                                        RankingsScreen(services: widget.services),
                                        DownloadsScreen(services: widget.services),
                                        SettingsScreen(services: widget.services),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildHeader(LayoutMetrics metrics) {
    final hasWindowControls = Platform.isLinux || Platform.isWindows || Platform.isMacOS;
    return DragToMoveArea(
      child: Container(
        height: 54,
        decoration: BoxDecoration(
          color: CinemaColors.canvas.withValues(alpha: 0.72),
          border: const Border(bottom: BorderSide(color: CinemaColors.separator)),
        ),
        child: Padding(
          padding: EdgeInsets.only(left: metrics.gutter, right: 8),
          child: Row(
            children: [
              Text(
                _tabTitle(_tab),
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const SizedBox(width: 16),
              if (!metrics.compact && _tab != _NavTab.search)
                InkWell(
                  onTap: _handleFocusSearch,
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    width: metrics.wide ? 280 : 210,
                    height: 32,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: CinemaColors.surface,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: CinemaColors.separator),
                    ),
                    child: const Row(
                      children: [
                        Icon(LucideIcons.search, size: 14, color: CinemaColors.textSecondary),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Search movies & series…',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: CinemaColors.textSecondary,
                            ),
                          ),
                        ),
                        Text(
                          'Ctrl K',
                          style: TextStyle(
                            fontSize: 11,
                            color: CinemaColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              const Spacer(),
              ListenableBuilder(
                listenable: widget.services.sidecar,
                builder: (context, _) {
                  if (widget.services.sidecar.status != SidecarStatus.unavailable) {
                    return const SizedBox.shrink();
                  }
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: TextButton.icon(
                      onPressed: () => widget.services.reconnect(),
                      icon: const Icon(LucideIcons.triangleAlert, size: 14, color: CinemaColors.brand),
                      label: const Text(
                        'Server offline · Retry',
                        style: TextStyle(fontSize: 12, color: CinemaColors.textPrimary),
                      ),
                    ),
                  );
                },
              ),
              if (_tab == _NavTab.home)
                IconButton(
                  onPressed: _handleRefresh,
                  tooltip: 'Refresh (F5)',
                  iconSize: 16,
                  icon: const Icon(LucideIcons.refreshCw, color: CinemaColors.textSecondary),
                ),
              if (hasWindowControls) const _WindowControls(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBottomBar() {
    return NavigationBar(
      backgroundColor: CinemaColors.surface,
      indicatorColor: CinemaColors.elevated,
      selectedIndex: _tab.index,
      onDestinationSelected: (i) => _selectTab(_NavTab.values[i]),
      destinations: const [
        NavigationDestination(icon: Icon(LucideIcons.house), label: 'Home'),
        NavigationDestination(icon: Icon(LucideIcons.search), label: 'Search'),
        NavigationDestination(icon: Icon(LucideIcons.bookmark), label: 'My List'),
        NavigationDestination(icon: Icon(LucideIcons.trophy), label: 'Top'),
        NavigationDestination(icon: Icon(LucideIcons.download), label: 'Downloads'),
        NavigationDestination(icon: Icon(LucideIcons.settings), label: 'Settings'),
      ],
    );
  }

  String _tabTitle(_NavTab tab) => switch (tab) {
        _NavTab.home => 'Home',
        _NavTab.search => 'Search',
        _NavTab.watchlist => 'My List',
        _NavTab.rankings => 'Rankings',
        _NavTab.downloads => 'Downloads',
        _NavTab.settings => 'Settings',
      };
}

class _WindowControls extends StatelessWidget {
  const _WindowControls();

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _WindowButton(
          tooltip: 'Minimize',
          icon: LucideIcons.minus,
          onTap: () => windowManager.minimize(),
        ),
        _WindowButton(
          tooltip: 'Maximize',
          icon: LucideIcons.square,
          iconSize: 13,
          onTap: () async {
            if (await windowManager.isMaximized()) {
              await windowManager.unmaximize();
            } else {
              await windowManager.maximize();
            }
          },
        ),
        _WindowButton(
          tooltip: 'Close',
          icon: LucideIcons.x,
          hoverColor: CinemaColors.brand,
          onTap: () => windowManager.close(),
        ),
      ],
    );
  }
}

class _WindowButton extends StatefulWidget {
  const _WindowButton({
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.hoverColor = CinemaColors.elevated,
    this.iconSize = 15,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;
  final Color hoverColor;
  final double iconSize;

  @override
  State<_WindowButton> createState() => _WindowButtonState();
}

class _WindowButtonState extends State<_WindowButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: InkWell(
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(6),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: 34,
            height: 30,
            decoration: BoxDecoration(
              color: _hovered ? widget.hoverColor : Colors.transparent,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Icon(
              widget.icon,
              size: widget.iconSize,
              color: _hovered ? CinemaColors.textPrimary : CinemaColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _DesktopSidebar extends StatelessWidget {
  const _DesktopSidebar({
    required this.expanded,
    required this.selected,
    required this.onSelect,
    required this.onToggleExpand,
  });

  final bool expanded;
  final _NavTab selected;
  final ValueChanged<_NavTab> onSelect;
  final VoidCallback onToggleExpand;

  static const _items = [
    (_NavTab.home, LucideIcons.house, 'Home', 'Ctrl 1'),
    (_NavTab.search, LucideIcons.search, 'Search', 'Ctrl 2'),
    (_NavTab.watchlist, LucideIcons.bookmark, 'My List', 'Ctrl 3'),
    (_NavTab.rankings, LucideIcons.trophy, 'Rankings', 'Ctrl 4'),
    (_NavTab.downloads, LucideIcons.download, 'Downloads', 'Ctrl 5'),
    (_NavTab.settings, LucideIcons.settings, 'Settings', 'Ctrl 6'),
  ];

  @override
  Widget build(BuildContext context) {
    final width = expanded ? 212.0 : 68.0;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
      width: width,
      decoration: const BoxDecoration(
        color: CinemaColors.surface,
        border: Border(right: BorderSide(color: CinemaColors.separator)),
      ),
      child: Column(
        children: [
          DragToMoveArea(
            child: SizedBox(
              height: 54,
              child: LayoutBuilder(
                builder: (context, box) {
                  final showBrand = expanded && box.maxWidth >= 168;
                  return Padding(
                    padding: EdgeInsets.symmetric(horizontal: showBrand ? 14 : 8),
                    child: Row(
                      mainAxisAlignment:
                          showBrand ? MainAxisAlignment.spaceBetween : MainAxisAlignment.center,
                      children: [
                        if (showBrand)
                          Flexible(
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(6),
                                  child: Image.asset(
                                    'assets/icon.jpg',
                                    width: 26,
                                    height: 26,
                                    fit: BoxFit.cover,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                const Flexible(
                                  child: Text(
                                    'CINEMACORE',
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 1.0,
                                      color: CinemaColors.textPrimary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        IconButton(
                          onPressed: onToggleExpand,
                          tooltip: expanded ? 'Collapse sidebar' : 'Expand sidebar',
                          iconSize: 17,
                          icon: Icon(
                            expanded ? LucideIcons.panelLeftClose : LucideIcons.panelLeftOpen,
                            color: CinemaColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 8),
          for (final item in _items)
            _SidebarItem(
              expanded: expanded,
              selected: selected == item.$1,
              icon: item.$2,
              label: item.$3,
              shortcut: item.$4,
              onTap: () => onSelect(item.$1),
            ),
          const Spacer(),
        ],
      ),
    );
  }
}

class _SidebarItem extends StatefulWidget {
  const _SidebarItem({
    required this.expanded,
    required this.selected,
    required this.icon,
    required this.label,
    required this.shortcut,
    required this.onTap,
  });

  final bool expanded;
  final bool selected;
  final IconData icon;
  final String label;
  final String shortcut;
  final VoidCallback onTap;

  @override
  State<_SidebarItem> createState() => _SidebarItemState();
}

class _SidebarItemState extends State<_SidebarItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final active = widget.selected;
    final bg = active
        ? CinemaColors.elevated
        : _hovered
            ? CinemaColors.elevated.withValues(alpha: 0.55)
            : Colors.transparent;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Tooltip(
          message: widget.expanded ? '' : '${widget.label} (${widget.shortcut})',
          child: InkWell(
            onTap: widget.onTap,
            borderRadius: BorderRadius.circular(8),
            child: Container(
              height: 42,
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    width: 3,
                    height: active ? 22 : 0,
                    decoration: BoxDecoration(
                      color: CinemaColors.brand,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  SizedBox(width: widget.expanded ? 11 : 0),
                  if (!widget.expanded)
                    Expanded(
                      child: Center(
                        child: Icon(
                          widget.icon,
                          size: 19,
                          color: active ? CinemaColors.textPrimary : CinemaColors.textSecondary,
                        ),
                      ),
                    )
                  else ...[
                    Icon(
                      widget.icon,
                      size: 18,
                      color: active ? CinemaColors.brand : CinemaColors.textSecondary,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        widget.label,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                          color: active ? CinemaColors.textPrimary : CinemaColors.textSecondary,
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: Text(
                        widget.shortcut,
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: CinemaColors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
