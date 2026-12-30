import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/api_client.dart';
import '../core/app_services.dart';
import '../core/models.dart';
import '../theme/cinema_theme.dart';
import 'detail_screen.dart';
import 'layout.dart';
import 'widgets.dart';

/// Cast member filmography page backed by `GET /v1/person?name=...`.
class PersonScreen extends StatefulWidget {
  const PersonScreen({
    super.key,
    required this.services,
    required this.name,
    this.initialRole = '',
    this.initialAvatar = '',
  });

  final AppServices services;
  final String name;
  final String initialRole;
  final String initialAvatar;

  @override
  State<PersonScreen> createState() => _PersonScreenState();
}

class _PersonScreenState extends State<PersonScreen> {
  Person? _person;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final person = await widget.services.api.person(widget.name);
      if (!mounted) return;
      setState(() {
        _person = person;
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
        _error = 'Could not load credits for ${widget.name}.';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final avatar = (_person?.avatar.isNotEmpty ?? false)
        ? _person!.avatar
        : widget.initialAvatar;
    final role = (_person?.role.isNotEmpty ?? false)
        ? _person!.role
        : widget.initialRole;
    final titles = _person?.titles ?? const <Subject>[];

    return SplitScaffold(
      title: widget.name,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final metrics = LayoutMetrics(constraints.maxWidth);
          if (_loading) {
            return const Center(child: CircularProgressIndicator());
          }
          if (_error != null) {
            return StateMessage(
              icon: LucideIcons.userX,
              title: widget.name,
              message: _error!,
              actionLabel: 'Retry',
              onAction: _load,
            );
          }
          return Scrollbar(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(metrics.gutter, 24, metrics.gutter, 48),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CastAvatar(url: avatar, size: 76),
                      const SizedBox(width: 20),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _person?.name ?? widget.name,
                              style: Theme.of(context).textTheme.headlineMedium,
                            ),
                            if (role.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(role, style: CinemaTheme.meta(context)),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 28),
                  SectionTitle(title: 'Known For (${titles.length})'),
                  const SizedBox(height: 14),
                  if (titles.isEmpty)
                    Text(
                      'No credited titles returned.',
                      style: Theme.of(context).textTheme.bodySmall,
                    )
                  else
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: metrics.gridColumns(
                          constraints.maxWidth - metrics.gutter * 2,
                        ),
                        crossAxisSpacing: metrics.cardGap,
                        mainAxisSpacing: 20,
                        childAspectRatio: 0.56,
                      ),
                      itemCount: titles.length,
                      itemBuilder: (context, index) {
                        final item = titles[index];
                        return CinemaPosterCard(
                          subject: item,
                          width: metrics.posterWidth,
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => DetailScreen(
                                services: widget.services,
                                subject: item,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
