import '../../domain/entities/station.dart';

/// Safe numeric and timestamp parsing helpers for NWDP and Forecast API responses.
double? parseNwdpDouble(dynamic value) {
  if (value == null) return null;
  if (value is num) {
    final d = value.toDouble();
    return d.isFinite ? d : null;
  }
  final parsed = double.tryParse(value.toString().trim());
  if (parsed == null || !parsed.isFinite) return null;
  return parsed;
}

int parseNwdpInt(dynamic value, {int fallback = 0}) {
  if (value == null) return fallback;
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value.toString().trim()) ?? fallback;
}

DateTime? parseNwdpTimestamp(dynamic value) {
  if (value == null) return null;
  final raw = value.toString().trim();
  if (raw.isEmpty) return null;
  final direct = DateTime.tryParse(raw);
  if (direct != null) return direct;
  // Handle "YYYY-MM-DD HH:MM" or "YYYY-MM-DD HH:MM:SS"
  final normalized = raw.replaceFirst(' ', 'T');
  return DateTime.tryParse(normalized);
}

/// Preserves existing frontend station status thresholds based on absolute
/// depth to water level (m bgl). Returns `'unavailable'` when [gwl] is null.
String classifyGwlStatus(double? gwl) {
  if (gwl == null) return 'unavailable';
  final absLevel = gwl.abs();
  if (absLevel > 40) return 'over-exploitation';
  if (absLevel > 20) return 'critical';
  if (absLevel > 10) return 'semi critical';
  return 'safe';
}

class NwdpApiException implements Exception {
  const NwdpApiException({
    this.statusCode,
    required this.message,
  });

  final int? statusCode;
  final String message;

  @override
  String toString() =>
      statusCode != null ? 'HTTP $statusCode: $message' : message;
}

class NwdpStatesResponse {
  const NwdpStatesResponse({
    required this.source,
    required this.totalStates,
    required this.states,
  });

  final String source;
  final int totalStates;
  final List<String> states;

  factory NwdpStatesResponse.fromJson(Map<String, dynamic> json) {
    final rawStates = json['states'] as List<dynamic>? ?? const [];
    final states = rawStates
        .map((e) => e.toString().trim())
        .where((e) => e.isNotEmpty)
        .toList();
    return NwdpStatesResponse(
      source: (json['source'] ?? 'NWDP').toString(),
      totalStates: parseNwdpInt(json['total_states'], fallback: states.length),
      states: states,
    );
  }
}

class NwdpStation {
  const NwdpStation({
    required this.id,
    required this.station,
    required this.state,
    required this.district,
    this.latitude,
    this.longitude,
    this.agency,
    this.tehsil,
    this.block,
    this.village,
  });

  final String id;
  final String station;
  final String state;
  final String district;
  final double? latitude;
  final double? longitude;
  final String? agency;
  final String? tehsil;
  final String? block;
  final String? village;

  bool get hasCoordinates => latitude != null && longitude != null;

  factory NwdpStation.fromJson(Map<String, dynamic> json) {
    String? optionalString(dynamic v) {
      if (v == null) return null;
      final s = v.toString().trim();
      return s.isEmpty ? null : s;
    }

    return NwdpStation(
      id: (json['id'] ?? '').toString().trim(),
      station: (json['station'] ?? '').toString().trim(),
      state: (json['state'] ?? '').toString().trim(),
      district: (json['district'] ?? '').toString().trim(),
      latitude: parseNwdpDouble(json['lat']),
      longitude: parseNwdpDouble(json['long']),
      agency: optionalString(json['agency']),
      tehsil: optionalString(json['tehsil']),
      block: optionalString(json['block']),
      village: optionalString(json['village']),
    );
  }
}

class NwdpObservation {
  const NwdpObservation({
    this.gwl,
    required this.rawTimestamp,
    this.timestamp,
  });

  final double? gwl;
  final String rawTimestamp;
  final DateTime? timestamp;

  factory NwdpObservation.fromJson(Map<String, dynamic> json) {
    final rawTs = (json['timestamp'] ?? '').toString().trim();
    return NwdpObservation(
      gwl: parseNwdpDouble(json['gwl']),
      rawTimestamp: rawTs,
      timestamp: parseNwdpTimestamp(rawTs),
    );
  }
}

class NwdpReading {
  const NwdpReading({
    required this.id,
    required this.station,
    required this.state,
    required this.district,
    this.latitude,
    this.longitude,
    this.latest,
    this.previous,
  });

  final String id;
  final String station;
  final String state;
  final String district;
  final double? latitude;
  final double? longitude;
  final NwdpObservation? latest;
  final NwdpObservation? previous;

  bool get hasCoordinates => latitude != null && longitude != null;

  double? get changeVsPrevious {
    final curr = latest?.gwl;
    final prev = previous?.gwl;
    if (curr == null || prev == null) return null;
    return curr - prev;
  }

  factory NwdpReading.fromJson(Map<String, dynamic> json) {
    final latestRaw = json['latest'];
    final prevRaw = json['previous'];
    return NwdpReading(
      id: (json['id'] ?? '').toString().trim(),
      station: (json['station'] ?? '').toString().trim(),
      state: (json['state'] ?? '').toString().trim(),
      district: (json['district'] ?? '').toString().trim(),
      latitude: parseNwdpDouble(json['lat']),
      longitude: parseNwdpDouble(json['long']),
      latest: latestRaw is Map<String, dynamic>
          ? NwdpObservation.fromJson(latestRaw)
          : null,
      previous: prevRaw is Map<String, dynamic>
          ? NwdpObservation.fromJson(prevRaw)
          : null,
    );
  }

  /// Converts to a [Station] entity only when a real [latest?.gwl],
  /// coordinates, and timestamp exist. Returns `null` if required runtime
  /// fields are missing so no fabricated zero coordinates or levels appear.
  Station? toStationOrNull() {
    final lat = latitude;
    final lng = longitude;
    final gwl = latest?.gwl;
    final ts = latest?.timestamp;
    if (lat == null || lng == null || gwl == null || ts == null) {
      return null;
    }
    return Station(
      id: id,
      name: station.isEmpty ? id : station,
      code: id,
      latitude: lat,
      longitude: lng,
      state: state,
      district: district,
      basin: null,
      status: classifyGwlStatus(gwl),
      lastUpdatedAt: ts,
      latestWaterLevel: gwl,
    );
  }
}

class NwdpSummary {
  const NwdpSummary({
    required this.source,
    required this.state,
    required this.totalStations,
    required this.stationsWithReadings,
    required this.stationsWithoutReadings,
    this.average,
    this.minimum,
    this.maximum,
  });

  final String source;
  final String state;
  final int totalStations;
  final int stationsWithReadings;
  final int stationsWithoutReadings;
  final double? average;
  final double? minimum;
  final double? maximum;

  factory NwdpSummary.fromJson(Map<String, dynamic> json) {
    final summary = json['summary'] as Map<String, dynamic>? ?? const {};
    return NwdpSummary(
      source: (json['source'] ?? 'NWDP').toString(),
      state: (json['state'] ?? '').toString(),
      totalStations: parseNwdpInt(summary['total_stations']),
      stationsWithReadings: parseNwdpInt(summary['stations_with_readings']),
      stationsWithoutReadings:
          parseNwdpInt(summary['stations_without_readings']),
      average: parseNwdpDouble(summary['average']),
      minimum: parseNwdpDouble(summary['minimum']),
      maximum: parseNwdpDouble(summary['maximum']),
    );
  }
}

class NwdpStorageBlock {
  const NwdpStorageBlock({
    required this.blockId,
    required this.blockName,
    required this.district,
    this.meanLevelChangeM,
    this.specificYield,
    this.blockAreaM2,
    this.changeInStorageM3,
    required this.stationCount,
    this.rawLatestObservation,
    this.latestObservation,
    this.rawOldestPreviousObservation,
    this.oldestPreviousObservation,
    this.latestGwl,
  });

  final String blockId;
  final String blockName;
  final String district;
  final double? meanLevelChangeM;
  final double? specificYield;
  final double? blockAreaM2;
  final double? changeInStorageM3;
  final int stationCount;
  final String? rawLatestObservation;
  final DateTime? latestObservation;
  final String? rawOldestPreviousObservation;
  final DateTime? oldestPreviousObservation;
  final double? latestGwl;

  double? get changeInStorageMcm =>
      changeInStorageM3 != null ? changeInStorageM3! / 1e6 : null;

  factory NwdpStorageBlock.fromJson(Map<String, dynamic> json) {
    final rawLatest = json['latest_observation']?.toString().trim();
    final rawOldestPrev =
        json['oldest_previous_observation']?.toString().trim();
    return NwdpStorageBlock(
      blockId: (json['block_id'] ?? '').toString().trim(),
      blockName: (json['block_name'] ?? '').toString().trim(),
      district: (json['district'] ?? '').toString().trim(),
      meanLevelChangeM: parseNwdpDouble(json['mean_level_change_m']),
      specificYield: parseNwdpDouble(json['specific_yield']),
      blockAreaM2: parseNwdpDouble(json['block_area_m2']),
      changeInStorageM3: parseNwdpDouble(json['change_in_storage_m3']),
      stationCount: parseNwdpInt(json['station_count']),
      rawLatestObservation:
          rawLatest == null || rawLatest.isEmpty ? null : rawLatest,
      latestObservation: parseNwdpTimestamp(rawLatest),
      rawOldestPreviousObservation:
          rawOldestPrev == null || rawOldestPrev.isEmpty ? null : rawOldestPrev,
      oldestPreviousObservation: parseNwdpTimestamp(rawOldestPrev),
      latestGwl: parseNwdpDouble(json['latest_gwl']),
    );
  }
}

class NwdpStorageChangeResponse {
  const NwdpStorageChangeResponse({
    required this.state,
    this.district,
    required this.totalBlocks,
    required this.data,
  });

  final String state;
  final String? district;
  final int totalBlocks;
  final List<NwdpStorageBlock> data;

  factory NwdpStorageChangeResponse.fromJson(Map<String, dynamic> json) {
    final rawList = json['data'] as List<dynamic>? ?? const [];
    final items = rawList
        .whereType<Map<String, dynamic>>()
        .map(NwdpStorageBlock.fromJson)
        .toList();
    final rawDistrict = json['district']?.toString().trim();
    return NwdpStorageChangeResponse(
      state: (json['state'] ?? 'Kerala').toString(),
      district: rawDistrict == null || rawDistrict.isEmpty ? null : rawDistrict,
      totalBlocks: parseNwdpInt(json['total_blocks'], fallback: items.length),
      data: items,
    );
  }
}

class NwdpStateCacheStatus {
  const NwdpStateCacheStatus({
    required this.status,
    required this.totalStations,
    required this.successfulReadingsThisRefresh,
    required this.cachedStationCount,
    this.rawCacheUpdatedAt,
    this.cacheUpdatedAt,
  });

  final String status;
  final int totalStations;
  final int successfulReadingsThisRefresh;
  final int cachedStationCount;
  final String? rawCacheUpdatedAt;
  final DateTime? cacheUpdatedAt;

  factory NwdpStateCacheStatus.fromJson(Map<String, dynamic> json) {
    final rawUpdated = json['cache_updated_at']?.toString().trim();
    return NwdpStateCacheStatus(
      status: (json['status'] ?? '').toString().trim(),
      totalStations: parseNwdpInt(json['total_stations']),
      successfulReadingsThisRefresh:
          parseNwdpInt(json['successful_readings_this_refresh']),
      cachedStationCount: parseNwdpInt(json['cached_station_count']),
      rawCacheUpdatedAt:
          rawUpdated == null || rawUpdated.isEmpty ? null : rawUpdated,
      cacheUpdatedAt: parseNwdpTimestamp(rawUpdated),
    );
  }
}

class NwdpStatus {
  const NwdpStatus({
    required this.source,
    required this.cache,
  });

  final String source;
  final Map<String, NwdpStateCacheStatus> cache;

  NwdpStateCacheStatus? statusForState(String stateName) {
    final target = stateName.trim().toLowerCase();
    for (final entry in cache.entries) {
      if (entry.key.trim().toLowerCase() == target) {
        return entry.value;
      }
    }
    return null;
  }

  /// True when the backend has not finished populating [stateName] yet.
  bool isRefreshPendingFor(String stateName) {
    return statusForState(stateName) == null;
  }

  factory NwdpStatus.fromJson(Map<String, dynamic> json) {
    final rawCache = json['cache'] as Map<String, dynamic>? ?? const {};
    final parsed = <String, NwdpStateCacheStatus>{};
    for (final entry in rawCache.entries) {
      if (entry.value is Map<String, dynamic>) {
        parsed[entry.key] =
            NwdpStateCacheStatus.fromJson(entry.value as Map<String, dynamic>);
      }
    }
    return NwdpStatus(
      source: (json['source'] ?? 'NWDP').toString(),
      cache: parsed,
    );
  }
}

class ForecastActualPoint {
  const ForecastActualPoint({
    required this.rawDate,
    this.date,
    required this.gwl,
    required this.readingsCount,
  });

  final String rawDate;
  final DateTime? date;
  final double gwl;
  final int readingsCount;

  static ForecastActualPoint? fromJsonOrNull(Map<String, dynamic> json) {
    final gwl = parseNwdpDouble(json['gwl']);
    if (gwl == null) return null;
    final rawDate = (json['date'] ?? '').toString().trim();
    return ForecastActualPoint(
      rawDate: rawDate,
      date: parseNwdpTimestamp(rawDate),
      gwl: gwl,
      readingsCount: parseNwdpInt(json['readings_count']),
    );
  }
}

class ForecastLatestObservation {
  const ForecastLatestObservation({
    required this.rawTimestamp,
    this.timestamp,
    required this.groundwaterLevelM,
  });

  final String rawTimestamp;
  final DateTime? timestamp;
  final double groundwaterLevelM;

  factory ForecastLatestObservation.fromJson(Map<String, dynamic> json) {
    final rawTs = (json['timestamp'] ?? json['date'] ?? '').toString().trim();
    final level = parseNwdpDouble(json['groundwater_level_m']);
    if (level == null) {
      throw const FormatException('Missing latest_observation.groundwater_level_m');
    }
    return ForecastLatestObservation(
      rawTimestamp: rawTs,
      timestamp: parseNwdpTimestamp(rawTs),
      groundwaterLevelM: level,
    );
  }
}

class PersistenceForecastDetail {
  const PersistenceForecastDetail({
    required this.forecastHorizonDays,
    required this.predictedGroundwaterLevelM,
    required this.method,
    required this.description,
    required this.rawForecastTimestamp,
    this.forecastTimestamp,
  });

  final int forecastHorizonDays;
  final double predictedGroundwaterLevelM;
  final String method;
  final String description;
  final String rawForecastTimestamp;
  final DateTime? forecastTimestamp;

  factory PersistenceForecastDetail.fromJson(Map<String, dynamic> json) {
    final predicted = parseNwdpDouble(json['predicted_groundwater_level_m']);
    if (predicted == null) {
      throw const FormatException('Missing forecast.predicted_groundwater_level_m');
    }
    final rawTs = (json['forecast_timestamp'] ?? '').toString().trim();
    return PersistenceForecastDetail(
      forecastHorizonDays:
          parseNwdpInt(json['forecast_horizon_days'], fallback: 7),
      predictedGroundwaterLevelM: predicted,
      method: (json['method'] ?? 'persistence').toString().trim(),
      description: (json['description'] ?? '').toString().trim(),
      rawForecastTimestamp: rawTs,
      forecastTimestamp: parseNwdpTimestamp(rawTs),
    );
  }
}

class SevenDayForecastResponse {
  const SevenDayForecastResponse({
    required this.source,
    required this.stationId,
    required this.stationName,
    required this.district,
    required this.state,
    required this.forecastType,
    required this.actualData,
    required this.latestObservation,
    required this.forecast,
  });

  final String source;
  final String stationId;
  final String stationName;
  final String district;
  final String state;
  final String forecastType;
  final List<ForecastActualPoint> actualData;
  final ForecastLatestObservation latestObservation;
  final PersistenceForecastDetail forecast;

  factory SevenDayForecastResponse.fromJson(Map<String, dynamic> json) {
    final rawActual = json['actual_data'] as List<dynamic>? ?? const [];
    final actualData = rawActual
        .whereType<Map<String, dynamic>>()
        .map(ForecastActualPoint.fromJsonOrNull)
        .whereType<ForecastActualPoint>()
        .toList();

    final latestMap = json['latest_observation'];
    final forecastMap = json['forecast'];
    if (latestMap is! Map<String, dynamic> ||
        forecastMap is! Map<String, dynamic>) {
      throw const FormatException('Incomplete 7-day forecast payload');
    }

    return SevenDayForecastResponse(
      source: (json['source'] ?? 'NWDP').toString().trim(),
      stationId: (json['station_id'] ?? '').toString().trim(),
      stationName: (json['station_name'] ?? '').toString().trim(),
      district: (json['district'] ?? '').toString().trim(),
      state: (json['state'] ?? '').toString().trim(),
      forecastType: (json['forecast_type'] ?? '7_day').toString().trim(),
      actualData: actualData,
      latestObservation: ForecastLatestObservation.fromJson(latestMap),
      forecast: PersistenceForecastDetail.fromJson(forecastMap),
    );
  }
}

class ThirtyDayForecastDetail {
  const ThirtyDayForecastDetail({
    required this.forecastHorizonDays,
    required this.predictedGroundwaterLevelM,
    required this.rawForecastTimestamp,
    this.forecastTimestamp,
    required this.method,
    required this.unit,
  });

  final int forecastHorizonDays;
  final double predictedGroundwaterLevelM;
  final String rawForecastTimestamp;
  final DateTime? forecastTimestamp;
  final String method;
  final String unit;

  factory ThirtyDayForecastDetail.fromJson(Map<String, dynamic> json) {
    final predicted = parseNwdpDouble(json['predicted_groundwater_level_m']);
    if (predicted == null) {
      throw const FormatException('Missing forecast.predicted_groundwater_level_m');
    }
    final rawTs = (json['forecast_timestamp'] ?? '').toString().trim();
    return ThirtyDayForecastDetail(
      forecastHorizonDays:
          parseNwdpInt(json['forecast_horizon_days'], fallback: 30),
      predictedGroundwaterLevelM: predicted,
      rawForecastTimestamp: rawTs,
      forecastTimestamp: parseNwdpTimestamp(rawTs),
      method: (json['method'] ?? 'xgboost').toString().trim(),
      unit: (json['unit'] ?? 'metres').toString().trim(),
    );
  }
}

class ThirtyDayForecastFeatureMetadata {
  const ThirtyDayForecastFeatureMetadata({
    required this.featureCount,
    required this.dailyObservations,
    required this.calendarDays,
  });

  final int featureCount;
  final int dailyObservations;
  final int calendarDays;

  factory ThirtyDayForecastFeatureMetadata.fromJson(Map<String, dynamic> json) {
    return ThirtyDayForecastFeatureMetadata(
      featureCount: parseNwdpInt(json['feature_count']),
      dailyObservations: parseNwdpInt(json['daily_observations']),
      calendarDays: parseNwdpInt(json['calendar_days']),
    );
  }
}

class ThirtyDayForecastResponse {
  const ThirtyDayForecastResponse({
    required this.source,
    required this.stationId,
    required this.stationName,
    required this.district,
    required this.state,
    required this.forecastType,
    required this.actualData,
    required this.latestObservation,
    required this.forecast,
    required this.featureMetadata,
  });

  final String source;
  final String stationId;
  final String stationName;
  final String district;
  final String state;
  final String forecastType;
  final List<ForecastActualPoint> actualData;
  final ForecastLatestObservation latestObservation;
  final ThirtyDayForecastDetail forecast;
  final ThirtyDayForecastFeatureMetadata featureMetadata;

  factory ThirtyDayForecastResponse.fromJson(Map<String, dynamic> json) {
    final rawActual = json['actual_data'] as List<dynamic>? ?? const [];
    final actualData = rawActual
        .whereType<Map<String, dynamic>>()
        .map(ForecastActualPoint.fromJsonOrNull)
        .whereType<ForecastActualPoint>()
        .toList();

    final latestMap = json['latest_observation'];
    final forecastMap = json['forecast'];
    if (latestMap is! Map<String, dynamic> ||
        forecastMap is! Map<String, dynamic>) {
      throw const FormatException('Incomplete 30-day forecast payload');
    }

    final metaRaw = json['feature_metadata'];
    return ThirtyDayForecastResponse(
      source: (json['source'] ?? 'NWDP').toString().trim(),
      stationId: (json['station_id'] ?? '').toString().trim(),
      stationName: (json['station_name'] ?? '').toString().trim(),
      district: (json['district'] ?? '').toString().trim(),
      state: (json['state'] ?? '').toString().trim(),
      forecastType: (json['forecast_type'] ?? '30_day').toString().trim(),
      actualData: actualData,
      latestObservation: ForecastLatestObservation.fromJson(latestMap),
      forecast: ThirtyDayForecastDetail.fromJson(forecastMap),
      featureMetadata: metaRaw is Map<String, dynamic>
          ? ThirtyDayForecastFeatureMetadata.fromJson(metaRaw)
          : const ThirtyDayForecastFeatureMetadata(
              featureCount: 0,
              dailyObservations: 0,
              calendarDays: 0,
            ),
    );
  }
}

class StationDailyObservation {
  const StationDailyObservation({
    required this.gwl,
    required this.rawTimestamp,
    this.timestamp,
  });

  final double gwl;
  final String rawTimestamp;
  final DateTime? timestamp;

  static StationDailyObservation? fromJsonOrNull(dynamic raw) {
    if (raw is! Map<String, dynamic>) return null;
    final gwl = parseNwdpDouble(raw['gwl']);
    final rawTs = (raw['timestamp'] ?? '').toString().trim();
    if (gwl == null) return null;
    return StationDailyObservation(
      gwl: gwl,
      rawTimestamp: rawTs,
      timestamp: parseNwdpTimestamp(rawTs),
    );
  }
}

class StationDayPairResponse {
  const StationDayPairResponse({
    required this.source,
    required this.stationId,
    required this.stationName,
    required this.state,
    this.district,
    this.today,
    this.yesterday,
  });

  final String source;
  final String stationId;
  final String stationName;
  final String state;
  final String? district;
  final StationDailyObservation? today;
  final StationDailyObservation? yesterday;

  factory StationDayPairResponse.fromJson(Map<String, dynamic> json) {
    return StationDayPairResponse(
      source: (json['source'] ?? 'NWDP').toString().trim(),
      stationId: (json['station_id'] ?? '').toString().trim(),
      stationName: (json['station_name'] ?? '').toString().trim(),
      state: (json['state'] ?? '').toString().trim(),
      district: json['district']?.toString().trim(),
      today: StationDailyObservation.fromJsonOrNull(json['today']),
      yesterday: StationDailyObservation.fromJsonOrNull(json['yesterday']),
    );
  }
}

class CropGuidanceStationReading {
  const CropGuidanceStationReading({
    required this.stationId,
    required this.stationName,
    required this.gwl,
    required this.rawTimestamp,
    this.timestamp,
  });

  final String stationId;
  final String stationName;
  final double gwl;
  final String rawTimestamp;
  final DateTime? timestamp;

  static CropGuidanceStationReading? fromJsonOrNull(Map<String, dynamic> json) {
    final gwl = parseNwdpDouble(json['gwl']);
    if (gwl == null) return null;
    final rawTs = (json['timestamp'] ?? '').toString().trim();
    final stationId = (json['station_id'] ?? '').toString().trim();
    final stationName = (json['station_name'] ?? '').toString().trim();
    return CropGuidanceStationReading(
      stationId: stationId,
      stationName: stationName.isEmpty ? stationId : stationName,
      gwl: gwl,
      rawTimestamp: rawTs,
      timestamp: parseNwdpTimestamp(rawTs),
    );
  }
}

class CropGroundwaterSummary {
  const CropGroundwaterSummary({
    required this.state,
    required this.district,
    this.groundwaterLevelM,
    required this.aggregationMethod,
    required this.totalDistrictStations,
    required this.stationsUsed,
    required this.stationsExcludedStale,
    required this.stationsExcludedInvalid,
    required this.rawLatestReadingTimestamp,
    this.latestReadingTimestamp,
    required this.maximumReadingAgeDays,
    required this.stationReadings,
  });

  final String state;
  final String district;
  final double? groundwaterLevelM;
  final String aggregationMethod;
  final int totalDistrictStations;
  final int stationsUsed;
  final int stationsExcludedStale;
  final int stationsExcludedInvalid;
  final String rawLatestReadingTimestamp;
  final DateTime? latestReadingTimestamp;
  final int maximumReadingAgeDays;
  final List<CropGuidanceStationReading> stationReadings;

  factory CropGroundwaterSummary.fromJson(Map<String, dynamic> json) {
    final rawReadings =
        json['station_readings'] as List<dynamic>? ?? const <dynamic>[];
    final readings = rawReadings
        .whereType<Map<String, dynamic>>()
        .map(CropGuidanceStationReading.fromJsonOrNull)
        .whereType<CropGuidanceStationReading>()
        .toList();
    final rawTs = (json['latest_reading_timestamp'] ?? '').toString().trim();

    return CropGroundwaterSummary(
      state: (json['state'] ?? '').toString().trim(),
      district: (json['district'] ?? '').toString().trim(),
      groundwaterLevelM: parseNwdpDouble(json['groundwater_level_m']),
      aggregationMethod:
          (json['aggregation_method'] ?? 'median').toString().trim(),
      totalDistrictStations: parseNwdpInt(json['total_district_stations']),
      stationsUsed: parseNwdpInt(json['stations_used']),
      stationsExcludedStale: parseNwdpInt(json['stations_excluded_stale']),
      stationsExcludedInvalid: parseNwdpInt(json['stations_excluded_invalid']),
      rawLatestReadingTimestamp: rawTs,
      latestReadingTimestamp: parseNwdpTimestamp(rawTs),
      maximumReadingAgeDays:
          parseNwdpInt(json['maximum_reading_age_days'], fallback: 30),
      stationReadings: readings,
    );
  }
}

class CropSeason {
  const CropSeason({
    required this.name,
    required this.months,
    required this.note,
  });

  final String name;
  final String months;
  final String note;

  factory CropSeason.fromJson(Map<String, dynamic> json) {
    return CropSeason(
      name: (json['name'] ?? '').toString().trim(),
      months: (json['months'] ?? '').toString().trim(),
      note: (json['note'] ?? '').toString().trim(),
    );
  }
}

class CropWaterAvailability {
  const CropWaterAvailability({
    required this.band,
    required this.meaning,
    required this.seasonEffect,
    required this.effectiveBand,
    required this.allowedWaterNeeds,
  });

  final String band;
  final String meaning;
  final String seasonEffect;
  final String effectiveBand;
  final List<String> allowedWaterNeeds;

  factory CropWaterAvailability.fromJson(Map<String, dynamic> json) {
    final rawAllowed =
        json['allowed_water_needs'] as List<dynamic>? ?? const <dynamic>[];
    return CropWaterAvailability(
      band: (json['band'] ?? '').toString().trim(),
      meaning: (json['meaning'] ?? '').toString().trim(),
      seasonEffect: (json['season_effect'] ?? '').toString().trim(),
      effectiveBand: (json['effective_band'] ?? '').toString().trim(),
      allowedWaterNeeds: rawAllowed
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toList(),
    );
  }
}

class CropRecommendationItem {
  const CropRecommendationItem({
    required this.crop,
    required this.waterNeed,
    required this.waterNeedDetail,
    required this.reason,
  });

  final String crop;
  final String waterNeed;
  final String waterNeedDetail;
  final String reason;

  static CropRecommendationItem? fromJsonOrNull(Map<String, dynamic> json) {
    final crop = (json['crop'] ?? '').toString().trim();
    if (crop.isEmpty) return null;
    return CropRecommendationItem(
      crop: crop,
      waterNeed: (json['water_need'] ?? '').toString().trim(),
      waterNeedDetail: (json['water_need_detail'] ?? '').toString().trim(),
      reason: (json['reason'] ?? '').toString().trim(),
    );
  }
}

class CropRecommendationInput {
  const CropRecommendationInput({
    this.gwlMBelowGround,
    required this.month,
  });

  final double? gwlMBelowGround;
  final int month;

  factory CropRecommendationInput.fromJson(Map<String, dynamic> json) {
    return CropRecommendationInput(
      gwlMBelowGround: parseNwdpDouble(json['gwl_m_below_ground']),
      month: parseNwdpInt(json['month'], fallback: DateTime.now().month),
    );
  }
}

class CropRecommendationResult {
  const CropRecommendationResult({
    required this.status,
    required this.input,
    required this.season,
    required this.waterAvailability,
    required this.recommendedCrops,
    required this.notRecommendedCrops,
    required this.advisories,
    required this.notes,
    required this.rulesVersion,
    required this.disclaimer,
  });

  final String status;
  final CropRecommendationInput input;
  final CropSeason season;
  final CropWaterAvailability waterAvailability;
  final List<CropRecommendationItem> recommendedCrops;
  final List<CropRecommendationItem> notRecommendedCrops;
  final List<String> advisories;
  final List<String> notes;
  final String rulesVersion;
  final String disclaimer;

  static List<CropRecommendationItem> _parseItems(dynamic raw) {
    if (raw is! List<dynamic>) return const <CropRecommendationItem>[];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(CropRecommendationItem.fromJsonOrNull)
        .whereType<CropRecommendationItem>()
        .toList();
  }

  static List<String> _parseStrings(dynamic raw) {
    if (raw is! List<dynamic>) return const <String>[];
    return raw
        .map((e) => e.toString().trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }

  factory CropRecommendationResult.fromJson(Map<String, dynamic> json) {
    final inputMap = json['input'] as Map<String, dynamic>? ?? const {};
    final seasonMap = json['season'] as Map<String, dynamic>? ?? const {};
    final waMap =
        json['water_availability'] as Map<String, dynamic>? ?? const {};
    return CropRecommendationResult(
      status: (json['status'] ?? '').toString().trim(),
      input: CropRecommendationInput.fromJson(inputMap),
      season: CropSeason.fromJson(seasonMap),
      waterAvailability: CropWaterAvailability.fromJson(waMap),
      recommendedCrops: _parseItems(json['recommended_crops']),
      notRecommendedCrops: _parseItems(json['not_recommended_crops']),
      advisories: _parseStrings(json['advisories']),
      notes: _parseStrings(json['notes']),
      rulesVersion: (json['rules_version'] ?? '').toString().trim(),
      disclaimer: (json['disclaimer'] ?? '').toString().trim(),
    );
  }
}

class CropGuidanceResponse {
  const CropGuidanceResponse({
    required this.source,
    required this.state,
    required this.district,
    required this.groundwaterSummary,
    required this.cropRecommendations,
  });

  final String source;
  final String state;
  final String district;
  final CropGroundwaterSummary groundwaterSummary;
  final CropRecommendationResult cropRecommendations;

  double? get depthBelowGroundM {
    final explicit = cropRecommendations.input.gwlMBelowGround;
    if (explicit != null) return explicit.abs();
    final raw = groundwaterSummary.groundwaterLevelM;
    return raw?.abs();
  }

  factory CropGuidanceResponse.fromJson(Map<String, dynamic> json) {
    final summaryMap = json['groundwater_summary'];
    final recsMap = json['crop_recommendations'];
    if (summaryMap is! Map<String, dynamic> ||
        recsMap is! Map<String, dynamic>) {
      throw const FormatException('Incomplete crop guidance payload');
    }

    return CropGuidanceResponse(
      source: (json['source'] ?? 'NWDP').toString().trim(),
      state: (json['state'] ?? '').toString().trim(),
      district: (json['district'] ?? '').toString().trim(),
      groundwaterSummary: CropGroundwaterSummary.fromJson(summaryMap),
      cropRecommendations: CropRecommendationResult.fromJson(recsMap),
    );
  }
}
