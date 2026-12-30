import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/app_services.dart';
import '../core/sidecar_service.dart';
import '../theme/cinema_theme.dart';
import 'downloads_screen.dart';
import 'home_screen.dart';
import 'layout.dart';
import 'search_screen.dart';
import 'settings_screen.dart';

enum _NavTab { home, search, downloads, settings }

/// Desktop-first shell with a collapsible left sidebar, top utility bar,
/// keyboard shortcuts (`Ctrl+K`, `F5`/`Ctrl+R`, `Ctrl+1..4`), and consistent
/// `8px`-grid gutters from `560px` up to `4K`.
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
  late final bool Function(KeyEvent) _shortcutHandler;

  @override
  void initState() {
    super.initState();
    _shortcutHandler = _handleHardwareKey;
    HardwareKeyboard.instance.addHandler(_shortcutHandler);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_shortcutHandler);
    _searchFocus.dispose();
    super.dispose();
  }

  /// Window-level shortcuts so they keep working after a detail route closes
  /// or focus sits inside a text field.
  bool _handleHardwareKey(KeyEvent event) {
    if (event is! KeyDownEvent || !mounted) return false;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    final keyboard = HardwareKeyboard.instance;
    final ctrl = keyboard.isControlPressed || keyboard.isMetaPressed;
    final key = event.logicalKey;
    if (ctrl && key == LogicalKeyboardKey.keyK) {
      _handleFocusSearch();
      return true;
    }
    if (key == LogicalKeyboardKey.f5 || (ctrl && key == LogicalKeyboardKey.keyR)) {
      _handleRefresh();
      return true;
    }
    if (ctrl) {
      if (key == LogicalKeyboardKey.digit1) {
        _selectTab(_NavTab.home);
        return true;
      }
      if (key == LogicalKeyboardKey.digit2) {
        _selectTab(_NavTab.search);
        return true;
      }
      if (key == LogicalKeyboardKey.digit3) {
        _selectTab(_NavTab.downloads);
        return true;
      }
      if (key == LogicalKeyboardKey.digit4) {
        _selectTab(_NavTab.settings);
        return true;
      }
    }
    return false;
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
      _homeKey.currentState?.reload();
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
            _selectTab(_NavTab.downloads),
        const SingleActivator(LogicalKeyboardKey.digit4, control: true): () =>
            _selectTab(_NavTab.settings),
      },
      child: Focus(
        autofocus: true,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isCompact = constraints.maxWidth < 700;
            final sidebarExpanded = _sidebarExpandedOverride ?? (constraints.maxWidth >= 1160);

            return Scaffold(
              backgroundColor: CinemaColors.canvas,
              bottomNavigationBar: isCompact ? _buildBottomBar() : null,
              body: Row(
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
            );
          },
        ),
      ),
    );
  }

  Widget _buildHeader(LayoutMetrics metrics) {
    return Container(
      height: 58,
      decoration: const BoxDecoration(
        color: CinemaColors.canvas,
        border: Border(bottom: BorderSide(color: CinemaColors.separator)),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: metrics.contentMaxWidth),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: metrics.gutter),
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
                      width: metrics.wide ? 340 : 260,
                      height: 34,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: CinemaColors.surface,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: CinemaColors.separator),
                      ),
                      child: const Row(
                        children: [
                          Icon(LucideIcons.search, size: 15, color: CinemaColors.textSecondary),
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
                if (_tab == _NavTab.home) ...[
                  IconButton(
                    onPressed: _handleRefresh,
                    tooltip: 'Refresh (F5)',
                    iconSize: 18,
                    icon: const Icon(LucideIcons.refreshCw, color: CinemaColors.textSecondary),
                  ),
                  const SizedBox(width: 6),
                ],
                ListenableBuilder(
                  listenable: widget.services.sidecar,
                  builder: (context, _) {
                    final status = widget.services.sidecar.status;
                    final ok = status == SidecarStatus.running;
                    return Tooltip(
                      message: ok
                          ? widget.services.sidecar.baseUri?.toString() ?? 'Core connected'
                          : widget.services.sidecar.lastError ?? 'Core ${status.name}',
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                        decoration: BoxDecoration(
                          color: CinemaColors.surface,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: CinemaColors.separator),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: ok ? CinemaColors.accentGreen : CinemaColors.textSecondary,
                              ),
                            ),
                            const SizedBox(width: 7),
                            Text(
                              ok ? 'Core ready' : 'Core: ${status.name}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: CinemaColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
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
        NavigationDestination(icon: Icon(LucideIcons.download), label: 'Downloads'),
        NavigationDestination(icon: Icon(LucideIcons.settings), label: 'Settings'),
      ],
    );
  }

  String _tabTitle(_NavTab tab) => switch (tab) {
        _NavTab.home => 'Home',
        _NavTab.search => 'Search',
        _NavTab.downloads => 'Downloads',
        _NavTab.settings => 'Settings',
      };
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
    (_NavTab.downloads, LucideIcons.download, 'Downloads', 'Ctrl 3'),
    (_NavTab.settings, LucideIcons.settings, 'Settings', 'Ctrl 4'),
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
          SizedBox(
            height: 58,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: expanded ? 14 : 8),
              child: Row(
                mainAxisAlignment: expanded
                    ? MainAxisAlignment.start
                    : MainAxisAlignment.center,
                children: [
                  if (expanded)
                    Expanded(
                      child: Row(
                        children: [
                          Container(
                            width: 24,
                            height: 24,
                            decoration: BoxDecoration(
                              color: CinemaColors.brand,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Icon(LucideIcons.play, size: 14, color: Colors.white),
                          ),
                          const SizedBox(width: 10),
                          const Expanded(
                            child: Text(
                              'CINEMACORE',
                              maxLines: 1,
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
                    iconSize: 18,
                    icon: Icon(
                      expanded ? LucideIcons.panelLeftClose : LucideIcons.panelLeftOpen,
                      color: CinemaColors.textSecondary,
                    ),
                  ),
                ],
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
