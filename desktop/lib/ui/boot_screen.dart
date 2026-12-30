import 'dart:async';

import 'package:flutter/material.dart';

import '../core/app_services.dart';
import '../theme/cinema_theme.dart';
import 'desktop_shell.dart';
import 'widgets.dart';

/// Displays the bundled glass brand mark with a subtle breathing glow while
/// local settings, downloads, and the Go sidecar initialize, then cross-fades
/// into [DesktopShell]. Never blocks launch past 1.8 seconds.
class BootGate extends StatefulWidget {
  const BootGate({
    super.key,
    required this.services,
    required this.bootFuture,
  });

  final AppServices services;
  final Future<void> bootFuture;

  @override
  State<BootGate> createState() => _BootGateState();
}

class _BootGateState extends State<BootGate> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat(reverse: true);
    _waitForBoot();
  }

  Future<void> _waitForBoot() async {
    await Future.any([
      Future.wait([
        widget.bootFuture,
        Future<void>.delayed(const Duration(milliseconds: 450)),
      ]),
      Future<void>.delayed(const Duration(milliseconds: 1800)),
    ]);
    if (mounted) setState(() => _ready = true);
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 280),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      child: _ready
          ? DesktopShell(key: const ValueKey('shell'), services: widget.services)
          : _BootView(key: const ValueKey('boot'), pulse: _pulse),
    );
  }
}

class _BootView extends StatelessWidget {
  const _BootView({super.key, required this.pulse});

  final Animation<double> pulse;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Scaffold(
      backgroundColor: CinemaColors.canvas,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const CinemaBackdrop(),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedBuilder(
                  animation: pulse,
                  builder: (context, child) {
                    final t = reduceMotion ? 0.5 : pulse.value;
                    final scale = 0.98 + (t * 0.03);
                    return Transform.scale(
                      scale: scale,
                      child: Container(
                        width: 84,
                        height: 84,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.14 + t * 0.12),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: CinemaColors.brand.withValues(alpha: 0.18 + t * 0.14),
                              blurRadius: 36,
                              spreadRadius: 2,
                            ),
                          ],
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: child,
                      ),
                    );
                  },
                  child: Image.asset('assets/icon.jpg', fit: BoxFit.cover),
                ),
                const SizedBox(height: 22),
                const Text(
                  'CINEMACORE',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 2.8,
                    color: CinemaColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 18),
                const SizedBox(
                  width: 112,
                  child: LinearProgressIndicator(
                    minHeight: 2.5,
                    color: CinemaColors.brand,
                    backgroundColor: CinemaColors.elevated,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
