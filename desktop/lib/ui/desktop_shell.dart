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

/// Responsive desktop shell:
/// - `< 720px`: bottom navigation bar
/// - `720px – 1200px`: compact NavigationRail
/// - `>= 1200px`: extended sidebar with a centered content column (up to 4K)
class DesktopShell extends StatefulWidget {
  const DesktopShell({super.key, required this.services});

  final AppServices services;

  @override
  State<DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends State<DesktopShell> {
  _NavTab _tab = _NavTab.home;
  final FocusNode _searchFocus = FocusNode();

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

  void _handleFocusSearch() {
    _selectTab(_NavTab.search, focusSearch: true);
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): _handleFocusSearch,
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): _handleFocusSearch,
        const SingleActivator(LogicalKeyboardKey.digit1, control: true): () => _selectTab(_NavTab.home),
        const SingleActivator(LogicalKeyboardKey.digit2, control: true): () => _selectTab(_NavTab.search),
        const SingleActivator(LogicalKeyboardKey.digit3, control: true): () => _selectTab(_NavTab.downloads),
        const SingleActivator(LogicalKeyboardKey.digit4, control: true): () => _selectTab(_NavTab.settings),
      },
      child: Focus(
        autofocus: true,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final metrics = LayoutMetrics(width);
            final isCompact = metrics.compact;
            final isExpanded = metrics.wide;

            return Scaffold(
              backgroundColor: CinemaColors.canvas,
              bottomNavigationBar: isCompact ? _buildBottomBar(metrics) : null,
              body: Row(
                children: [
                  if (!isCompact) _buildRail(extended: isExpanded),
                  Expanded(
                    child: Column(
                      children: [
                        _buildHeader(metrics),
                        Expanded(
                          child: Center(
                            child: ConstrainedBox(
                              constraints: BoxConstraints(maxWidth: metrics.contentMaxWidth),
                              child: IndexedStack(
                                index: _tab.index,
                                children: [
                                  HomeScreen(services: widget.services),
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
      height: 62,
      padding: EdgeInsets.symmetric(horizontal: metrics.gutter),
      decoration: const BoxDecoration(
        color: CinemaColors.canvas,
        border: Border(bottom: BorderSide(color: CinemaColors.separator)),
      ),
      child: Row(
        children: [
          Text(
            _tabTitle(_tab),
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(width: 16),
          if (metrics.wide)
            Text(
              _tab == _NavTab.search ? 'Ctrl K' : 'Ctrl K to search',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          const Spacer(),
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
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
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
                      const SizedBox(width: 8),
                      Text(
                        ok ? 'Core connected' : 'Core: ${status.name}',
                        style: TextStyle(
                          fontSize: 12,
                          color: ok ? CinemaColors.textSecondary : CinemaColors.textSecondary,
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
    );
  }

  Widget _buildRail({required bool extended}) {
    return NavigationRail(
      backgroundColor: CinemaColors.surface,
      extended: extended,
      minWidth: 72,
      minExtendedWidth: 204,
      selectedIndex: _tab.index,
      indicatorColor: CinemaColors.elevated,
      selectedIconTheme: const IconThemeData(color: CinemaColors.brand),
      unselectedIconTheme: const IconThemeData(color: CinemaColors.textSecondary),
      selectedLabelTextStyle: const TextStyle(
        color: CinemaColors.textPrimary,
        fontWeight: FontWeight.w700,
      ),
      unselectedLabelTextStyle: const TextStyle(
        color: CinemaColors.textSecondary,
        fontWeight: FontWeight.w600,
      ),
      onDestinationSelected: (i) => _selectTab(_NavTab.values[i]),
      destinations: const [
        NavigationRailDestination(
          icon: Icon(LucideIcons.house),
          label: Text('Home'),
        ),
        NavigationRailDestination(
          icon: Icon(LucideIcons.search),
          label: Text('Search'),
        ),
        NavigationRailDestination(
          icon: Icon(LucideIcons.download),
          label: Text('Downloads'),
        ),
        NavigationRailDestination(
          icon: Icon(LucideIcons.settings),
          label: Text('Settings'),
        ),
      ],
    );
  }

  Widget _buildBottomBar(LayoutMetrics metrics) {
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
