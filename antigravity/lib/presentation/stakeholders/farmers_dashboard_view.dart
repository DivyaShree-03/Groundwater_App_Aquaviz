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
    final storageResp = storageAsync?.valueOrNull;
    final isRefreshPending = readingsBundle?.isRefreshPending ?? false;

    final NwdpStorageBlock? matchedStorageBlock =
        (effectiveBlock != null && storageResp != null)
            ? StakeholderAnalyticsHelper.findStorageForBlock(
                storageResp.data,
                effectiveBlock,
              )
            : null;

    // CGWB assessment classification (static GeoJSON for Kerala)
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

    // Latest Groundwater Level:
    // - Specific station -> selected station's latest.gwl (plus previous in hint)
    // - Block scope -> exact latest_gwl only if backend provides it, else '—'
    // - District scope -> mean of filtered latest.gwl
    // - State scope -> summary.average
    final double? latestGwl;
    final String gwlScopeHint;
    if (selectedStation != null) {
      latestGwl = selectedStationReading?.latest?.gwl;
      final prev = selectedStationReading?.previous;
      final stationName = selectedStation.station.isEmpty
          ? selectedStation.id
          : selectedStation.station;
      gwlScopeHint = prev?.gwl != null
          ? '$stationName (previous: ${prev!.gwl!.toStringAsFixed(2)} m at ${prev.rawTimestamp})'
          : '$stationName (selected station latest level)';
    } else if (effectiveBlock != null) {
      latestGwl = matchedStorageBlock?.latestGwl;
      gwlScopeHint = latestGwl != null
          ? 'Block latest groundwater level'
          : 'Block-specific GWL unavailable';
    } else if (effectiveDistrict != null) {
      latestGwl = StakeholderAnalyticsHelper.meanLatestGwl(matchingReadings);
      gwlScopeHint = '$effectiveDistrict district mean (below ground level)';
    } else {
      latestGwl = summary?.average;
      gwlScopeHint = StakeholderAnalyticsHelper.isAllStates(effectiveState)
          ? 'All States summary mean (below ground level)'
          : '$effectiveState state summary mean (below ground level)';
    }

    final String levelValue;
    if ((readingsStateAsync.isLoading || summaryAsync.isLoading) &&
        latestGwl == null &&
        (effectiveBlock == null || selectedStation != null)) {
      levelValue = 'Loading...';
    } else if (latestGwl != null) {
      levelValue = '${latestGwl.toStringAsFixed(2)} m';
    } else {
      levelValue = '— m';
    }

    // Storage Change & Water-Level Change (Kerala-only)
    final String storageValue;
    final String storageSubtitle;
    final String levelChangeValue;
    final String levelChangeSubtitle;
    final String stationCountValue;
    final String stationCountSubtitle;
    final DateTime? lastUpdatedDate;

    if (!isKerala) {
      storageValue = '— m³';
      storageSubtitle =
          'Storage-change data currently available for Kerala only.';
      levelChangeValue = '—';
      levelChangeSubtitle =
          'Storage-change data currently available for Kerala only.';
      final count = effectiveDistrict == null
          ? summary?.stationsWithReadings
          : matchingReadings.where((r) => r.latest?.gwl != null).length;
      stationCountValue = readingsStateAsync.isLoading && count == null
          ? '...'
          : (count != null ? count.toString() : '—');
      stationCountSubtitle = readingsStateAsync.hasError
          ? 'Backend/API unavailable'
          : (isRefreshPending
              ? 'Loading / refresh pending'
              : 'Reporting stations in selection');
      lastUpdatedDate =
          StakeholderAnalyticsHelper.maxLatestTimestamp(matchingReadings);
    } else if (storageAsync!.isLoading && storageResp == null) {
      storageValue = 'Loading...';
      storageSubtitle = 'Fetching Kerala storage-change data';
      levelChangeValue = 'Loading...';
      levelChangeSubtitle = 'Fetching water-level change';
      stationCountValue = '...';
      stationCountSubtitle = 'Loading monitoring stations';
      lastUpdatedDate =
          StakeholderAnalyticsHelper.maxLatestTimestamp(matchingReadings);
    } else if (storageAsync.hasError) {
      storageValue = '— m³';
      storageSubtitle = 'Backend/API unavailable';
      levelChangeValue = '—';
      levelChangeSubtitle = 'Backend/API unavailable';
      stationCountValue = '—';
      stationCountSubtitle = 'Backend/API unavailable';
      lastUpdatedDate =
          StakeholderAnalyticsHelper.maxLatestTimestamp(matchingReadings);
    } else {
      final blocksInScope = storageResp?.data ?? const <NwdpStorageBlock>[];
      if (effectiveBlock != null) {
        final rawStorage = matchedStorageBlock?.changeInStorageM3;
        final rawDeltaH = matchedStorageBlock?.meanLevelChangeM;
        storageValue = rawStorage != null
            ? StakeholderAnalyticsHelper.formatStorageMcm(rawStorage)
            : '— m³';
        storageSubtitle = rawStorage != null
            ? 'Change in storage (${effectiveBlock.displayName})'
            : (isRefreshPending
                ? 'Loading / refresh pending'
                : 'No calculation available');
        levelChangeValue = rawDeltaH != null
            ? '${rawDeltaH > 0 ? '+' : ''}${rawDeltaH.toStringAsFixed(2)} m'
            : '—';
        levelChangeSubtitle = rawDeltaH != null
            ? 'Mean level change across paired stations'
            : 'No calculation available';
        stationCountValue = matchedStorageBlock != null
            ? matchedStorageBlock.stationCount.toString()
            : '—';
        stationCountSubtitle = matchedStorageBlock != null
            ? 'Stations included in block calculation'
            : 'Block not mapped in storage output';
        lastUpdatedDate = matchedStorageBlock?.latestObservation ??
            StakeholderAnalyticsHelper.maxLatestTimestamp(matchingReadings);
      } else {
        final validStorageBlocks = blocksInScope
            .where((b) => b.changeInStorageM3 != null)
            .toList();
        if (validStorageBlocks.isNotEmpty) {
          final totalM3 = validStorageBlocks
              .map((b) => b.changeInStorageM3!)
              .reduce((a, b) => a + b);
          storageValue = StakeholderAnalyticsHelper.formatStorageMcm(totalM3);
          storageSubtitle =
              'Across ${validStorageBlocks.length} calculated block(s)';
        } else {
          storageValue = '— m³';
          storageSubtitle = isRefreshPending
              ? 'Loading / refresh pending'
              : 'No calculation available';
        }

        final validDeltaBlocks = blocksInScope
            .where((b) => b.meanLevelChangeM != null)
            .toList();
        if (validDeltaBlocks.isNotEmpty) {
          final meanDelta = validDeltaBlocks
                  .map((b) => b.meanLevelChangeM!)
                  .reduce((a, b) => a + b) /
              validDeltaBlocks.length;
          levelChangeValue =
              '${meanDelta > 0 ? '+' : ''}${meanDelta.toStringAsFixed(2)} m';
          levelChangeSubtitle =
              'Mean Water-Level Change (${validDeltaBlocks.length} blocks)';
        } else {
          levelChangeValue = '—';
          levelChangeSubtitle = 'No calculation available';
        }

        if (blocksInScope.isNotEmpty) {
          final sumStations = blocksInScope
              .map((b) => b.stationCount)
              .reduce((a, b) => a + b);
          stationCountValue = sumStations.toString();
          stationCountSubtitle = 'Mapped monitoring stations in scope';
        } else {
          final count = effectiveDistrict == null
              ? summary?.stationsWithReadings
              : matchingReadings.where((r) => r.latest?.gwl != null).length;
          stationCountValue = count != null ? count.toString() : '—';
          stationCountSubtitle = isRefreshPending
              ? 'Loading / refresh pending'
              : 'Reporting stations in scope';
        }

        DateTime? newestObs;
        for (final b in blocksInScope) {
          final obs = b.latestObservation;
          if (obs == null) continue;
          if (newestObs == null || obs.isAfter(newestObs)) newestObs = obs;
        }
        lastUpdatedDate = newestObs ??
            StakeholderAnalyticsHelper.maxLatestTimestamp(matchingReadings);
      }
    }

    final DateTime? stationObs = selectedStationReading?.latest?.timestamp;
    final String lastUpdatedLabel = selectedStation != null && stationObs != null
        ? DateFormat('dd MMM yyyy, HH:mm').format(stationObs)
        : (lastUpdatedDate != null
            ? DateFormat('dd MMM yyyy, HH:mm').format(lastUpdatedDate)
            : (isRefreshPending ? 'Refresh pending' : '—'));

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
                        label: '${b.displayName} (${b.normalizedCategory})',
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
            if (!isKerala) ...[
              const SizedBox(height: AppTheme.spacingS),
              const DataUnavailableNotice(
                icon: Icons.info_outline,
                title: 'Kerala-only storage-change module',
                message:
                    'Storage-change data currently available for Kerala only.',
              ),
            ] else if (isRefreshPending && (storageResp?.data.isEmpty ?? true)) ...[
              const SizedBox(height: AppTheme.spacingS),
              const DataUnavailableNotice(
                icon: Icons.hourglass_top_rounded,
                title: 'Loading / refresh pending',
                message:
                    'Backend NWDP refresh for Kerala is pending; block storage figures will populate once telemetry finishes refreshing.',
              ),
            ],
            const SizedBox(height: AppTheme.spacingM),

            // Status gauge + Latest Level + Storage Change + Water-Level Change + Stations
            BreakpointBuilder(
              builder: (context, sizeClass) {
                final gaugeCard = _buildGaugeLevelCard(
                  context,
                  statusLabel: statusLabel,
                  levelValue: levelValue,
                  gwlScopeHint: gwlScopeHint,
                  lastUpdatedLabel: lastUpdatedLabel,
                  blockContext: effectiveBlock != null
                      ? '${effectiveBlock.displayName} Block (${effectiveBlock.displayDistrict})'
                      : (effectiveDistrict ?? effectiveState),
                );
                final storageCard = StakeholderKpiCard(
                  label: 'Storage Change',
                  value: storageValue,
                  subtitle: storageSubtitle,
                  icon: Icons.layers_outlined,
                  accentColor: StakeholderRole.farmers.accentColor,
                  tintBackground: true,
                );
                final deltaCard = StakeholderKpiCard(
                  label: 'Water-Level Change',
                  value: levelChangeValue,
                  subtitle: levelChangeSubtitle,
                  icon: Icons.swap_vert_rounded,
                  accentColor: Theme.of(context).colorScheme.primary,
                  tintBackground: true,
                );
                final stationsCard = StakeholderKpiCard(
                  label: 'Monitoring Stations',
                  value: stationCountValue,
                  subtitle: stationCountSubtitle,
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
                          Expanded(child: deltaCard),
                        ],
                      ),
                      const SizedBox(height: AppTheme.spacingS),
                      stationsCard,
                    ],
                  );
                }

                return Column(
                  children: [
                    Row(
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
                              deltaCard,
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppTheme.spacingM),
                    stationsCard,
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
    required String gwlScopeHint,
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
                  gwlScopeHint,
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
