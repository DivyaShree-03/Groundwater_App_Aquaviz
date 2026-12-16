import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/network/dio_provider.dart';
import '../../models/nwdp_models.dart';
import '../../models/station_model.dart';
import '../../models/water_level_point_model.dart';
import '../nwdp_remote_data_source.dart';

part 'station_remote_data_source.g.dart';

abstract class StationRemoteDataSource {
  Future<List<StationModel>> getStations(
      {String? state, String? district, String? status});
  Future<StationModel> getStationDetail(String stationId);
  Future<List<WaterLevelPointModel>> getStationTimeSeries(
      String stationId, DateTime from, DateTime to);
}

@riverpod
StationRemoteDataSource stationRemoteDataSource(Ref ref) {
  final dio = ref.watch(dioProvider);
  return StationRemoteDataSourceImpl(dio);
}

class StationRemoteDataSourceImpl implements StationRemoteDataSource {
  StationRemoteDataSourceImpl(Dio dio) : _nwdp = NwdpRemoteDataSource(dio);

  final NwdpRemoteDataSource _nwdp;

  @override
  Future<List<StationModel>> getStations({
    String? state,
    String? district,
    String? status,
  }) async {
    final statesToFetch = <String>[];
    if (state != null && state.trim().isNotEmpty) {
      statesToFetch.add(state.trim());
    } else {
      final cacheStatus = await _nwdp.fetchStatus();
      statesToFetch.addAll(
        cacheStatus.cache.entries
            .where((e) => e.value.cachedStationCount > 0)
            .map((e) => e.key),
      );
      if (statesToFetch.isEmpty) {
        statesToFetch.add('Kerala');
      }
    }

    final lists = await Future.wait(
      statesToFetch.map(
        (st) => _nwdp.fetchReadings(st).catchError((_) => <NwdpReading>[]),
      ),
    );

    final models = <StationModel>[];
    for (final list in lists) {
      for (final reading in list) {
        final s = reading.toStationOrNull();
        if (s == null) continue;
        if (district != null &&
            district.trim().isNotEmpty &&
            s.district.trim().toLowerCase() != district.trim().toLowerCase()) {
          continue;
        }
        if (status != null &&
            status.trim().isNotEmpty &&
            s.status.toLowerCase() != status.trim().toLowerCase()) {
          continue;
        }
        models.add(
          StationModel(
            id: s.id,
            code: s.code,
            name: s.name,
            latitude: s.latitude,
            longitude: s.longitude,
            state: s.state,
            district: s.district,
            basin: s.basin,
            status: s.status,
            lastUpdatedAt: s.lastUpdatedAt,
            latestWaterLevel: s.latestWaterLevel,
          ),
        );
      }
    }
    return models;
  }

  @override
  Future<StationModel> getStationDetail(String stationId) async {
    final all = await getStations();
    return all.firstWhere(
      (element) => element.id == stationId,
      orElse: () => throw Exception('Station $stationId not found in active NWDP cache'),
    );
  }

  @override
  Future<List<WaterLevelPointModel>> getStationTimeSeries(
      String stationId, DateTime from, DateTime to) async {
    // Only latest + previous readings exist in NWDP API (no multi-month history).
    return const [];
  }
}
