import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_marker_cluster/flutter_map_marker_cluster.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/layout/breakpoints.dart';
import '../../../core/layout/content_frame.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/datasources/groundwater_remote_data_source.dart';
import '../../../data/datasources/kerala_blocks_data_source.dart';
import '../../../domain/entities/kerala_block.dart';
import '../../../domain/entities/station.dart';
import '../../common/widgets/custom_card.dart';
import '../../map/map_controller.dart' as app_map;
import '../../stakeholders/stakeholder_providers.dart';
import '../../stakeholders/widgets/stakeholder_common_widgets.dart';
import '../home_controller.dart';

class DashboardTab extends ConsumerStatefulWidget {
  const DashboardTab({
    super.key,
    this.onOpenLiveData,
  });

  final VoidCallback? onOpenLiveData;

  @override
  ConsumerState<DashboardTab> createState() => _DashboardTabState();
}

class _DashboardTabState extends ConsumerState<DashboardTab> {
  String _selectedState = 'Kerala';
  String? _selectedDistrict;
  String? _selectedBlockCode;

  static const LatLng _indiaCenter = LatLng(20.5937, 78.9629);

  @override
  Widget build(BuildContext context) {
    final blocksAsync = ref.watch(keralaBlocksProvider);
    final stationsAsync = ref.watch(liveStationsProvider);
    final mapStationsAsync = ref.watch(app_map.mapControllerProvider);

    final blocks = blocksAsync.valueOrNull ?? const <KeralaBlock>[];
    final liveStations = stationsAsync.valueOrNull ??
        const LiveStationsResult(stations: [], isAvailable: false);
    final mapStations = mapStationsAsync.valueOrNull ?? const <Station>[];

    // Show Kerala only in State filter, reusing shared stakeholder filter helpers.
    const List<String> states = ['Kerala'];
    final effectiveState =
        states.contains(_selectedState) ? _selectedState : 'Kerala';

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

    final matchingStations = StakeholderAnalyticsHelper.filterStations(
      state: effectiveState,
      district: effectiveDistrict,
      liveStations: liveStations,
    );

    final visibleMapStations = effectiveDistrict == null
        ? mapStations
        : mapStations
            .where((s) =>
                s.state.trim().toLowerCase() == effectiveState.toLowerCase() &&
                s.district.trim().toLowerCase() ==
                    effectiveDistrict.toLowerCase())
            .toList();

    final theme = Theme.of(context);

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(liveStationsProvider);
        ref.invalidate(app_map.mapControllerProvider);
        await ref.read(homeControllerProvider.notifier).refresh();
      },
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: ContentFrame.wide(
          verticalPadding: AppTheme.spacingM,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. Welcome Banner (Image 2: "Welcome" only, no username)
              _buildWelcomeBanner(context),
              const SizedBox(height: AppTheme.spacingM),

              // 2. State (Kerala) / District / Block Filters + Clear filters
              _buildFilterSection(
                context,
                states: states,
                effectiveState: effectiveState,
                districts: districts,
                effectiveDistrict: effectiveDistrict,
                districtBlocks: districtBlocks,
                effectiveBlock: effectiveBlock,
              ),
              const SizedBox(height: AppTheme.spacingM),

              // 3. 4 KPI Summary Cards
              _buildKpiRow(
                context,
                liveStations: liveStations,
                matchingStations: matchingStations,
              ),
              const SizedBox(height: AppTheme.spacingM),

              // 4. Interactive Map Card (entire section clickable) + ATTENTION Card
              BreakpointBuilder(
                builder: (context, sizeClass) {
                  final mapCard = _buildClickableMapCard(
                    context,
                    theme: theme,
                    sizeClass: sizeClass,
                    stations: visibleMapStations.isNotEmpty
                        ? visibleMapStations
                        : mapStations,
                  );
                  final attentionCard = _buildAttentionCard(
                    context,
                    liveStations: liveStations,
                    matchingStations: matchingStations,
                    filteredBlocks: filteredBlocks,
                    hasBlockDataset: effectiveState.toLowerCase() == 'kerala',
                  );

                  if (!sizeClass.isExpandedOrLarger) {
                    return Column(
                      children: [
                        mapCard,
                        const SizedBox(height: AppTheme.spacingM),
                        attentionCard,
                      ],
                    );
                  }

                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 3, child: mapCard),
                      const SizedBox(width: AppTheme.spacingM),
                      Expanded(flex: 2, child: attentionCard),
                    ],
                  );
                },
              ),
              const SizedBox(height: AppTheme.spacingM),

              // 5. Recent Monitoring Data Card
              _buildRecentMonitoringCard(
                context,
                liveStations: liveStations,
                matchingStations: matchingStations,
              ),
              const SizedBox(height: AppTheme.spacingM),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWelcomeBanner(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            theme.colorScheme.primary,
            theme.colorScheme.primary,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
        boxShadow: [
          BoxShadow(
            color: theme.colorScheme.primary.withValues(alpha: 0.3),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: const EdgeInsets.all(AppTheme.spacingM),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Welcome',
            style: textTheme.titleMedium?.copyWith(
              color: Colors.white.withValues(alpha: 0.9),
            ),
          ),
          const SizedBox(height: AppTheme.spacingS),
          Text(
            'Dynamic Groundwater Analytics',
            style: textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: AppTheme.spacingS),
          ReadableText(
            child: Text(
              'Powered by real-time data and predictive models — clear insights for every region.',
              style: textTheme.bodyMedium?.copyWith(
                color: Colors.white.withValues(alpha: 0.9),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterSection(
    BuildContext context, {
    required List<String> states,
    required String effectiveState,
    required List<String> districts,
    required String? effectiveDistrict,
    required List<KeralaBlock> districtBlocks,
    required KeralaBlock? effectiveBlock,
  }) {
    final filterFields = [
      FilterFieldSpec(
        label: 'State',
        value: effectiveState,
        items: states
            .map((s) => FilterDropdownItem(value: s, label: s))
            .toList(),
        onChanged: (val) {
          if (val == null || val.isEmpty) return;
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
            _selectedDistrict = (val == null || val.isEmpty) ? null : val;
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
            (b) => FilterDropdownItem(value: b.code, label: b.displayName),
          ),
        ],
        onChanged: (val) {
          setState(() {
            _selectedBlockCode = (val == null || val.isEmpty) ? null : val;
          });
        },
      ),
    ];

    void clearFilters() {
      setState(() {
        _selectedState = 'Kerala';
        _selectedDistrict = null;
        _selectedBlockCode = null;
      });
    }

    return BreakpointBuilder(
      builder: (context, sizeClass) {
        if (sizeClass.isCompact) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StakeholderFilterBar(fields: filterFields),
              const SizedBox(height: AppTheme.spacingS),
              Align(
                alignment: Alignment.centerRight,
                child: OutlinedButton.icon(
                  onPressed: clearFilters,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('Clear filters'),
                ),
              ),
            ],
          );
        }

        return CustomCard(
          padding: const EdgeInsets.all(AppTheme.spacingM),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: StakeholderFilterBar(fields: filterFields),
              ),
              const SizedBox(width: AppTheme.spacingM),
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: OutlinedButton.icon(
                  onPressed: clearFilters,
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 16,
                    ),
                  ),
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('Clear filters'),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildKpiRow(
    BuildContext context, {
    required LiveStationsResult liveStations,
    required List<Station> matchingStations,
  }) {
    final now = DateTime.now();
    final staleCount = liveStations.isAvailable
        ? matchingStations
            .where((s) => now.difference(s.lastUpdatedAt).inDays > 7)
            .length
        : 0;

    final stateCount = liveStations.isAvailable
        ? matchingStations
            .map((s) => s.state.trim())
            .where((s) => s.isNotEmpty)
            .toSet()
            .length
        : 0;
    final districtCount = liveStations.isAvailable
        ? matchingStations
            .map((s) => s.district.trim())
            .where((d) => d.isNotEmpty)
            .toSet()
            .length
        : 0;

    String resolvedDate = '—';
    String resolvedTime = 'Data unavailable';
    if (liveStations.isAvailable && matchingStations.isNotEmpty) {
      final latest = matchingStations
          .map((s) => s.lastUpdatedAt)
          .reduce((a, b) => a.isAfter(b) ? a : b);
      resolvedDate = DateFormat('dd MMM yyyy').format(latest);
      resolvedTime = DateFormat('HH:mm').format(latest);
    }

    final kpis = [
      StakeholderKpiCard(
        label: 'REPORTING STATIONS',
        value: liveStations.isAvailable
            ? matchingStations.length.toString()
            : '—',
        subtitle: liveStations.isAvailable
            ? 'Latest reporting cycle'
            : 'Data unavailable',
        icon: Icons.sensors,
        accentColor: Theme.of(context).colorScheme.primary,
      ),
      StakeholderKpiCard(
        label: 'GEOGRAPHIC COVERAGE',
        value: liveStations.isAvailable ? '$stateCount States' : '—',
        subtitle: liveStations.isAvailable
            ? '$districtCount Districts'
            : 'Data unavailable',
        icon: Icons.location_on_outlined,
        accentColor: AppTheme.normalColor,
      ),
      StakeholderKpiCard(
        label: 'LATEST OBSERVATION',
        value: resolvedDate,
        subtitle: resolvedTime,
        icon: Icons.calendar_today_outlined,
        accentColor: Theme.of(context).colorScheme.secondary,
      ),
      StakeholderKpiCard(
        label: 'DATA GAPS',
        value: liveStations.isAvailable ? '$staleCount Stations' : '—',
        subtitle: liveStations.isAvailable
            ? 'Missing / stale observations'
            : 'Data unavailable',
        icon: Icons.warning_amber_rounded,
        accentColor: AppTheme.warningColor,
      ),
    ];

    return BreakpointBuilder(
      builder: (context, sizeClass) {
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

        if (!sizeClass.isExpandedOrLarger) {
          return Column(
            children: [
              Row(
                children: [
                  Expanded(child: kpis[0]),
                  const SizedBox(width: AppTheme.spacingM),
                  Expanded(child: kpis[1]),
                ],
              ),
              const SizedBox(height: AppTheme.spacingM),
              Row(
                children: [
                  Expanded(child: kpis[2]),
                  const SizedBox(width: AppTheme.spacingM),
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
    );
  }

  /// Renders the real interactive `FlutterMap` widget showing India, coloured
  /// station pins (matching Image 1 & MapScreen), and the Water Levels legend.
  /// A transparent full-card `InkWell` overlay above the map makes the entire
  /// card, map, legend and controls clickable to navigate to `/map`.
  Widget _buildClickableMapCard(
    BuildContext context, {
    required ThemeData theme,
    required WindowSizeClass sizeClass,
    required List<Station> stations,
  }) {
    final mapHeight = sizeClass.isCompact ? 270.0 : 350.0;
    final initialZoom = sizeClass.isCompact ? 3.8 : 4.5;

    final markers = stations
        .map(
          (station) => Marker(
            key: ValueKey('dash_${station.id}'),
            point: LatLng(station.latitude, station.longitude),
            width: 32,
            height: 32,
            alignment: Alignment.bottomCenter,
            child: Icon(
              Icons.location_on,
              size: 32,
              color: _stationColor(station.status),
              shadows: const [
                Shadow(
                  color: Colors.black26,
                  blurRadius: 4,
                  offset: Offset(0, 2),
                ),
              ],
            ),
          ),
        )
        .toList();

    return Semantics(
      button: true,
      label: 'Open full groundwater map',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Card(
          key: const Key('dashboard_map_card'),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            width: double.infinity,
            height: mapHeight,
            child: Stack(
              children: [
                // Base interactive FlutterMap layer (explicit bounds, no InkWell wrapping it)
                Positioned.fill(
                  child: RepaintBoundary(
                    child: FlutterMap(
                      options: MapOptions(
                        initialCenter: _indiaCenter,
                        initialZoom: initialZoom,
                        minZoom: 3.0,
                        maxZoom: 18.0,
                        backgroundColor: const Color(0xFFDCEEF8),
                        interactionOptions: const InteractionOptions(
                          flags: InteractiveFlag.none,
                        ),
                      ),
                      children: [
                        TileLayer(
                          urlTemplate:
                              'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                          userAgentPackageName:
                              'in.gov.antigravity.antigravity',
                        ),
                        if (markers.isNotEmpty)
                          MarkerClusterLayerWidget(
                            options: MarkerClusterLayerOptions(
                              maxClusterRadius: 45,
                              size: const Size(14, 14),
                              alignment: Alignment.center,
                              padding: const EdgeInsets.all(30),
                              disableClusteringAtZoom: 4,
                              spiderfyCluster: false,
                              markers: markers,
                              builder: (context, clusteredMarkers) {
                                return Container(
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: theme.colorScheme.primary
                                        .withValues(alpha: 0.85),
                                    border: Border.all(
                                      color: Colors.white,
                                      width: 1.5,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                ),

                // Visual Zoom / Center badge
                const Positioned(
                  top: 10,
                  left: 10,
                  child: Column(
                    children: [
                      _MapOverlayIconBox(icon: Icons.add),
                      SizedBox(height: 4),
                      _MapOverlayIconBox(icon: Icons.remove),
                      SizedBox(height: 6),
                      _MapOverlayIconBox(icon: Icons.my_location),
                    ],
                  ),
                ),

                // Water Levels Legend (matching Image 1 & MapScreen)
                Positioned(
                  left: 10,
                  bottom: 10,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.92),
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.1),
                          blurRadius: 6,
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Water Levels',
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: Colors.black87,
                          ),
                        ),
                        const SizedBox(height: 4),
                        const _LegendDot(label: 'Safe', color: Colors.green),
                        _LegendDot(
                          label: 'Semi Critical',
                          color: Colors.yellow.shade700,
                        ),
                        const _LegendDot(
                          label: 'Critical',
                          color: Colors.orange,
                        ),
                        const _LegendDot(
                          label: 'Over-Exploited',
                          color: Colors.red,
                        ),
                      ],
                    ),
                  ),
                ),

                // Open full map CTA pill
                Positioned(
                  right: 10,
                  bottom: 10,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary,
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.2),
                          blurRadius: 6,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Open full map',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Icon(
                          Icons.arrow_forward,
                          size: 15,
                          color: Colors.white,
                        ),
                      ],
                    ),
                  ),
                ),

                // Full-card clickable overlay on top so tapping anywhere on
                // map tiles, markers, legend, controls or CTA opens /map.
                Positioned.fill(
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      key: const Key('dashboard_map_tap_overlay'),
                      onTap: () => context.push('/map'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAttentionCard(
    BuildContext context, {
    required LiveStationsResult liveStations,
    required List<Station> matchingStations,
    required List<KeralaBlock> filteredBlocks,
    required bool hasBlockDataset,
  }) {
    final theme = Theme.of(context);
    final now = DateTime.now();
    final staleCount = liveStations.isAvailable
        ? matchingStations
            .where((s) => now.difference(s.lastUpdatedAt).inDays > 7)
            .length
        : 0;

    final counts = StakeholderAnalyticsHelper.classifyBlocks(filteredBlocks);
    final criticalText = hasBlockDataset && filteredBlocks.isNotEmpty
        ? '${counts.critical} Critical blocks'
        : 'Critical blocks: —';
    final semiCriticalText = hasBlockDataset && filteredBlocks.isNotEmpty
        ? '${counts.semiCritical} Semi-Critical blocks'
        : 'Semi-Critical blocks: —';

    return CustomCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.notifications_none,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'ATTENTION',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
            ],
          ),
          const Divider(height: 20),
          Text(
            'Data availability',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          _AttentionTile(
            icon: Icons.sensors_off_outlined,
            title: liveStations.isAvailable ? '0 stations' : '—',
            subtitle: liveStations.isAvailable
                ? 'No recent observation'
                : 'Live telemetry unavailable',
            color: theme.colorScheme.primary,
          ),
          const SizedBox(height: 8),
          _AttentionTile(
            icon: Icons.schedule,
            title: liveStations.isAvailable ? '$staleCount stations' : '—',
            subtitle: 'Observation older than expected',
            color: theme.colorScheme.secondary,
          ),
          const SizedBox(height: 14),
          Text(
            'Assessment',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          _AssessmentPill(
            icon: Icons.error_outline,
            text: criticalText,
            color: AppTheme.criticalColor,
          ),
          const SizedBox(height: 8),
          _AssessmentPill(
            icon: Icons.warning_amber_rounded,
            text: semiCriticalText,
            color: AppTheme.warningColor,
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () => context.push('/stakeholders/policymakers'),
              icon: const Text('View details'),
              label: const Icon(Icons.arrow_forward, size: 16),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRecentMonitoringCard(
    BuildContext context, {
    required LiveStationsResult liveStations,
    required List<Station> matchingStations,
  }) {
    final theme = Theme.of(context);
    final rows = matchingStations.take(5).toList();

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
                  'RECENT MONITORING DATA',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed:
                    widget.onOpenLiveData ?? () => context.push('/live-data'),
                icon: const Text('View Live Data'),
                label: const Icon(Icons.arrow_forward, size: 16),
              ),
            ],
          ),
          const SizedBox(height: AppTheme.spacingS),
          if (!liveStations.isAvailable)
            const DataUnavailableNotice(
              title: 'Data unavailable',
              message:
                  'Live station readings are not connected yet. Real station observations will appear here once backend integration is active.',
            )
          else if (rows.isEmpty)
            const DataUnavailableNotice(
              title: 'No matching stations',
              message: 'No stations match the current State / District filter.',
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
                  DataColumn(label: Text('Station')),
                  DataColumn(label: Text('District')),
                  DataColumn(label: Text('Groundwater level')),
                  DataColumn(label: Text('Observation')),
                ],
                rows: rows.map((s) {
                  return DataRow(
                    cells: [
                      DataCell(Text(s.name)),
                      DataCell(Text('${s.district}, ${s.state}')),
                      DataCell(
                        Text('${s.latestWaterLevel.toStringAsFixed(1)} m'),
                      ),
                      DataCell(
                        Text(
                          DateFormat('dd MMM yyyy, HH:mm')
                              .format(s.lastUpdatedAt),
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

  Color _stationColor(String status) {
    switch (status.toLowerCase()) {
      case 'over-exploitation':
        return Colors.red;
      case 'critical':
        return Colors.orange;
      case 'semi critical':
        return Colors.yellow.shade700;
      case 'safe':
      case 'normal':
        return Colors.green;
      default:
        return Colors.blue;
    }
  }
}

class _MapOverlayIconBox extends StatelessWidget {
  const _MapOverlayIconBox({required this.icon});
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(6),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.12),
            blurRadius: 4,
          ),
        ],
      ),
      child: Icon(icon, size: 16, color: Colors.black87),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.circle, color: color, size: 10),
          const SizedBox(width: 6),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: Colors.black87,
                ),
          ),
        ],
      ),
    );
  }
}

class _AttentionTile extends StatelessWidget {
  const _AttentionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: theme.brightness == Brightness.dark
            ? Colors.white.withValues(alpha: 0.05)
            : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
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
        ],
      ),
    );
  }
}

class _AssessmentPill extends StatelessWidget {
  const _AssessmentPill({
    required this.icon,
    required this.text,
    required this.color,
  });

  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
