import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/layout/breakpoints.dart';
import '../../core/layout/content_frame.dart';
import '../../core/theme/app_theme.dart';
import '../../data/datasources/groundwater_remote_data_source.dart';
import '../../data/datasources/kerala_blocks_data_source.dart';
import '../../domain/entities/kerala_block.dart';
import '../common/widgets/custom_card.dart';
import 'stakeholder_models.dart';
import 'stakeholder_providers.dart';
import 'widgets/stakeholder_common_widgets.dart';

class PolicymakersDashboardView extends ConsumerStatefulWidget {
  const PolicymakersDashboardView({super.key});

  @override
  ConsumerState<PolicymakersDashboardView> createState() =>
      _PolicymakersDashboardViewState();
}

class _PolicymakersDashboardViewState
    extends ConsumerState<PolicymakersDashboardView> {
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
    final filteredBlocks = StakeholderAnalyticsHelper.filterBlocks(
      state: effectiveState,
      district: effectiveDistrict,
      blockCode: _selectedBlockCode,
      keralaBlocks: blocks,
    );
    final effectiveBlock = _selectedBlockCode != null &&
            districtBlocks.any((b) => b.code == _selectedBlockCode)
        ? districtBlocks.firstWhere((b) => b.code == _selectedBlockCode)
        : null;

    final counts = StakeholderAnalyticsHelper.classifyBlocks(filteredBlocks);
    final priorityRows =
        StakeholderAnalyticsHelper.districtPriorities(filteredBlocks);

    final matchingStations = StakeholderAnalyticsHelper.filterStations(
      state: effectiveState,
      district: effectiveDistrict,
      liveStations: liveStations,
    );

    final hasBlockData = effectiveState.toLowerCase() == 'kerala' &&
        blocksAsync.hasValue &&
        filteredBlocks.isNotEmpty;

    final String blocksMonitoredValue =
        hasBlockData ? counts.total.toString() : '—';
    final String criticalBlocksValue =
        hasBlockData ? counts.critical.toString() : '—';
    const String decliningStorageValue = '—'; // Requires live Δh telemetry
    final String recentStationsValue =
        liveStations.isAvailable ? matchingStations.length.toString() : '—';

    return SingleChildScrollView(
      child: ContentFrame.wide(
        verticalPadding: AppTheme.spacingM,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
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
                    const FilterDropdownItem(
                        value: '', label: 'All Districts'),
                    ...districts
                        .map((d) => FilterDropdownItem(value: d, label: d)),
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

            // 4 KPI cards (2x2 mobile, 4-across web)
            BreakpointBuilder(
              builder: (context, sizeClass) {
                final kpis = [
                  StakeholderKpiCard(
                    label: 'Blocks monitored',
                    value: blocksMonitoredValue,
                    icon: Icons.layers_outlined,
                    accentColor: StakeholderRole.policymakers.accentColor,
                    tintBackground: true,
                  ),
                  StakeholderKpiCard(
                    label: 'Critical blocks',
                    value: criticalBlocksValue,
                    icon: Icons.warning_amber_rounded,
                    accentColor: AppTheme.criticalColor,
                    tintBackground: true,
                  ),
                  const StakeholderKpiCard(
                    label: 'Declining storage',
                    value: decliningStorageValue,
                    subtitle: 'Storage trend Δh unavailable',
                    icon: Icons.trending_down,
                    accentColor: AppTheme.warningColor,
                    tintBackground: true,
                  ),
                  StakeholderKpiCard(
                    label: 'Stations with recent data',
                    value: recentStationsValue,
                    subtitle: liveStations.isAvailable
                        ? 'Live telemetry active'
                        : 'Telemetry offline',
                    icon: Icons.sensors,
                    accentColor: AppTheme.normalColor,
                    tintBackground: true,
                  ),
                ];

                if (sizeClass.isCompact) {
                  return Column(
                    children: [
                      Row(
                        children: [
                          Expanded(child: kpis[0]),
                          const SizedBox(width: AppTheme.spacingS),
                          Expanded(child: kpis[1]),
                        ],
                      ),
                      const SizedBox(height: AppTheme.spacingS),
                      Row(
                        children: [
                          Expanded(child: kpis[2]),
                          const SizedBox(width: AppTheme.spacingS),
                          Expanded(child: kpis[3]),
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

            // Distribution + Suggested Interventions alongside District Priority Table
            BreakpointBuilder(
              builder: (context, sizeClass) {
                final distCard =
                    _buildDistributionCard(context, counts, hasBlockData);
                final interventionsCard =
                    _buildInterventionsCard(context, counts, hasBlockData);
                final tableCard =
                    _buildPriorityTableCard(context, priorityRows, hasBlockData);

                if (sizeClass.isCompact) {
                  return Column(
                    children: [
                      distCard,
                      const SizedBox(height: AppTheme.spacingM),
                      tableCard,
                      const SizedBox(height: AppTheme.spacingM),
                      interventionsCard,
                    ],
                  );
                }

                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 2,
                      child: Column(
                        children: [
                          distCard,
                          const SizedBox(height: AppTheme.spacingM),
                          interventionsCard,
                        ],
                      ),
                    ),
                    const SizedBox(width: AppTheme.spacingM),
                    Expanded(flex: 3, child: tableCard),
                  ],
                );
              },
            ),
            const SizedBox(height: AppTheme.spacingM),
          ],
        ),
      ),
    );
  }

  Widget _buildDistributionCard(
    BuildContext context,
    BlockClassificationCounts counts,
    bool hasData,
  ) {
    final theme = Theme.of(context);
    return CustomCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.bar_chart,
                color: StakeholderRole.policymakers.accentColor,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Block Classification Distribution',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTheme.spacingM),
          if (!hasData)
            const DataUnavailableNotice(
              title: 'Block classification unavailable',
              message:
                  'Block-level assessment boundaries are currently loaded for Kerala.',
            )
          else ...[
            _DistributionBarRow(
              label: 'Safe',
              count: counts.safe,
              ratio: counts.ratioFor(counts.safe),
              color: AppTheme.normalColor,
            ),
            const SizedBox(height: 12),
            _DistributionBarRow(
              label: 'Semi-Critical',
              count: counts.semiCritical,
              ratio: counts.ratioFor(counts.semiCritical),
              color: AppTheme.warningColor,
            ),
            const SizedBox(height: 12),
            _DistributionBarRow(
              label: 'Critical',
              count: counts.critical,
              ratio: counts.ratioFor(counts.critical),
              color: AppTheme.criticalColor,
            ),
            const SizedBox(height: 10),
            Text(
              'Assessment classification from CGWB block dataset (kept separate from calculated storage change).',
              style: theme.textTheme.labelSmall,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPriorityTableCard(
    BuildContext context,
    List<DistrictPriorityRow> rows,
    bool hasData,
  ) {
    final theme = Theme.of(context);
    final displayedRows = rows.take(8).toList();

    return CustomCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.table_chart_outlined,
                color: StakeholderRole.policymakers.accentColor,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'District-wise Intervention Priority',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTheme.spacingS),
          if (!hasData)
            const DataUnavailableNotice(
              title: 'No block assessment rows',
              message:
                  'District priority ranking requires block classification records.',
            )
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columnSpacing: 20,
                headingRowHeight: 40,
                dataRowMinHeight: 38,
                dataRowMaxHeight: 46,
                columns: const [
                  DataColumn(label: Text('District')),
                  DataColumn(label: Text('Blocks needing\nattention')),
                  DataColumn(label: Text('Trend')),
                  DataColumn(label: Text('Priority')),
                ],
                rows: displayedRows.map((row) {
                  final priorityColor = switch (row.priorityLabel) {
                    'High' => AppTheme.criticalColor,
                    'Moderate' => AppTheme.warningColor,
                    _ => AppTheme.normalColor,
                  };
                  return DataRow(
                    cells: [
                      DataCell(Text(row.district)),
                      DataCell(
                        Text('${row.attentionBlocks} / ${row.totalBlocks}'),
                      ),
                      DataCell(Text(row.trendLabel ?? '—')),
                      DataCell(
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: priorityColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            row.priorityLabel,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: priorityColor,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                }).toList(),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildInterventionsCard(
    BuildContext context,
    BlockClassificationCounts counts,
    bool hasData,
  ) {
    final theme = Theme.of(context);
    final attentionCount = counts.semiCritical + counts.critical;
    final bullets = hasData
        ? [
            'Review groundwater stress areas ($attentionCount block(s) classified Semi-Critical or worse)',
            'Prioritise monitoring gaps where station telemetry is offline',
            'Assess recharge and conservation measures in priority districts',
          ]
        : [
            'Review groundwater stress areas',
            'Prioritise monitoring gaps',
            'Assess recharge and conservation measures',
          ];

    return CustomCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.track_changes_outlined,
                color: StakeholderRole.policymakers.accentColor,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Suggested Interventions',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTheme.spacingS),
          for (final item in bullets)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '•  ',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: StakeholderRole.policymakers.accentColor,
                    ),
                  ),
                  Expanded(
                    child: ReadableText(
                      child: Text(item, style: theme.textTheme.bodyMedium),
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

class _DistributionBarRow extends StatelessWidget {
  const _DistributionBarRow({
    required this.label,
    required this.count,
    required this.ratio,
    required this.color,
  });

  final String label;
  final int count;
  final double ratio;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        SizedBox(
          width: 102,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(
                color: color,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: ratio,
              minHeight: 10,
              backgroundColor: theme.brightness == Brightness.dark
                  ? Colors.white.withValues(alpha: 0.08)
                  : const Color(0xFFE2E8F0),
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
        ),
        const SizedBox(width: 12),
        SizedBox(
          width: 36,
          child: Text(
            count.toString(),
            textAlign: TextAlign.end,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ],
    );
  }
}
