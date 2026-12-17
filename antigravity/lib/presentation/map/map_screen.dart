import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_marker_cluster/flutter_map_marker_cluster.dart';
import 'package:latlong2/latlong.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:intl/intl.dart';
import '../../core/layout/breakpoints.dart';
import '../../core/layout/content_frame.dart';
import '../../core/utils/haptic_utils.dart';
import '../../data/models/nwdp_models.dart';
import '../../data/repositories/nwdp_providers.dart';
import '../common/async_value_widget.dart';
import '../stakeholders/stakeholder_providers.dart';
// Hide the app's own MapController (map_controller.dart) so it does not
// clash with flutter_map's MapController, which is the one this screen uses.
import 'map_controller.dart' hide MapController;
import '../../domain/entities/station.dart';

// Map engine: flutter_map (open-source Leaflet equivalent) + OpenStreetMap
// tiles. No API key, no billing. Stations come from `/api/v1/nwdp/readings/{state}`
// and Kerala blocks join `assets/data/kerala_blocks.geojson` (`code`) with
// `/api/v1/nwdp/kerala/storage-change` (`block_id`).

enum _MapMode { stations, blockVolume }

class _KeralaBlock {
  const _KeralaBlock({
    required this.code,
    required this.block,
    required this.district,
    required this.category,
    required this.aquifer,
    required this.sy,
    required this.areaKm2,
    required this.rings,
  });

  final String code;
  final String block;
  final String district;
  final String category;
  final String aquifer;
  final double sy;
  final double areaKm2;
  final List<List<List<LatLng>>> rings;
}

class MapScreen extends ConsumerStatefulWidget {
  final bool showAppBar;

  const MapScreen({super.key, this.showAppBar = true});

  @override
  ConsumerState<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends ConsumerState<MapScreen> {
  // Map State
  final MapController _mapController = MapController();
  bool _mapReady = false;

  // Mode State
  _MapMode _mode = _MapMode.stations;
  bool _hasOpenedBlockMode = false;
  _KeralaBlock? _selectedBlock;

  // Filter State (null = show every station in India)
  String? _selectedState;
  String? _selectedDistrict;
  String? _selectedBlockCode;
  String? _selectedStationId;
  bool _filtersExpanded = false;

  // Block Volume State
  final LayerHitNotifier<_KeralaBlock> _blockHitNotifier = ValueNotifier(null);
  List<_KeralaBlock> _blocks = const [];
  bool _blocksLoading = true;
  String? _blocksError;

  static const LatLng _indiaCenter = LatLng(20.5937, 78.9629);
  static const double _indiaZoom = 5;
  static final LatLngBounds _keralaBounds = LatLngBounds(
    const LatLng(8.29, 74.86),
    const LatLng(12.79, 77.41),
  );

  @override
  void initState() {
    super.initState();
    _loadKeralaBlocks();
  }

  @override
  void dispose() {
    _blockHitNotifier.dispose();
    super.dispose();
  }

  Future<void> _loadKeralaBlocks() async {
    try {
      final raw = await rootBundle.loadString('assets/data/kerala_blocks.geojson');
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final features = decoded['features'] as List<dynamic>? ?? const [];

      final parsedBlocks = <_KeralaBlock>[];

      for (final item in features) {
        if (item is! Map<String, dynamic>) continue;
        final props =
            item['properties'] as Map<String, dynamic>? ?? const <String, dynamic>{};
        final geometry = item['geometry'] as Map<String, dynamic>?;
        if (geometry == null) continue;

        final code = (props['block_id'] ?? props['code'] ?? '').toString();
        final blockName =
            (props['block_name'] ?? props['block'] ?? '').toString();
        final district = (props['district'] ?? '').toString();
        final category = (props['category'] ?? '').toString();
        final aquifer = (props['aquifer'] ?? '').toString();
        final sy =
            _tryParseDouble(props['specific_yield'] ?? props['sy']) ?? 0.0;
        final areaKm2 =
            _tryParseDouble(props['area_sq_km'] ?? props['area_km2']) ?? 0.0;

        final geomType = geometry['type']?.toString();
        final coords = geometry['coordinates'];
        if (coords is! List<dynamic>) continue;

        final List<List<List<LatLng>>> rings;
        if (geomType == 'Polygon') {
          final parsedPoly = _parsePolygonRings(coords);
          rings = parsedPoly.isEmpty ? const [] : [parsedPoly];
        } else if (geomType == 'MultiPolygon') {
          rings = coords
              .whereType<List<dynamic>>()
              .map(_parsePolygonRings)
              .where((poly) => poly.isNotEmpty)
              .toList();
        } else {
          continue;
        }

        if (rings.isEmpty) continue;

        parsedBlocks.add(
          _KeralaBlock(
            code: code,
            block: blockName,
            district: district,
            category: category,
            aquifer: aquifer,
            sy: sy,
            areaKm2: areaKm2,
            rings: rings,
          ),
        );
      }

      if (!mounted) return;
      setState(() {
        _blocks = parsedBlocks;
        _blocksLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _blocksLoading = false;
        _blocksError = 'Failed to load Kerala blocks: $e';
      });
    }
  }

  double? _tryParseDouble(dynamic value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value.trim());
    return null;
  }

  List<List<LatLng>> _parsePolygonRings(List<dynamic> polygonCoords) {
    final rings = <List<LatLng>>[];
    for (final ring in polygonCoords) {
      if (ring is! List<dynamic>) continue;
      final parsed = _parseRing(ring);
      if (parsed.isNotEmpty) {
        rings.add(parsed);
      }
    }
    return rings;
  }

  List<LatLng> _parseRing(List<dynamic> ringCoords) {
    final points = <LatLng>[];
    for (final point in ringCoords) {
      if (point is! List<dynamic> || point.length < 2) continue;
      final lat = _tryParseDouble(point[1]);
      final lon = _tryParseDouble(point[0]);
      if (lat == null || lon == null || !lat.isFinite || !lon.isFinite) {
        continue;
      }
      points.add(LatLng(lat, lon));
    }
    return points;
  }

  Color _divergingVolumeColor(double dvMcm, double maxAbsDv) {
    const zeroColor = Color(0xFFF7F7F7);
    const negativeColor = Color(0xFFD32F2F);
    const positiveColor = Color(0xFF1565C0);

    final double normalized =
        maxAbsDv <= 0 ? 0.0 : (dvMcm / maxAbsDv).clamp(-1.0, 1.0);
    final Color base = normalized < 0
        ? Color.lerp(zeroColor, negativeColor, -normalized)!
        : Color.lerp(zeroColor, positiveColor, normalized)!;
    return base.withValues(alpha: 0.78);
  }

  @override
  Widget build(BuildContext context) {
    final stationsAsync = ref.watch(mapControllerProvider);
    final nwdpStatesAsync = ref.watch(nwdpStatesProvider);
    final selectedStateStationsAsync = _selectedState != null
        ? ref.watch(nwdpMapStationsProvider(_selectedState))
        : null;
    final selectedStateMetaAsync = _selectedState != null
        ? ref.watch(nwdpStationsByStateProvider(_selectedState!))
        : null;
    final storageAsync = _mode == _MapMode.blockVolume
        ? ref.watch(nwdpKeralaStorageChangeProvider(null))
        : null;

    final storageResp = storageAsync?.valueOrNull;
    final Map<String, NwdpStorageBlock> storageByCode = {
      for (final b in storageResp?.data ?? const <NwdpStorageBlock>[])
        if (b.blockId.trim().isNotEmpty) b.blockId.trim().toUpperCase(): b,
    };

    double minDv = 0.0;
    double maxDv = 0.0;
    double maxAbsDv = 0.0;
    int calculatedCount = 0;
    for (final block in _blocks) {
      final dv = storageByCode[block.code.trim().toUpperCase()]?.changeInStorageMcm;
      if (dv == null) continue;
      if (calculatedCount == 0) {
        minDv = dv;
        maxDv = dv;
      } else {
        if (dv < minDv) minDv = dv;
        if (dv > maxDv) maxDv = dv;
      }
      maxAbsDv = math.max(maxAbsDv, dv.abs());
      calculatedCount++;
    }

    final blockPolygons = <Polygon<_KeralaBlock>>[];
    for (final block in _blocks) {
      final dv = storageByCode[block.code.trim().toUpperCase()]?.changeInStorageMcm;
      final fillColor = dv == null
          ? const Color(0xFFBDBDBD).withValues(alpha: 0.65)
          : _divergingVolumeColor(dv, maxAbsDv);
      for (final polyRings in block.rings) {
        if (polyRings.isEmpty) continue;
        blockPolygons.add(
          Polygon<_KeralaBlock>(
            points: polyRings.first,
            holePointsList: polyRings.length > 1 ? polyRings.sublist(1) : null,
            color: fillColor,
            borderColor: const Color(0xFF1F2937),
            borderStrokeWidth: 1.0,
            hitValue: block,
          ),
        );
      }
    }

    final theme = Theme.of(context);
    final topControlOffset = widget.showAppBar
        ? MediaQuery.paddingOf(context).top + kToolbarHeight + 8
        : 12.0;

    return Scaffold(
      extendBodyBehindAppBar: widget.showAppBar,
      appBar: widget.showAppBar
          ? AppBar(
              title: const Text('Station Map'),
              leading: IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: () {
                  if (context.canPop()) {
                    context.pop();
                  } else {
                    context.go('/home');
                  }
                },
              ),
              backgroundColor: Colors.transparent,
              elevation: 0,
              flexibleSpace: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.7),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            )
          : null,
      body: AsyncValueWidget(
        value: stationsAsync,
        data: (stations) {
          final apiStates = nwdpStatesAsync.valueOrNull?.states ?? const <String>[];
          final stationStates = stations.map((s) => s.state).where((s) => s.trim().isNotEmpty);
          final availableStates = <String>{...apiStates, ...stationStates}.toList()..sort();

          final stateMeta =
              selectedStateMetaAsync?.valueOrNull ?? const <NwdpStation>[];
          final availableDistricts = _selectedState == null
              ? const <String>[]
              : StakeholderAnalyticsHelper.districtsFromNwdp(
                  state: _selectedState!,
                  stations: stateMeta,
                );
          final effectiveDistrict = _selectedDistrict != null &&
                  availableDistricts.contains(_selectedDistrict)
              ? _selectedDistrict
              : null;
          final districtStations = _selectedState == null
              ? const <NwdpStation>[]
              : StakeholderAnalyticsHelper.stationsForDistrict(
                  stateMeta,
                  effectiveDistrict,
                );
          final selectedStationMeta = _selectedStationId != null &&
                  districtStations.any((s) => s.id == _selectedStationId)
              ? districtStations.firstWhere((s) => s.id == _selectedStationId)
              : null;

          final List<Station> baseStateStations;
          if (_selectedState == null) {
            baseStateStations = stations;
          } else {
            final stateSpecific = selectedStateStationsAsync?.valueOrNull;
            if (stateSpecific != null && stateSpecific.isNotEmpty) {
              baseStateStations = stateSpecific;
            } else {
              baseStateStations = stations
                  .where((s) =>
                      s.state.trim().toLowerCase() ==
                      _selectedState!.trim().toLowerCase())
                  .toList();
            }
          }

          final districtFiltered = effectiveDistrict == null
              ? baseStateStations
              : baseStateStations
                  .where((s) =>
                      StakeholderAnalyticsHelper.canonicalDistrictKey(s.district) ==
                      StakeholderAnalyticsHelper.canonicalDistrictKey(
                          effectiveDistrict))
                  .toList();

          final List<Station> visibleStations;
          if (selectedStationMeta != null) {
            final match = districtFiltered
                .where((s) => s.id == selectedStationMeta.id)
                .toList();
            visibleStations = match;
          } else {
            visibleStations = districtFiltered;
          }

          return BreakpointBuilder(
            builder: (context, sizeClass) {
              final showSidePanel = _mode == _MapMode.blockVolume &&
                  _selectedBlock != null &&
                  sizeClass.isExpandedOrLarger;

              return Stack(
                children: [
                  // Map Layer (always full bleed)
                  RepaintBoundary(
                    child: FlutterMap(
                      mapController: _mapController,
                      options: MapOptions(
                        initialCenter: _indiaCenter,
                        initialZoom: _indiaZoom,
                        minZoom: 4,
                        maxZoom: 18,
                        onMapReady: () {
                          _mapReady = true;
                          if (_mode == _MapMode.blockVolume &&
                              !_hasOpenedBlockMode) {
                            _fitKeralaBoundsOnce();
                          }
                        },
                      ),
                      children: [
                        // Base map: OpenStreetMap raster tiles (free, no key).
                        TileLayer(
                          urlTemplate:
                              'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                          userAgentPackageName:
                              'in.gov.antigravity.antigravity',
                        ),

                        if (_mode == _MapMode.stations)
                          MarkerClusterLayerWidget(
                            options: MarkerClusterLayerOptions(
                              maxClusterRadius: 60,
                              size: const Size(14, 14),
                              alignment: Alignment.center,
                              padding: const EdgeInsets.all(50),
                              disableClusteringAtZoom: 8,
                              zoomToBoundsOnClick: true,
                              spiderfyCluster: false,
                              markerChildBehavior: true,
                              markers: visibleStations
                                  .map(_buildStationMarker)
                                  .toList(),
                              builder: (context, clusteredMarkers) {
                                return _buildClusterDot();
                              },
                            ),
                          ),

                        if (_mode == _MapMode.blockVolume &&
                            blockPolygons.isNotEmpty)
                          GestureDetector(
                            onTap: () {
                              final hit = _blockHitNotifier.value;
                              if (hit != null && hit.hitValues.isNotEmpty) {
                                final block = hit.hitValues.first;
                                _onBlockTapped(
                                  block,
                                  storageByCode[block.code.trim().toUpperCase()],
                                  sizeClass,
                                );
                              }
                            },
                            child: PolygonLayer<_KeralaBlock>(
                              hitNotifier: _blockHitNotifier,
                              polygons: blockPolygons,
                            ),
                          ),

                        Align(
                          alignment: Alignment.bottomRight,
                          child: SafeArea(
                            child: ColoredBox(
                              color: const Color(0x80FFFFFF),
                              child: Padding(
                                padding: const EdgeInsets.all(3),
                                child: Text(
                                  'flutter_map | © OpenStreetMap contributors',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    fontSize: 9,
                                    color: Colors.black54,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Mode Toggle + Compact Collapsible Filter Control
                  Positioned(
                    top: topControlOffset,
                    left: 16,
                    right: showSidePanel ? 416 : 16,
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 560),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _buildModeToggle(),
                            const SizedBox(height: 8),
                            _buildCollapsibleFilters(
                              context,
                              sizeClass: sizeClass,
                              availableStates: availableStates,
                              availableDistricts: availableDistricts,
                              effectiveDistrict: effectiveDistrict,
                              districtStations: districtStations,
                              selectedStationMeta: selectedStationMeta,
                              allStationsForBounds: districtFiltered,
                              storageByCode: storageByCode,
                            ),
                            if (_mode == _MapMode.blockVolume &&
                                (_blocksLoading ||
                                    (storageAsync?.isLoading ?? false)))
                              const Padding(
                                padding: EdgeInsets.only(top: 8),
                                child: Card(
                                  child: Padding(
                                    padding: EdgeInsets.symmetric(
                                        horizontal: 16, vertical: 10),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                              strokeWidth: 2),
                                        ),
                                        SizedBox(width: 10),
                                        Flexible(
                                          child: Text(
                                            'Loading Kerala block storage...',
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            if (_mode == _MapMode.blockVolume &&
                                _blocksError != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: Card(
                                  color: Colors.red.shade50,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 16, vertical: 10),
                                    child: Text(
                                      _blocksError!,
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                              color: Colors.red.shade900),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),

                  // Custom Controls (Right Side)
                  Positioned(
                    right: showSidePanel ? 416 : 16,
                    bottom: 100,
                    child: RepaintBoundary(
                      child: Column(
                        children: [
                          FloatingActionButton.small(
                            heroTag: 'zoom_in',
                            onPressed: () {
                              _zoomBy(1);
                              HapticUtils.selectionClick();
                            },
                            backgroundColor: Colors.white,
                            foregroundColor: Colors.black,
                            child: const Icon(Icons.add),
                          ).animate().scale(delay: 400.ms, duration: 300.ms),
                          const SizedBox(height: 8),
                          FloatingActionButton.small(
                            heroTag: 'zoom_out',
                            onPressed: () {
                              _zoomBy(-1);
                              HapticUtils.selectionClick();
                            },
                            backgroundColor: Colors.white,
                            foregroundColor: Colors.black,
                            child: const Icon(Icons.remove),
                          ).animate().scale(delay: 500.ms, duration: 300.ms),
                          const SizedBox(height: 16),
                          FloatingActionButton(
                            heroTag: 'my_location',
                            onPressed: () {
                              if (_mode == _MapMode.blockVolume) {
                                _fitKeralaBounds();
                              } else {
                                _mapController.move(_indiaCenter, _indiaZoom);
                              }
                              HapticUtils.mediumImpact();
                            },
                            backgroundColor: theme.colorScheme.primary,
                            child: const Icon(Icons.my_location),
                          ).animate().scale(delay: 600.ms, duration: 300.ms),
                        ],
                      ),
                    ),
                  ),

                  Positioned(
                    left: 16,
                    bottom: 32,
                    child: _mode == _MapMode.stations
                        ? _buildLegend()
                        : _buildVolumeLegend(
                            minDvMcm: minDv,
                            maxDvMcm: maxDv,
                            calculatedCount: calculatedCount,
                          ),
                  ),

                  // Docked right-hand 400dp side panel for Block Volume on expanded+
                  if (showSidePanel)
                    Positioned(
                      top: 0,
                      right: 0,
                      bottom: 0,
                      width: 400,
                      child: SafeArea(
                        left: false,
                        child: Material(
                          key: const Key('block_volume_side_panel'),
                          elevation: 8,
                          color: Colors.white,
                          child: Container(
                            decoration: BoxDecoration(
                              border: Border(
                                left: BorderSide(color: Colors.grey.shade300),
                              ),
                            ),
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.all(24),
                              child: _buildBlockDetailsContent(
                                _selectedBlock!,
                                storageByCode[
                                    _selectedBlock!.code.trim().toUpperCase()],
                                onClose: () =>
                                    setState(() => _selectedBlock = null),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildModeToggle() {
    return Card(
      color: Colors.white.withValues(alpha: 0.95),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      elevation: 4,
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: SizedBox(
          width: double.infinity,
          child: SegmentedButton<_MapMode>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment<_MapMode>(
                value: _MapMode.stations,
                label: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('Stations', maxLines: 1),
                ),
                icon: Icon(Icons.location_on_outlined, size: 18),
              ),
              ButtonSegment<_MapMode>(
                value: _MapMode.blockVolume,
                label: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('Block Volume', maxLines: 1),
                ),
                icon: Icon(Icons.layers_outlined, size: 18),
              ),
            ],
            selected: {_mode},
            onSelectionChanged: (selection) {
              final nextMode = selection.first;
              if (nextMode == _mode) return;
              HapticUtils.selectionClick();
              setState(() {
                _mode = nextMode;
                _filtersExpanded = false;
                if (nextMode == _MapMode.stations) {
                  _selectedBlock = null;
                }
              });
              if (nextMode == _MapMode.blockVolume && !_hasOpenedBlockMode) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) {
                    _fitKeralaBoundsOnce();
                  }
                });
              }
            },
          ),
        ),
      ),
    );
  }

  void _fitKeralaBoundsOnce() {
    if (_hasOpenedBlockMode || !_mapReady) return;
    _hasOpenedBlockMode = true;
    _fitKeralaBounds();
  }

  void _fitKeralaBounds() {
    if (!_mapReady) return;
    _mapController.fitCamera(
      CameraFit.bounds(
        bounds: _keralaBounds,
        padding: const EdgeInsets.all(24),
      ),
    );
  }

  void _zoomBy(double delta) {
    if (!_mapReady) return;
    final camera = _mapController.camera;
    _mapController.move(camera.center, camera.zoom + delta);
  }

  // One tappable pin per station. The color still encodes the water-level
  // status, and tapping opens the same details sheet as before.
  Marker _buildStationMarker(Station station) {
    final isHighlighted = _selectedStationId == station.id;
    return Marker(
      key: ValueKey(station.id),
      point: LatLng(station.latitude, station.longitude),
      width: isHighlighted ? 48 : 36,
      height: isHighlighted ? 48 : 36,
      // Pin tip sits on the station coordinates, not the icon center.
      alignment: Alignment.bottomCenter,
      child: GestureDetector(
        onTap: () => _showStationDetails(station),
        child: Icon(
          Icons.location_on,
          size: isHighlighted ? 46 : 36,
          color: _getStatusColor(station.status),
          shadows: [
            Shadow(
              color: isHighlighted ? Colors.black54 : Colors.black26,
              blurRadius: isHighlighted ? 8 : 4,
              offset: const Offset(0, 2),
            ),
          ],
        ),
      ),
    );
  }

  // A small plain dot shown where stations overlap when zoomed far out.
  // No count number, per the app's design.
  Widget _buildClusterDot() {
    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.8),
        border: Border.all(color: Colors.white, width: 1.5),
      ),
    );
  }

  int _activeFilterCount({
    required String? effectiveDistrict,
    required List<_KeralaBlock> keralaDistrictBlocks,
    required NwdpStation? selectedStationMeta,
  }) {
    int count = 0;
    if (_mode == _MapMode.stations && _selectedState != null) count++;
    if (effectiveDistrict != null) count++;
    final hasBlock = _selectedBlockCode != null &&
        keralaDistrictBlocks.any((b) => b.code == _selectedBlockCode);
    if (hasBlock) count++;
    if (_mode == _MapMode.stations && selectedStationMeta != null) count++;
    return count;
  }

  List<String> _blockVolumeDistricts() {
    final map = <String, String>{};
    for (final b in _blocks) {
      final key = StakeholderAnalyticsHelper.canonicalDistrictKey(b.district);
      if (key.isEmpty) continue;
      map.putIfAbsent(key, () => _toTitleCase(b.district));
    }
    final list = map.values.toList()..sort();
    return list;
  }

  String _collapsedFilterSummary({
    required WindowSizeClass sizeClass,
    required String? effectiveDistrict,
    required List<_KeralaBlock> keralaDistrictBlocks,
    required NwdpStation? selectedStationMeta,
  }) {
    final count = _activeFilterCount(
      effectiveDistrict: effectiveDistrict,
      keralaDistrictBlocks: keralaDistrictBlocks,
      selectedStationMeta: selectedStationMeta,
    );
    if (sizeClass.isCompact) {
      return count > 0 ? 'Filters ($count)' : 'Filters';
    }

    final parts = <String>[];
    if (_mode == _MapMode.stations && _selectedState != null) {
      parts.add(_selectedState!);
    }
    if (effectiveDistrict != null) {
      parts.add(_toTitleCase(effectiveDistrict));
    }
    final matchingBlock = _selectedBlockCode != null
        ? keralaDistrictBlocks
            .where((b) => b.code == _selectedBlockCode)
            .firstOrNull
        : null;
    if (_mode == _MapMode.stations && selectedStationMeta != null) {
      parts.add(
        selectedStationMeta.station.isEmpty
            ? selectedStationMeta.id
            : selectedStationMeta.station,
      );
    } else if (matchingBlock != null) {
      parts.add(_toTitleCase(matchingBlock.block));
    }

    if (parts.isEmpty) return 'Filters';
    return parts.join(' · ');
  }

  void _clearAllFilters() {
    setState(() {
      _selectedState = null;
      _selectedDistrict = null;
      _selectedBlockCode = null;
      _selectedStationId = null;
      if (_mode == _MapMode.blockVolume) {
        _selectedBlock = null;
      }
    });
    if (_mapReady) {
      if (_mode == _MapMode.blockVolume) {
        _fitKeralaBounds();
      } else {
        _mapController.move(_indiaCenter, _indiaZoom);
      }
    }
  }

  void _handleStateChanged(String? val) {
    setState(() {
      _selectedState = val;
      _selectedDistrict = null;
      _selectedBlockCode = null;
      _selectedStationId = null;
    });
    if (!_mapReady) return;
    if (val == null) {
      _mapController.move(_indiaCenter, _indiaZoom);
    } else {
      final stations = ref.read(mapControllerProvider).valueOrNull ?? [];
      _fitBounds(
        stations
            .where(
              (s) => s.state.trim().toLowerCase() == val.trim().toLowerCase(),
            )
            .toList(),
      );
    }
  }

  void _handleDistrictChanged({
    required String? nextDistrict,
    required List<Station> allStationsForBounds,
  }) {
    setState(() {
      _selectedDistrict = nextDistrict;
      _selectedBlockCode = null;
      _selectedStationId = null;
    });
    if (!_mapReady) return;
    if (_mode == _MapMode.blockVolume) {
      if (nextDistrict == null) {
        _fitKeralaBounds();
      } else {
        final targetKey =
            StakeholderAnalyticsHelper.canonicalDistrictKey(nextDistrict);
        final blocks = _blocks
            .where(
              (b) =>
                  StakeholderAnalyticsHelper.canonicalDistrictKey(b.district) ==
                  targetKey,
            )
            .toList();
        _fitBlockBounds(blocks);
      }
      return;
    }
    if (nextDistrict != null) {
      final distStations = allStationsForBounds
          .where(
            (s) =>
                StakeholderAnalyticsHelper.canonicalDistrictKey(s.district) ==
                StakeholderAnalyticsHelper.canonicalDistrictKey(nextDistrict),
          )
          .toList();
      _fitBounds(distStations);
    }
  }

  void _handleBlockChanged({
    required String? nextCode,
    required Map<String, NwdpStorageBlock> storageByCode,
    required WindowSizeClass sizeClass,
  }) {
    setState(() {
      _selectedBlockCode = nextCode;
    });
    if (_mode == _MapMode.blockVolume && nextCode != null) {
      final block = _blocks.where((b) => b.code == nextCode).firstOrNull;
      if (block != null) {
        _fitBlockBounds([block]);
        _onBlockTapped(
          block,
          storageByCode[block.code.trim().toUpperCase()],
          sizeClass,
        );
      }
    }
  }

  void _handleStationChanged({
    required String? nextId,
    required List<NwdpStation> districtStations,
    required List<Station> allStationsForBounds,
  }) {
    setState(() {
      _selectedStationId = nextId;
    });
    if (nextId != null) {
      final st = districtStations.where((s) => s.id == nextId).firstOrNull;
      if (st?.latitude != null && st?.longitude != null && _mapReady) {
        _mapController.move(LatLng(st!.latitude!, st.longitude!), 12.5);
      }
    } else if (allStationsForBounds.isNotEmpty) {
      _fitBounds(allStationsForBounds);
    }
  }

  void _fitBlockBounds(List<_KeralaBlock> blocks) {
    if (!_mapReady || blocks.isEmpty) return;
    double? minLat;
    double? maxLat;
    double? minLng;
    double? maxLng;
    for (final block in blocks) {
      for (final poly in block.rings) {
        for (final ring in poly) {
          for (final pt in ring) {
            minLat = minLat == null
                ? pt.latitude
                : math.min(minLat, pt.latitude);
            maxLat = maxLat == null
                ? pt.latitude
                : math.max(maxLat, pt.latitude);
            minLng = minLng == null
                ? pt.longitude
                : math.min(minLng, pt.longitude);
            maxLng = maxLng == null
                ? pt.longitude
                : math.max(maxLng, pt.longitude);
          }
        }
      }
    }
    if (minLat == null || maxLat == null || minLng == null || maxLng == null) {
      return;
    }
    _mapController.fitCamera(
      CameraFit.bounds(
        bounds: LatLngBounds(
          LatLng(minLat - 0.05, minLng - 0.05),
          LatLng(maxLat + 0.05, maxLng + 0.05),
        ),
        padding: const EdgeInsets.all(48),
        maxZoom: 12,
      ),
    );
  }

  Widget _buildCollapsibleFilters(
    BuildContext context, {
    required WindowSizeClass sizeClass,
    required List<String> availableStates,
    required List<String> availableDistricts,
    required String? effectiveDistrict,
    required List<NwdpStation> districtStations,
    required NwdpStation? selectedStationMeta,
    required List<Station> allStationsForBounds,
    required Map<String, NwdpStorageBlock> storageByCode,
  }) {
    final isKeralaMode =
        _mode == _MapMode.blockVolume || _selectedState?.toLowerCase() == 'kerala';
    final effectiveModeDistricts = _mode == _MapMode.blockVolume
        ? _blockVolumeDistricts()
        : availableDistricts;
    final modeEffectiveDistrict = _mode == _MapMode.blockVolume
        ? (_selectedDistrict != null &&
                effectiveModeDistricts.any(
                  (d) =>
                      StakeholderAnalyticsHelper.canonicalDistrictKey(d) ==
                      StakeholderAnalyticsHelper.canonicalDistrictKey(
                          _selectedDistrict!),
                )
            ? effectiveModeDistricts.firstWhere(
                (d) =>
                    StakeholderAnalyticsHelper.canonicalDistrictKey(d) ==
                    StakeholderAnalyticsHelper.canonicalDistrictKey(
                        _selectedDistrict!),
              )
            : null)
        : effectiveDistrict;

    final keralaDistrictBlocks = isKeralaMode
        ? _blocks
            .where(
              (b) =>
                  modeEffectiveDistrict == null ||
                  StakeholderAnalyticsHelper.canonicalDistrictKey(b.district) ==
                      StakeholderAnalyticsHelper.canonicalDistrictKey(
                          modeEffectiveDistrict),
            )
            .toList()
        : const <_KeralaBlock>[];

    final summary = _collapsedFilterSummary(
      sizeClass: sizeClass,
      effectiveDistrict: modeEffectiveDistrict,
      keralaDistrictBlocks: keralaDistrictBlocks,
      selectedStationMeta: selectedStationMeta,
    );

    if (sizeClass.isCompact || !_filtersExpanded) {
      return _buildCollapsedFilterPill(
        context,
        summary: summary,
        sizeClass: sizeClass,
        onTap: () {
          if (sizeClass.isCompact) {
            _openMobileFilterSheet(context, sizeClass: sizeClass);
          } else {
            setState(() {
              _filtersExpanded = true;
            });
          }
        },
      );
    }

    return AnimatedSize(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        child: _buildExpandedFilterPanel(
          context,
          key: const ValueKey('expanded_map_filters'),
          sizeClass: sizeClass,
          availableStates: availableStates,
          availableDistricts: effectiveModeDistricts,
          effectiveDistrict: modeEffectiveDistrict,
          keralaDistrictBlocks: keralaDistrictBlocks,
          districtStations: districtStations,
          selectedStationMeta: selectedStationMeta,
          allStationsForBounds: allStationsForBounds,
          storageByCode: storageByCode,
          onDone: () => setState(() => _filtersExpanded = false),
        ),
      ),
    );
  }

  Widget _buildCollapsedFilterPill(
    BuildContext context, {
    required String summary,
    required WindowSizeClass sizeClass,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(
        minHeight: 44,
        maxHeight: 48,
        maxWidth: 380,
      ),
      child: Material(
        color: Colors.white.withValues(alpha: 0.96),
        elevation: 2,
        shadowColor: Colors.black26,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: Colors.grey.shade300),
        ),
        child: InkWell(
          key: const Key('map_filters_collapsed_pill'),
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.filter_list,
                  size: 18,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    summary,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: Colors.black87,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                const Icon(
                  Icons.keyboard_arrow_down,
                  size: 20,
                  color: Colors.black54,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildExpandedFilterPanel(
    BuildContext context, {
    Key? key,
    required WindowSizeClass sizeClass,
    required List<String> availableStates,
    required List<String> availableDistricts,
    required String? effectiveDistrict,
    required List<_KeralaBlock> keralaDistrictBlocks,
    required List<NwdpStation> districtStations,
    required NwdpStation? selectedStationMeta,
    required List<Station> allStationsForBounds,
    required Map<String, NwdpStorageBlock> storageByCode,
    required VoidCallback onDone,
    VoidCallback? onClearOverride,
    void Function(String?)? onStateOverride,
    void Function(String?)? onDistrictOverride,
    void Function(String?)? onBlockOverride,
    void Function(String?)? onStationOverride,
    bool isBottomSheet = false,
  }) {
    final theme = Theme.of(context);
    final isKerala = _selectedState?.toLowerCase() == 'kerala';
    final showDistrict =
        _mode == _MapMode.blockVolume || _selectedState != null;
    final showBlock = _mode == _MapMode.blockVolume ||
        (_selectedState != null && isKerala);
    final showStation = _mode == _MapMode.stations && _selectedState != null;

    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(
              Icons.filter_list,
              size: 18,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Filters',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: Colors.black87,
                ),
              ),
            ),
            IconButton(
              key: const Key('map_filters_collapse_arrow'),
              icon: const Icon(Icons.keyboard_arrow_up),
              tooltip: 'Collapse filters',
              visualDensity: VisualDensity.compact,
              onPressed: onDone,
            ),
          ],
        ),
        const Divider(height: 12),
        if (_mode == _MapMode.stations) ...[
          _buildLabeledDropdown<String?>(
            context,
            label: 'State',
            value: _selectedState,
            items: [
              const DropdownMenuItem<String?>(
                value: null,
                child: Text('All States', overflow: TextOverflow.ellipsis),
              ),
              ...availableStates.map(
                (state) => DropdownMenuItem<String?>(
                  value: state,
                  child: Text(state, overflow: TextOverflow.ellipsis),
                ),
              ),
            ],
            onChanged: onStateOverride ?? _handleStateChanged,
          ),
          if (showDistrict) const SizedBox(height: 12),
        ],
        if (showDistrict) ...[
          _buildLabeledDropdown<String>(
            context,
            label: 'District',
            value: effectiveDistrict ?? '',
            items: [
              const DropdownMenuItem<String>(
                value: '',
                child: Text('All Districts', overflow: TextOverflow.ellipsis),
              ),
              ...availableDistricts.map(
                (d) => DropdownMenuItem<String>(
                  value: d,
                  child: Text(d, overflow: TextOverflow.ellipsis),
                ),
              ),
            ],
            onChanged: (val) {
              final nextDistrict = (val == null || val.isEmpty) ? null : val;
              if (onDistrictOverride != null) {
                onDistrictOverride(nextDistrict);
              } else {
                _handleDistrictChanged(
                  nextDistrict: nextDistrict,
                  allStationsForBounds: allStationsForBounds,
                );
              }
            },
          ),
        ],
        if (showBlock) ...[
          const SizedBox(height: 12),
          _buildLabeledDropdown<String>(
            context,
            label: 'Block',
            value: _selectedBlockCode != null &&
                    keralaDistrictBlocks.any((b) => b.code == _selectedBlockCode)
                ? _selectedBlockCode!
                : '',
            items: [
              const DropdownMenuItem<String>(
                value: '',
                child: Text('All Blocks', overflow: TextOverflow.ellipsis),
              ),
              ...keralaDistrictBlocks.map(
                (b) => DropdownMenuItem<String>(
                  value: b.code,
                  child: Text(
                    _toTitleCase(b.block),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
            onChanged: (val) {
              final nextCode = (val == null || val.isEmpty) ? null : val;
              if (onBlockOverride != null) {
                onBlockOverride(nextCode);
              } else {
                _handleBlockChanged(
                  nextCode: nextCode,
                  storageByCode: storageByCode,
                  sizeClass: sizeClass,
                );
              }
            },
          ),
        ],
        if (showStation) ...[
          const SizedBox(height: 12),
          _buildLabeledDropdown<String>(
            context,
            label: 'Station',
            value: selectedStationMeta?.id ?? '',
            items: [
              const DropdownMenuItem<String>(
                value: '',
                child: Text('All Stations', overflow: TextOverflow.ellipsis),
              ),
              ...districtStations.map(
                (s) => DropdownMenuItem<String>(
                  value: s.id,
                  child: Text(
                    s.station.isEmpty ? s.id : s.station,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
            onChanged: (val) {
              final nextId = (val == null || val.isEmpty) ? null : val;
              if (onStationOverride != null) {
                onStationOverride(nextId);
              } else {
                _handleStationChanged(
                  nextId: nextId,
                  districtStations: districtStations,
                  allStationsForBounds: allStationsForBounds,
                );
              }
            },
          ),
        ],
        const SizedBox(height: 14),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            TextButton(
              onPressed: onClearOverride ?? _clearAllFilters,
              child: const Text('Clear filters'),
            ),
            FilledButton(
              onPressed: onDone,
              child: const Text('Done'),
            ),
          ],
        ),
      ],
    );

    if (isBottomSheet) {
      return content;
    }

    return ConstrainedBox(
      key: key,
      constraints: const BoxConstraints(
        maxWidth: 380,
        maxHeight: 440,
      ),
      child: Material(
        color: Colors.white.withValues(alpha: 0.97),
        elevation: 4,
        shadowColor: Colors.black26,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: Colors.grey.shade300),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 10, 12, 12),
          child: content,
        ),
      ),
    );
  }

  Widget _buildLabeledDropdown<T>(
    BuildContext context, {
    required String label,
    required T value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
  }) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: theme.textTheme.labelMedium?.copyWith(
            fontWeight: FontWeight.w600,
            color: Colors.black87,
          ),
        ),
        const SizedBox(height: 4),
        Container(
          height: 42,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: Colors.grey.shade50,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.grey.shade300),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<T>(
              isExpanded: true,
              value: value,
              icon: const Icon(Icons.keyboard_arrow_down, size: 20),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: Colors.black87,
              ),
              items: items,
              onChanged: onChanged,
            ),
          ),
        ),
      ],
    );
  }

  void _openMobileFilterSheet(
    BuildContext context, {
    required WindowSizeClass sizeClass,
  }) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (sheetContext, setSheetState) {
            return Consumer(
              builder: (sheetContext, sheetRef, _) {
                final stationsAsync = sheetRef.watch(mapControllerProvider);
                final nwdpStatesAsync = sheetRef.watch(nwdpStatesProvider);
                final selectedStateStationsAsync = _selectedState != null
                    ? sheetRef.watch(nwdpMapStationsProvider(_selectedState))
                    : null;
                final selectedStateMetaAsync = _selectedState != null
                    ? sheetRef.watch(nwdpStationsByStateProvider(_selectedState!))
                    : null;
                final storageAsync = _mode == _MapMode.blockVolume
                    ? sheetRef.watch(nwdpKeralaStorageChangeProvider(null))
                    : null;

                final allStations =
                    stationsAsync.valueOrNull ?? const <Station>[];
                final apiStates =
                    nwdpStatesAsync.valueOrNull?.states ?? const <String>[];
                final stationStates = allStations
                    .map((s) => s.state)
                    .where((s) => s.trim().isNotEmpty);
                final availableStates = <String>{
                  ...apiStates,
                  ...stationStates,
                }.toList()
                  ..sort();

                final stateMeta = selectedStateMetaAsync?.valueOrNull ??
                    const <NwdpStation>[];
                final availableDistricts = _mode == _MapMode.blockVolume
                    ? _blockVolumeDistricts()
                    : (_selectedState == null
                        ? const <String>[]
                        : StakeholderAnalyticsHelper.districtsFromNwdp(
                            state: _selectedState!,
                            stations: stateMeta,
                          ));
                final effectiveDistrict = _selectedDistrict != null &&
                        availableDistricts.any(
                          (d) =>
                              StakeholderAnalyticsHelper.canonicalDistrictKey(
                                  d) ==
                              StakeholderAnalyticsHelper.canonicalDistrictKey(
                                  _selectedDistrict!),
                        )
                    ? availableDistricts.firstWhere(
                        (d) =>
                            StakeholderAnalyticsHelper.canonicalDistrictKey(
                                d) ==
                            StakeholderAnalyticsHelper.canonicalDistrictKey(
                                _selectedDistrict!),
                      )
                    : null;
                final districtStations = _selectedState == null
                    ? const <NwdpStation>[]
                    : StakeholderAnalyticsHelper.stationsForDistrict(
                        stateMeta,
                        effectiveDistrict,
                      );
                final selectedStationMeta = _selectedStationId != null &&
                        districtStations.any((s) => s.id == _selectedStationId)
                    ? districtStations
                        .firstWhere((s) => s.id == _selectedStationId)
                    : null;

                final baseStateStations = _selectedState == null
                    ? allStations
                    : ((selectedStateStationsAsync?.valueOrNull != null &&
                            selectedStateStationsAsync!.valueOrNull!.isNotEmpty)
                        ? selectedStateStationsAsync.valueOrNull!
                        : allStations
                            .where(
                              (s) =>
                                  s.state.trim().toLowerCase() ==
                                  _selectedState!.trim().toLowerCase(),
                            )
                            .toList());
                final allStationsForBounds = effectiveDistrict == null
                    ? baseStateStations
                    : baseStateStations
                        .where(
                          (s) =>
                              StakeholderAnalyticsHelper.canonicalDistrictKey(
                                  s.district) ==
                              StakeholderAnalyticsHelper.canonicalDistrictKey(
                                  effectiveDistrict),
                        )
                        .toList();

                final isKeralaMode = _mode == _MapMode.blockVolume ||
                    _selectedState?.toLowerCase() == 'kerala';
                final keralaDistrictBlocks = isKeralaMode
                    ? _blocks
                        .where(
                          (b) =>
                              effectiveDistrict == null ||
                              StakeholderAnalyticsHelper.canonicalDistrictKey(
                                      b.district) ==
                                  StakeholderAnalyticsHelper
                                      .canonicalDistrictKey(effectiveDistrict),
                        )
                        .toList()
                    : const <_KeralaBlock>[];
                final storageByCode = <String, NwdpStorageBlock>{
                  for (final b in storageAsync?.valueOrNull?.data ??
                      const <NwdpStorageBlock>[])
                    if (b.blockId.trim().isNotEmpty)
                      b.blockId.trim().toUpperCase(): b,
                };

                return SafeArea(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      16,
                      12,
                      16,
                      16 + MediaQuery.viewInsetsOf(sheetContext).bottom,
                    ),
                    child: SingleChildScrollView(
                      child: _buildExpandedFilterPanel(
                        sheetContext,
                        sizeClass: sizeClass,
                        availableStates: availableStates,
                        availableDistricts: availableDistricts,
                        effectiveDistrict: effectiveDistrict,
                        keralaDistrictBlocks: keralaDistrictBlocks,
                        districtStations: districtStations,
                        selectedStationMeta: selectedStationMeta,
                        allStationsForBounds: allStationsForBounds,
                        storageByCode: storageByCode,
                        isBottomSheet: true,
                        onClearOverride: () {
                          _clearAllFilters();
                          setSheetState(() {});
                        },
                        onStateOverride: (val) {
                          _handleStateChanged(val);
                          setSheetState(() {});
                        },
                        onDistrictOverride: (nextDistrict) {
                          _handleDistrictChanged(
                            nextDistrict: nextDistrict,
                            allStationsForBounds: allStationsForBounds,
                          );
                          setSheetState(() {});
                        },
                        onBlockOverride: (nextCode) {
                          _handleBlockChanged(
                            nextCode: nextCode,
                            storageByCode: storageByCode,
                            sizeClass: sizeClass,
                          );
                          setSheetState(() {});
                        },
                        onStationOverride: (nextId) {
                          _handleStationChanged(
                            nextId: nextId,
                            districtStations: districtStations,
                            allStationsForBounds: allStationsForBounds,
                          );
                          setSheetState(() {});
                        },
                        onDone: () => Navigator.of(sheetContext).pop(),
                      ),
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  void _showStationDetails(Station station) {
    final textTheme = Theme.of(context).textTheme;
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => SingleChildScrollView(
        child: Container(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  CircleAvatar(
                    backgroundColor:
                        _getStatusColor(station.status).withValues(alpha: 0.2),
                    child: Icon(Icons.water_drop,
                        color: _getStatusColor(station.status)),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          station.name,
                          style: textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        Text(
                          'ID: ${station.code}',
                          style: textTheme.bodySmall?.copyWith(
                            color: Colors.grey,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Chip(
                    label: Text(
                      station.status.toUpperCase(),
                      style: textTheme.labelSmall?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    backgroundColor: _getStatusColor(station.status),
                    padding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
              const Divider(height: 30),

              // Daily Calendar-Day Observations (Today & Yesterday) fetched lazily
              _StationDayPairSection(station: station),
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                    color: Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.grey.shade300)),
                child: Row(
                  children: [
                    Icon(Icons.location_city,
                        color: Colors.blueGrey.shade400, size: 20),
                    const SizedBox(width: 12),
                    Text(
                      'District: ',
                      style: textTheme.bodyMedium
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    Text(station.district, style: textTheme.bodyMedium),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                    color: Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.grey.shade300)),
                child: Row(
                  children: [
                    Icon(Icons.map, color: Colors.blueGrey.shade400, size: 20),
                    const SizedBox(width: 12),
                    Text(
                      'State: ',
                      style: textTheme.bodyMedium
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    Text(station.state, style: textTheme.bodyMedium),
                  ],
                ),
              ),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }

  void _onBlockTapped(
    _KeralaBlock block,
    NwdpStorageBlock? storage,
    WindowSizeClass sizeClass,
  ) {
    if (sizeClass.isExpandedOrLarger) {
      setState(() {
        _selectedBlock = block;
      });
      return;
    }

    setState(() {
      _selectedBlock = null;
    });
    _showBlockBottomSheet(block, storage);
  }

  void _showBlockBottomSheet(
    _KeralaBlock block,
    NwdpStorageBlock? storage,
  ) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: _buildBlockDetailsContent(block, storage),
        ),
      ),
    );
  }

  Widget _buildBlockDetailsContent(
    _KeralaBlock block,
    NwdpStorageBlock? storage, {
    VoidCallback? onClose,
  }) {
    final textTheme = Theme.of(context).textTheme;
    final displayName = _toTitleCase(block.block);
    final displayDistrict = _toTitleCase(block.district);
    final double? dvMcm = storage?.changeInStorageMcm;
    final double? dh = storage?.meanLevelChangeM;
    final summary = _buildVolumeSentence(displayName, dvMcm);
    final categoryColor = _getStatusColor(block.category);
    final dhSign = dh != null && dh > 0 ? '+' : '';
    final dvSign = dvMcm != null && dvMcm > 0 ? '+' : '';
    final Color bannerAccent = dvMcm == null
        ? Colors.grey.shade700
        : (dvMcm < 0 ? const Color(0xFFD32F2F) : const Color(0xFF1565C0));

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            CircleAvatar(
              backgroundColor: categoryColor.withValues(alpha: 0.2),
              child: Icon(Icons.water_drop, color: categoryColor),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    displayName,
                    style: textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  Text(
                    '$displayDistrict District',
                    style: textTheme.bodySmall?.copyWith(color: Colors.grey),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Chip(
              label: Text(
                block.category.toUpperCase(),
                style: textTheme.labelSmall?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
              backgroundColor: categoryColor,
              padding: EdgeInsets.zero,
              visualDensity: VisualDensity.compact,
            ),
            if (onClose != null) ...[
              const SizedBox(width: 4),
              IconButton(
                icon: const Icon(Icons.close),
                tooltip: 'Close panel',
                onPressed: onClose,
              ),
            ],
          ],
        ),
        const SizedBox(height: 16),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: bannerAccent.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: bannerAccent.withValues(alpha: 0.25),
            ),
          ),
          child: ReadableText(
            child: Text(
              summary,
              style: textTheme.bodyLarge?.copyWith(
                fontWeight: FontWeight.w600,
                color: Colors.black87,
              ),
            ),
          ),
        ),
        const Divider(height: 28),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            Expanded(
              child: _detailItem(
                Icons.waves,
                'Change in Volume',
                dvMcm != null
                    ? '$dvSign${dvMcm.toStringAsFixed(2)} MCM'
                    : 'No calculation',
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _detailItem(
                Icons.height,
                'Water Level (dh)',
                dh != null
                    ? '$dhSign${dh.toStringAsFixed(2)} m'
                    : 'No calculation',
              ),
            ),
          ],
        ),
        if (storage != null) ...[
          const SizedBox(height: 12),
          Text(
            'Stations: ${storage.stationCount}'
            '${storage.rawLatestObservation != null ? ' • Latest obs: ${storage.rawLatestObservation}' : ''}',
            style: textTheme.bodySmall?.copyWith(color: Colors.grey.shade700),
          ),
        ],
        const SizedBox(height: 16),
      ],
    );
  }

  String _buildVolumeSentence(String displayName, double? dvMcm) {
    if (dvMcm == null) {
      return '$displayName has no storage calculation available';
    }
    final absVal = dvMcm.abs();
    if (absVal < 0.05) {
      return '$displayName had almost no volume change';
    }
    final formatted = absVal >= 1
        ? '${absVal.round()} MCM'
        : '${absVal.toStringAsFixed(2)} MCM';
    if (dvMcm < 0) {
      return '$displayName lost about $formatted';
    }
    return '$displayName gained about $formatted';
  }

  String _toTitleCase(String input) {
    return input
        .trim()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .map((word) =>
            word[0].toUpperCase() + word.substring(1).toLowerCase())
        .join(' ');
  }

  Widget _detailItem(IconData icon, String label, String value) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      children: [
        Icon(icon, size: 28, color: Theme.of(context).primaryColor),
        const SizedBox(height: 4),
        Text(
          value,
          textAlign: TextAlign.center,
          style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
        ),
        Text(
          label,
          textAlign: TextAlign.center,
          style: textTheme.bodySmall?.copyWith(color: Colors.grey),
        ),
      ],
    );
  }

  Color _getStatusColor(String status) {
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

  Widget _buildLegend() {
    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 5, sigmaY: 5),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.8),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.5),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.1),
                  blurRadius: 8,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Water Levels',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: Colors.black87,
                      ),
                ),
                const SizedBox(height: 8),
                _buildLegendItem('Safe', Colors.green),
                const SizedBox(height: 4),
                _buildLegendItem('Semi Critical', Colors.yellow.shade700),
                const SizedBox(height: 4),
                _buildLegendItem('Critical', Colors.orange),
                const SizedBox(height: 4),
                _buildLegendItem('Over-Exploited', Colors.red),
              ],
            ),
          ),
        ),
      ),
    ).animate().slideY(
        begin: 1, end: 0, duration: 500.ms, curve: Curves.easeOutBack);
  }

  Widget _buildVolumeLegend({
    required double minDvMcm,
    required double maxDvMcm,
    required int calculatedCount,
  }) {
    final textTheme = Theme.of(context).textTheme;
    final hasCalc = calculatedCount > 0;
    final minLabel = hasCalc ? minDvMcm.toStringAsFixed(2) : '—';
    final maxLabel = hasCalc
        ? '${maxDvMcm >= 0 ? '+' : ''}${maxDvMcm.toStringAsFixed(2)}'
        : '—';

    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 5, sigmaY: 5),
          child: Container(
            width: 205,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.88),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.5),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.1),
                  blurRadius: 8,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Volume Change (MCM)',
                  style: textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: Colors.black87,
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  height: 12,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Colors.black26, width: 0.5),
                    gradient: const LinearGradient(
                      colors: [
                        Color(0xFFD32F2F),
                        Color(0xFFF7F7F7),
                        Color(0xFF1565C0),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      minLabel,
                      style: textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: Colors.black87,
                      ),
                    ),
                    Text(
                      '0',
                      style: textTheme.labelSmall?.copyWith(
                        color: Colors.black54,
                      ),
                    ),
                    Text(
                      maxLabel,
                      style: textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: Colors.black87,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: const Color(0xFFBDBDBD),
                        borderRadius: BorderRadius.circular(2),
                        border: Border.all(color: Colors.black38, width: 0.5),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'No calculation',
                      style: textTheme.labelSmall?.copyWith(
                        fontSize: 10,
                        color: Colors.black54,
                      ),
                    ),
                  ],
                ),
                if (_blocks.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    hasCalc
                        ? '${_blocks.length} Kerala blocks ($calculatedCount calc)'
                        : '${_blocks.length} Kerala blocks',
                    style: textTheme.labelSmall?.copyWith(
                      fontSize: 10,
                      color: Colors.black54,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    ).animate().slideY(
        begin: 1, end: 0, duration: 500.ms, curve: Curves.easeOutBack);
  }

  Widget _buildLegendItem(String label, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.circle, color: color, size: 12),
        const SizedBox(width: 4),
        Text(
          label,
          style: Theme.of(context)
              .textTheme
              .bodySmall
              ?.copyWith(color: Colors.black),
        ),
      ],
    );
  }

  void _fitBounds(List<Station> stations) {
    if (stations.isEmpty || !_mapReady) return;
    double minLat = stations.first.latitude;
    double maxLat = stations.first.latitude;
    double minLng = stations.first.longitude;
    double maxLng = stations.first.longitude;

    for (final station in stations) {
      if (station.latitude < minLat) minLat = station.latitude;
      if (station.latitude > maxLat) maxLat = station.latitude;
      if (station.longitude < minLng) minLng = station.longitude;
      if (station.longitude > maxLng) maxLng = station.longitude;
    }

    _mapController.fitCamera(
      CameraFit.bounds(
        bounds: LatLngBounds(
          LatLng(minLat - 0.5, minLng - 0.5),
          LatLng(maxLat + 0.5, maxLng + 0.5),
        ),
        padding: const EdgeInsets.all(60),
        maxZoom: 12,
      ),
    );
  }
}

/// Lazily fetches calendar-day TODAY and YESTERDAY raw observations when a
/// station marker popup is opened, never during initial map marker loading.
class _StationDayPairSection extends ConsumerWidget {
  const _StationDayPairSection({required this.station});

  final Station station;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canFetch =
        station.state.trim().isNotEmpty && station.id.trim().isNotEmpty;
    final asyncDayPair = canFetch
        ? ref.watch(
            stationDayPairProvider(
              (stateName: station.state, stationId: station.id),
            ),
          )
        : null;

    if (asyncDayPair == null) {
      return const Row(
        children: [
          Expanded(child: _DayObservationCard(label: 'TODAY')),
          SizedBox(width: 12),
          Expanded(child: _DayObservationCard(label: 'YESTERDAY')),
        ],
      );
    }

    return asyncDayPair.when(
      loading: () => const Row(
        children: [
          Expanded(child: _DayObservationCard.loading(label: 'TODAY')),
          SizedBox(width: 12),
          Expanded(child: _DayObservationCard.loading(label: 'YESTERDAY')),
        ],
      ),
      error: (_, __) => const Row(
        children: [
          Expanded(child: _DayObservationCard(label: 'TODAY')),
          SizedBox(width: 12),
          Expanded(child: _DayObservationCard(label: 'YESTERDAY')),
        ],
      ),
      data: (pair) => Row(
        children: [
          Expanded(
            child: _DayObservationCard(
              label: 'TODAY',
              observation: pair.today,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _DayObservationCard(
              label: 'YESTERDAY',
              observation: pair.yesterday,
            ),
          ),
        ],
      ),
    );
  }
}

class _DayObservationCard extends StatelessWidget {
  const _DayObservationCard({
    required this.label,
    this.observation,
  }) : isLoading = false;

  const _DayObservationCard.loading({
    required this.label,
  })  : observation = null,
        isLoading = true;

  final String label;
  final StationDailyObservation? observation;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final obs = observation;

    final String levelText;
    final String timeText;
    if (isLoading) {
      levelText = 'Loading...';
      timeText = 'Fetching observation';
    } else if (obs != null) {
      levelText = '${obs.gwl.toStringAsFixed(2)} m';
      timeText = obs.timestamp != null
          ? DateFormat('dd MMM yyyy · HH:mm').format(obs.timestamp!)
          : obs.rawTimestamp;
    } else {
      levelText = '—';
      timeText = 'No observation available';
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.blueGrey.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.bold,
              letterSpacing: 0.6,
              color: Colors.blueGrey.shade700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            levelText,
            style: textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
              color: obs != null ? Colors.black87 : Colors.grey.shade700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            timeText,
            style: textTheme.bodySmall?.copyWith(
              color: Colors.grey.shade700,
            ),
          ),
        ],
      ),
    );
  }
}
