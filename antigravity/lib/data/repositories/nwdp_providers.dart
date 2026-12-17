import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/station.dart';
import '../datasources/nwdp_remote_data_source.dart';
import '../models/nwdp_models.dart';

/// Reads the 36 states/UTs from `GET /api/v1/nwdp/states`.
final nwdpStatesProvider = FutureProvider<NwdpStatesResponse>((ref) async {
  return ref.watch(nwdpRemoteDataSourceProvider).fetchStates();
});

/// Reads the backend scheduler cache state from `GET /api/v1/nwdp/status`.
final nwdpStatusProvider = FutureProvider<NwdpStatus>((ref) async {
  return ref.watch(nwdpRemoteDataSourceProvider).fetchStatus();
});

bool _isAllStates(String stateName) =>
    stateName.trim().toLowerCase() == 'all states';

Future<List<NwdpReading>> _fetchAllCachedReadings(
  NwdpRemoteDataSource ds,
  NwdpStatus status,
) async {
  final cachedStates = status.cache.entries
      .where((e) => e.value.cachedStationCount > 0)
      .map((e) => e.key)
      .toList();

  if (cachedStates.isEmpty) {
    return ds.fetchReadings('Kerala').catchError((_) => <NwdpReading>[]);
  }

  final lists = await Future.wait(
    cachedStates
        .map((st) => ds.fetchReadings(st).catchError((_) => <NwdpReading>[])),
  );
  return [for (final list in lists) ...list];
}

/// Reads station metadata for a state from `GET /api/v1/nwdp/stations/{state}`.
/// Returns an empty list for `'All States'` so district/station dropdowns stay
/// scoped until a specific state is chosen.
final nwdpStationsByStateProvider =
    FutureProvider.family<List<NwdpStation>, String>((ref, stateName) async {
  if (_isAllStates(stateName)) return const <NwdpStation>[];
  return ref.watch(nwdpRemoteDataSourceProvider).fetchStations(stateName);
});

/// Reads latest + previous readings for a state from
/// `GET /api/v1/nwdp/readings/{state}` (or across cached states for `'All States'`).
final nwdpReadingsByStateProvider =
    FutureProvider.family<List<NwdpReading>, String>((ref, stateName) async {
  final ds = ref.watch(nwdpRemoteDataSourceProvider);
  if (_isAllStates(stateName)) {
    final status = await ds.fetchStatus().catchError(
          (_) => const NwdpStatus(source: 'NWDP', cache: {}),
        );
    return _fetchAllCachedReadings(ds, status);
  }
  return ds.fetchReadings(stateName);
});

/// Reads state-level summary statistics from `GET /api/v1/nwdp/summary/{state}`
/// or aggregates active caches for `'All States'`.
final nwdpSummaryByStateProvider =
    FutureProvider.family<NwdpSummary, String>((ref, stateName) async {
  if (_isAllStates(stateName)) {
    final status = await ref.watch(nwdpStatusProvider.future).catchError(
          (_) => const NwdpStatus(source: 'NWDP', cache: {}),
        );
    final readingsState =
        await ref.watch(nwdpStateReadingsWithStatusProvider(stateName).future);

    int totalStations = 0;
    for (final entry in status.cache.values) {
      totalStations += entry.totalStations;
    }

    final validGwl = <double>[];
    int reportingStations = 0;
    for (final r in readingsState.readings) {
      final gwl = r.latest?.gwl;
      if (gwl != null) {
        reportingStations++;
        if (gwl.isFinite && gwl >= -50 && gwl <= 1) {
          validGwl.add(gwl);
        }
      }
    }

    if (totalStations < reportingStations) {
      totalStations = reportingStations;
    }
    final missingStations =
        (totalStations - reportingStations).clamp(0, totalStations);

    double? avg;
    double? minGwl;
    double? maxGwl;
    if (validGwl.isNotEmpty) {
      avg = validGwl.reduce((a, b) => a + b) / validGwl.length;
      minGwl = validGwl.reduce((a, b) => a < b ? a : b);
      maxGwl = validGwl.reduce((a, b) => a > b ? a : b);
    }

    return NwdpSummary(
      source: 'NWDP',
      state: 'All States',
      totalStations: totalStations,
      stationsWithReadings: reportingStations,
      stationsWithoutReadings: missingStations,
      average: avg,
      minimum: minGwl,
      maximum: maxGwl,
    );
  }
  return ref.watch(nwdpRemoteDataSourceProvider).fetchSummary(stateName);
});

/// Reads Kerala block storage-change calculations from
/// `GET /api/v1/nwdp/kerala/storage-change` with optional `district` filter.
final nwdpKeralaStorageChangeProvider =
    FutureProvider.family<NwdpStorageChangeResponse, String?>(
        (ref, district) async {
  return ref
      .watch(nwdpRemoteDataSourceProvider)
      .fetchKeralaStorageChange(district: district);
});

/// Combines readings and `/status` cache metadata for a state so UI widgets
/// can distinguish backend cold-start refresh pending vs genuine empty vs ready.
class NwdpStateReadingsState {
  const NwdpStateReadingsState({
    required this.stateName,
    required this.readings,
    this.cacheStatus,
    this.isRefreshPending = false,
  });

  final String stateName;
  final List<NwdpReading> readings;
  final NwdpStateCacheStatus? cacheStatus;
  final bool isRefreshPending;
}

final nwdpStateReadingsWithStatusProvider =
    FutureProvider.family<NwdpStateReadingsState, String>(
        (ref, stateName) async {
  final ds = ref.watch(nwdpRemoteDataSourceProvider);
  if (_isAllStates(stateName)) {
    final status = await ds.fetchStatus().catchError(
          (_) => const NwdpStatus(source: 'NWDP', cache: {}),
        );
    final readings = await _fetchAllCachedReadings(ds, status);
    return NwdpStateReadingsState(
      stateName: stateName,
      readings: readings,
      isRefreshPending: readings.isEmpty && status.cache.isEmpty,
    );
  }

  final results = await Future.wait<dynamic>([
    ds.fetchReadings(stateName),
    ds.fetchStatus().catchError(
          (_) => const NwdpStatus(source: 'NWDP', cache: {}),
        ),
  ]);
  final readings = results[0] as List<NwdpReading>;
  final status = results[1] as NwdpStatus;
  final stateCache = status.statusForState(stateName);
  return NwdpStateReadingsState(
    stateName: stateName,
    readings: readings,
    cacheStatus: stateCache,
    isRefreshPending: readings.isEmpty && status.isRefreshPendingFor(stateName),
  );
});

/// Fetches live station markers from `/api/v1/nwdp/readings/{state}` for either
/// a chosen [stateName] or across all states currently cached in `/status`.
final nwdpMapStationsProvider =
    FutureProvider.family<List<Station>, String?>((ref, stateName) async {
  final ds = ref.watch(nwdpRemoteDataSourceProvider);
  if (stateName != null && stateName.trim().isNotEmpty) {
    final readings = await ds.fetchReadings(stateName.trim());
    return readings
        .map((r) => r.toStationOrNull())
        .whereType<Station>()
        .toList();
  }

  final status = await ds.fetchStatus();
  final cachedStates = status.cache.entries
      .where((e) => e.value.cachedStationCount > 0)
      .map((e) => e.key)
      .toList();

  if (cachedStates.isEmpty) {
    // Attempt Kerala as primary default if no states are cached yet.
    final readings = await ds.fetchReadings('Kerala');
    return readings
        .map((r) => r.toStationOrNull())
        .whereType<Station>()
        .toList();
  }

  final lists = await Future.wait(
    cachedStates.map((st) => ds.fetchReadings(st).catchError((_) => <NwdpReading>[])),
  );
  final stations = <Station>[];
  for (final list in lists) {
    for (final reading in list) {
      final station = reading.toStationOrNull();
      if (station != null) stations.add(station);
    }
  }
  return stations;
});

typedef ForecastStationQuery = ({
  String stateName,
  String district,
  String stationName,
});

/// Reads the 7-day groundwater persistence forecast and historical daily
/// `actual_data` from `GET /api/v1/forecast/stations/7-day`.
final sevenDayForecastProvider =
    FutureProvider.family<SevenDayForecastResponse, ForecastStationQuery>(
        (ref, query) async {
  return ref.watch(nwdpRemoteDataSourceProvider).fetchSevenDayForecast(
        stateName: query.stateName,
        district: query.district,
        stationName: query.stationName,
      );
});

/// Reads the 30-day XGBoost groundwater forecast and historical daily
/// `actual_data` from `GET /api/v1/forecast/stations/30-day`.
final thirtyDayForecastProvider =
    FutureProvider.family<ThirtyDayForecastResponse, ForecastStationQuery>(
        (ref, query) async {
  return ref.watch(nwdpRemoteDataSourceProvider).fetchThirtyDayForecast(
        stateName: query.stateName,
        district: query.district,
        stationName: query.stationName,
      );
});

typedef StationDayPairQuery = ({
  String stateName,
  String stationId,
});

/// Lazily reads exact calendar-day Today & Yesterday observations for a
/// clicked map station from `GET /api/v1/nwdp/station-observations/day-pair`.
final stationDayPairProvider =
    FutureProvider.family<StationDayPairResponse, StationDayPairQuery>(
        (ref, query) async {
  return ref.watch(nwdpRemoteDataSourceProvider).fetchStationDayPair(
        stateName: query.stateName,
        stationId: query.stationId,
      );
});

typedef CropGuidanceQuery = ({
  String stateName,
  String district,
  int month,
});

/// Reads district-level groundwater crop recommendations from
/// `GET /api/v1/crop-guidance/recommendations`. Keyed strictly by State,
/// District, and current calendar Month (never Block or Station).
final cropGuidanceProvider =
    FutureProvider.family<CropGuidanceResponse, CropGuidanceQuery>(
        (ref, query) async {
  return ref.watch(nwdpRemoteDataSourceProvider).fetchCropGuidance(
        stateName: query.stateName,
        district: query.district,
        month: query.month,
      );
});
