import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/dio_provider.dart';
import '../models/nwdp_models.dart';

final nwdpRemoteDataSourceProvider = Provider<NwdpRemoteDataSource>((ref) {
  return NwdpRemoteDataSource(ref.watch(dioProvider));
});

/// Centralized client for all `/api/v1/nwdp/*` endpoints and `/health`.
///
/// Uses [dioProvider] configured with `AppConfig.apiBaseUrl`. Never returns
/// fabricated fallback values when requests fail.
class NwdpRemoteDataSource {
  NwdpRemoteDataSource(this._dio);

  final Dio _dio;

  Future<bool> checkHealth() async {
    final response = await _dio.get<dynamic>('/health');
    return response.statusCode == 200;
  }

  Future<NwdpStatesResponse> fetchStates() async {
    final response = await _dio.get<dynamic>('/api/v1/nwdp/states');
    final data = response.data;
    if (response.statusCode == 200 && data is Map<String, dynamic>) {
      return NwdpStatesResponse.fromJson(data);
    }
    throw Exception('Unexpected /api/v1/nwdp/states response format');
  }

  Future<List<NwdpStation>> fetchStations(String stateName) async {
    final encodedState = Uri.encodeComponent(stateName.trim());
    final response =
        await _dio.get<dynamic>('/api/v1/nwdp/stations/$encodedState');
    final data = response.data;
    if (response.statusCode == 200 && data is Map<String, dynamic>) {
      final rawList = data['data'] as List<dynamic>? ?? const [];
      return rawList
          .whereType<Map<String, dynamic>>()
          .map(NwdpStation.fromJson)
          .toList();
    }
    throw Exception('Unexpected /api/v1/nwdp/stations response format');
  }

  Future<List<NwdpReading>> fetchReadings(String stateName) async {
    final encodedState = Uri.encodeComponent(stateName.trim());
    final response =
        await _dio.get<dynamic>('/api/v1/nwdp/readings/$encodedState');
    final data = response.data;
    if (response.statusCode == 200 && data is List<dynamic>) {
      return data
          .whereType<Map<String, dynamic>>()
          .map(NwdpReading.fromJson)
          .toList();
    }
    if (response.statusCode == 200 &&
        data is Map<String, dynamic> &&
        data['data'] is List<dynamic>) {
      return (data['data'] as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .map(NwdpReading.fromJson)
          .toList();
    }
    throw Exception('Unexpected /api/v1/nwdp/readings response format');
  }

  Future<NwdpSummary> fetchSummary(String stateName) async {
    final encodedState = Uri.encodeComponent(stateName.trim());
    final response =
        await _dio.get<dynamic>('/api/v1/nwdp/summary/$encodedState');
    final data = response.data;
    if (response.statusCode == 200 && data is Map<String, dynamic>) {
      return NwdpSummary.fromJson(data);
    }
    throw Exception('Unexpected /api/v1/nwdp/summary response format');
  }

  Future<NwdpStorageChangeResponse> fetchKeralaStorageChange({
    String? district,
  }) async {
    final trimmed = district?.trim();
    final response = await _dio.get<dynamic>(
      '/api/v1/nwdp/kerala/storage-change',
      queryParameters: trimmed != null && trimmed.isNotEmpty
          ? {'district': trimmed}
          : null,
    );
    final data = response.data;
    if (response.statusCode == 200 && data is Map<String, dynamic>) {
      return NwdpStorageChangeResponse.fromJson(data);
    }
    throw Exception(
        'Unexpected /api/v1/nwdp/kerala/storage-change response format');
  }

  Future<NwdpStatus> fetchStatus() async {
    final response = await _dio.get<dynamic>('/api/v1/nwdp/status');
    final data = response.data;
    if (response.statusCode == 200 && data is Map<String, dynamic>) {
      return NwdpStatus.fromJson(data);
    }
    throw Exception('Unexpected /api/v1/nwdp/status response format');
  }

  Future<SevenDayForecastResponse> fetchSevenDayForecast({
    required String stateName,
    required String district,
    required String stationName,
  }) async {
    try {
      final response = await _dio.get<dynamic>(
        '/api/v1/forecast/stations/7-day',
        queryParameters: {
          'state_name': stateName.trim(),
          'district': district.trim(),
          'station_name': stationName.trim(),
        },
      );
      final data = response.data;
      if (response.statusCode == 200 && data is Map<String, dynamic>) {
        return SevenDayForecastResponse.fromJson(data);
      }
      throw NwdpApiException(
        statusCode: response.statusCode,
        message: 'Unexpected /api/v1/forecast/stations/7-day response format',
      );
    } on DioException catch (e) {
      final statusCode = e.response?.statusCode;
      final body = e.response?.data;
      String message = 'Forecast request failed';
      if (body is Map<String, dynamic> && body['detail'] != null) {
        message = body['detail'].toString();
      } else if (e.message != null && e.message!.trim().isNotEmpty) {
        message = e.message!.trim();
      }
      throw NwdpApiException(statusCode: statusCode, message: message);
    }
  }
}
