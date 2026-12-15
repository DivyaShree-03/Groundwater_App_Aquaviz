import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'dart:typed_data';
import '../../core/errors/exceptions.dart';
import '../models/station_model.dart';
import 'package:flutter/foundation.dart';

part 'groundwater_remote_data_source.g.dart';

@riverpod
GroundwaterRemoteDataSource groundwaterRemoteDataSource(GroundwaterRemoteDataSourceRef ref) {
  return GroundwaterRemoteDataSource(Dio());
}

class LiveStationsResult {
  const LiveStationsResult({
    required this.stations,
    required this.isAvailable,
    this.errorMessage,
  });

  final List<StationModel> stations;
  final bool isAvailable;
  final String? errorMessage;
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

class GroundwaterRemoteDataSource {
  final Dio _dio;
  static const String _baseUrl = 'https://uncooperative-unlexicographically-mikayla.ngrok-free.dev';
  
  // Simple in-memory cache
  final Map<String, List<StationModel>> _cache = {};
  bool _lastStationsUsedFallback = false;

  GroundwaterRemoteDataSource(Dio dio) : _dio = dio {
    // Add ngrok header to bypass browser warning
    _dio.options.headers['ngrok-skip-browser-warning'] = 'true';
  }

  /// Exposes the base URL so authenticated/ngrok-header image requests can
  /// reuse the same endpoint configuration.
  static String get baseUrl => _baseUrl;

  /// Strict live station fetch without silent mock fallback.
  /// When the backend is unreachable or returns an error, [isAvailable] is
  /// `false` and [stations] is empty so callers can show an unavailable state.
  Future<LiveStationsResult> fetchLiveStations() async {
    if (_cache.containsKey('all') && !_lastStationsUsedFallback) {
      return LiveStationsResult(stations: _cache['all']!, isAvailable: true);
    }

    try {
      final response = await _dio.get('$_baseUrl/groundwater/all');

      if (response.statusCode == 200) {
        final data = response.data;
        if (data is Map<String, dynamic> && data.containsKey('data')) {
          final List<dynamic> stationsJson = data['data'];
          final stations = stationsJson
              .map((json) => _mapJsonToModel(json as Map<String, dynamic>))
              .toList();

          _cache['all'] = stations;
          _lastStationsUsedFallback = false;
          return LiveStationsResult(stations: stations, isAvailable: true);
        }
        return const LiveStationsResult(
          stations: [],
          isAvailable: false,
          errorMessage: 'Unexpected station payload format',
        );
      }
      return LiveStationsResult(
        stations: const [],
        isAvailable: false,
        errorMessage: 'Station service returned HTTP ${response.statusCode}',
      );
    } catch (e) {
      if (kDebugMode) print('Live Stations API Error: $e');
      return const LiveStationsResult(
        stations: [],
        isAvailable: false,
        errorMessage: 'Live station telemetry unavailable',
      );
    }
  }

  /// Strict provisional/model-derived recharge fetch (`POST /recharge`) without
  /// silent mock fallback.
  Future<RechargeEstimationResult> fetchProvisionalRecharge({
    String? state,
    String? district,
  }) async {
    try {
      final payload = <String, dynamic>{};
      if (state != null && state.isNotEmpty) payload['state'] = state;
      if (district != null && district.isNotEmpty) payload['district'] = district;

      final response = await _dio.post(
        '$_baseUrl/recharge',
        data: payload,
      );

      if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
        final map = response.data as Map<String, dynamic>;
        final rawRate = map['recharge_rate'];
        final rate = rawRate is num
            ? rawRate.toDouble()
            : double.tryParse(rawRate?.toString() ?? '');
        if (rate == null) {
          return const RechargeEstimationResult(
            isAvailable: false,
            errorMessage: 'Recharge estimate missing from response',
          );
        }
        return RechargeEstimationResult(
          isAvailable: true,
          rechargeRate: rate,
          unit: map['unit']?.toString(),
          status: map['status']?.toString(),
        );
      }
      return RechargeEstimationResult(
        isAvailable: false,
        errorMessage: 'Recharge service returned HTTP ${response.statusCode}',
      );
    } catch (e) {
      if (kDebugMode) print('Recharge API Error: $e');
      return const RechargeEstimationResult(
        isAvailable: false,
        errorMessage: 'Provisional recharge service unavailable',
      );
    }
  }

  Future<List<StationModel>> getStations() async {
    // Check cache first (for 'all' request)
    if (_cache.containsKey('all')) {
      return _cache['all']!;
    }

    try {
      final response = await _dio.get('$_baseUrl/groundwater/all');

      if (response.statusCode == 200) {
        final data = response.data;
        if (data is Map<String, dynamic> && data.containsKey('data')) {
          final List<dynamic> stationsJson = data['data'];
          final stations = stationsJson.map((json) => _mapJsonToModel(json as Map<String, dynamic>)).toList();
          
          _cache['all'] = stations;
          _lastStationsUsedFallback = false;
          return stations;
        } else {
          throw const ServerException(message: 'Invalid data format');
        }
      } else {
        throw ServerException(message: 'Failed to fetch stations: ${response.statusCode}');
      }
    } catch (e) {
      if (kDebugMode) print('API Error: $e');
      // Fallback to mock data if API fails (e.g. 502 Bad Gateway)
      if (e is DioException || e is ServerException) {
        final fallback = _getFallbackStations();
        _cache['all'] = fallback;
        _lastStationsUsedFallback = true;
        return fallback;
      }
      throw ServerException(message: e.toString());
    }
  }

  Future<Map<String, dynamic>> getRechargeEstimation() async {
    try {
      final response = await _dio.post(
        '$_baseUrl/recharge', 
        data: {}, 
      );

      if (response.statusCode == 200) {
        return response.data as Map<String, dynamic>;
      } else {
         throw const ServerException(message: 'Failed to fetch recharge data');
      }
    } catch (e) {
      // Mock Data
      return {'recharge_rate': 12.5, 'unit': 'mm/year', 'status': 'Good'};
    }
  }

  Future<String?> getWeeklyTrend(String state, String district) async {
    try {
      final response = await _dio.get(
        '$_baseUrl/trend/weekly',
        queryParameters: {'state': state, 'district': district},
      );
      if (kDebugMode) print('Weekly API Response: ${response.data}');
      if (response.statusCode == 200 && response.data != null) {
        final data = response.data;
        if (data is Map && data.containsKey('image_url')) {
           String relativePath = data['image_url'].toString().replaceAll('\\', '/');
           // Handle both "/static/..." and "static/..." formats
           if (relativePath.startsWith('/')) {
             return '$_baseUrl$relativePath';
           }
           return '$_baseUrl/$relativePath';
        }
      }
      return null;
    } on DioException catch (e) {
      if (kDebugMode) print('Weekly Trend Error: ${e.response?.statusCode} - ${e.message}');
      // Return special marker for server errors so UI can differentiate
      if (e.response?.statusCode == 500 || e.response?.statusCode == 503) {
        return 'SERVER_ERROR';
      }
      return null;
    } catch (e) {
      if (kDebugMode) print('Weekly Trend Error: $e');
      return null;
    }
  }

  Future<String?> getMonthlyTrend(String state, String district) async {
    try {
      final response = await _dio.get(
        '$_baseUrl/trend/monthly',
        queryParameters: {'state': state, 'district': district},
      );
      if (kDebugMode) print('Monthly API Response: ${response.data}');
       if (response.statusCode == 200 && response.data != null) {
        final data = response.data;
        if (data is Map && data.containsKey('image_url')) {
           String relativePath = data['image_url'].toString().replaceAll('\\', '/');
           // Handle both "/static/..." and "static/..." formats
           if (relativePath.startsWith('/')) {
             return '$_baseUrl$relativePath';
           }
           return '$_baseUrl/$relativePath';
        }
       }
       return null;
    } on DioException catch (e) {
      if (kDebugMode) print('Monthly Trend Error: ${e.response?.statusCode} - ${e.message}');
      if (e.response?.statusCode == 500 || e.response?.statusCode == 503) {
        return 'SERVER_ERROR';
      }
      return null;
    } catch (e) {
      if (kDebugMode) print('Monthly Trend Error: $e');
      return null;
    }
  }
  
  Future<String?> getSensSlopeTrend(String state, String district) async {
    try {
      final response = await _dio.post(
        '$_baseUrl/trend/sens-slope',
        data: {'state': state, 'district': district},
      );
      if (kDebugMode) print('Sens Slope API Response: ${response.data}');
      
      if (response.statusCode == 200 && response.data != null) {
         final data = response.data;
         if (data is Map && data.containsKey('image_url')) {
           String relativePath = data['image_url'].toString().replaceAll('\\', '/');
           // Handle both "/static/..." and "static/..." formats
           if (relativePath.startsWith('/')) {
             return '$_baseUrl$relativePath';
           }
           return '$_baseUrl/$relativePath';
        }
      }
      return null;
    } on DioException catch (e) {
       if (kDebugMode) print('Sens Slope Error: ${e.response?.statusCode} - ${e.message}');
       if (e.response?.statusCode == 500 || e.response?.statusCode == 503) {
        return 'SERVER_ERROR';
      }
       return null;
    } catch (e) {
       if (kDebugMode) print('Sens Slope Error: $e');
       return null;
    }
  }

  Future<Map<String, List<String>>> getLocations() async {
    try {
      final stations = await getStations();
      final Map<String, Set<String>> locations = {};

      for (var station in stations) {
        if (station.state.isNotEmpty) {
          if (!locations.containsKey(station.state)) {
            locations[station.state] = {};
          }
          if (station.district.isNotEmpty) {
            locations[station.state]!.add(station.district);
          }
        }
      }

      // Convert Set to List and sort
      final Map<String, List<String>> sortedLocations = {};
      final sortedStates = locations.keys.toList()..sort();

      for (var state in sortedStates) {
        final districts = locations[state]!.toList()..sort();
        if (districts.isNotEmpty) {
           sortedLocations[state] = districts;
        }
      }
      
      return sortedLocations;
    } catch (e) {
      if (kDebugMode) print('Locations Error: $e');
      return {};
    }
  }

  /// Fetch alerts for a specific state and district
  Future<Map<String, dynamic>?> getAlerts(String state, String district) async {
    try {
      final response = await _dio.post(
        '$_baseUrl/alerts',
        data: {'state': state, 'district': district},
      );
      if (kDebugMode) print('Alerts API Response: ${response.data}');
      
      if (response.statusCode == 200 && response.data != null) {
        return response.data as Map<String, dynamic>;
      }
      return null;
    } on DioException catch (e) {
      if (kDebugMode) print('Alerts Error: ${e.response?.statusCode} - ${e.message}');
      return null;
    } catch (e) {
      if (kDebugMode) print('Alerts Error: $e');
      return null;
    }
  }

  Future<String> classifyStation(double value) async {
      // Placeholder for specific classify API logic if needed
      // Currently logic is embedded in _mapJsonToModel for bulk processing
      return 'safe';
  }

  StationModel _mapJsonToModel(Map<String, dynamic> json) {
    final double? level = json['data_value'] != null 
        ? (json['data_value'] is num ? (json['data_value'] as num).toDouble() : double.tryParse(json['data_value'].toString())) 
        : null;

    String status = 'safe';
    
    // Auto-classify based on user requirements: Safe, Semi Critical, Critical, Over-Exploitation
    if (level != null) {
        final absLevel = level.abs();
        if (absLevel > 40) status = 'over-exploitation';
        else if (absLevel > 20) status = 'critical';
        else if (absLevel > 10) status = 'semi critical';
        else status = 'safe';
    }

    return StationModel(
      id: json['station_code']?.toString() ?? '',
      code: json['station_code']?.toString() ?? '',
      name: json['station_name']?.toString() ?? 'Unknown Station',
      latitude: (json['latitude'] as num?)?.toDouble() ?? 0.0,
      longitude: (json['longitude'] as num?)?.toDouble() ?? 0.0,
      state: json['state']?.toString() ?? '',
      district: json['district']?.toString() ?? '',
      basin: null,
      status: status,
      lastUpdatedAt: DateTime.now(), 
      latestWaterLevel: level ?? 0.0,
    );
  }
  
  List<StationModel> _getFallbackStations() {
    return [
      StationModel(id: '1', code: 'TN001', name: 'Chennai Central', latitude: 13.0827, longitude: 80.2707, state: 'Tamil Nadu', district: 'Chennai', status: 'over-exploitation', lastUpdatedAt: DateTime.now(), latestWaterLevel: -45.5),
      StationModel(id: '2', code: 'TN002', name: 'Coimbatore South', latitude: 11.0168, longitude: 76.9558, state: 'Tamil Nadu', district: 'Coimbatore', status: 'safe', lastUpdatedAt: DateTime.now(), latestWaterLevel: -5.2),
      StationModel(id: '3', code: 'TN003', name: 'Madurai North', latitude: 9.9252, longitude: 78.1198, state: 'Tamil Nadu', district: 'Madurai', status: 'semi critical', lastUpdatedAt: DateTime.now(), latestWaterLevel: -15.8),
      StationModel(id: '4', code: 'KA001', name: 'Bangalore East', latitude: 12.9716, longitude: 77.5946, state: 'Karnataka', district: 'Bangalore', status: 'over-exploitation', lastUpdatedAt: DateTime.now(), latestWaterLevel: -50.1),
      StationModel(id: '5', code: 'KA002', name: 'Mysore West', latitude: 12.2958, longitude: 76.6394, state: 'Karnataka', district: 'Mysore', status: 'safe', lastUpdatedAt: DateTime.now(), latestWaterLevel: -8.5),
      StationModel(id: '6', code: 'KL001', name: 'Trivandrum City', latitude: 8.5241, longitude: 76.9366, state: 'Kerala', district: 'Thiruvananthapuram', status: 'safe', lastUpdatedAt: DateTime.now(), latestWaterLevel: -2.0),
      StationModel(id: '7', code: 'KL002', name: 'Kochi Port', latitude: 9.9312, longitude: 76.2673, state: 'Kerala', district: 'Ernakulam', status: 'semi critical', lastUpdatedAt: DateTime.now(), latestWaterLevel: -12.4),
      StationModel(id: '8', code: 'AP001', name: 'Visakhapatnam', latitude: 17.6868, longitude: 83.2185, state: 'Andhra Pradesh', district: 'Visakhapatnam', status: 'safe', lastUpdatedAt: DateTime.now(), latestWaterLevel: -6.7),
      StationModel(id: '9', code: 'TS001', name: 'Hyderabad Central', latitude: 17.3850, longitude: 78.4867, state: 'Telangana', district: 'Hyderabad', status: 'critical', lastUpdatedAt: DateTime.now(), latestWaterLevel: -35.0),
      StationModel(id: '10', code: 'MH001', name: 'Mumbai South', latitude: 18.9220, longitude: 72.8347, state: 'Maharashtra', district: 'Mumbai', status: 'safe', lastUpdatedAt: DateTime.now(), latestWaterLevel: -4.5),
       StationModel(id: '11', code: 'DL001', name: 'New Delhi West', latitude: 28.6139, longitude: 77.2090, state: 'Delhi', district: 'New Delhi', status: 'over-exploitation', lastUpdatedAt: DateTime.now(), latestWaterLevel: -85.0),
       StationModel(id: '12', code: 'UP001', name: 'Lucknow', latitude: 26.8467, longitude: 80.9462, state: 'Uttar Pradesh', district: 'Lucknow', status: 'semi critical', lastUpdatedAt: DateTime.now(), latestWaterLevel: -18.2),
       StationModel(id: '13', code: 'RJ001', name: 'Jaipur', latitude: 26.9124, longitude: 75.7873, state: 'Rajasthan', district: 'Jaipur', status: 'critical', lastUpdatedAt: DateTime.now(), latestWaterLevel: -35.6),
       StationModel(id: '14', code: 'GJ001', name: 'Ahmedabad', latitude: 23.0225, longitude: 72.5714, state: 'Gujarat', district: 'Ahmedabad', status: 'warning', lastUpdatedAt: DateTime.now(), latestWaterLevel: -22.1),
    ];
  }
}
