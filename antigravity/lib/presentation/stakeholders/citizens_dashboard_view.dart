import 'dart:math' as math;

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

class CitizensDashboardView extends ConsumerStatefulWidget {
  const CitizensDashboardView({super.key});

  @override
  ConsumerState<CitizensDashboardView> createState() =>
      _CitizensDashboardViewState();
}

class _CitizensDashboardViewState
    extends ConsumerState<CitizensDashboardView> {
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
    final allReadings =
        readingsStateAsync.valueOrNull?.readings ?? const <NwdpReading>[];
    final selectedStationReading = StakeholderAnalyticsHelper.readingForStation(
      allReadings,
      selectedStation,
    );

    final AsyncValue<NwdpStorageChangeResponse>? storageAsync = isKerala
        ? ref.watch(
            nwdpKeralaStorageChangeProvider(
              effectiveDistrict?.toUpperCase(),
            ),
          )
        : null;
    final storageResp = storageAsync?.valueOrNull;
    final NwdpStorageBlock? matchedBlock =
        (effectiveBlock != null && storageResp != null)
            ? StakeholderAnalyticsHelper.findStorageForBlock(
                storageResp.data,
                effectiveBlock,
              )
            : null;

    final String areaStatusBadge;
    final String areaSummary;
    if (effectiveBlock != null) {
      areaStatusBadge = effectiveBlock.normalizedCategory;
      areaSummary =
          '${effectiveBlock.displayName} (${effectiveBlock.displayDistrict}) is classified as ${effectiveBlock.normalizedCategory} in the CGWB block dataset.';
    } else if (districtBlocks.isNotEmpty) {
      final counts = StakeholderAnalyticsHelper.classifyBlocks(districtBlocks);
      areaStatusBadge = counts.critical > 0
          ? '${counts.critical} Critical'
          : (counts.semiCritical > 0
              ? '${counts.semiCritical} Semi-Critical'
              : 'Safe');
      areaSummary =
          '${counts.safe} Safe, ${counts.semiCritical} Semi-Critical, and ${counts.critical} Critical blocks in ${effectiveDistrict ?? effectiveState} (CGWB assessment).';
    } else {
      areaStatusBadge = 'Unavailable';
      areaSummary = isKerala
          ? 'Groundwater assessment classification based on CGWB block data.'
          : 'Storage-change and CGWB block assessment currently available for Kerala only.';
    }

    // Factual storage-change metrics for Kerala
    final String storageChangeText;
    final String waterLevelChangeText;
    final String monitoringStationsText;
    final String latestObservationText;
    if (!isKerala) {
      storageChangeText = '—';
      waterLevelChangeText = '—';
      monitoringStationsText = '—';
      latestObservationText = 'Unavailable';
    } else if (storageAsync!.isLoading && storageResp == null) {
      storageChangeText = 'Loading...';
      waterLevelChangeText = 'Loading...';
      monitoringStationsText = '...';
      latestObservationText = 'Loading...';
    } else if (storageAsync.hasError) {
      storageChangeText = '—';
      waterLevelChangeText = '—';
      monitoringStationsText = '—';
      latestObservationText = 'Backend/API unavailable';
    } else if (effectiveBlock != null) {
      final m3 = matchedBlock?.changeInStorageM3;
      final dh = matchedBlock?.meanLevelChangeM;
      storageChangeText = StakeholderAnalyticsHelper.formatStorageMcm(m3);
      waterLevelChangeText = dh != null
          ? '${dh > 0 ? '+' : ''}${dh.toStringAsFixed(2)} m'
          : '—';
      monitoringStationsText =
          matchedBlock != null ? matchedBlock.stationCount.toString() : '—';
      final obs = matchedBlock?.latestObservation;
      latestObservationText = obs != null
          ? DateFormat('dd MMM yyyy, HH:mm').format(obs)
          : 'No observation';
    } else {
      final list = storageResp?.data ?? const <NwdpStorageBlock>[];
      final validStorage =
          list.where((b) => b.changeInStorageM3 != null).toList();
      if (validStorage.isNotEmpty) {
        final totalM3 = validStorage
            .map((b) => b.changeInStorageM3!)
            .reduce((a, b) => a + b);
        storageChangeText = StakeholderAnalyticsHelper.formatStorageMcm(totalM3);
      } else {
        storageChangeText = '—';
      }
      final validDh = list.where((b) => b.meanLevelChangeM != null).toList();
      if (validDh.isNotEmpty) {
        final meanDh = validDh
                .map((b) => b.meanLevelChangeM!)
                .reduce((a, b) => a + b) /
            validDh.length;
        waterLevelChangeText =
            '${meanDh > 0 ? '+' : ''}${meanDh.toStringAsFixed(2)} m';
      } else {
        waterLevelChangeText = '—';
      }
      monitoringStationsText = list.isNotEmpty
          ? list.map((b) => b.stationCount).reduce((a, b) => a + b).toString()
          : '—';
      DateTime? newest;
      for (final b in list) {
        final obs = b.latestObservation;
        if (obs != null && (newest == null || obs.isAfter(newest))) {
          newest = obs;
        }
      }
      latestObservationText = newest != null
          ? DateFormat('dd MMM yyyy, HH:mm').format(newest)
          : 'Unavailable';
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
                      _selectedBlockCode = null;
                      _selectedStationId = null;
                    });
                  },
                ),
                FilterFieldSpec(
                  label: 'Block',
                  value: effectiveBlock?.code ?? '',
                  hint: isKerala ? 'Select Block' : 'Kerala only',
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

            // Dynamic Groundwater / Storage Situation + Water Calculators
            BreakpointBuilder(
              builder: (context, sizeClass) {
                final situationCard = _CitizenInfoCard(
                  icon: Icons.water_drop,
                  iconColor: Theme.of(context).colorScheme.primary,
                  title: 'Water Situation in Your Area',
                  badge: areaStatusBadge,
                  description: areaSummary,
                  metrics: [
                    (label: 'Storage Change', value: storageChangeText),
                    (label: 'Water-Level Change', value: waterLevelChangeText),
                    (label: 'Monitoring Stations', value: monitoringStationsText),
                    (label: 'Latest Observation', value: latestObservationText),
                    if (selectedStation != null) ...[
                      (
                        label: 'Station Latest GWL',
                        value: selectedStationReading?.latest?.gwl != null
                            ? '${selectedStationReading!.latest!.gwl!.toStringAsFixed(2)} m'
                            : '—',
                      ),
                      (
                        label: 'Station Latest Obs.',
                        value: selectedStationReading?.latest?.timestamp != null
                            ? DateFormat('dd MMM yyyy, HH:mm')
                                .format(selectedStationReading!.latest!.timestamp!)
                            : (selectedStationReading?.latest?.rawTimestamp
                                        .isNotEmpty ==
                                    true
                                ? selectedStationReading!.latest!.rawTimestamp
                                : '—'),
                      ),
                    ],
                  ],
                );
                final calculatorsCard = _buildCalculatorsCard(context);

                if (!sizeClass.isExpandedOrLarger) {
                  return Column(
                    children: [
                      situationCard,
                      const SizedBox(height: AppTheme.spacingM),
                      calculatorsCard,
                    ],
                  );
                }

                return IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(flex: 2, child: situationCard),
                      const SizedBox(width: AppTheme.spacingM),
                      Expanded(flex: 3, child: calculatorsCard),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: AppTheme.spacingM),

            // Conservation Tips + Government Schemes + Official Portals / Helplines
            BreakpointBuilder(
              builder: (context, sizeClass) {
                final tipsCard = _buildConservationTipsCard(context);
                final schemesCard = _buildSchemesCard(context);
                final portalsCard = _buildPortalsCard(context);

                if (sizeClass.isCompact) {
                  return Column(
                    children: [
                      tipsCard,
                      const SizedBox(height: AppTheme.spacingS),
                      schemesCard,
                      const SizedBox(height: AppTheme.spacingS),
                      portalsCard,
                    ],
                  );
                }

                if (!sizeClass.isExpandedOrLarger) {
                  return Column(
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: tipsCard),
                          const SizedBox(width: AppTheme.spacingM),
                          Expanded(child: schemesCard),
                        ],
                      ),
                      const SizedBox(height: AppTheme.spacingM),
                      portalsCard,
                    ],
                  );
                }

                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: tipsCard),
                    const SizedBox(width: AppTheme.spacingM),
                    Expanded(child: schemesCard),
                    const SizedBox(width: AppTheme.spacingM),
                    Expanded(child: portalsCard),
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

  Widget _buildCalculatorsCard(BuildContext context) {
    final theme = Theme.of(context);
    return CustomCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.calculate_outlined,
                  color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Water Calculators',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _CalculatorTile(
                  icon: Icons.propane_tank_outlined,
                  title: 'Tank Storage',
                  subtitle: 'Estimate water in your tank',
                  color: StakeholderRole.researchers.accentColor,
                  onTap: () => _openTankCalculator(context),
                ),
              ),
              const SizedBox(width: AppTheme.spacingS),
              Expanded(
                child: _CalculatorTile(
                  icon: Icons.roofing_outlined,
                  title: 'Rainwater Harvesting',
                  subtitle: 'Estimate roof water collection',
                  color: Theme.of(context).colorScheme.primary,
                  onTap: () => _openRainwaterCalculator(context),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildConservationTipsCard(BuildContext context) {
    final theme = Theme.of(context);
    const tips = [
      'Use water judiciously at home.',
      'Fix leaking taps and cisterns promptly.',
      'Reuse RO reject water for gardening or cleaning.',
      'Consider rooftop rainwater harvesting.',
    ];
    return CustomCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.eco_outlined,
                  color: StakeholderRole.farmers.accentColor),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Water Conservation Tips',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final tip in tips)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('•  ',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: StakeholderRole.farmers.accentColor,
                      )),
                  Expanded(
                    child: Text(tip, style: theme.textTheme.bodySmall),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSchemesCard(BuildContext context) {
    final theme = Theme.of(context);
    return CustomCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.account_balance_outlined,
                  color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Government Schemes & Support',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            leading: Icon(Icons.water_drop_outlined,
                color: StakeholderRole.farmers.accentColor),
            title: const Text('Jal Shakti Abhiyan'),
            subtitle: const Text('Official rainwater conservation portal'),
            trailing: const Icon(Icons.open_in_new, size: 16),
            onTap: () => launchVerifiedUrl(
              context,
              'https://jsactr.mowr.gov.in/',
            ),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            leading: Icon(Icons.waves_outlined,
                color: Theme.of(context).colorScheme.primary),
            title: const Text('Atal Bhujal Yojana'),
            subtitle: const Text('Community groundwater management'),
            trailing: const Icon(Icons.open_in_new, size: 16),
            onTap: () => launchVerifiedUrl(
              context,
              'https://ataljal.mowr.gov.in/',
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPortalsCard(BuildContext context) {
    final theme = Theme.of(context);
    return CustomCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.support_agent_outlined,
                  color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Water Helplines & Official Portals',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            leading: Icon(Icons.public,
                color: Theme.of(context).colorScheme.primary),
            title: const Text('India-WRIS Portal'),
            subtitle: const Text('Verified national water resources data'),
            trailing: const Icon(Icons.open_in_new, size: 16),
            onTap: () => launchVerifiedUrl(
              context,
              'https://indiawris.gov.in/wris/',
            ),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            leading: Icon(Icons.phone_in_talk_outlined,
                color: StakeholderRole.citizens.accentColor),
            title: const Text('Local Helpline Details'),
            subtitle: const Text(
              'District helpline directory unavailable — check state portal.',
            ),
          ),
        ],
      ),
    );
  }

  void _openTankCalculator(BuildContext context) {
    final lengthCtrl = TextEditingController(text: '2.0');
    final widthCtrl = TextEditingController(text: '1.5');
    final heightCtrl = TextEditingController(text: '1.5');
    bool isCylindrical = false;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final l = double.tryParse(lengthCtrl.text) ?? 0;
          final w = double.tryParse(widthCtrl.text) ?? 0;
          final h = double.tryParse(heightCtrl.text) ?? 0;
          final double volumeM3 = isCylindrical
              ? math.pi * math.pow(l / 2, 2) * h
              : l * w * h;
          final liters = (volumeM3 * 1000).clamp(0.0, double.infinity);

          return Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              MediaQuery.viewInsetsOf(ctx).bottom + 24,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Tank Storage Calculator',
                  style: Theme.of(ctx).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment<bool>(
                        value: false, label: Text('Rectangular')),
                    ButtonSegment<bool>(
                        value: true, label: Text('Cylindrical')),
                  ],
                  selected: {isCylindrical},
                  onSelectionChanged: (sel) =>
                      setSheetState(() => isCylindrical = sel.first),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: lengthCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: isCylindrical ? 'Diameter (m)' : 'Length (m)',
                  ),
                  onChanged: (_) => setSheetState(() {}),
                ),
                if (!isCylindrical) ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: widthCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Width (m)'),
                    onChanged: (_) => setSheetState(() {}),
                  ),
                ],
                const SizedBox(height: 10),
                TextField(
                  controller: heightCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration:
                      const InputDecoration(labelText: 'Water Height (m)'),
                  onChanged: (_) => setSheetState(() {}),
                ),
                const SizedBox(height: 16),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Theme.of(ctx)
                        .colorScheme
                        .primary
                        .withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    'Estimated Volume: ${liters.toStringAsFixed(0)} Liters (${volumeM3.toStringAsFixed(2)} m³)',
                    style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _openRainwaterCalculator(BuildContext context) {
    final roofCtrl = TextEditingController(text: '100');
    final rainCtrl = TextEditingController(text: '50');
    const double runoffCoeff = 0.8;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final area = double.tryParse(roofCtrl.text) ?? 0;
          final rain = double.tryParse(rainCtrl.text) ?? 0;
          final liters = (area * rain * runoffCoeff).clamp(0.0, double.infinity);

          return Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              MediaQuery.viewInsetsOf(ctx).bottom + 24,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Rainwater Harvesting Calculator',
                  style: Theme.of(ctx).textTheme.titleLarge,
                ),
                const SizedBox(height: 6),
                Text(
                  'Formula: Roof Area (m²) × Rainfall (mm) × 0.80 runoff factor',
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: roofCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration:
                      const InputDecoration(labelText: 'Roof Area (m²)'),
                  onChanged: (_) => setSheetState(() {}),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: rainCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration:
                      const InputDecoration(labelText: 'Rainfall (mm)'),
                  onChanged: (_) => setSheetState(() {}),
                ),
                const SizedBox(height: 16),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Theme.of(ctx)
                        .colorScheme
                        .primary
                        .withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    'Harvestable Potential: ${liters.toStringAsFixed(0)} Liters',
                    style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _CitizenInfoCard extends StatelessWidget {
  const _CitizenInfoCard({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.badge,
    required this.description,
    this.metrics = const [],
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String badge;
  final String description;
  final List<({String label, String value})> metrics;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return CustomCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: iconColor, size: 28),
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
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 3),
                      decoration: BoxDecoration(
                        color: iconColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        badge,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: iconColor,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    ReadableText(
                      child: Text(description, style: theme.textTheme.bodySmall),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (metrics.isNotEmpty) ...[
            const Divider(height: 20),
            Wrap(
              spacing: 16,
              runSpacing: 8,
              children: [
                for (final m in metrics)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        m.label,
                        style: theme.textTheme.labelSmall,
                      ),
                      Text(
                        m.value,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _CalculatorTile extends StatelessWidget {
  const _CalculatorTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: Row(
          children: [
            Icon(icon, color: color, size: 26),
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
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall,
                  ),
                ],
              ),
            ),
            Icon(Icons.arrow_forward, size: 16, color: color),
          ],
        ),
      ),
    );
  }
}
