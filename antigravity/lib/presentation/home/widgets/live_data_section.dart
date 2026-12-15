import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/layout/breakpoints.dart';
import '../../../core/layout/content_frame.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/datasources/groundwater_remote_data_source.dart';
import '../../../data/datasources/kerala_blocks_data_source.dart';
import '../../../domain/entities/kerala_block.dart';
import '../../../domain/entities/station.dart';
import '../../common/widgets/custom_card.dart';
import '../../stakeholders/stakeholder_providers.dart';
import '../../stakeholders/widgets/stakeholder_common_widgets.dart';

class LiveDataSection extends ConsumerStatefulWidget {
  const LiveDataSection({super.key});

  @override
  ConsumerState<LiveDataSection> createState() => _LiveDataSectionState();
}

class _LiveDataSectionState extends ConsumerState<LiveDataSection> {
  String _selectedState = 'Kerala';
  String? _selectedDistrict;
  String? _selectedBlockCode;

  @override
  Widget build(BuildContext context) {
    final blocksAsync = ref.watch(keralaBlocksProvider);
    final stationsAsync = ref.watch(liveStationsProvider);

    final blocks = blocksAsync.valueOrNull ?? const <KeralaBlock>[];
    final liveStations = stationsAsync.valueOrNull ??
        const LiveStationsResult(stations: [], isAvailable: false);

    final states = StakeholderAnalyticsHelper.availableStates(
      keralaBlocks: blocks,
      liveStations: liveStations,
    );
    final effectiveState = states.contains(_selectedState)
        ? _selectedState
        : (states.isNotEmpty ? states.first : 'Kerala');

    final districts = StakeholderAnalyticsHelper.districtsForState(
      state: effectiveState,
      keralaBlocks: blocks,
      liveStations: liveStations,
    );
    final effectiveDistrict =
        _selectedDistrict != null && districts.contains(_selectedDistrict)
            ? _selectedDistrict
            : null;

    final districtBlocks = StakeholderAnalyticsHelper.filterBlocks(
      state: effectiveState,
      district: effectiveDistrict,
      keralaBlocks: blocks,
    );
    final effectiveBlock = _selectedBlockCode != null &&
            districtBlocks.any((b) => b.code == _selectedBlockCode)
        ? districtBlocks.firstWhere((b) => b.code == _selectedBlockCode)
        : null;

    final matchingStations = StakeholderAnalyticsHelper.filterStations(
      state: effectiveState,
      district: effectiveDistrict,
      liveStations: liveStations,
    );

    final rechargeAsync = ref.watch(
      provisionalRechargeProvider(
        (state: effectiveState, district: effectiveDistrict),
      ),
    );

    final String waterLevelValue;
    final String freshnessValue;
    final String freshnessSub;
    if (liveStations.isAvailable && matchingStations.isNotEmpty) {
      final avg = matchingStations
              .map((s) => s.latestWaterLevel)
              .reduce((a, b) => a + b) /
          matchingStations.length;
      waterLevelValue = '${avg.toStringAsFixed(2)} m bgl';
      final latestDate = matchingStations
          .map((s) => s.lastUpdatedAt)
          .reduce((a, b) => a.isAfter(b) ? a : b);
      final diff = DateTime.now().difference(latestDate);
      freshnessValue = diff.inHours < 24 ? 'Near real-time' : '${diff.inDays}d old';
      freshnessSub =
          'Last received: ${DateFormat('dd MMM, HH:mm').format(latestDate)}';
    } else {
      waterLevelValue = '—';
      freshnessValue = '—';
      freshnessSub = 'Data unavailable';
    }

    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // State / District / Block Dropdowns (shared stakeholder components)
        StakeholderFilterBar(
          fields: [
            FilterFieldSpec(
              label: 'State',
              value: effectiveState,
              items: (states.isEmpty ? ['Kerala'] : states)
                  .map((s) => FilterDropdownItem(value: s, label: s))
                  .toList(),
              onChanged: (val) {
                if (val == null) return;
                setState(() {
                  _selectedState = val;
                  _selectedDistrict = null;
                  _selectedBlockCode = null;
                });
              },
            ),
            FilterFieldSpec(
              label: 'District',
              value: effectiveDistrict ?? '',
              hint: 'All Districts',
              items: [
                const FilterDropdownItem(value: '', label: 'All Districts'),
                ...districts.map((d) => FilterDropdownItem(value: d, label: d)),
              ],
              onChanged: (val) {
                setState(() {
                  _selectedDistrict =
                      (val == null || val.isEmpty) ? null : val;
                  _selectedBlockCode = null;
                });
              },
            ),
            FilterFieldSpec(
              label: 'Block',
              value: effectiveBlock?.code ?? '',
              hint: 'All Blocks',
              items: [
                const FilterDropdownItem(value: '', label: 'All Blocks'),
                ...districtBlocks.map(
                  (b) => FilterDropdownItem(
                    value: b.code,
                    label: b.displayName,
                  ),
                ),
              ],
              onChanged: (val) {
                setState(() {
                  _selectedBlockCode =
                      (val == null || val.isEmpty) ? null : val;
                });
              },
            ),
          ],
        ),
        const SizedBox(height: AppTheme.spacingM),

        // 3 Top KPI Cards (Rainfall & Evapotranspiration removed)
        BreakpointBuilder(
          builder: (context, sizeClass) {
            final kpis = [
              StakeholderKpiCard(
                label: 'Latest Water Level',
                value: waterLevelValue,
                subtitle: liveStations.isAvailable
                    ? (effectiveBlock != null
                        ? '${effectiveBlock.displayName} (${effectiveBlock.normalizedCategory})'
                        : 'Average below ground level')
                    : 'Data unavailable',
                icon: Icons.waves,
                accentColor: primary,
              ),
              StakeholderKpiCard(
                label: 'Reporting Stations',
                value: liveStations.isAvailable
                    ? matchingStations.length.toString()
                    : '—',
                subtitle: liveStations.isAvailable
                    ? '${matchingStations.length} operational'
                    : 'Data unavailable',
                icon: Icons.sensors,
                accentColor: AppTheme.normalColor,
              ),
              StakeholderKpiCard(
                label: 'Data Freshness',
                value: freshnessValue,
                subtitle: freshnessSub,
                icon: Icons.access_time,
                accentColor: theme.colorScheme.secondary,
              ),
            ];

            if (sizeClass.isCompact) {
              return Column(
                children: [
                  kpis[0],
                  const SizedBox(height: AppTheme.spacingS),
                  Row(
                    children: [
                      Expanded(child: kpis[1]),
                      const SizedBox(width: AppTheme.spacingS),
                      Expanded(child: kpis[2]),
                    ],
                  ),
                ],
              );
            }

            return Row(
              children: [
                for (int i = 0; i < kpis.length; i++) ...[
                  if (i > 0) const SizedBox(width: AppTheme.spacingM),
                  Expanded(child: kpis[i]),
                ],
              ],
            );
          },
        ),
        const SizedBox(height: AppTheme.spacingM),

        // Dynamic Real-Time Analysis + Provisional Recharge Estimate (HGB)
        BreakpointBuilder(
          builder: (context, sizeClass) {
            final analysisCard = _buildAnalysisCard(
              context,
              waterLevelValue: waterLevelValue,
              stationCount: liveStations.isAvailable
                  ? '${matchingStations.length} / ${matchingStations.length}'
                  : '—',
              isAvailable: liveStations.isAvailable,
            );
            final rechargeCard =
                _buildRechargeCard(context, rechargeAsync);

            if (!sizeClass.isExpandedOrLarger) {
              return Column(
                children: [
                  analysisCard,
                  const SizedBox(height: AppTheme.spacingM),
                  rechargeCard,
                ],
              );
            }

            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: analysisCard),
                  const SizedBox(width: AppTheme.spacingM),
                  Expanded(child: rechargeCard),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: AppTheme.spacingM),

        // Recent Station Readings Table
        _buildRecentReadingsCard(
          context,
          liveStations: liveStations,
          matchingStations: matchingStations,
        ),
      ],
    );
  }

  Widget _buildAnalysisCard(
    BuildContext context, {
    required String waterLevelValue,
    required String stationCount,
    required bool isAvailable,
  }) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;

    return CustomCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppTheme.spacingM,
              vertical: 12,
            ),
            decoration: BoxDecoration(
              color: primary,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(AppTheme.radiusMedium),
              ),
            ),
            child: Row(
              children: [
                const Icon(Icons.bar_chart, color: Colors.white, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Dynamic Real-Time Analysis',
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    isAvailable ? 'Live Monitoring' : 'Offline',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: isAvailable ? AppTheme.normalColor : Colors.grey[700],
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(AppTheme.spacingM),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ReadableText(
                  child: Text(
                    'Current, observed indicators from reporting stations in the selected area.',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                const SizedBox(height: AppTheme.spacingM),
                _IndicatorRow(
                  icon: Icons.waves,
                  iconColor: primary,
                  title: 'Latest Water Level',
                  subtitle: 'Current groundwater level (below ground level)',
                  valueText: waterLevelValue,
                  badgeText: isAvailable ? 'Observed' : 'Unavailable',
                  badgeColor: isAvailable ? AppTheme.normalColor : Colors.grey,
                ),
                const Divider(height: 20),
                _IndicatorRow(
                  icon: Icons.sensors,
                  iconColor: AppTheme.normalColor,
                  title: 'Reporting Stations',
                  subtitle: 'Total stations sending live data',
                  valueText: stationCount,
                  badgeText: isAvailable ? 'Operational' : 'Unavailable',
                  badgeColor: isAvailable ? AppTheme.normalColor : Colors.grey,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRechargeCard(
    BuildContext context,
    AsyncValue<RechargeEstimationResult> rechargeAsync,
  ) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final res = rechargeAsync.valueOrNull;

    final String rateValue;
    if (rechargeAsync.isLoading) {
      rateValue = 'Loading...';
    } else if (res != null && res.isAvailable && res.rechargeRate != null) {
      rateValue = '${res.rechargeRate} ${res.unit ?? ''}';
    } else {
      rateValue = '—';
    }

    return CustomCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppTheme.spacingM,
              vertical: 12,
            ),
            decoration: BoxDecoration(
              color: primary,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(AppTheme.radiusMedium),
              ),
            ),
            child: Row(
              children: [
                const Icon(Icons.bolt, color: Colors.white, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Provisional Recharge Estimate (HGB)',
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    'Model-Derived',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: primary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(AppTheme.spacingM),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ReadableText(
                  child: Text(
                    'Estimated groundwater recharge based on a hydrological groundwater balance (HGB) model. Provisional / model-derived rate, not field-measured.',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                const SizedBox(height: AppTheme.spacingM),
                _SimpleMetricLine(
                  icon: Icons.water_drop_outlined,
                  title: 'Recharge Rate',
                  subtitle: 'Estimated groundwater recharge',
                  value: rateValue,
                ),
                const Divider(height: 18),
                const _SimpleMetricLine(
                  icon: Icons.calendar_today_outlined,
                  title: 'Seasonal Context',
                  subtitle: 'Current hydrological season',
                  value: '—',
                ),
                const Divider(height: 18),
                const _SimpleMetricLine(
                  icon: Icons.verified_outlined,
                  title: 'Estimate Confidence',
                  subtitle: 'Model reliability for current period',
                  value: '—',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRecentReadingsCard(
    BuildContext context, {
    required LiveStationsResult liveStations,
    required List<Station> matchingStations,
  }) {
    final theme = Theme.of(context);
    final rows = matchingStations.take(6).toList();

    return CustomCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.layers_outlined, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Recent Station Readings',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: () => context.push('/stations'),
                icon: const Text('View All Stations'),
                label: const Icon(Icons.arrow_forward, size: 16),
              ),
            ],
          ),
          const SizedBox(height: AppTheme.spacingS),
          if (!liveStations.isAvailable)
            const DataUnavailableNotice(
              title: 'Data unavailable',
              message:
                  'Live station reading endpoint is not connected yet. Real readings will appear automatically once backend integration is active.',
            )
          else if (rows.isEmpty)
            const DataUnavailableNotice(
              title: 'No matching stations',
              message: 'No stations match the selected State / District.',
            )
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columnSpacing: 24,
                headingRowHeight: 40,
                dataRowMinHeight: 40,
                dataRowMaxHeight: 48,
                columns: const [
                  DataColumn(label: Text('Station Name')),
                  DataColumn(label: Text('Groundwater Level (m bgl)')),
                  DataColumn(label: Text('Observation Time')),
                  DataColumn(label: Text('Status')),
                ],
                rows: rows.map((s) {
                  return DataRow(
                    cells: [
                      DataCell(Text(s.name)),
                      DataCell(Text(s.latestWaterLevel.toStringAsFixed(2))),
                      DataCell(
                        Text(DateFormat('dd MMM yyyy, HH:mm').format(s.lastUpdatedAt)),
                      ),
                      DataCell(Text(s.status)),
                    ],
                  );
                }).toList(),
              ),
            ),
        ],
      ),
    );
  }
}

class _IndicatorRow extends StatelessWidget {
  const _IndicatorRow({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.valueText,
    required this.badgeText,
    required this.badgeColor,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final String valueText;
  final String badgeText;
  final Color badgeColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Icon(icon, color: iconColor, size: 22),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(subtitle, style: theme.textTheme.bodySmall),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(
                color: badgeColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                valueText,
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: badgeColor,
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(badgeText, style: theme.textTheme.labelSmall),
          ],
        ),
      ],
    );
  }
}

class _SimpleMetricLine extends StatelessWidget {
  const _SimpleMetricLine({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Icon(icon, size: 20, color: theme.colorScheme.primary),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(subtitle, style: theme.textTheme.bodySmall),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: theme.colorScheme.primary.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            value,
            style: theme.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.bold,
              color: theme.colorScheme.primary,
            ),
          ),
        ),
      ],
    );
  }
}
