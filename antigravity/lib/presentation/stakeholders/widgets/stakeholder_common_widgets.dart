import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/layout/breakpoints.dart';
import '../../../core/layout/content_frame.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/models/nwdp_models.dart';
import '../../common/widgets/custom_card.dart';
import '../stakeholder_models.dart';
import '../stakeholder_providers.dart';

/// Top header banner shared by all four stakeholder dashboards.
class StakeholderHeaderBanner extends StatelessWidget {
  const StakeholderHeaderBanner({
    super.key,
    required this.role,
    required this.title,
    required this.subtitle,
    this.trailingBadge,
  });

  final StakeholderRole role;
  final String title;
  final String subtitle;
  final Widget? trailingBadge;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppTheme.spacingM),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isDark
              ? [
                  role.accentColor.withValues(alpha: 0.22),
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
        ),
        boxShadow: [
          BoxShadow(
            color: role.accentColor.withValues(alpha: 0.06),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: role.accentColor.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
            ),
            child: Icon(role.icon, color: role.accentColor, size: 28),
          ),
          const SizedBox(width: AppTheme.spacingM),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 2),
                ReadableText(
                  child: Text(
                    subtitle,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.textTheme.bodySmall?.color,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (trailingBadge != null) ...[
            const SizedBox(width: AppTheme.spacingS),
            trailingBadge!,
          ],
        ],
      ),
    );
  }
}

class FilterDropdownItem {
  const FilterDropdownItem({
    required this.value,
    required this.label,
  });

  final String value;
  final String label;
}

class FilterFieldSpec {
  const FilterFieldSpec({
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
    this.hint,
  });

  final String label;
  final String? value;
  final List<FilterDropdownItem> items;
  final ValueChanged<String?> onChanged;
  final String? hint;
}

/// Builds the shared `Station (Optional)` dropdown specification reused across
/// Dashboard, Live Data, Map, Stakeholder views, and Analytics.
FilterFieldSpec buildStationFilterField({
  required List<NwdpStation> stations,
  required String? selectedStationId,
  required String? selectedDistrict,
  required ValueChanged<String?> onChanged,
}) {
  final hasDistrict = selectedDistrict != null && selectedDistrict.isNotEmpty;
  final nameCounts = <String, int>{};
  for (final s in stations) {
    final key = s.station.trim().toLowerCase();
    nameCounts[key] = (nameCounts[key] ?? 0) + 1;
  }

  return FilterFieldSpec(
    label: 'Station (Optional)',
    value: selectedStationId != null &&
            stations.any((s) => s.id == selectedStationId)
        ? selectedStationId
        : '',
    hint: 'All Stations',
    items: [
      const FilterDropdownItem(value: '', label: 'All Stations'),
      ...stations.map((s) {
        final baseName = s.station.isEmpty ? s.id : s.station;
        final isDuplicate =
            (nameCounts[s.station.trim().toLowerCase()] ?? 0) > 1;
        final suffix = isDuplicate
            ? ' (${s.id})'
            : (!hasDistrict && s.district.trim().isNotEmpty
                ? ' (${StakeholderAnalyticsHelper.toTitleCase(s.district)})'
                : '');
        return FilterDropdownItem(
          value: s.id,
          label: '$baseName$suffix',
        );
      }),
    ],
    onChanged: (val) =>
        onChanged((val == null || val.isEmpty) ? null : val),
  );
}

/// Responsive State / District / Block-or-Station filter bar.
/// Stacks compactly on mobile and arranges horizontally on tablet/web.
class StakeholderFilterBar extends StatelessWidget {
  const StakeholderFilterBar({
    super.key,
    required this.fields,
  });

  final List<FilterFieldSpec> fields;

  @override
  Widget build(BuildContext context) {
    return CustomCard(
      padding: const EdgeInsets.all(AppTheme.spacingM),
      child: BreakpointBuilder(
        builder: (context, sizeClass) {
          if (sizeClass.isCompact) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (int i = 0; i < fields.length; i++) ...[
                  if (i > 0) const SizedBox(height: AppTheme.spacingS),
                  _buildField(context, fields[i]),
                ],
              ],
            );
          }

          if (!sizeClass.isExpandedOrLarger && fields.length > 3) {
            return Column(
              children: [
                for (int i = 0; i < fields.length; i += 2) ...[
                  if (i > 0) const SizedBox(height: AppTheme.spacingS),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: _buildField(context, fields[i])),
                      const SizedBox(width: AppTheme.spacingM),
                      Expanded(
                        child: i + 1 < fields.length
                            ? _buildField(context, fields[i + 1])
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ),
                ],
              ],
            );
          }

          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (int i = 0; i < fields.length; i++) ...[
                if (i > 0) const SizedBox(width: AppTheme.spacingM),
                Expanded(child: _buildField(context, fields[i])),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _buildField(BuildContext context, FilterFieldSpec spec) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final hasValidValue =
        spec.value != null && spec.items.any((i) => i.value == spec.value);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          spec.label,
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.textTheme.bodySmall?.color,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: isDark
                ? Colors.white.withValues(alpha: 0.05)
                : const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
            border: Border.all(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.14)
                  : const Color(0xFFE2E8F0),
            ),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: hasValidValue ? spec.value : null,
              isExpanded: true,
              hint: Text(
                spec.hint ?? 'Select',
                overflow: TextOverflow.ellipsis,
              ),
              icon: const Icon(Icons.keyboard_arrow_down),
              items: spec.items
                  .map(
                    (item) => DropdownMenuItem<String>(
                      value: item.value,
                      child: Text(
                        item.label,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: spec.onChanged,
            ),
          ),
        ),
      ],
    );
  }
}

/// Compact KPI tile used across Stakeholder Insights and stakeholder dashboards.
class StakeholderKpiCard extends StatelessWidget {
  const StakeholderKpiCard({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.accentColor,
    this.subtitle,
    this.tintBackground = false,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color accentColor;
  final String? subtitle;
  final bool tintBackground;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.all(AppTheme.spacingM),
      decoration: BoxDecoration(
        color: tintBackground && !isDark
            ? accentColor.withValues(alpha: 0.07)
            : theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
        border: Border.all(
          color: tintBackground
              ? accentColor.withValues(alpha: 0.25)
              : (isDark
                  ? Colors.white.withValues(alpha: 0.1)
                  : const Color(0xFFE2E8F0)),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: accentColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: accentColor, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.textTheme.bodySmall?.color,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// AquaViz-styled bottom map shortcut card shared across screens.
class StakeholderMapShortcutCard extends StatelessWidget {
  const StakeholderMapShortcutCard({
    super.key,
    required this.title,
    required this.subtitle,
    this.onTap,
  });

  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final primary = theme.colorScheme.primary;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap ?? () => context.push('/map'),
        borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
        child: Ink(
          padding: const EdgeInsets.all(AppTheme.spacingM),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: isDark
                  ? [
                      primary.withValues(alpha: 0.25),
                      theme.colorScheme.secondary.withValues(alpha: 0.18),
                    ]
                  : const [
                      Color(0xFFEFF6FF),
                      Color(0xFFE0F2FE),
                    ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
            border: Border.all(
              color: primary.withValues(alpha: 0.25),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(Icons.location_on, color: primary, size: 24),
              ),
              const SizedBox(width: AppTheme.spacingM),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    ReadableText(
                      child: Text(
                        subtitle,
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppTheme.spacingS),
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: primary,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.arrow_forward,
                  color: Colors.white,
                  size: 20,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Consistent empty/unavailable notice for endpoints not yet connected or offline.
class DataUnavailableNotice extends StatelessWidget {
  const DataUnavailableNotice({
    super.key,
    required this.title,
    required this.message,
    this.icon = Icons.cloud_off_outlined,
  });

  final String title;
  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppTheme.spacingM),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.04)
            : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.12)
              : const Color(0xFFE2E8F0),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            icon,
            size: 20,
            color: theme.textTheme.bodySmall?.color,
          ),
          const SizedBox(width: AppTheme.spacingS),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                ReadableText(
                  child: Text(
                    message,
                    style: theme.textTheme.bodySmall,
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

/// Semicircular groundwater status gauge for the Farmer Dashboard.
class GroundwaterStatusGauge extends StatelessWidget {
  const GroundwaterStatusGauge({
    super.key,
    required this.statusLabel,
  });

  final String statusLabel;

  Color _statusColor() {
    final lower = statusLabel.toLowerCase();
    if (lower.contains('over') || lower.contains('critical')) {
      return lower.contains('semi')
          ? AppTheme.warningColor
          : AppTheme.criticalColor;
    }
    if (lower.contains('safe') || lower.contains('stable')) {
      return AppTheme.normalColor;
    }
    return Colors.blueGrey;
  }

  double _fillRatio() {
    final lower = statusLabel.toLowerCase();
    if (lower.contains('over')) return 0.92;
    if (lower.contains('semi')) return 0.58;
    if (lower.contains('critical')) return 0.80;
    if (lower.contains('safe') || lower.contains('stable')) return 0.35;
    return 0.0;
  }

  @override
  Widget build(BuildContext context) {
    final color = _statusColor();
    final ratio = _fillRatio();
    final theme = Theme.of(context);

    return SizedBox(
      width: 150,
      height: 108,
      child: CustomPaint(
        painter: _ArcGaugePainter(
          progress: ratio,
          activeColor: color,
          trackColor: theme.brightness == Brightness.dark
              ? Colors.white.withValues(alpha: 0.12)
              : const Color(0xFFE2E8F0),
        ),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.water_drop, color: color, size: 24),
                const SizedBox(height: 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    statusLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: color,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ArcGaugePainter extends CustomPainter {
  _ArcGaugePainter({
    required this.progress,
    required this.activeColor,
    required this.trackColor,
  });

  final double progress;
  final Color activeColor;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    const strokeWidth = 12.0;
    final rect = Rect.fromLTWH(
      strokeWidth,
      strokeWidth / 2,
      size.width - strokeWidth * 2,
      (size.height - strokeWidth) * 1.4,
    );

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    final activePaint = Paint()
      ..color = activeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(rect, math.pi, math.pi, false, trackPaint);
    if (progress > 0) {
      canvas.drawArc(
        rect,
        math.pi,
        math.pi * progress.clamp(0.0, 1.0),
        false,
        activePaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ArcGaugePainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.activeColor != activeColor ||
        oldDelegate.trackColor != trackColor;
  }
}

Future<void> launchVerifiedUrl(BuildContext context, String url) async {
  final uri = Uri.parse(url);
  try {
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open $url')),
      );
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open $url')),
      );
    }
  }
}
