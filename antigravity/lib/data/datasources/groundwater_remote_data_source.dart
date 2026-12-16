import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/config/app_config.dart';
import '../../core/network/dio_provider.dart';
import '../models/nwdp_models.dart';
import '../models/station_model.dart';
import 'nwdp_remote_data_source.dart';

part 'groundwater_remote_data_source.g.dart';

@riverpod
GroundwaterRemoteDataSource groundwaterRemoteDataSource(
    GroundwaterRemoteDataSourceRef ref) {
  final dio = ref.watch(dioProvider);
  return GroundwaterRemoteDataSource(dio);
}

class LiveStationsResult {
  const LiveStationsResult({
    required this.stations,
    required this.isAvailable,
    this.errorMessage,
    this.isRefreshPending = false,
  });

  final List<StationModel> stations;
  final bool isAvailable;
  final String? errorMessage;
  final bool isRefreshPending;
}

class RechargeEstimationResult {
  const RechargeEstimationResult({
    required this.isAvailable,
    this.rechargeRate,
    this.unit,
    this.status,
    this.errorMessage,
  });

  final bool isAvailable;
  final double? rechargeRate;
  final String? unit;
  final String? status;
  final String? errorMessage;
}

/// Live groundwater data source backed exclusively by `/api/v1/nwdp/*` on
/// [AppConfig.apiBaseUrl]. Legacy ngrok/trend/recharge/alerts calls and all
/// mock fallbacks have been removed.
class GroundwaterRemoteDataSource {
  final NwdpRemoteDataSource _nwdp;

  static String get baseUrl => AppConfig.apiBaseUrl;

  GroundwaterRemoteDataSource(Dio dio) : _nwdp = NwdpRemoteDataSource(dio);

  Future<LiveStationsResult> fetchLiveStations({String? stateName}) async {
    try {
      if (stateName != null && stateName.trim().isNotEmpty) {
        final targetState = stateName.trim();
        final readings = await _nwdp.fetchReadings(targetState);
        final stations = _mapReadingsToModels(readings);
        if (stations.isEmpty) {
          final status = await _nwdp.fetchStatus().catchError(
                (_) => const NwdpStatus(source: 'NWDP', cache: {}),
              );
          final pending = status.isRefreshPendingFor(targetState);
          return LiveStationsResult(
            stations: const [],
            isAvailable: true,
            isRefreshPending: pending,
          );
        }
        return LiveStationsResult(stations: stations, isAvailable: true);
      }

      final status = await _nwdp.fetchStatus();
      final cachedStates = status.cache.entries
          .where((e) => e.value.cachedStationCount > 0)
          .map((e) => e.key)
          .toList();

      if (cachedStates.isEmpty) {
        final readings = await _nwdp.fetchReadings('Kerala');
        final stations = _mapReadingsToModels(readings);
        return LiveStationsResult(
          stations: stations,
          isAvailable: true,
          isRefreshPending:
              stations.isEmpty && status.isRefreshPendingFor('Kerala'),
        );
      }

      final readingsLists = await Future.wait(
        cachedStates.map(
          (state) => _nwdp.fetchReadings(state).catchError((_) => <NwdpReading>[]),
        ),
      );

      final stations = <StationModel>[];
      for (final readings in readingsLists) {
        stations.addAll(_mapReadingsToModels(readings));
      }
      return LiveStationsResult(stations: stations, isAvailable: true);
    } catch (e) {
      if (kDebugMode) print('Live Stations NWDP Error: $e');
      return const LiveStationsResult(
        stations: [],
        isAvailable: false,
        errorMessage: 'Backend/API unavailable',
      );
    }
  }

  List<StationModel> _mapReadingsToModels(List<NwdpReading> readings) {
    final models = <StationModel>[];
    for (final r in readings) {
      final station = r.toStationOrNull();
      if (station == null) continue;
      models.add(
        StationModel(
          id: station.id,
          code: station.code,
          name: station.name,
          latitude: station.latitude,
          longitude: station.longitude,
          state: station.state,
          district: station.district,
          basin: station.basin,
          status: station.status,
          lastUpdatedAt: station.lastUpdatedAt,
          latestWaterLevel: station.latestWaterLevel,
        ),
      );
    }
    return models;
  }

  /// Provisional HGB recharge endpoint is not present in the current backend.
  Future<RechargeEstimationResult> fetchProvisionalRecharge({
    String? state,
    String? district,
  }) async {
    return const RechargeEstimationResult(
      isAvailable: false,
      errorMessage: 'Recharge endpoint not available in current backend',
    );
  }

  Future<List<StationModel>> getStations() async {
    final res = await fetchLiveStations();
    if (!res.isAvailable) {
      throw Exception(res.errorMessage ?? 'NWDP backend unavailable');
    }
    return res.stations;
  }

  Future<Map<String, List<String>>> getLocations() async {
    try {
      final statesRes = await _nwdp.fetchStates();
      return {for (final state in statesRes.states) state: const []};
    } catch (e) {
      if (kDebugMode) print('Locations Error: $e');
      return {};
    }
  }
}
