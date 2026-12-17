import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/layout/breakpoints.dart';
import '../../../core/layout/content_frame.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/datasources/kerala_blocks_data_source.dart';
import '../../../data/models/nwdp_models.dart';
import '../../../data/repositories/nwdp_providers.dart';
import '../../../domain/entities/kerala_block.dart';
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
  String? _selectedStationId;

  @override
  Widget build(BuildContext context) {
    final statesAsync = ref.watch(nwdpStatesProvider);
    final blocksAsync = ref.watch(keralaBlocksProvider);
    final blocks = blocksAsync.valueOrNull ?? const <KeralaBlock>[];

    final states = StakeholderAnalyticsHelper.statesFromNwdp(
      statesAsync.valueOrNull,
    );
    final effectiveState = states.contains(_selectedState)
        ? _selectedState
        : (states.isNotEmpty ? states.first : 'Kerala');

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
    final effectiveBlock = _selectedBlockCode != null &&
            districtBlocks.any((b) => b.code == _selectedBlockCode)
        ? districtBlocks.firstWhere((b) => b.code == _selectedBlockCode)
        : null;

    final readingsBundle = readingsStateAsync.valueOrNull;
    final allReadings = readingsBundle?.readings ?? const <NwdpReading>[];
    final districtReadings = StakeholderAnalyticsHelper.filterReadingsByDistrict(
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
      districtReadings,
      selectedStation,
    );
    final matchingReadings = selectedStation != null
        ? (selectedStationReading != null
            ? [selectedStationReading]
            : const <NwdpReading>[])
        : districtReadings;
    final matchingMetaCount = selectedStation != null ? 1 : districtStations.length;

    final summary = summaryAsync.valueOrNull;
    final bool hasApiError =
        readingsStateAsync.hasError && summaryAsync.hasError;
    final bool isLoading =
        readingsStateAsync.isLoading || summaryAsync.isLoading;
    final bool isRefreshPending = readingsBundle?.isRefreshPending ?? false;

    // Groundwater Level:
    // - Specific station -> selected station's latest.gwl
    // - District scope -> mean of filtered latest.gwl values
    // - State scope -> /summary/{state}.average
    final double? avgGwl;
    if (selectedStation != null) {
      avgGwl = selectedStationReading?.latest?.gwl;
    } else if (effectiveDistrict != null) {
      avgGwl = StakeholderAnalyticsHelper.meanLatestGwl(matchingReadings);
    } else {
      avgGwl = summary?.average;
    }

    final String waterLevelValue;
    if (isLoading && avgGwl == null) {
      waterLevelValue = 'Loading...';
    } else if (avgGwl != null) {
      waterLevelValue = '${avgGwl.toStringAsFixed(2)} m bgl';
    } else {
      waterLevelValue = '—';
    }

    // Reporting Stations:
    final int? reportingCount;
    final int? totalStationsCount;
    if (selectedStation != null && readingsBundle != null) {
      reportingCount = selectedStationReading?.latest?.gwl != null ? 1 : 0;
      totalStationsCount = 1;
    } else if (effectiveDistrict == null && summary != null) {
      reportingCount = summary.stationsWithReadings;
      totalStationsCount = summary.totalStations;
    } else if (readingsBundle != null) {
      reportingCount =
          matchingReadings.where((r) => r.latest?.gwl != null).length;
      totalStationsCount =
          matchingMetaCount > 0 ? matchingMetaCount : matchingReadings.length;
    } else {
      reportingCount = null;
      totalStationsCount = null;
    }

    final String reportingKpiValue;
    final String reportingKpiSub;
    if (hasApiError) {
      reportingKpiValue = '—';
      reportingKpiSub = 'Backend/API unavailable';
    } else if (isLoading && reportingCount == null) {
      reportingKpiValue = 'Loading...';
      reportingKpiSub = 'Fetching station telemetry';
    } else if (isRefreshPending) {
      reportingKpiValue = '—';
      reportingKpiSub = 'Loading / refresh pending';
    } else if (reportingCount != null) {
      reportingKpiValue = reportingCount.toString();
      reportingKpiSub = totalStationsCount != null && totalStationsCount > 0
          ? 'of $totalStationsCount total stations'
          : 'Stations with readings';
    } else {
      reportingKpiValue = '—';
      reportingKpiSub = 'No reading available';
    }

    final bool isAllStates =
        StakeholderAnalyticsHelper.isAllStates(effectiveState);
    final DateTime? latestObs =
        StakeholderAnalyticsHelper.maxLatestTimestamp(matchingReadings);
    final String observationValue;
    final String observationSub;
    if (latestObs != null) {
      observationValue = DateFormat('dd MMM yyyy, HH:mm').format(latestObs);
      observationSub = isAllStates
          ? 'All States scope'
          : (effectiveDistrict == null
              ? '$effectiveState scope'
              : '$effectiveDistrict district');
    } else if (isLoading) {
      observationValue = 'Loading...';
      observationSub = 'Checking latest observation';
    } else if (isRefreshPending) {
      observationValue = 'Pending';
      observationSub = 'Refresh pending for $effectiveState';
    } else {
      observationValue = '—';
      observationSub = hasApiError ? 'Backend/API unavailable' : 'No observation';
    }

    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final bool hasObservations =
        !hasApiError && (reportingCount ?? 0) > 0 && avgGwl != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // State / District / Block / Station (Optional) Dropdowns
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
                const FilterDropdownItem(value: '', label: 'All Districts'),
                ...districts.map((d) => FilterDropdownItem(value: d, label: d)),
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
              hint: effectiveState.toLowerCase() == 'kerala'
                  ? 'All Blocks'
                  : 'Kerala only',
              items: [
                FilterDropdownItem(
                  value: '',
                  label: effectiveState.toLowerCase() == 'kerala'
                      ? 'All Blocks'
                      : 'Kerala blocks only',
                ),
                ...districtBlocks.map(
                  (b) => FilterDropdownItem(
                    value: b.code,
                    label: b.displayName,
                  ),
                ),
              ],
              onChanged: effectiveState.toLowerCase() == 'kerala'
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

        if (isRefreshPending && !hasApiError) ...[
          DataUnavailableNotice(
            icon: Icons.hourglass_top_rounded,
            title: 'Loading / refresh pending',
            message:
                'The backend is currently refreshing NWDP state caches. $effectiveState readings will populate once its scheduled refresh completes.',
          ),
          const SizedBox(height: AppTheme.spacingM),
        ] else if (hasApiError) ...[
          const DataUnavailableNotice(
            icon: Icons.cloud_off_outlined,
            title: 'Backend/API unavailable',
            message:
                'Could not reach the NWDP groundwater API. Start the backend service and pull to refresh.',
          ),
          const SizedBox(height: AppTheme.spacingM),
        ],

        // 3 Top KPI Cards
        BreakpointBuilder(
          builder: (context, sizeClass) {
            final kpis = [
              StakeholderKpiCard(
                label: selectedStation != null
                    ? 'Latest Groundwater Level'
                    : 'Average Groundwater Level',
                value: waterLevelValue,
                subtitle: avgGwl != null
                    ? (selectedStation != null
                        ? '${selectedStation.station.isEmpty ? selectedStation.id : selectedStation.station} (${StakeholderAnalyticsHelper.toTitleCase(selectedStation.district)})'
                        : effectiveBlock != null
                            ? '${effectiveDistrict ?? effectiveState} mean (${effectiveBlock.displayName}: ${effectiveBlock.normalizedCategory})'
                            : (effectiveDistrict != null
                                ? '$effectiveDistrict district mean'
                                : (isAllStates
                                    ? 'All States summary mean'
                                    : '$effectiveState state summary mean')))
                    : (isRefreshPending
                        ? 'Refresh pending'
                        : 'Data unavailable'),
                icon: Icons.waves,
                accentColor: primary,
              ),
              StakeholderKpiCard(
                label: 'Reporting Stations',
                value: reportingKpiValue,
                subtitle: reportingKpiSub,
                icon: Icons.sensors,
                accentColor: AppTheme.normalColor,
              ),
              StakeholderKpiCard(
                label: 'Latest observation',
                value: observationValue,
                subtitle: observationSub,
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
              stationCount: reportingCount != null && totalStationsCount != null
                  ? '$reportingCount / $totalStationsCount'
                  : '—',
              isAvailable: hasObservations,
              isRefreshPending: isRefreshPending,
              selectedStation: selectedStation,
              selectedReading: selectedStationReading,
            );
            final rechargeCard = _buildRechargeCard(context);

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
          readings: matchingReadings,
          isLoading: readingsStateAsync.isLoading,
          hasError: readingsStateAsync.hasError,
          isRefreshPending: isRefreshPending,
          effectiveState: effectiveState,
        ),
      ],
    );
  }

  Widget _buildAnalysisCard(
    BuildContext context, {
    required String waterLevelValue,
    required String stationCount,
    required bool isAvailable,
    required bool isRefreshPending,
    NwdpStation? selectedStation,
    NwdpReading? selectedReading,
  }) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final prev = selectedReading?.previous;
    final delta = selectedReading?.changeVsPrevious;
    final prevValueText = prev?.gwl != null ? '${prev!.gwl!.toStringAsFixed(2)} m bgl' : '—';
    final prevSub = prev?.rawTimestamp.isNotEmpty == true
        ? 'Observed ${prev!.rawTimestamp}'
        : 'Previous observation unavailable';
    final deltaText = delta != null
        ? '${delta > 0 ? '+' : ''}${delta.toStringAsFixed(2)} m'
        : '—';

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
                    isAvailable
                        ? 'NWDP Active'
                        : (isRefreshPending ? 'Pending' : 'Unavailable'),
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
                    selectedStation != null
                        ? 'Observed NWDP groundwater indicators for ${selectedStation.station.isEmpty ? selectedStation.id : selectedStation.station}.'
                        : 'Observed NWDP groundwater indicators for the selected state or district.',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                const SizedBox(height: AppTheme.spacingM),
                _IndicatorRow(
                  icon: Icons.waves,
                  iconColor: primary,
                  title: selectedStation != null
                      ? 'Latest Groundwater Level'
                      : 'Average Groundwater Level',
                  subtitle: selectedStation != null
                      ? (selectedReading?.latest?.rawTimestamp.isNotEmpty == true
                          ? 'Latest Observation: ${selectedReading!.latest!.rawTimestamp}'
                          : 'Latest station reading (below ground level)')
                      : 'Mean depth to water level (below ground level)',
                  valueText: waterLevelValue,
                  badgeText: isAvailable ? 'Observed' : 'Unavailable',
                  badgeColor: isAvailable ? AppTheme.normalColor : Colors.grey,
                ),
                if (selectedStation != null) ...[
                  const Divider(height: 18),
                  _IndicatorRow(
                    icon: Icons.history,
                    iconColor: theme.colorScheme.secondary,
                    title: 'Previous Observation',
                    subtitle: prevSub,
                    valueText: prevValueText,
                    badgeText: prev?.gwl != null ? 'Previous' : 'Unavailable',
                    badgeColor: prev?.gwl != null
                        ? theme.colorScheme.secondary
                        : Colors.grey,
                  ),
                  const Divider(height: 18),
                  _IndicatorRow(
                    icon: Icons.compare_arrows,
                    iconColor: AppTheme.normalColor,
                    title: 'Change vs previous reading',
                    subtitle: 'Latest minus previous groundwater level',
                    valueText: deltaText,
                    badgeText: delta != null ? 'Calculated' : 'Unavailable',
                    badgeColor: delta != null ? primary : Colors.grey,
                  ),
                ],
                const Divider(height: 18),
                _IndicatorRow(
                  icon: Icons.sensors,
                  iconColor: AppTheme.normalColor,
                  title: 'Reporting Stations',
                  subtitle: 'Stations with valid NWDP readings',
                  valueText: stationCount,
                  badgeText: isAvailable ? 'Reporting' : 'Unavailable',
                  badgeColor: isAvailable ? AppTheme.normalColor : Colors.grey,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRechargeCard(BuildContext context) {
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
                    'Unavailable',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: Colors.grey[700],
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
                    'No groundwater recharge estimation endpoint is exposed by the current NWDP backend.',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                const SizedBox(height: AppTheme.spacingM),
                const _SimpleMetricLine(
                  icon: Icons.water_drop_outlined,
                  title: 'Recharge Rate',
                  subtitle: 'Endpoint not available',
                  value: '—',
                ),
                const Divider(height: 18),
                const _SimpleMetricLine(
                  icon: Icons.calendar_today_outlined,
                  title: 'Seasonal Context',
                  subtitle: 'Endpoint not available',
                  value: '—',
                ),
                const Divider(height: 18),
                const _SimpleMetricLine(
                  icon: Icons.verified_outlined,
                  title: 'Estimate Confidence',
                  subtitle: 'Endpoint not available',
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
    required List<NwdpReading> readings,
    required bool isLoading,
    required bool hasError,
    required bool isRefreshPending,
    required String effectiveState,
  }) {
    final theme = Theme.of(context);
    final rows = readings.take(8).toList();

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
          if (isLoading && rows.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (hasError)
            const DataUnavailableNotice(
              title: 'Backend/API unavailable',
              message:
                  'Could not fetch station readings from `/api/v1/nwdp/readings`.',
            )
          else if (isRefreshPending)
            DataUnavailableNotice(
              icon: Icons.hourglass_top_rounded,
              title: 'Loading / refresh pending',
              message:
                  'Waiting for backend NWDP cache refresh for $effectiveState.',
            )
          else if (rows.isEmpty)
            const DataUnavailableNotice(
              title: 'No reading available',
              message: 'No NWDP readings available for the selected State / District.',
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
                  DataColumn(label: Text('Latest GWL (m)')),
                  DataColumn(label: Text('Change vs previous reading')),
                  DataColumn(label: Text('Observation Time')),
                  DataColumn(label: Text('Status')),
                ],
                rows: rows.map((r) {
                  final gwl = r.latest?.gwl;
                  final delta = r.changeVsPrevious;
                  final ts = r.latest?.timestamp;
                  final deltaText = delta == null
                      ? '—'
                      : '${delta > 0 ? '+' : ''}${delta.toStringAsFixed(2)} m';
                  final obsText = ts != null
                      ? DateFormat('dd MMM yyyy, HH:mm').format(ts)
                      : (r.latest?.rawTimestamp.isNotEmpty == true
                          ? r.latest!.rawTimestamp
                          : '—');
                  return DataRow(
                    cells: [
                      DataCell(Text(r.station.isEmpty ? r.id : r.station)),
                      DataCell(
                        Text(gwl != null ? gwl.toStringAsFixed(2) : '—'),
                      ),
                      DataCell(Text(deltaText)),
                      DataCell(Text(obsText)),
                      DataCell(Text(classifyGwlStatus(gwl))),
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
