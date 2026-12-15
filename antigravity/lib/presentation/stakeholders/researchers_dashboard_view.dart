import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/layout/breakpoints.dart';
import '../../core/layout/content_frame.dart';
import '../../core/theme/app_theme.dart';
import '../../data/datasources/groundwater_remote_data_source.dart';
import '../../data/datasources/kerala_blocks_data_source.dart';
import '../../domain/entities/kerala_block.dart';
import '../../domain/entities/station.dart';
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

    final matchingStations = StakeholderAnalyticsHelper.filterStations(
      state: effectiveState,
      district: effectiveDistrict,
      liveStations: liveStations,
    );

    final effectiveStation = _selectedStationId != null &&
            matchingStations.any((s) => s.id == _selectedStationId)
        ? matchingStations.firstWhere((s) => s.id == _selectedStationId)
        : null;

    final districtForApi = effectiveDistrict ??
        (districts.isNotEmpty ? districts.first : '');

    final trendsAsync = districtForApi.isNotEmpty
        ? ref.watch(
            researcherTrendsProvider(
              (state: effectiveState, district: districtForApi),
            ),
          )
        : null;

    final filteredBlocks = StakeholderAnalyticsHelper.filterBlocks(
      state: effectiveState,
      district: effectiveDistrict,
      keralaBlocks: blocks,
    );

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
                  value: effectiveStation?.id ?? '',
                  hint: 'All Stations',
                  items: [
                    const FilterDropdownItem(value: '', label: 'All Stations'),
                    ...matchingStations.map(
                      (s) => FilterDropdownItem(
                        value: s.id,
                        label: '${s.name} (${s.code})',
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

            // Forecast Horizon bar (7 Days / 30 Days) directly below filters
            _buildHorizonBar(context),
            const SizedBox(height: AppTheme.spacingM),

            // Technical Graphs: Groundwater Trend + Forecast Analysis
            BreakpointBuilder(
              builder: (context, sizeClass) {
                final trendCard = _buildTrendCard(
                  context,
                  trendsAsync: trendsAsync,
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
                final sensCard = _buildSensSlopeCard(context, trendsAsync);
                final evalCard = _buildForecastEvalCard(context);
                final coverageCard = _buildCoverageCard(
                  context,
                  liveStations: liveStations,
                  matchingStations: matchingStations,
                  selectedStation: effectiveStation,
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
                    stations: matchingStations,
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
    required AsyncValue<TrendEndpointsResult>? trendsAsync,
  }) {
    final theme = Theme.of(context);
    final accent = StakeholderRole.researchers.accentColor;

    final imageUrl = _forecastDays == 30
        ? trendsAsync?.valueOrNull?.monthlyImageUrl
        : trendsAsync?.valueOrNull?.weeklyImageUrl;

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
          const SizedBox(height: AppTheme.spacingM),
          if (trendsAsync == null)
            const DataUnavailableNotice(
              title: 'Select a district',
              message:
                  'Select a district to query `/trend/weekly` or `/trend/monthly`.',
            )
          else if (trendsAsync.isLoading)
            const SizedBox(
              height: 150,
              child: Center(child: CircularProgressIndicator()),
            )
          else if (imageUrl != null && imageUrl.isNotEmpty)
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.network(
                imageUrl,
                height: 180,
                width: double.infinity,
                fit: BoxFit.contain,
                headers: const {'ngrok-skip-browser-warning': 'true'},
                errorBuilder: (_, __, ___) => const DataUnavailableNotice(
                  title: 'Trend plot unavailable',
                  message:
                      'Could not load trend image from the backend endpoint.',
                ),
              ),
            )
          else
            const DataUnavailableNotice(
              title: 'Data unavailable',
              message:
                  'Live trend plot endpoint (`/trend/weekly`, `/trend/monthly`) is unreachable or returned no plot for this selection.',
            ),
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
                'No 7/30-day forecast API endpoint is configured in the backend yet. Observed vs. forecast series will render here once connected.',
          ),
        ],
      ),
    );
  }

  Widget _buildSensSlopeCard(
    BuildContext context,
    AsyncValue<TrendEndpointsResult>? trendsAsync,
  ) {
    final theme = Theme.of(context);
    final accent = StakeholderRole.researchers.accentColor;
    final sensUrl = trendsAsync?.valueOrNull?.sensSlopeImageUrl;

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
            '— m/day',
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            sensUrl != null
                ? 'Slope plot returned by `/trend/sens-slope`'
                : 'Numeric slope unavailable (—)',
            style: theme.textTheme.bodySmall,
          ),
          if (sensUrl != null && sensUrl.isNotEmpty) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.network(
                sensUrl,
                height: 110,
                width: double.infinity,
                fit: BoxFit.contain,
                headers: const {'ngrok-skip-browser-warning': 'true'},
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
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
            'Evaluation metrics unavailable until forecast endpoint is wired.',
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
    required LiveStationsResult liveStations,
    required List<Station> matchingStations,
    required Station? selectedStation,
  }) {
    final theme = Theme.of(context);
    final accent = StakeholderRole.researchers.accentColor;

    final String totalText =
        liveStations.isAvailable ? matchingStations.length.toString() : '—';
    final now = DateTime.now();
    final recentCount = liveStations.isAvailable
        ? matchingStations
            .where((s) => now.difference(s.lastUpdatedAt).inDays <= 7)
            .length
        : 0;
    final String recentText =
        liveStations.isAvailable ? recentCount.toString() : '—';
    final String staleText = liveStations.isAvailable
        ? (matchingStations.length - recentCount).toString()
        : '—';
    final double? completeness =
        liveStations.isAvailable && matchingStations.isNotEmpty
            ? recentCount / matchingStations.length
            : null;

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
          _CoverageRow(label: 'Total stations', value: totalText),
          _CoverageRow(label: 'With recent data (≤7d)', value: recentText),
          _CoverageRow(label: 'Missing / stale data', value: staleText),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Data completeness', style: theme.textTheme.bodySmall),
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
          if (selectedStation != null) ...[
            const SizedBox(height: 10),
            TextButton.icon(
              onPressed: () => context.push('/stations/${selectedStation.id}'),
              icon: const Icon(Icons.open_in_new, size: 16),
              label: Text('Inspect ${selectedStation.name}'),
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
    required List<Station> stations,
  }) {
    final buffer = StringBuffer();
    buffer.writeln('type,code,name,district,state,category_or_status,sy_or_level_m,area_km2');
    for (final b in blocks) {
      buffer.writeln(
        'block,${b.code},"${b.displayName}","${b.displayDistrict}",Kerala,${b.normalizedCategory},${b.sy},${b.areaKm2.toStringAsFixed(2)}',
      );
    }
    for (final s in stations) {
      buffer.writeln(
        'station,${s.code},"${s.name}","${s.district}","${s.state}",${s.status},${s.latestWaterLevel},',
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
                'CSV contains ${blocks.length} block row(s) and ${stations.length} live station row(s) for ${district ?? state}. PDF export requires a dedicated report generator (not configured).',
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
          Text(label, style: Theme.of(context).textTheme.bodyMedium),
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
