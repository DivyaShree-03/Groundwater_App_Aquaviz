import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/layout/breakpoints.dart';
import '../../core/layout/content_frame.dart';
import '../../core/theme/app_theme.dart';
import '../../data/datasources/kerala_blocks_data_source.dart';
import '../../data/models/nwdp_models.dart';
import '../../data/repositories/nwdp_providers.dart';
import '../../domain/entities/kerala_block.dart';
import '../common/widgets/custom_card.dart';
import 'export/groundwater_pdf_exporter.dart';
import 'stakeholder_models.dart';
import 'stakeholder_providers.dart';
import 'widgets/stakeholder_common_widgets.dart';

class ResearchersDashboardView extends ConsumerStatefulWidget {
  const ResearchersDashboardView({super.key});

  @override
  ConsumerState<ResearchersDashboardView> createState() =>
      _ResearchersDashboardViewState();
}

enum _ForecastHorizon { sevenDays, thirtyDays }

class _ResearchersDashboardViewState
    extends ConsumerState<ResearchersDashboardView> {
  String _selectedState = 'Kerala';
  String? _selectedDistrict;
  String? _selectedBlockCode;
  String? _selectedStationId;
  _ForecastHorizon _horizon = _ForecastHorizon.sevenDays;
  bool _showObservationBarChart = false;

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
    final effectiveBlock = isKerala &&
            _selectedBlockCode != null &&
            districtBlocks.any((b) => b.code == _selectedBlockCode)
        ? districtBlocks.firstWhere((b) => b.code == _selectedBlockCode)
        : null;

    final districtStations = StakeholderAnalyticsHelper.stationsForDistrict(
      stationsMeta,
      effectiveDistrict,
    );
    final NwdpStation? selectedStation = _selectedStationId != null &&
            districtStations.any((s) => s.id == _selectedStationId)
        ? districtStations.firstWhere((s) => s.id == _selectedStationId)
        : null;

    final readingsBundle = readingsStateAsync.valueOrNull;
    final allReadings = readingsBundle?.readings ?? const <NwdpReading>[];
    final matchingReadings = StakeholderAnalyticsHelper.filterReadingsByDistrict(
      allReadings,
      effectiveDistrict,
    );
    final effectiveReading = StakeholderAnalyticsHelper.readingForStation(
      matchingReadings,
      selectedStation,
    );

    final filteredBlocks = StakeholderAnalyticsHelper.filterBlocks(
      state: effectiveState,
      district: effectiveDistrict,
      blockCode: effectiveBlock?.code,
      keralaBlocks: blocks,
    );

    final bool canRequestForecast = selectedStation != null &&
        selectedStation.district.trim().isNotEmpty &&
        selectedStation.station.trim().isNotEmpty;
    final ForecastStationQuery? forecastQuery = canRequestForecast
        ? (
            stateName: effectiveState,
            district: selectedStation.district,
            stationName: selectedStation.station,
          )
        : null;

    final AsyncValue<SevenDayForecastResponse>? sevenDayForecastAsync =
        forecastQuery != null && _horizon == _ForecastHorizon.sevenDays
            ? ref.watch(sevenDayForecastProvider(forecastQuery))
            : null;
    final AsyncValue<ThirtyDayForecastResponse>? thirtyDayForecastAsync =
        forecastQuery != null && _horizon == _ForecastHorizon.thirtyDays
            ? ref.watch(thirtyDayForecastProvider(forecastQuery))
            : null;

    final summary = summaryAsync.valueOrNull;
    final isRefreshPending = readingsBundle?.isRefreshPending ?? false;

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

            // Forecast Horizon bar (7 Days Persistence, 30 Days XGBoost)
            _buildHorizonBar(context),
            const SizedBox(height: AppTheme.spacingM),

            // Primary Forecast Panel + Groundwater Trend Pair
            BreakpointBuilder(
              builder: (context, sizeClass) {
                final forecastCard = _buildForecastCard(
                  context,
                  horizon: _horizon,
                  selectedStation: selectedStation,
                  sevenDayAsync: sevenDayForecastAsync,
                  thirtyDayAsync: thirtyDayForecastAsync,
                );
                final trendCard = _buildTrendCard(
                  context,
                  selectedReading: effectiveReading,
                  matchingReadings: matchingReadings,
                  summary: summary,
                  isLoading: readingsStateAsync.isLoading,
                  hasError: readingsStateAsync.hasError,
                  isRefreshPending: isRefreshPending,
                  effectiveState: effectiveState,
                );

                if (!sizeClass.isExpandedOrLarger) {
                  return Column(
                    children: [
                      forecastCard,
                      const SizedBox(height: AppTheme.spacingM),
                      trendCard,
                    ],
                  );
                }

                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 3, child: forecastCard),
                    const SizedBox(width: AppTheme.spacingM),
                    Expanded(flex: 2, child: trendCard),
                  ],
                );
              },
            ),
            const SizedBox(height: AppTheme.spacingM),

            // Forecast Evaluation + Recharge Estimation + Coverage
            BreakpointBuilder(
              builder: (context, sizeClass) {
                final evalCard = _buildForecastEvalCard(context);
                final rechargeCard = _buildRechargeCard(context);
                final coverageCard = _buildCoverageCard(
                  context,
                  effectiveState: effectiveState,
                  effectiveDistrict: effectiveDistrict,
                  summary: summary,
                  matchingReadings: matchingReadings,
                  matchingMeta: districtStations,
                  selectedReading: effectiveReading,
                  isLoading:
                      readingsStateAsync.isLoading || summaryAsync.isLoading,
                  hasError: readingsStateAsync.hasError && summaryAsync.hasError,
                  isRefreshPending: isRefreshPending,
                );

                if (sizeClass.isCompact) {
                  return Column(
                    children: [
                      evalCard,
                      const SizedBox(height: AppTheme.spacingS),
                      rechargeCard,
                      const SizedBox(height: AppTheme.spacingS),
                      coverageCard,
                    ],
                  );
                }

                return Column(
                  children: [
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: evalCard),
                          const SizedBox(width: AppTheme.spacingM),
                          Expanded(child: rechargeCard),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppTheme.spacingM),
                    coverageCard,
                  ],
                );
              },
            ),
            const SizedBox(height: AppTheme.spacingL),

            // Export Report (PDF / CSV)
            BreakpointBuilder(
              builder: (context, sizeClass) {
                final button = FilledButton.icon(
                  onPressed: () => _showExportSheet(
                    context,
                    state: effectiveState,
                    district: effectiveDistrict,
                    blocks: filteredBlocks,
                    readings: matchingReadings,
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: StakeholderRole.researchers.accentColor,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 14,
                    ),
                  ),
                  icon: const Icon(Icons.download_outlined),
                  label: const Text('Export Report (PDF / CSV)'),
                );

                if (sizeClass.isCompact) {
                  return SizedBox(width: double.infinity, child: button);
                }
                return Align(alignment: Alignment.centerRight, child: button);
              },
            ),
            const SizedBox(height: AppTheme.spacingM),
          ],
        ),
      ),
    );
  }

  Widget _buildForecastCard(
    BuildContext context, {
    required _ForecastHorizon horizon,
    required NwdpStation? selectedStation,
    required AsyncValue<SevenDayForecastResponse>? sevenDayAsync,
    required AsyncValue<ThirtyDayForecastResponse>? thirtyDayAsync,
  }) {
    final theme = Theme.of(context);
    final accent = StakeholderRole.researchers.accentColor;

    final String? sourceLabel = horizon == _ForecastHorizon.sevenDays
        ? sevenDayAsync?.valueOrNull?.source
        : thirtyDayAsync?.valueOrNull?.source;

    Widget buildLoading() => const Padding(
          padding: EdgeInsets.symmetric(vertical: 32),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(),
                SizedBox(height: 12),
                Text('Loading forecast…'),
              ],
            ),
          ),
        );

    Widget buildError(Object error) {
      final String detailText =
          error is NwdpApiException ? error.message : error.toString();
      final String titleText = error is NwdpApiException &&
              error.statusCode == 422
          ? 'Insufficient station data (422)'
          : (error is NwdpApiException && error.statusCode == 404
              ? 'Station not found (404)'
              : 'Forecast unavailable');
      return DataUnavailableNotice(
        icon: Icons.error_outline,
        title: titleText,
        message: detailText,
      );
    }

    const emptyNotice = DataUnavailableNotice(
      icon: Icons.info_outline,
      title: 'No observations available',
      message:
          'The backend returned no historical daily observations for this station.',
    );

    final Widget body;
    if (selectedStation == null) {
      body = const DataUnavailableNotice(
        icon: Icons.sensors_outlined,
        title: 'Select a station to view forecast.',
        message:
            'Choose a State, District, and Station (Optional) above to load observed daily history and the selected forecast.',
      );
    } else if (horizon == _ForecastHorizon.sevenDays) {
      body = (sevenDayAsync == null)
          ? buildLoading()
          : sevenDayAsync.when(
              loading: buildLoading,
              error: (error, _) => buildError(error),
              data: (resp) {
                if (resp.actualData.isEmpty) return emptyNotice;
                return _ForecastChartBody.fromSevenDay(
                  response: resp,
                  accentColor: accent,
                );
              },
            );
    } else {
      body = (thirtyDayAsync == null)
          ? buildLoading()
          : thirtyDayAsync.when(
              loading: buildLoading,
              error: (error, _) => buildError(error),
              data: (resp) {
                if (resp.actualData.isEmpty) return emptyNotice;
                return _ForecastChartBody.fromThirtyDay(
                  response: resp,
                  accentColor: accent,
                );
              },
            );
    }

    return CustomCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.timeline, color: accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Forecast Analysis',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              if (sourceLabel != null)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    'Source: $sourceLabel',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: accent,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppTheme.spacingM),
          body,
        ],
      ),
    );
  }

  Widget _buildTrendCard(
    BuildContext context, {
    required NwdpReading? selectedReading,
    required List<NwdpReading> matchingReadings,
    required NwdpSummary? summary,
    required bool isLoading,
    required bool hasError,
    required bool isRefreshPending,
    required String effectiveState,
  }) {
    final theme = Theme.of(context);
    final accent = StakeholderRole.researchers.accentColor;

    final NwdpReading? previewReading = selectedReading ??
        (matchingReadings.isNotEmpty ? matchingReadings.first : null);
    final latest = previewReading?.latest;
    final previous = previewReading?.previous;
    final delta = previewReading?.changeVsPrevious;

    return CustomCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.show_chart, color: accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Groundwater Trend',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTheme.spacingS),
          const DataUnavailableNotice(
            title: 'Multi-day / 30-day trend endpoints unavailable',
            message:
                'Separate weekly/monthly trend plot endpoints are not present. Observed daily series & 7-day forecast appear in Forecast Analysis; latest vs. previous NWDP reading pair is shown below.',
          ),
          if (isLoading && previewReading == null)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: LinearProgressIndicator(),
            )
          else if (!hasError && isRefreshPending && previewReading == null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                'Loading / refresh pending for $effectiveState.',
                style: theme.textTheme.bodySmall,
              ),
            )
          else if (previewReading != null) ...[
            const Divider(height: 24),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Observation Pair: ${previewReading.station.isEmpty ? previewReading.id : previewReading.station}',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilterChip(
                  key: const Key('observation_pair_bar_graph_toggle'),
                  avatar: Icon(
                    Icons.bar_chart,
                    size: 16,
                    color: _showObservationBarChart ? Colors.white : accent,
                  ),
                  label: const Text('Bar Graph'),
                  selected: _showObservationBarChart,
                  selectedColor: accent,
                  showCheckmark: false,
                  labelStyle: theme.textTheme.labelMedium?.copyWith(
                    color: _showObservationBarChart ? Colors.white : accent,
                    fontWeight: FontWeight.w600,
                  ),
                  onSelected: (selected) {
                    setState(() {
                      _showObservationBarChart = selected;
                    });
                  },
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (_showObservationBarChart) ...[
              _ObservationPairBarChart(
                reading: previewReading,
                accentColor: accent,
              ),
              const SizedBox(height: 8),
              _CoverageRow(
                label: 'Change vs previous reading',
                value: delta != null
                    ? '${delta > 0 ? '+' : ''}${delta.toStringAsFixed(3)} m'
                    : '—',
              ),
            ] else ...[
              _CoverageRow(
                label:
                    'Latest observation (${latest?.rawTimestamp.isNotEmpty == true ? latest!.rawTimestamp : '—'})',
                value: latest?.gwl != null
                    ? '${latest!.gwl!.toStringAsFixed(3)} m'
                    : '—',
              ),
              _CoverageRow(
                label:
                    'Previous observation (${previous?.rawTimestamp.isNotEmpty == true ? previous!.rawTimestamp : '—'})',
                value: previous?.gwl != null
                    ? '${previous!.gwl!.toStringAsFixed(3)} m'
                    : '—',
              ),
              _CoverageRow(
                label: 'Change vs previous reading',
                value: delta != null
                    ? '${delta > 0 ? '+' : ''}${delta.toStringAsFixed(3)} m'
                    : '—',
              ),
            ],
          ] else if (summary?.average != null) ...[
            const Divider(height: 24),
            _CoverageRow(
              label: 'State current average GWL',
              value: '${summary!.average!.toStringAsFixed(2)} m',
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildForecastEvalCard(BuildContext context) {
    final theme = Theme.of(context);
    final accent = StakeholderRole.researchers.accentColor;
    return CustomCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.assessment_outlined, color: accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Forecast Evaluation',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Combined forecasting performance',
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 12),
          const Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _MetricColumn(
                label: 'Average R²',
                value: '0.858',
                valueColor: AppTheme.normalColor,
              ),
              _MetricColumn(
                label: 'Average MAE',
                value: '0.1345 m',
                valueColor: AppTheme.normalColor,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRechargeCard(BuildContext context) {
    final theme = Theme.of(context);
    final accent = StakeholderRole.researchers.accentColor;
    return CustomCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.bolt_outlined, color: accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Recharge Estimation',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '—',
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Recharge data unavailable in the current backend.',
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  Widget _buildHorizonBar(BuildContext context) {
    final theme = Theme.of(context);
    final accent = StakeholderRole.researchers.accentColor;

    return CustomCard(
      padding: const EdgeInsets.symmetric(
        horizontal: AppTheme.spacingM,
        vertical: 12,
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 8,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.date_range_outlined, color: accent, size: 20),
              const SizedBox(width: 8),
              Text(
                'Forecast Horizon',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ChoiceChip(
                label: const Text('7 Days'),
                selected: _horizon == _ForecastHorizon.sevenDays,
                selectedColor: accent.withValues(alpha: 0.18),
                labelStyle: theme.textTheme.labelMedium?.copyWith(
                  color: _horizon == _ForecastHorizon.sevenDays ? accent : null,
                  fontWeight: _horizon == _ForecastHorizon.sevenDays
                      ? FontWeight.bold
                      : FontWeight.normal,
                ),
                onSelected: (_) {
                  if (_horizon != _ForecastHorizon.sevenDays) {
                    setState(() => _horizon = _ForecastHorizon.sevenDays);
                  }
                },
              ),
              ChoiceChip(
                label: const Text('30 Days'),
                selected: _horizon == _ForecastHorizon.thirtyDays,
                selectedColor: accent.withValues(alpha: 0.18),
                labelStyle: theme.textTheme.labelMedium?.copyWith(
                  color: _horizon == _ForecastHorizon.thirtyDays ? accent : null,
                  fontWeight: _horizon == _ForecastHorizon.thirtyDays
                      ? FontWeight.bold
                      : FontWeight.normal,
                ),
                onSelected: (_) {
                  if (_horizon != _ForecastHorizon.thirtyDays) {
                    setState(() => _horizon = _ForecastHorizon.thirtyDays);
                  }
                },
              ),
              Text(
                _horizon == _ForecastHorizon.sevenDays
                    ? 'Persistence baseline'
                    : 'XGBoost 30-day model',
                style: theme.textTheme.labelSmall,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCoverageCard(
    BuildContext context, {
    required String effectiveState,
    required String? effectiveDistrict,
    required NwdpSummary? summary,
    required List<NwdpReading> matchingReadings,
    required List<NwdpStation> matchingMeta,
    required NwdpReading? selectedReading,
    required bool isLoading,
    required bool hasError,
    required bool isRefreshPending,
  }) {
    final theme = Theme.of(context);
    final accent = StakeholderRole.researchers.accentColor;

    final int? totalCount = effectiveDistrict == null && summary != null
        ? summary.totalStations
        : (matchingMeta.isNotEmpty ? matchingMeta.length : null);
    final int? reportingCount = effectiveDistrict == null && summary != null
        ? summary.stationsWithReadings
        : (!isLoading && !hasError
            ? matchingReadings.where((r) => r.latest?.gwl != null).length
            : null);
    final int? missingCount = (totalCount != null && reportingCount != null)
        ? (totalCount - reportingCount).clamp(0, totalCount)
        : (effectiveDistrict == null ? summary?.stationsWithoutReadings : null);

    final double? completeness =
        (totalCount != null && totalCount > 0 && reportingCount != null)
            ? (reportingCount / totalCount).clamp(0.0, 1.0)
            : null;

    final String totalText = isLoading && totalCount == null
        ? '...'
        : (totalCount != null ? totalCount.toString() : '—');
    final String reportingText = isRefreshPending
        ? 'Pending'
        : (reportingCount != null ? reportingCount.toString() : '—');
    final String missingText = isRefreshPending
        ? 'Pending'
        : (missingCount != null ? missingCount.toString() : '—');

    return CustomCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.storage_outlined, color: accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Station Data Coverage & Quality',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => context.push('/stations'),
                child: const Text('Station List'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _CoverageRow(
              label: 'Total stations ($effectiveState)', value: totalText),
          _CoverageRow(label: 'Stations with readings', value: reportingText),
          _CoverageRow(label: 'Without readings', value: missingText),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Station coverage', style: theme.textTheme.bodySmall),
              Text(
                completeness != null
                    ? '${(completeness * 100).toStringAsFixed(0)}%'
                    : '—',
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: completeness ?? 0.0,
              minHeight: 8,
              backgroundColor: theme.brightness == Brightness.dark
                  ? Colors.white.withValues(alpha: 0.08)
                  : const Color(0xFFE2E8F0),
              valueColor: AlwaysStoppedAnimation<Color>(accent),
            ),
          ),
          if (selectedReading != null) ...[
            const SizedBox(height: 10),
            TextButton.icon(
              onPressed: () => context.push('/stations/${selectedReading.id}'),
              icon: const Icon(Icons.open_in_new, size: 16),
              label: Text(
                'Inspect ${selectedReading.station.isEmpty ? selectedReading.id : selectedReading.station}',
              ),
            ),
          ],
        ],
      ),
    );
  }

  void _showExportSheet(
    BuildContext context, {
    required String state,
    required String? district,
    required List<KeralaBlock> blocks,
    required List<NwdpReading> readings,
  }) {
    final buffer = StringBuffer();
    buffer.writeln(
        'type,code_or_id,name,district,state,latest_gwl_m,latest_timestamp,previous_gwl_m,previous_timestamp');
    for (final b in blocks) {
      buffer.writeln(
        'block,${b.code},"${b.displayName}","${b.displayDistrict}",Kerala,,,,',
      );
    }
    for (final r in readings) {
      buffer.writeln(
        'station,${r.id},"${r.station}","${r.district}","${r.state}",${r.latest?.gwl ?? ''},${r.latest?.rawTimestamp ?? ''},${r.previous?.gwl ?? ''},${r.previous?.rawTimestamp ?? ''}',
      );
    }
    final csv = buffer.toString();

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppTheme.spacingM),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Export Groundwater Report',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Text(
                'Export ${blocks.length} block row(s) and ${readings.length} NWDP station row(s) for ${district ?? state} as CSV or PDF.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: csv));
                        if (sheetContext.mounted) {
                          Navigator.pop(sheetContext);
                        }
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('CSV report copied to clipboard'),
                            ),
                          );
                        }
                      },
                      icon: const Icon(Icons.copy),
                      label: const Text('Copy CSV'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('export_as_pdf_button'),
                      onPressed: () async {
                        final horizonLabel =
                            _horizon == _ForecastHorizon.sevenDays
                                ? '7 Days (Persistence)'
                                : '30 Days (XGBoost)';
                        try {
                          final statusMsg = await exportGroundwaterReportPdf(
                            state: state,
                            district: district,
                            horizonLabel: horizonLabel,
                            blocks: blocks,
                            readings: readings,
                          );
                          if (sheetContext.mounted) {
                            Navigator.pop(sheetContext);
                          }
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(statusMsg)),
                            );
                          }
                        } catch (e) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('PDF export failed: $e'),
                              ),
                            );
                          }
                        }
                      },
                      icon: const Icon(Icons.picture_as_pdf_outlined),
                      label: const Text('Export as PDF'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ForecastChartBody extends StatelessWidget {
  const _ForecastChartBody({
    super.key,
    required this.horizonDays,
    required this.bannerTitle,
    required this.stationName,
    required this.district,
    required this.actualData,
    required this.latestLevelM,
    required this.latestObservationLabel,
    required this.predictedLevelM,
    required this.forecastTimestamp,
    required this.rawForecastTimestamp,
    required this.methodLabel,
    required this.accentColor,
    this.historicalDailyObservationsCount,
  });

  factory _ForecastChartBody.fromSevenDay({
    required SevenDayForecastResponse response,
    required Color accentColor,
  }) {
    final latestObs = response.latestObservation;
    final latestObsLabel = latestObs.timestamp != null
        ? DateFormat('dd MMM yyyy, HH:mm').format(latestObs.timestamp!)
        : latestObs.rawTimestamp;
    final method = response.forecast.method.toLowerCase() == 'persistence'
        ? 'Persistence'
        : StakeholderAnalyticsHelper.toTitleCase(response.forecast.method);
    return _ForecastChartBody(
      key: ValueKey('forecast_chart_7d_${response.stationId}'),
      horizonDays: 7,
      bannerTitle: '7-Day Forecast',
      stationName: response.stationName,
      district: response.district,
      actualData: response.actualData,
      latestLevelM: latestObs.groundwaterLevelM,
      latestObservationLabel: latestObsLabel,
      predictedLevelM: response.forecast.predictedGroundwaterLevelM,
      forecastTimestamp: response.forecast.forecastTimestamp,
      rawForecastTimestamp: response.forecast.rawForecastTimestamp,
      methodLabel: method,
      accentColor: accentColor,
    );
  }

  factory _ForecastChartBody.fromThirtyDay({
    required ThirtyDayForecastResponse response,
    required Color accentColor,
  }) {
    final latestObs = response.latestObservation;
    final latestObsLabel = latestObs.timestamp != null
        ? DateFormat('dd MMM yyyy').format(latestObs.timestamp!)
        : latestObs.rawTimestamp;
    final method = response.forecast.method.toLowerCase() == 'xgboost'
        ? 'XGBoost'
        : StakeholderAnalyticsHelper.toTitleCase(response.forecast.method);
    return _ForecastChartBody(
      key: ValueKey('forecast_chart_30d_${response.stationId}'),
      horizonDays: 30,
      bannerTitle: '30-Day Forecast',
      stationName: response.stationName,
      district: response.district,
      actualData: response.actualData,
      latestLevelM: latestObs.groundwaterLevelM,
      latestObservationLabel: latestObsLabel,
      predictedLevelM: response.forecast.predictedGroundwaterLevelM,
      forecastTimestamp: response.forecast.forecastTimestamp,
      rawForecastTimestamp: response.forecast.rawForecastTimestamp,
      methodLabel: method,
      accentColor: accentColor,
      historicalDailyObservationsCount:
          response.featureMetadata.dailyObservations,
    );
  }

  final int horizonDays;
  final String bannerTitle;
  final String stationName;
  final String district;
  final List<ForecastActualPoint> actualData;
  final double latestLevelM;
  final String latestObservationLabel;
  final double predictedLevelM;
  final DateTime? forecastTimestamp;
  final String rawForecastTimestamp;
  final String methodLabel;
  final Color accentColor;
  final int? historicalDailyObservationsCount;

  String _formatDateLabel(DateTime? dt, String fallback) {
    if (dt == null) return fallback;
    return DateFormat('dd MMM yyyy').format(dt);
  }

  String _formatShortDate(DateTime? dt, String fallback) {
    if (dt == null) return fallback;
    return DateFormat('dd MMM').format(dt);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final actual = actualData;

    final forecastDateText = _formatDateLabel(
      forecastTimestamp,
      rawForecastTimestamp,
    );

    // Build spots for actual historical data and dashed future prediction segment.
    final actualSpots = <FlSpot>[
      for (int i = 0; i < actual.length; i++) FlSpot(i.toDouble(), actual[i].gwl),
    ];
    final int forecastX = actual.length;
    final forecastSpots = <FlSpot>[
      FlSpot(
        (actual.length - 1).toDouble(),
        latestLevelM,
      ),
      FlSpot(
        forecastX.toDouble(),
        predictedLevelM,
      ),
    ];

    final allValues = <double>[
      for (final p in actual) p.gwl,
      latestLevelM,
      predictedLevelM,
    ];
    final double rawMin = allValues.reduce(math.min);
    final double rawMax = allValues.reduce(math.max);
    final double span = (rawMax - rawMin).abs();
    final double padding = span < 0.2 ? 0.5 : span * 0.25;
    final double minY = rawMin - padding;
    final double maxY = rawMax + padding;
    final int labelStep =
        actual.length <= 6 ? 1 : (actual.length / 4).ceil().clamp(2, 10);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Forecast Summary Banner
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(AppTheme.spacingM),
          decoration: BoxDecoration(
            color: accentColor.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
            border: Border.all(color: accentColor.withValues(alpha: 0.24)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                bannerTitle,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: accentColor,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    '${predictedLevelM.toStringAsFixed(2)} m',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Predicted groundwater level on $forecastDateText',
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 18,
                runSpacing: 6,
                children: [
                  _MetaChip(label: 'Station', value: stationName),
                  _MetaChip(label: 'District', value: district),
                  _MetaChip(
                    label: 'Latest observation',
                    value:
                        '$latestObservationLabel (${latestLevelM.toStringAsFixed(2)} m)',
                  ),
                  _MetaChip(label: 'Forecast Date', value: forecastDateText),
                  _MetaChip(label: 'Method', value: methodLabel),
                  if (historicalDailyObservationsCount != null &&
                      historicalDailyObservationsCount! > 0)
                    _MetaChip(
                      label: 'Historical daily observations',
                      value: '$historicalDailyObservationsCount',
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppTheme.spacingM),

        // Legend distinguishing historical solid line vs forecast dashed line
        Wrap(
          spacing: 16,
          runSpacing: 6,
          children: [
            _LegendEntry(
              color: theme.colorScheme.primary,
              isDashed: false,
              label: 'Historical actual data (${actual.length} daily pts)',
            ),
            _LegendEntry(
              color: accentColor,
              isDashed: true,
              label: '$horizonDays-day forecast ($methodLabel)',
            ),
          ],
        ),
        const SizedBox(height: 12),

        SizedBox(
          height: 240,
          child: LineChart(
            LineChartData(
              minX: 0,
              maxX: forecastX.toDouble(),
              minY: minY,
              maxY: maxY,
              gridData: const FlGridData(show: true),
              borderData: FlBorderData(
                show: true,
                border: Border.all(
                  color: theme.dividerColor.withValues(alpha: 0.4),
                ),
              ),
              titlesData: FlTitlesData(
                topTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                rightTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                leftTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 52,
                    getTitlesWidget: (value, meta) => Text(
                      '${value.toStringAsFixed(1)}m',
                      style: theme.textTheme.labelSmall,
                    ),
                  ),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    interval: 1,
                    reservedSize: 30,
                    getTitlesWidget: (value, meta) {
                      final int idx = value.round();
                      if ((value - idx).abs() > 0.01) {
                        return const SizedBox.shrink();
                      }
                      if (idx == forecastX) {
                        return Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            _formatShortDate(
                              forecastTimestamp,
                              'Day +$horizonDays',
                            ),
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: accentColor,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        );
                      }
                      if (idx >= 0 && idx < actual.length) {
                        final showLabel = idx == 0 ||
                            (idx % labelStep == 0 &&
                                (forecastX - idx) >= (labelStep / 2).ceil());
                        if (!showLabel) return const SizedBox.shrink();
                        return Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            _formatShortDate(
                              actual[idx].date,
                              actual[idx].rawDate,
                            ),
                            style: theme.textTheme.labelSmall,
                          ),
                        );
                      }
                      return const SizedBox.shrink();
                    },
                  ),
                ),
              ),
              lineTouchData: LineTouchData(
                enabled: true,
                touchTooltipData: LineTouchTooltipData(
                  tooltipBgColor: Colors.black87,
                  getTooltipItems: (touchedSpots) {
                    return touchedSpots.map((spot) {
                      final int idx = spot.x.round();
                      if (spot.barIndex == 1 && idx == forecastX) {
                        final subtitle = horizonDays == 30
                            ? '30-day $methodLabel forecast'
                            : '$methodLabel forecast';
                        return LineTooltipItem(
                          '$forecastDateText\n'
                          '${predictedLevelM.toStringAsFixed(3)} m\n'
                          '$subtitle',
                          const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        );
                      }
                      if (spot.barIndex == 0 && idx >= 0 && idx < actual.length) {
                        final pt = actual[idx];
                        final dateStr = _formatDateLabel(pt.date, pt.rawDate);
                        final countLabel = pt.readingsCount == 1
                            ? '1 reading'
                            : '${pt.readingsCount} readings';
                        return LineTooltipItem(
                          '$dateStr\n'
                          '${pt.gwl.toStringAsFixed(3)} m\n'
                          '$countLabel',
                          const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                          ),
                        );
                      }
                      return null;
                    }).toList();
                  },
                ),
              ),
              lineBarsData: [
                LineChartBarData(
                  spots: actualSpots,
                  isCurved: false,
                  color: theme.colorScheme.primary,
                  barWidth: 3,
                  dotData: FlDotData(show: actual.length <= 35),
                  belowBarData: BarAreaData(
                    show: true,
                    color: theme.colorScheme.primary.withValues(alpha: 0.08),
                  ),
                ),
                LineChartBarData(
                  spots: forecastSpots,
                  isCurved: false,
                  color: accentColor,
                  barWidth: 3,
                  dashArray: const [6, 4],
                  dotData: const FlDotData(show: true),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return RichText(
      text: TextSpan(
        style: theme.textTheme.bodySmall,
        children: [
          TextSpan(
            text: '$label: ',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          TextSpan(text: value),
        ],
      ),
    );
  }
}

class _LegendEntry extends StatelessWidget {
  const _LegendEntry({
    required this.color,
    required this.isDashed,
    required this.label,
  });

  final Color color;
  final bool isDashed;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (isDashed)
          Row(
            children: [
              Container(width: 7, height: 2.5, color: color),
              const SizedBox(width: 3),
              Container(width: 7, height: 2.5, color: color),
            ],
          )
        else
          Row(
            children: [
              Container(width: 14, height: 2.5, color: color),
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
            ],
          ),
        const SizedBox(width: 6),
        Text(label, style: Theme.of(context).textTheme.labelSmall),
      ],
    );
  }
}

class _MetricColumn extends StatelessWidget {
  const _MetricColumn({
    required this.label,
    required this.value,
    this.valueColor,
  });

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          value,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
                color: valueColor,
              ),
        ),
        const SizedBox(height: 4),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

class _ObservationPairBarChart extends StatelessWidget {
  const _ObservationPairBarChart({
    required this.reading,
    required this.accentColor,
  });

  final NwdpReading reading;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final entries = <({
      String title,
      String shortTime,
      String fullTime,
      double value,
      Color color,
    })>[
      if (reading.previous?.gwl != null)
        (
          title: 'Previous',
          shortTime: _shortLabel(reading.previous!),
          fullTime: reading.previous!.rawTimestamp,
          value: reading.previous!.gwl!,
          color: theme.colorScheme.secondary,
        ),
      if (reading.latest?.gwl != null)
        (
          title: 'Latest',
          shortTime: _shortLabel(reading.latest!),
          fullTime: reading.latest!.rawTimestamp,
          value: reading.latest!.gwl!,
          color: accentColor,
        ),
    ];

    if (entries.isEmpty) {
      return const DataUnavailableNotice(
        title: 'No numeric readings',
        message: 'Previous and latest groundwater readings are unavailable.',
      );
    }

    final values = [0.0, for (final e in entries) e.value];
    final double rawMin = values.reduce(math.min);
    final double rawMax = values.reduce(math.max);
    final double span = (rawMax - rawMin).abs();
    final double pad = span < 0.2 ? 0.5 : span * 0.2;
    final double minY = rawMin < 0 ? rawMin - pad : 0.0;
    final double maxY = rawMax > 0 ? rawMax + pad : (span < 0.2 ? 0.2 : 0.0);

    return SizedBox(
      key: const Key('observation_pair_bar_chart'),
      height: 185,
      child: BarChart(
        BarChartData(
          minY: minY,
          maxY: maxY,
          alignment: BarChartAlignment.spaceAround,
          gridData: const FlGridData(show: true, drawVerticalLine: false),
          borderData: FlBorderData(
            show: true,
            border: Border.all(
              color: theme.dividerColor.withValues(alpha: 0.4),
            ),
          ),
          extraLinesData: ExtraLinesData(
            horizontalLines: [
              HorizontalLine(
                y: 0,
                color: theme.dividerColor,
                strokeWidth: 1,
              ),
            ],
          ),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            rightTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 48,
                getTitlesWidget: (value, meta) => Text(
                  '${value.toStringAsFixed(1)}m',
                  style: theme.textTheme.labelSmall,
                ),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 52,
                getTitlesWidget: (value, meta) {
                  final idx = value.round();
                  if (idx < 0 || idx >= entries.length) {
                    return const SizedBox.shrink();
                  }
                  final entry = entries[idx];
                  return Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          entry.title,
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        if (entry.shortTime.isNotEmpty)
                          Text(
                            entry.shortTime,
                            style: theme.textTheme.labelSmall,
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
          barTouchData: BarTouchData(
            enabled: true,
            touchTooltipData: BarTouchTooltipData(
              tooltipBgColor: Colors.black87,
              fitInsideHorizontally: true,
              fitInsideVertically: true,
              getTooltipItem: (group, groupIndex, rod, rodIndex) {
                final entry = entries[groupIndex];
                final ts = entry.fullTime.isNotEmpty ? '\n${entry.fullTime}' : '';
                return BarTooltipItem(
                  '${entry.title}: ${entry.value.toStringAsFixed(3)} m$ts',
                  const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                );
              },
            ),
          ),
          barGroups: [
            for (int i = 0; i < entries.length; i++)
              BarChartGroupData(
                x: i,
                barRods: [
                  BarChartRodData(
                    fromY: 0,
                    toY: entries[i].value,
                    width: 34,
                    color: entries[i].color,
                    borderRadius: entries[i].value >= 0
                        ? const BorderRadius.vertical(top: Radius.circular(6))
                        : const BorderRadius.vertical(
                            bottom: Radius.circular(6),
                          ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  String _shortLabel(NwdpObservation obs) {
    if (obs.timestamp != null) {
      return DateFormat('dd MMM').format(obs.timestamp!);
    }
    final raw = obs.rawTimestamp;
    return raw.length >= 10 ? raw.substring(0, 10) : raw;
  }
}

class _CoverageRow extends StatelessWidget {
  const _CoverageRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            value,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
          ),
        ],
      ),
    );
  }
}
