import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/layout/breakpoints.dart';
import '../../core/layout/content_frame.dart';
import '../../core/theme/app_theme.dart';
import '../../data/datasources/groundwater_remote_data_source.dart';
import '../../data/datasources/kerala_blocks_data_source.dart';
import '../../domain/entities/kerala_block.dart';
import '../common/widgets/custom_card.dart';
import '../stakeholders/stakeholder_models.dart';
import '../stakeholders/stakeholder_providers.dart';
import '../stakeholders/widgets/stakeholder_common_widgets.dart';

/// Stakeholder Insights hub (shown under the Mobile `Community` tab and `/community`).
/// Displays the four stakeholder entry cards, shared Kerala groundwater-at-a-glance
/// summary, and a map shortcut.
class CommunityPage extends ConsumerWidget {
  const CommunityPage({
    super.key,
    this.onSelectRole,
    this.onOpenMap,
  });

  final ValueChanged<StakeholderRole>? onSelectRole;
  final VoidCallback? onOpenMap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final blocksAsync = ref.watch(keralaBlocksProvider);
    final stationsAsync = ref.watch(liveStationsProvider);

    final blocks = blocksAsync.valueOrNull ?? const <KeralaBlock>[];
    final liveStations = stationsAsync.valueOrNull ??
        const LiveStationsResult(stations: [], isAvailable: false);

    final keralaStations = StakeholderAnalyticsHelper.filterStations(
      state: 'Kerala',
      liveStations: liveStations,
    );

    final String blocksValue =
        blocksAsync.hasValue && blocks.isNotEmpty ? blocks.length.toString() : '—';
    final String stationsValue =
        liveStations.isAvailable ? keralaStations.length.toString() : '—';
    final String lastUpdateValue;
    if (liveStations.isAvailable && keralaStations.isNotEmpty) {
      final latest = keralaStations
          .map((s) => s.lastUpdatedAt)
          .reduce((a, b) => a.isAfter(b) ? a : b);
      lastUpdateValue = DateFormat('dd MMM yyyy').format(latest);
    } else {
      lastUpdateValue = '—';
    }

    return SingleChildScrollView(
      child: ContentFrame.wide(
        verticalPadding: AppTheme.spacingM,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.groups_2_outlined,
                  color: theme.colorScheme.primary,
                  size: 28,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Stakeholder Insights',
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      ReadableText(
                        child: Text(
                          'Groundwater information tailored to every decision.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.textTheme.bodySmall?.color,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppTheme.spacingL),

            // Four stakeholder cards: 2x2 on compact mobile, 4-across on wide screens
            LayoutBuilder(
              builder: (context, constraints) {
                final sizeClass = WindowSizeClass.fromWidth(
                  MediaQuery.sizeOf(context).width,
                );
                final columns = sizeClass.isCompact
                    ? 2
                    : (sizeClass.isExpandedOrLarger ? 4 : 2);
                const spacing = AppTheme.spacingM;
                final itemWidth =
                    (constraints.maxWidth - spacing * (columns - 1)) / columns;
                final targetHeight = sizeClass.isCompact ? 185.0 : 195.0;
                final aspectRatio =
                    (itemWidth / targetHeight).clamp(0.85, 1.55);

                return GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: StakeholderRole.values.length,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    crossAxisSpacing: spacing,
                    mainAxisSpacing: spacing,
                    childAspectRatio: aspectRatio,
                  ),
                  itemBuilder: (context, index) {
                    final role = StakeholderRole.values[index];
                    return _StakeholderEntryCard(
                      role: role,
                      onTap: () {
                        if (onSelectRole != null) {
                          onSelectRole!(role);
                        } else {
                          context.push(role.routePath);
                        }
                      },
                    );
                  },
                );
              },
            ),
            const SizedBox(height: AppTheme.spacingL),

            // Shared Kerala groundwater at a glance
            Row(
              children: [
                Icon(Icons.bar_chart, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Kerala groundwater at a glance',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppTheme.spacingS),
            CustomCard(
              padding: const EdgeInsets.all(AppTheme.spacingM),
              child: BreakpointBuilder(
                builder: (context, sizeClass) {
                  final items = [
                    _GlanceMetric(
                      icon: Icons.layers_outlined,
                      label: 'Blocks monitored',
                      value: blocksValue,
                      color: theme.colorScheme.primary,
                    ),
                    _GlanceMetric(
                      icon: Icons.sensors,
                      label: 'Monitoring stations',
                      value: stationsValue,
                      color: theme.colorScheme.secondary,
                    ),
                    _GlanceMetric(
                      icon: Icons.calendar_today_outlined,
                      label: 'Latest data update',
                      value: lastUpdateValue,
                      color: theme.colorScheme.primary,
                    ),
                  ];

                  if (sizeClass.isCompact) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (int i = 0; i < items.length; i++) ...[
                          if (i > 0) const SizedBox(width: AppTheme.spacingS),
                          Expanded(child: items[i]),
                        ],
                      ],
                    );
                  }

                  return Row(
                    children: [
                      for (int i = 0; i < items.length; i++) ...[
                        if (i > 0) ...[
                          const SizedBox(width: AppTheme.spacingM),
                          Container(
                            width: 1,
                            height: 44,
                            color: theme.dividerColor,
                          ),
                          const SizedBox(width: AppTheme.spacingM),
                        ],
                        Expanded(child: items[i]),
                      ],
                    ],
                  );
                },
              ),
            ),
            const SizedBox(height: AppTheme.spacingM),

            StakeholderMapShortcutCard(
              title: 'Explore groundwater map',
              subtitle:
                  'View block boundaries, groundwater status and storage change.',
              onTap: onOpenMap,
            ),
            const SizedBox(height: AppTheme.spacingM),
          ],
        ),
      ),
    );
  }
}

class _StakeholderEntryCard extends StatelessWidget {
  const _StakeholderEntryCard({
    required this.role,
    required this.onTap,
  });

  final StakeholderRole role;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
        child: Ink(
          padding: const EdgeInsets.all(AppTheme.spacingM),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: isDark
                  ? [
                      role.accentColor.withValues(alpha: 0.2),
                      theme.colorScheme.surfaceContainer,
                    ]
                  : [
                      role.softTint,
                      Colors.white,
                    ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
            border: Border.all(
              color: isDark
                  ? role.accentColor.withValues(alpha: 0.35)
                  : role.borderTint,
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 8,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: role.accentColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(role.icon, color: role.accentColor, size: 24),
              ),
              const SizedBox(height: 10),
              Text(
                role.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              Expanded(
                child: Text(
                  role.cardSubtitle,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
              ),
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: role.accentColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      'Explore',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: role.accentColor,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.arrow_forward,
                      size: 14,
                      color: role.accentColor,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GlanceMetric extends StatelessWidget {
  const _GlanceMetric({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }
}
