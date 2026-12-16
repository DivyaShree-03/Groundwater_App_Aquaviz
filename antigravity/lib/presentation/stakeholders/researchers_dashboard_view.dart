import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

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

class ResearchersDashboardView extends ConsumerStatefulWidget {
  const ResearchersDashboardView({super.key});

  @override
  ConsumerState<ResearchersDashboardView> createState() =>
      _ResearchersDashboardViewState();
}

class _ResearchersDashboardViewState
    extends ConsumerState<ResearchersDashboardView> {
  String _selectedState = 'Kerala';
  String? _selectedDistrict;
  String? _selectedStationId;
  int _forecastDays = 7;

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

    final readingsBundle = readingsStateAsync.valueOrNull;
    final allReadings = readingsBundle?.readings ?? const <NwdpReading>[];
    final matchingReadings = StakeholderAnalyticsHelper.filterReadingsByDistrict(
      allReadings,
      effectiveDistrict,
    );
    final matchingMeta = StakeholderAnalyticsHelper.filterNwdpStationsByDistrict(
      stationsMeta,
      effectiveDistrict,
    );

    final NwdpReading? effectiveReading = _selectedStationId != null &&
            matchingReadings.any((r) => r.id == _selectedStationId)
        ? matchingReadings.firstWhere((r) => r.id == _selectedStationId)
        : null;

    final filteredBlocks = StakeholderAnalyticsHelper.filterBlocks(
      state: effectiveState,
      district: effectiveDistrict,
      keralaBlocks: blocks,
    );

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
                      _selectedStationId = null;
                    });
                  },
                ),
                FilterFieldSpec(
                  label: 'District',
                  value: effectiveDistrict ?? '',
                  hint: 'Select District',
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
                      _selectedStationId = null;
                    });
                  },
                ),
                FilterFieldSpec(
                  label: 'Station (Optional)',
                  value: effectiveReading?.id ?? '',
                  hint: 'All Stations',
                  items: [
                    const FilterDropdownItem(value: '', label: 'All Stations'),
                    ...matchingReadings.map(
                      (r) => FilterDropdownItem(
                        value: r.id,
                        label: '${r.station.isEmpty ? r.id : r.station} (${r.id})',
                      ),
                    ),
                  ],
                  onChanged: (val) {
                    setState(() {
                      _selectedStationId =
                          (val == null || val.isEmpty) ? null : val;
                    });
                  },
                ),
              ],
            ),
            const SizedBox(height: AppTheme.spacingM),

            // Forecast Horizon bar (7 Days / 30 Days)
            _buildHorizonBar(context),
            const SizedBox(height: AppTheme.spacingM),

            // Two-observation summary + Trend / Forecast unavailability
            BreakpointBuilder(
              builder: (context, sizeClass) {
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
                final forecastCard = _buildForecastCard(context);

                if (sizeClass.isCompact) {
                  return Column(
                    children: [
                      trendCard,
                      const SizedBox(height: AppTheme.spacingM),
                      forecastCard,
                    ],
                  );
                }

                return IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: trendCard),
                      const SizedBox(width: AppTheme.spacingM),
                      Expanded(child: forecastCard),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: AppTheme.spacingM),

            // Sen's Slope + Forecast Evaluation + Station Data Coverage & Quality
            BreakpointBuilder(
              builder: (context, sizeClass) {
                final sensCard = _buildSensSlopeCard(context);
                final evalCard = _buildForecastEvalCard(context);
                final coverageCard = _buildCoverageCard(
                  context,
                  effectiveState: effectiveState,
                  effectiveDistrict: effectiveDistrict,
                  summary: summary,
                  matchingReadings: matchingReadings,
                  matchingMeta: matchingMeta,
                  selectedReading: effectiveReading,
                  isLoading:
                      readingsStateAsync.isLoading || summaryAsync.isLoading,
                  hasError: readingsStateAsync.hasError && summaryAsync.hasError,
                  isRefreshPending: isRefreshPending,
                );

                if (sizeClass.isCompact) {
                  return Column(
                    children: [
                      sensCard,
                      const SizedBox(height: AppTheme.spacingS),
                      evalCard,
                      const SizedBox(height: AppTheme.spacingS),
                      coverageCard,
                    ],
                  );
                }

                if (!sizeClass.isExpandedOrLarger) {
                  return Column(
                    children: [
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(child: sensCard),
                            const SizedBox(width: AppTheme.spacingM),
                            Expanded(child: evalCard),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppTheme.spacingM),
                      coverageCard,
                    ],
                  );
                }

                return IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(flex: 2, child: sensCard),
                      const SizedBox(width: AppTheme.spacingM),
                      Expanded(flex: 2, child: evalCard),
                      const SizedBox(width: AppTheme.spacingM),
                      Expanded(flex: 3, child: coverageCard),
                    ],
                  ),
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
          DataUnavailableNotice(
            title: '$_forecastDays-day historical trend unavailable',
            message:
                'Multi-day trend series endpoints are not present in the current backend. Only the latest and previous reading pair from `/api/v1/nwdp/readings` is available.',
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
            Text(
              'Observation Pair: ${previewReading.station.isEmpty ? previewReading.id : previewReading.station}',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            _CoverageRow(
              label: 'Latest observation (${latest?.rawTimestamp.isNotEmpty == true ? latest!.rawTimestamp : '—'})',
              value: latest?.gwl != null ? '${latest!.gwl!.toStringAsFixed(3)} m' : '—',
            ),
            _CoverageRow(
              label: 'Previous observation (${previous?.rawTimestamp.isNotEmpty == true ? previous!.rawTimestamp : '—'})',
              value: previous?.gwl != null ? '${previous!.gwl!.toStringAsFixed(3)} m' : '—',
            ),
            _CoverageRow(
              label: 'Change vs previous reading',
              value: delta != null
                  ? '${delta > 0 ? '+' : ''}${delta.toStringAsFixed(3)} m'
                  : '—',
            ),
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

  Widget _buildForecastCard(BuildContext context) {
    final theme = Theme.of(context);
    final accent = StakeholderRole.researchers.accentColor;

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
            ],
          ),
          const SizedBox(height: AppTheme.spacingM),
          const DataUnavailableNotice(
            icon: Icons.science_outlined,
            title: 'Forecast endpoint not available',
            message:
                'No 7/30-day forecast API endpoint is configured in the current backend.',
          ),
        ],
      ),
    );
  }

  Widget _buildSensSlopeCard(BuildContext context) {
    final theme = Theme.of(context);
    final accent = StakeholderRole.researchers.accentColor;

    return CustomCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.stacked_line_chart, color: accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Sen\'s Slope (Trend)',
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
            'Sen\'s slope computation is unavailable in the current backend.',
            style: theme.textTheme.bodySmall,
          ),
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
          const SizedBox(height: 12),
          const Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _MetricColumn(label: 'RMSE', value: '—'),
              _MetricColumn(label: 'MAE', value: '—'),
              _MetricColumn(label: 'R²', value: '—'),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Evaluation metrics unavailable until a forecast endpoint exists.',
            style: theme.textTheme.labelSmall,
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
            children: [7, 30].map((days) {
              final selected = _forecastDays == days;
              return ChoiceChip(
                label: Text('$days Days'),
                selected: selected,
                selectedColor: accent.withValues(alpha: 0.18),
                labelStyle: theme.textTheme.labelMedium?.copyWith(
                  color: selected ? accent : null,
                  fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                ),
                onSelected: (_) => setState(() => _forecastDays = days),
              );
            }).toList(),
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
          _CoverageRow(label: 'Total stations ($effectiveState)', value: totalText),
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
                'CSV contains ${blocks.length} block row(s) and ${readings.length} NWDP station row(s) for ${district ?? state}. PDF export requires a dedicated report generator (not configured).',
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
                      onPressed: null,
                      icon: const Icon(Icons.picture_as_pdf_outlined),
                      label: const Text('PDF unavailable'),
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

class _MetricColumn extends StatelessWidget {
  const _MetricColumn({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 4),
        Text(
          value,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
        ),
      ],
    );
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
