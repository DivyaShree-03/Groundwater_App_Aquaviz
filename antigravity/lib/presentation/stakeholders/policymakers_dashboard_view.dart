import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/layout/breakpoints.dart';
import '../../core/layout/content_frame.dart';
import '../../core/theme/app_theme.dart';
import '../../data/datasources/kerala_blocks_data_source.dart';
import '../../data/models/nwdp_models.dart';
import '../../data/repositories/nwdp_providers.dart';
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
  String? _selectedStationId;

  @override
  Widget build(BuildContext context) {
    final statesAsync = ref.watch(nwdpStatesProvider);
    final blocksAsync = ref.watch(keralaBlocksProvider);

    final blocks = blocksAsync.valueOrNull ?? const <KeralaBlock>[];
    final states =
        StakeholderAnalyticsHelper.statesFromNwdp(statesAsync.valueOrNull);
    final effectiveState = states.contains(_selectedState)
        ? _selectedState
        : (states.isNotEmpty ? states.first : 'Kerala');
    final isKerala = effectiveState.toLowerCase() == 'kerala';

    final stationsMetaAsync =
        ref.watch(nwdpStationsByStateProvider(effectiveState));
    final readingsStateAsync =
        ref.watch(nwdpStateReadingsWithStatusProvider(effectiveState));
    final summaryAsync = ref.watch(nwdpSummaryByStateProvider(effectiveState));

    final stationsMeta = stationsMetaAsync.valueOrNull ?? const <NwdpStation>[];
    final districts = StakeholderAnalyticsHelper.districtsFromNwdp(
      state: effectiveState,
      stations: stationsMeta,
      keralaBlocks: blocks,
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
    final effectiveBlock = isKerala &&
            _selectedBlockCode != null &&
            districtBlocks.any((b) => b.code == _selectedBlockCode)
        ? districtBlocks.firstWhere((b) => b.code == _selectedBlockCode)
        : null;

    final AsyncValue<NwdpStorageChangeResponse>? storageAsync = isKerala
        ? ref.watch(
            nwdpKeralaStorageChangeProvider(
              effectiveDistrict?.toUpperCase(),
            ),
          )
        : null;

    final readingsBundle = readingsStateAsync.valueOrNull;
    final allReadings = readingsBundle?.readings ?? const <NwdpReading>[];
    final matchingReadings = StakeholderAnalyticsHelper.filterReadingsByDistrict(
      allReadings,
      effectiveDistrict,
    );
    final districtStations = StakeholderAnalyticsHelper.stationsForDistrict(
      stationsMeta,
      effectiveDistrict,
    );
    final NwdpStation? selectedStation = _selectedStationId != null &&
            districtStations.any((s) => s.id == _selectedStationId)
        ? districtStations.firstWhere((s) => s.id == _selectedStationId)
        : null;
    final NwdpReading? selectedStationReading =
        StakeholderAnalyticsHelper.readingForStation(
      matchingReadings,
      selectedStation,
    );
    final summary = summaryAsync.valueOrNull;
    final isRefreshPending = readingsBundle?.isRefreshPending ?? false;

    final counts = StakeholderAnalyticsHelper.classifyBlocks(filteredBlocks);
    final priorityRows =
        StakeholderAnalyticsHelper.districtPriorities(filteredBlocks);

    final storageResp = storageAsync?.valueOrNull;
    final storageBlocksInScope = (storageResp?.data ?? const <NwdpStorageBlock>[])
        .where((sb) =>
            effectiveBlock == null ||
            sb.blockId.trim().toUpperCase() ==
                effectiveBlock.code.trim().toUpperCase())
        .toList();

    final hasBlockData =
        isKerala && blocksAsync.hasValue && filteredBlocks.isNotEmpty;

    final String blocksMonitoredValue =
        hasBlockData ? counts.total.toString() : '—';
    final String criticalBlocksValue =
        hasBlockData ? counts.critical.toString() : '—';

    final String decliningStorageValue;
    final String decliningStorageSub;
    if (!isKerala) {
      decliningStorageValue = '—';
      decliningStorageSub = 'Kerala storage-change only';
    } else if (storageAsync!.isLoading && storageResp == null) {
      decliningStorageValue = '...';
      decliningStorageSub = 'Loading Kerala storage data';
    } else if (storageAsync.hasError) {
      decliningStorageValue = '—';
      decliningStorageSub = 'Backend/API unavailable';
    } else {
      final calculated = storageBlocksInScope
          .where((b) => b.changeInStorageM3 != null)
          .toList();
      if (calculated.isEmpty) {
        decliningStorageValue = '—';
        decliningStorageSub = isRefreshPending
            ? 'Loading / refresh pending'
            : 'No storage calculation available';
      } else {
        final negativeCount =
            calculated.where((b) => b.changeInStorageM3! < 0).length;
        decliningStorageValue = negativeCount.toString();
        decliningStorageSub =
            'Blocks with negative storage change (${calculated.length} calculated)';
      }
    }

    final int? reportingStations = selectedStation != null
        ? (readingsBundle != null
            ? (selectedStationReading?.latest?.gwl != null ? 1 : 0)
            : null)
        : (effectiveDistrict == null
            ? summary?.stationsWithReadings
            : (readingsBundle != null
                ? matchingReadings.where((r) => r.latest?.gwl != null).length
                : null));

    final String recentStationsValue;
    final String recentStationsSub;
    if (readingsStateAsync.hasError && summaryAsync.hasError) {
      recentStationsValue = '—';
      recentStationsSub = 'Backend/API unavailable';
    } else if ((readingsStateAsync.isLoading || summaryAsync.isLoading) &&
        reportingStations == null) {
      recentStationsValue = '...';
      recentStationsSub = 'Fetching NWDP stations';
    } else if (isRefreshPending) {
      recentStationsValue = '—';
      recentStationsSub = 'Loading / refresh pending';
    } else if (selectedStation != null) {
      final gwl = selectedStationReading?.latest?.gwl;
      recentStationsValue = reportingStations == 1 && gwl != null
          ? '${gwl.toStringAsFixed(2)} m'
          : '—';
      recentStationsSub = selectedStationReading?.latest?.rawTimestamp.isNotEmpty == true
          ? '${selectedStation.station} (${selectedStationReading!.latest!.rawTimestamp})'
          : 'Selected station latest observation';
    } else if (reportingStations != null) {
      recentStationsValue = reportingStations.toString();
      recentStationsSub = 'NWDP reporting stations';
    } else {
      recentStationsValue = '—';
      recentStationsSub = 'Telemetry offline';
    }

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
                  items: states
                      .map((s) => FilterDropdownItem(value: s, label: s))
                      .toList(),
                  onChanged: (val) {
                    if (val == null) return;
                    setState(() {
                      _selectedState = val;
                      _selectedDistrict = null;
                      _selectedBlockCode = null;
                      _selectedStationId = null;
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
                      _selectedStationId = null;
                    });
                  },
                ),
                FilterFieldSpec(
                  label: 'Block',
                  value: effectiveBlock?.code ?? '',
                  hint: isKerala ? 'All Blocks' : 'Kerala only',
                  items: [
                    FilterDropdownItem(
                      value: '',
                      label: isKerala ? 'All Blocks' : 'Kerala blocks only',
                    ),
                    ...districtBlocks.map(
                      (b) => FilterDropdownItem(
                        value: b.code,
                        label: b.displayName,
                      ),
                    ),
                  ],
                  onChanged: isKerala
                      ? (val) {
                          setState(() {
                            _selectedBlockCode =
                                (val == null || val.isEmpty) ? null : val;
                          });
                        }
                      : (_) {},
                ),
                buildStationFilterField(
                  stations: districtStations,
                  selectedStationId: selectedStation?.id,
                  selectedDistrict: effectiveDistrict,
                  onChanged: (stationId) {
                    setState(() {
                      _selectedStationId = stationId;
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
                  StakeholderKpiCard(
                    label: 'Declining storage',
                    value: decliningStorageValue,
                    subtitle: decliningStorageSub,
                    icon: Icons.trending_down,
                    accentColor: AppTheme.warningColor,
                    tintBackground: true,
                  ),
                  StakeholderKpiCard(
                    label: 'Stations with recent data',
                    value: recentStationsValue,
                    subtitle: recentStationsSub,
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

            // Distribution + Suggested Interventions alongside stretched District Priority Table
            BreakpointBuilder(
              builder: (context, sizeClass) {
                final distCard =
                    _buildDistributionCard(context, counts, hasBlockData);
                final interventionsCard =
                    _buildInterventionsCard(context, counts, hasBlockData);
                final tableCard = _buildPriorityTableCard(
                  context,
                  priorityRows,
                  hasBlockData,
                  storageBlocksInScope,
                );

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

                return LayoutBuilder(
                  builder: (context, constraints) {
                    if (constraints.maxWidth < 1300) {
                      return Column(
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: distCard),
                              const SizedBox(width: AppTheme.spacingM),
                              Expanded(child: interventionsCard),
                            ],
                          ),
                          const SizedBox(height: AppTheme.spacingM),
                          tableCard,
                        ],
                      );
                    }

                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 3,
                          child: Column(
                            children: [
                              distCard,
                              const SizedBox(height: AppTheme.spacingM),
                              interventionsCard,
                            ],
                          ),
                        ),
                        const SizedBox(width: AppTheme.spacingM),
                        Expanded(flex: 7, child: tableCard),
                      ],
                    );
                  },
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
    List<NwdpStorageBlock> storageBlocks,
  ) {
    final theme = Theme.of(context);
    final displayedRows = rows.take(8).toList();

    final storageByDistrict = <String, List<NwdpStorageBlock>>{};
    for (final sb in storageBlocks) {
      final key = sb.district.trim().toLowerCase();
      if (key.isEmpty) continue;
      storageByDistrict.putIfAbsent(key, () => []).add(sb);
    }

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
                  'District assessment & storage breakdown is currently loaded for Kerala.',
            )
          else
            LayoutBuilder(
              builder: (context, tableConstraints) {
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: ConstrainedBox(
                    constraints:
                        BoxConstraints(minWidth: tableConstraints.maxWidth),
                    child: DataTable(
                      horizontalMargin: 6,
                      columnSpacing: 8,
                      headingRowHeight: 42,
                      dataRowMinHeight: 38,
                      dataRowMaxHeight: 46,
                      headingTextStyle: theme.textTheme.labelMedium?.copyWith(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: theme.colorScheme.onSurface,
                      ),
                      dataTextStyle: theme.textTheme.bodyMedium?.copyWith(
                        fontSize: 12.5,
                      ),
                      columns: const [
                  DataColumn(label: Text('District')),
                  DataColumn(label: Text('Blocks needing\nattention')),
                  DataColumn(label: Text('Storage\nChange')),
                  DataColumn(label: Text('Stations')),
                  DataColumn(label: Text('Latest\nObs.')),
                  DataColumn(label: Text('Trend')),
                  DataColumn(label: Text('CGWB Priority')),
                ],
                rows: displayedRows.map((row) {
                  final priorityColor = switch (row.priorityLabel) {
                    'High' => AppTheme.criticalColor,
                    'Moderate' => AppTheme.warningColor,
                    _ => AppTheme.normalColor,
                  };
                  final dBlocks = storageByDistrict[
                          row.district.trim().toLowerCase()] ??
                      const <NwdpStorageBlock>[];
                  final calcBlocks = dBlocks
                      .where((b) => b.changeInStorageM3 != null)
                      .toList();
                  final String storageText = calcBlocks.isNotEmpty
                      ? StakeholderAnalyticsHelper.formatStorageMcm(
                          calcBlocks
                              .map((b) => b.changeInStorageM3!)
                              .reduce((a, b) => a + b),
                        )
                      : '—';
                  final String stCountText = dBlocks.isNotEmpty
                      ? dBlocks
                          .map((b) => b.stationCount)
                          .reduce((a, b) => a + b)
                          .toString()
                      : '—';
                  DateTime? newestObs;
                  for (final b in dBlocks) {
                    final obs = b.latestObservation;
                    if (obs != null &&
                        (newestObs == null || obs.isAfter(newestObs))) {
                      newestObs = obs;
                    }
                  }
                  final obsText = newestObs != null
                      ? DateFormat('dd MMM, HH:mm').format(newestObs)
                      : '—';

                  return DataRow(
                    cells: [
                      DataCell(Text(row.district)),
                      DataCell(
                        Text('${row.attentionBlocks} / ${row.totalBlocks}'),
                      ),
                      DataCell(Text(storageText)),
                      DataCell(Text(stCountText)),
                      DataCell(Text(obsText)),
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
                );
              },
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
