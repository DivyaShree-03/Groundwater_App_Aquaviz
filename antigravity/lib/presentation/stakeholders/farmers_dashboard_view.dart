import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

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

class FarmersDashboardView extends ConsumerStatefulWidget {
  const FarmersDashboardView({super.key});

  @override
  ConsumerState<FarmersDashboardView> createState() =>
      _FarmersDashboardViewState();
}

class _FarmersDashboardViewState extends ConsumerState<FarmersDashboardView> {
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
    final effectiveState =
        states.contains(_selectedState) ? _selectedState : (states.isNotEmpty ? states.first : 'Kerala');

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

    final String statusLabel;
    if (effectiveBlock != null) {
      statusLabel = effectiveBlock.normalizedCategory;
    } else if (districtBlocks.isNotEmpty) {
      final counts = StakeholderAnalyticsHelper.classifyBlocks(districtBlocks);
      if (counts.critical > 0) {
        statusLabel = 'Critical';
      } else if (counts.semiCritical > 0) {
        statusLabel = 'Semi-Critical';
      } else {
        statusLabel = 'Safe';
      }
    } else {
      statusLabel = '—';
    }

    final String levelValue;
    final String lastUpdatedLabel;
    if (liveStations.isAvailable && matchingStations.isNotEmpty) {
      final avg = matchingStations
              .map((s) => s.latestWaterLevel)
              .reduce((a, b) => a + b) /
          matchingStations.length;
      levelValue = '${avg.toStringAsFixed(2)} m';
      final latestDate = matchingStations
          .map((s) => s.lastUpdatedAt)
          .reduce((a, b) => a.isAfter(b) ? a : b);
      lastUpdatedLabel = DateFormat('dd MMM yyyy').format(latestDate);
    } else {
      levelValue = '— m';
      lastUpdatedLabel = '—';
    }

    final String stationCountValue =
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
                        label: '${b.displayName} (${b.normalizedCategory})',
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

            // Status gauge + Latest Level + Storage Change + Stations
            BreakpointBuilder(
              builder: (context, sizeClass) {
                final gaugeCard = _buildGaugeLevelCard(
                  context,
                  statusLabel: statusLabel,
                  levelValue: levelValue,
                  lastUpdatedLabel: lastUpdatedLabel,
                  blockContext: effectiveBlock != null
                      ? '${effectiveBlock.displayName} Block (${effectiveBlock.displayDistrict})'
                      : (effectiveDistrict ?? effectiveState),
                );
                final storageCard = StakeholderKpiCard(
                  label: 'Storage Change',
                  value: '— m³',
                  subtitle:
                      'Calculated volume change unavailable (no live Δh series)',
                  icon: Icons.layers_outlined,
                  accentColor: StakeholderRole.farmers.accentColor,
                  tintBackground: true,
                );
                final stationsCard = StakeholderKpiCard(
                  label: 'Monitoring Stations',
                  value: stationCountValue,
                  subtitle: liveStations.isAvailable
                      ? 'Active stations in selection'
                      : 'Live telemetry service offline',
                  icon: Icons.sensors,
                  accentColor: StakeholderRole.farmers.accentColor,
                  tintBackground: true,
                );

                if (sizeClass.isCompact) {
                  return Column(
                    children: [
                      gaugeCard,
                      const SizedBox(height: AppTheme.spacingS),
                      Row(
                        children: [
                          Expanded(child: storageCard),
                          const SizedBox(width: AppTheme.spacingS),
                          Expanded(child: stationsCard),
                        ],
                      ),
                    ],
                  );
                }

                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 3, child: gaugeCard),
                    const SizedBox(width: AppTheme.spacingM),
                    Expanded(
                      flex: 2,
                      child: Column(
                        children: [
                          storageCard,
                          const SizedBox(height: AppTheme.spacingM),
                          stationsCard,
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: AppTheme.spacingL),

            // Farmer Advisory Section
            Row(
              children: [
                Icon(
                  Icons.eco_outlined,
                  color: StakeholderRole.farmers.accentColor,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Farmer Advisory',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppTheme.spacingS),
            _buildAdvisoryCards(
              context,
              selectedBlock: effectiveBlock,
            ),
            const SizedBox(height: AppTheme.spacingL),

            // Government Schemes for Farmers
            CustomCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.account_balance_outlined,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Government Schemes for Farmers',
                          style:
                              Theme.of(context).textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                  ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Key national farmer support programmes.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: AppTheme.spacingM),
                  BreakpointBuilder(
                    builder: (context, sizeClass) {
                      final schemes = [
                        _SchemeTile(
                          title: 'PMKSY',
                          subtitle: 'Per Drop More Crop (Micro-irrigation)',
                          color: StakeholderRole.farmers.accentColor,
                          icon: Icons.water_drop_outlined,
                        ),
                        _SchemeTile(
                          title: 'PM-KUSUM',
                          subtitle: 'Solar pumps & grid-connected irrigation',
                          color: Theme.of(context).colorScheme.primary,
                          icon: Icons.solar_power_outlined,
                        ),
                        _SchemeTile(
                          title: 'Soil Health Card',
                          subtitle: 'Soil testing & nutrient advisory',
                          color: StakeholderRole.researchers.accentColor,
                          icon: Icons.assignment_outlined,
                        ),
                      ];

                      if (sizeClass.isCompact) {
                        return Column(
                          children: [
                            for (int i = 0; i < schemes.length; i++) ...[
                              if (i > 0)
                                const SizedBox(height: AppTheme.spacingS),
                              schemes[i],
                            ],
                          ],
                        );
                      }

                      return Row(
                        children: [
                          for (int i = 0; i < schemes.length; i++) ...[
                            if (i > 0) const SizedBox(width: AppTheme.spacingM),
                            Expanded(child: schemes[i]),
                          ],
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppTheme.spacingM),
          ],
        ),
      ),
    );
  }

  Widget _buildGaugeLevelCard(
    BuildContext context, {
    required String statusLabel,
    required String levelValue,
    required String lastUpdatedLabel,
    required String blockContext,
  }) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppTheme.spacingM),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
        border: Border.all(color: StakeholderRole.farmers.borderTint),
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
          GroundwaterStatusGauge(statusLabel: statusLabel),
          const SizedBox(width: AppTheme.spacingM),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Latest Groundwater Level',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  levelValue,
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  'below ground level',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(
                      Icons.calendar_today_outlined,
                      size: 14,
                      color: theme.textTheme.bodySmall?.color,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Last Updated: $lastUpdatedLabel',
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Assessment: $blockContext',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: StakeholderRole.farmers.accentColor,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAdvisoryCards(
    BuildContext context, {
    required KeralaBlock? selectedBlock,
  }) {
    final String cropBody;
    if (selectedBlock != null && selectedBlock.needsAttention) {
      cropBody =
          'Block classified as ${selectedBlock.normalizedCategory}. Crop-specific advisory feed is unavailable — consult your local Krishi Vigyan Kendra before water-intensive sowing.';
    } else if (selectedBlock != null) {
      cropBody =
          'Block classified as ${selectedBlock.normalizedCategory}. Crop-specific recommendation API is currently unavailable.';
    } else {
      cropBody =
          'Crop-specific recommendation service unavailable. Select a block to view its groundwater classification.';
    }

    final String irrigationBody = selectedBlock != null &&
            selectedBlock.needsAttention
        ? 'Live irrigation schedule feed is unavailable (—). Prefer water-saving practices as this block needs groundwater attention.'
        : 'Live irrigation schedule feed is unavailable (—). Connect agricultural telemetry for field schedules.';

    final cards = [
      _AdvisoryCard(
        icon: Icons.grass_outlined,
        title: 'Crop Guidance',
        body: cropBody,
        accentColor: StakeholderRole.farmers.accentColor,
        statusChip: 'Feed unavailable',
      ),
      _AdvisoryCard(
        icon: Icons.water_outlined,
        title: 'Irrigation Guidance',
        body: irrigationBody,
        accentColor: Theme.of(context).colorScheme.primary,
        statusChip: 'Schedule unavailable',
      ),
    ];

    return BreakpointBuilder(
      builder: (context, sizeClass) {
        if (sizeClass.isCompact) {
          return Column(
            children: [
              for (int i = 0; i < cards.length; i++) ...[
                if (i > 0) const SizedBox(height: AppTheme.spacingS),
                cards[i],
              ],
            ],
          );
        }
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (int i = 0; i < cards.length; i++) ...[
                if (i > 0) const SizedBox(width: AppTheme.spacingM),
                Expanded(child: cards[i]),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _AdvisoryCard extends StatelessWidget {
  const _AdvisoryCard({
    required this.icon,
    required this.title,
    required this.body,
    required this.accentColor,
    required this.statusChip,
  });

  final IconData icon;
  final String title;
  final String body;
  final Color accentColor;
  final String statusChip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppTheme.spacingM),
      decoration: BoxDecoration(
        color: accentColor.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
        border: Border.all(color: accentColor.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: accentColor, size: 22),
              const SizedBox(width: 8),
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
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: accentColor.withValues(alpha: 0.3),
                        ),
                      ),
                      child: Text(
                        statusChip,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: accentColor,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ReadableText(
            child: Text(
              body,
              style: theme.textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

class _SchemeTile extends StatelessWidget {
  const _SchemeTile({
    required this.title,
    required this.subtitle,
    required this.color,
    required this.icon,
  });

  final String title;
  final String subtitle;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
        border: Border.all(color: color.withValues(alpha: 0.22)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 22),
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
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
