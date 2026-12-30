import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/models.dart';
import '../theme/cinema_theme.dart';

/// Subtle, GPU-friendly ambient backdrop over `#000000` canvas. Wrapped in a
/// `RepaintBoundary` so scrolling rails never repaint the background.
class CinemaBackdrop extends StatelessWidget {
  const CinemaBackdrop({super.key});

  @override
  Widget build(BuildContext context) {
    return const RepaintBoundary(
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: CinemaColors.canvas,
            gradient: RadialGradient(
              center: Alignment(-0.75, -0.85),
              radius: 1.35,
              colors: [
                Color(0x14E50914),
                Color(0x0A1C2233),
                CinemaColors.canvas,
              ],
              stops: [0.0, 0.42, 1.0],
            ),
          ),
        ),
      ),
    );
  }
}

String formatBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final fixed = unit == 0 ? value.toStringAsFixed(0) : value.toStringAsFixed(1);
  return '$fixed ${units[unit]}';
}

String formatClock(double seconds) {
  if (!seconds.isFinite || seconds < 0) return '0:00';
  final total = seconds.round();
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  final mm = m.toString().padLeft(2, '0');
  final ss = s.toString().padLeft(2, '0');
  return h > 0 ? '$h:$mm:$ss' : '$m:$ss';
}

String formatDurationMinutes(int minutes) {
  if (minutes <= 0) return '';
  final h = minutes ~/ 60;
  final m = minutes % 60;
  if (h > 0) return m > 0 ? '${h}h ${m}m' : '${h}h';
  return '${m}m';
}

void showAppSnackBar(BuildContext context, String message) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 3),
      ),
    );
}

class PosterImage extends StatelessWidget {
  const PosterImage({
    super.key,
    required this.url,
    this.fit = BoxFit.cover,
    this.radius = 10,
    this.cacheWidth = 420,
  });

  final String url;
  final BoxFit fit;
  final double radius;
  final int cacheWidth;

  @override
  Widget build(BuildContext context) {
    final placeholder = ColoredBox(
      color: CinemaColors.posterPlaceholder,
      child: const Center(
        child: Icon(LucideIcons.film, color: CinemaColors.separator, size: 32),
      ),
    );
    final child = url.isEmpty
        ? placeholder
        : Image.network(
            url,
            fit: fit,
            cacheWidth: cacheWidth,
            width: double.infinity,
            height: double.infinity,
            filterQuality: FilterQuality.medium,
            errorBuilder: (_, error, _) {
              assert(() {
                debugPrint('PosterImage failed for $url: $error');
                return true;
              }());
              return placeholder;
            },
            loadingBuilder: (context, widget, progress) =>
                progress == null ? widget : placeholder,
          );
    if (radius <= 0) return child;
    return ClipRRect(borderRadius: BorderRadius.circular(radius), child: child);
  }
}

class CinemaPosterCard extends StatefulWidget {
  const CinemaPosterCard({
    super.key,
    required this.subject,
    required this.width,
    required this.onTap,
  });

  final Subject subject;
  final double width;
  final VoidCallback onTap;

  @override
  State<CinemaPosterCard> createState() => _CinemaPosterCardState();
}

class _CinemaPosterCardState extends State<CinemaPosterCard> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final height = widget.width * 1.5;
    final active = _hovered || _focused;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final duration = reduceMotion ? Duration.zero : const Duration(milliseconds: 140);
    return RepaintBoundary(
      child: SizedBox(
        width: widget.width,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: InkWell(
            onTap: widget.onTap,
            onFocusChange: (value) => setState(() => _focused = value),
            borderRadius: BorderRadius.circular(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedContainer(
                  duration: duration,
                  curve: Curves.easeOutCubic,
                  width: widget.width,
                  height: height,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: _focused
                          ? CinemaColors.brand
                          : _hovered
                              ? Colors.white.withValues(alpha: 0.48)
                              : CinemaColors.separator.withValues(alpha: 0.55),
                      width: _focused ? 1.8 : 1.0,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      PosterImage(url: widget.subject.poster, radius: 0),
                      AnimatedOpacity(
                        opacity: active ? 1.0 : 0.0,
                        duration: duration,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.transparent,
                                Colors.black.withValues(alpha: 0.65),
                              ],
                              stops: const [0.45, 1.0],
                            ),
                          ),
                          child: Align(
                            alignment: Alignment.bottomRight,
                            child: Padding(
                              padding: const EdgeInsets.all(10),
                              child: Container(
                                width: 32,
                                height: 32,
                                decoration: const BoxDecoration(
                                  color: CinemaColors.brand,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  LucideIcons.play,
                                  size: 15,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (widget.subject.rating > 0)
                        Positioned(
                          top: 8,
                          right: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                            decoration: BoxDecoration(
                              color: const Color(0xD90A0A0A),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: CinemaColors.separator),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  LucideIcons.star,
                                  size: 11,
                                  color: CinemaColors.accentGreen,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  widget.subject.rating.toStringAsFixed(1),
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: CinemaColors.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  widget.subject.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: active ? CinemaColors.textPrimary : const Color(0xFFE6E6E6),
                      ),
                ),
                if (widget.subject.year > 0)
                  Text(
                    '${widget.subject.year}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class HorizontalRail extends StatefulWidget {
  const HorizontalRail({
    super.key,
    required this.height,
    required this.itemCount,
    required this.gap,
    required this.itemBuilder,
  });

  final double height;
  final int itemCount;
  final double gap;
  final IndexedWidgetBuilder itemBuilder;

  @override
  State<HorizontalRail> createState() => _HorizontalRailState();
}

class _HorizontalRailState extends State<HorizontalRail> {
  final ScrollController _controller = ScrollController();
  bool _hovered = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _scrollBy(double delta) {
    if (!_controller.hasClients) return;
    final max = _controller.position.maxScrollExtent;
    final target = (_controller.offset + delta).clamp(0.0, max);
    _controller.animateTo(
      target,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: SizedBox(
        height: widget.height,
        child: Stack(
          children: [
            ListView.separated(
              controller: _controller,
              scrollDirection: Axis.horizontal,
              itemCount: widget.itemCount,
              separatorBuilder: (_, _) => SizedBox(width: widget.gap),
              itemBuilder: widget.itemBuilder,
            ),
            if (_hovered) ...[
              Positioned(
                left: 4,
                top: 0,
                bottom: 44,
                child: Center(
                  child: _RailArrowButton(
                    icon: LucideIcons.chevronLeft,
                    onTap: () => _scrollBy(-480),
                  ),
                ),
              ),
              Positioned(
                right: 4,
                top: 0,
                bottom: 44,
                child: Center(
                  child: _RailArrowButton(
                    icon: LucideIcons.chevronRight,
                    onTap: () => _scrollBy(480),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _RailArrowButton extends StatelessWidget {
  const _RailArrowButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: CinemaColors.canvas.withValues(alpha: 0.8),
      shape: const CircleBorder(side: BorderSide(color: CinemaColors.separator)),
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Icon(icon, size: 18, color: CinemaColors.textPrimary),
        ),
      ),
    );
  }
}

class CastAvatar extends StatelessWidget {
  const CastAvatar({super.key, required this.url, this.size = 64});

  final String url;
  final double size;

  @override
  Widget build(BuildContext context) {
    final fallback = ColoredBox(
      color: CinemaColors.elevated,
      child: Center(
        child: Icon(
          LucideIcons.user,
          size: size * 0.42,
          color: CinemaColors.textSecondary,
        ),
      ),
    );
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: CinemaColors.separator),
      ),
      clipBehavior: Clip.antiAlias,
      child: url.isEmpty
          ? fallback
          : Image.network(
              url,
              fit: BoxFit.cover,
              cacheWidth: (size * 2).round(),
              errorBuilder: (_, _, _) => fallback,
            ),
    );
  }
}

class CastAvatarCard extends StatefulWidget {
  const CastAvatarCard({
    super.key,
    required this.member,
    required this.onTap,
  });

  final CastMember member;
  final VoidCallback onTap;

  @override
  State<CastAvatarCard> createState() => _CastAvatarCardState();
}

class _CastAvatarCardState extends State<CastAvatarCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 96,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: InkWell(
          onTap: widget.member.name.isEmpty ? null : widget.onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: Column(
              children: [
                AnimatedScale(
                  scale: _hovered ? 1.05 : 1.0,
                  duration: const Duration(milliseconds: 140),
                  curve: Curves.easeOutCubic,
                  child: CastAvatar(url: widget.member.avatar, size: 64),
                ),
                const SizedBox(height: 8),
                Text(
                  widget.member.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: CinemaColors.textPrimary,
                      ),
                ),
                if (widget.member.role.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    widget.member.role,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: CinemaColors.textSecondary,
                        ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle({super.key, required this.title, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(title, style: Theme.of(context).textTheme.titleLarge),
        ),
                  ?trailing,
      ],
    );
  }
}

class StateMessage extends StatelessWidget {
  const StateMessage({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.all(32),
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
                child: Icon(icon, size: 28, color: CinemaColors.textSecondary),
              ),
              const SizedBox(height: 20),
              Text(
                title,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: CinemaColors.textSecondary,
                    ),
              ),
              if (actionLabel != null && onAction != null) ...[
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: onAction,
                  child: Text(actionLabel!),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class SkeletonBox extends StatefulWidget {
  const SkeletonBox({
    super.key,
    this.width = double.infinity,
    required this.height,
    this.radius = 10,
  });

  final double width;
  final double height;
  final double radius;

  @override
  State<SkeletonBox> createState() => _SkeletonBoxState();
}

class _SkeletonBoxState extends State<SkeletonBox> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1300),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion) {
      return Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          color: CinemaColors.surface,
          borderRadius: BorderRadius.circular(widget.radius),
        ),
      );
    }
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final slide = _controller.value * 2 - 1;
          return Container(
            width: widget.width,
            height: widget.height,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(widget.radius),
              gradient: LinearGradient(
                begin: Alignment(-1.2 + slide, -0.2),
                end: Alignment(0.2 + slide, 0.2),
                colors: const [
                  CinemaColors.surface,
                  CinemaColors.elevated,
                  CinemaColors.surface,
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class HomeSkeleton extends StatelessWidget {
  const HomeSkeleton({super.key, required this.metricsWidth});

  final double metricsWidth;

  @override
  Widget build(BuildContext context) {
    final posterWidth = metricsWidth >= 2200 ? 216.0 : metricsWidth >= 1200 ? 176.0 : 140.0;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SkeletonBox(height: 280, radius: 16),
          const SizedBox(height: 28),
          const SkeletonBox(width: 180, height: 20),
          const SizedBox(height: 16),
          SizedBox(
            height: posterWidth * 1.5 + 48,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: 6,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (_, _) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SkeletonBox(width: posterWidth, height: posterWidth * 1.5),
                  const SizedBox(height: 8),
                  SkeletonBox(width: posterWidth * 0.7, height: 12),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          const SkeletonBox(width: 220, height: 20),
          const SizedBox(height: 16),
          SizedBox(
            height: posterWidth * 1.5,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: 6,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (_, _) => SkeletonBox(width: posterWidth, height: posterWidth * 1.5),
            ),
          ),
        ],
      ),
    );
  }
}

class SlowNotice extends StatelessWidget {
  const SlowNotice({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: CinemaColors.elevated,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: CinemaColors.separator),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 10),
          const Text('Taking longer than usual…'),
          const SizedBox(width: 12),
          TextButton(
            onPressed: onRetry,
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }
}

class SplitScaffold extends StatelessWidget {
  const SplitScaffold({super.key, required this.title, required this.child, this.actions});

  final String title;
  final Widget child;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) {
    void goBack() => Navigator.of(context).maybePop();
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): goBack,
        const SingleActivator(LogicalKeyboardKey.arrowLeft, alt: true): goBack,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: CinemaColors.canvas,
          body: Column(
            children: [
              Container(
                height: 60,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: const BoxDecoration(
                  color: CinemaColors.canvas,
                  border: Border(bottom: BorderSide(color: CinemaColors.separator)),
                ),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'Back (Esc)',
                      onPressed: goBack,
                      icon: const Icon(LucideIcons.arrowLeft),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    ...?actions,
                  ],
                ),
              ),
              Expanded(child: child),
            ],
          ),
        ),
      ),
    );
  }
}
