import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/network/dio_provider.dart';
import '../../models/region_model.dart';
import '../nwdp_remote_data_source.dart';

part 'region_remote_data_source.g.dart';

abstract class RegionRemoteDataSource {
  Future<RegionModel> getRegionSummary(
      {required String regionType, required String regionName});
  Future<List<String>> getAvailableRegions(String regionType);
}

@riverpod
RegionRemoteDataSource regionRemoteDataSource(Ref ref) {
  final dio = ref.watch(dioProvider);
  return RegionRemoteDataSourceImpl(dio);
}

class RegionRemoteDataSourceImpl implements RegionRemoteDataSource {
  RegionRemoteDataSourceImpl(Dio dio) : _nwdp = NwdpRemoteDataSource(dio);

  final NwdpRemoteDataSource _nwdp;

  @override
  Future<RegionModel> getRegionSummary({
    required String regionType,
    required String regionName,
  }) async {
    if (regionType.toLowerCase() == 'state' && regionName.trim().isNotEmpty) {
      final summary = await _nwdp.fetchSummary(regionName.trim());
      return RegionModel(
        regionType: regionType,
        regionName: summary.state.isEmpty ? regionName : summary.state,
        stationCount: summary.totalStations,
        stationsOnline: summary.stationsWithReadings,
        percentageCritical: 0,
        percentageWarning: 0,
        percentageNormal: 0,
        overallTrend: 'unavailable',
        averageGWLevel: summary.average ?? 0.0,
        criticalDistrictsCount: 0,
        topCriticalStates: const [],
        narrativeSummary: summary.stationsWithReadings > 0
            ? '${summary.stationsWithReadings} of ${summary.totalStations} NWDP stations reporting for ${summary.state}.'
            : 'No NWDP readings cached yet for $regionName.',
      );
    }

    final status = await _nwdp.fetchStatus();
    int totalStations = 0;
    int cachedStations = 0;
    for (final entry in status.cache.values) {
      totalStations += entry.totalStations;
      cachedStations += entry.cachedStationCount;
    }

    return RegionModel(
      regionType: regionType,
      regionName: regionName,
      stationCount: totalStations,
      stationsOnline: cachedStations,
      percentageCritical: 0,
      percentageWarning: 0,
      percentageNormal: 0,
      overallTrend: 'unavailable',
      averageGWLevel: 0.0,
      criticalDistrictsCount: 0,
      topCriticalStates: const [],
      narrativeSummary: status.cache.isEmpty
          ? 'NWDP state refresh starting up.'
          : '${status.cache.length} state caches initialized ($cachedStations reporting stations).',
    );
  }

  @override
  Future<List<String>> getAvailableRegions(String regionType) async {
    if (regionType.toLowerCase() == 'state') {
      final statesRes = await _nwdp.fetchStates();
      return statesRes.states;
    }
    return const [];
  }
}
