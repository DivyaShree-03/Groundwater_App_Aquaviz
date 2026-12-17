import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/datasources/groundwater_remote_data_source.dart';
import '../../data/models/nwdp_models.dart';
import '../../domain/entities/kerala_block.dart';
import '../../domain/entities/station.dart';
import 'stakeholder_models.dart';

/// Live DWLR stations backed by active NWDP state caches (no mock fallback).
final liveStationsProvider = FutureProvider<LiveStationsResult>((ref) async {
  final ds = ref.watch(groundwaterRemoteDataSourceProvider);
  return ds.fetchLiveStations();
});

/// Provisional HGB recharge endpoint is not present in current backend.
final provisionalRechargeProvider = FutureProvider.family<
    RechargeEstimationResult, ({String? state, String? district})>(
  (ref, args) async {
    return const RechargeEstimationResult(
      isAvailable: false,
      errorMessage: 'Recharge endpoint not available in current backend',
    );
  },
);

/// Legacy `/alerts` endpoint is not present in current backend.
final districtAlertsProvider = FutureProvider.family<Map<String, dynamic>?,
    ({String state, String district})>(
  (ref, args) async => null,
);

/// Legacy `/trend/*` plot endpoints are not present in current backend.
final researcherTrendsProvider = FutureProvider.family<TrendEndpointsResult,
    ({String state, String district})>(
  (ref, args) async => const TrendEndpointsResult(),
);

/// Shared aggregation helpers so all stakeholder views use consistent NWDP logic.
class StakeholderAnalyticsHelper {
  static const String allStatesOption = 'All States';

  static bool isAllStates(String? state) {
    return state != null &&
        state.trim().toLowerCase() == allStatesOption.toLowerCase();
  }

  static String toTitleCase(String input) {
    return input
        .trim()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .map((word) =>
            word[0].toUpperCase() + word.substring(1).toLowerCase())
        .join(' ');
  }

  /// Normalizes minor spelling variants between GeoJSON and NWDP station
  /// metadata (`KOZHIKKODE`/`KOZHIKODE`, `KASARGOD`/`KASARAGOD`) so Kerala
  /// consistently has 14 districts and block filters match API districts.
  static String canonicalDistrictKey(String district) {
    final lower = district.trim().toLowerCase();
    if (lower == 'kozhikkode') return 'kozhikode';
    if (lower == 'kasargod') return 'kasaragod';
    return lower;
  }

  /// Derives distinct sorted states from `/api/v1/nwdp/states` (plus Kerala fallback)
  /// with `'All States'` included as an option alongside individual states.
  static List<String> statesFromNwdp(NwdpStatesResponse? statesResponse) {
    final states = <String>{};
    if (statesResponse != null) {
      for (final s in statesResponse.states) {
        if (s.trim().isNotEmpty) states.add(s.trim());
      }
    }
    if (states.isEmpty) {
      states.add('Kerala');
    }
    final list = states.toList()..sort();
    if (list.remove('Kerala')) {
      list.insert(0, 'Kerala');
    }
    list.removeWhere(isAllStates);
    list.insert(0, allStatesOption);
    return list;
  }

  /// Derives distinct sorted display districts from `/api/v1/nwdp/stations/{state}`
  /// (falling back to GeoJSON districts only before station metadata loads).
  static List<String> districtsFromNwdp({
    required String state,
    required List<NwdpStation> stations,
    List<KeralaBlock> keralaBlocks = const [],
  }) {
    final mapByKey = <String, String>{};
    for (final s in stations) {
      final raw = s.district.trim();
      if (raw.isEmpty) continue;
      mapByKey.putIfAbsent(
          canonicalDistrictKey(raw), () => toTitleCase(raw));
    }
    if (mapByKey.isEmpty && state.trim().toLowerCase() == 'kerala') {
      for (final b in keralaBlocks) {
        final raw = b.district.trim();
        if (raw.isEmpty) continue;
        final key = canonicalDistrictKey(raw);
        mapByKey.putIfAbsent(key, () => toTitleCase(key));
      }
    }
    final list = mapByKey.values.toList()..sort();
    return list;
  }

  /// Returns `/api/v1/nwdp/stations/{state}` filtered by [district] (if chosen)
  /// and sorted deterministically by station name.
  static List<NwdpStation> stationsForDistrict(
    List<NwdpStation> stations,
    String? district,
  ) {
    final filtered = filterNwdpStationsByDistrict(stations, district).toList();
    filtered.sort((a, b) {
      final byName =
          a.station.toLowerCase().compareTo(b.station.toLowerCase());
      if (byName != 0) return byName;
      return a.id.compareTo(b.id);
    });
    return filtered;
  }

  /// Finds the [NwdpReading] corresponding to a selected [NwdpStation].
  static NwdpReading? readingForStation(
    List<NwdpReading> readings,
    NwdpStation? station,
  ) {
    if (station == null) return null;
    for (final r in readings) {
      if (r.id == station.id) return r;
    }
    final targetName = station.station.trim().toLowerCase();
    final targetDist = canonicalDistrictKey(station.district);
    for (final r in readings) {
      if (r.station.trim().toLowerCase() == targetName &&
          canonicalDistrictKey(r.district) == targetDist) {
        return r;
      }
    }
    return null;
  }

  static List<NwdpReading> filterReadingsByDistrict(
    List<NwdpReading> readings,
    String? district,
  ) {
    if (district == null || district.trim().isEmpty) return readings;
    final target = canonicalDistrictKey(district);
    return readings
        .where((r) => canonicalDistrictKey(r.district) == target)
        .toList();
  }

  static List<NwdpStation> filterNwdpStationsByDistrict(
    List<NwdpStation> stations,
    String? district,
  ) {
    if (district == null || district.trim().isEmpty) return stations;
    final target = canonicalDistrictKey(district);
    return stations
        .where((s) => canonicalDistrictKey(s.district) == target)
        .toList();
  }

  /// Mean of valid `latest.gwl` values across [readings]. Returns null if none exist.
  static double? meanLatestGwl(List<NwdpReading> readings) {
    double sum = 0.0;
    int count = 0;
    for (final r in readings) {
      final gwl = r.latest?.gwl;
      if (gwl != null) {
        sum += gwl;
        count++;
      }
    }
    if (count == 0) return null;
    return sum / count;
  }

  /// Maximum `latest.timestamp` across [readings]. Returns null if none exist.
  static DateTime? maxLatestTimestamp(List<NwdpReading> readings) {
    DateTime? newest;
    for (final r in readings) {
      final ts = r.latest?.timestamp;
      if (ts == null) continue;
      if (newest == null || ts.isAfter(newest)) {
        newest = ts;
      }
    }
    return newest;
  }

  /// Matches [KeralaBlock.code] against [NwdpStorageBlock.blockId].
  static Map<String, NwdpStorageBlock> indexStorageByBlockId(
    List<NwdpStorageBlock> blocks,
  ) {
    final map = <String, NwdpStorageBlock>{};
    for (final b in blocks) {
      final key = b.blockId.trim().toUpperCase();
      if (key.isNotEmpty) {
        map[key] = b;
      }
    }
    return map;
  }

  static NwdpStorageBlock? findStorageForBlock(
    List<NwdpStorageBlock> storageBlocks,
    KeralaBlock block,
  ) {
    final code = block.code.trim().toUpperCase();
    for (final sb in storageBlocks) {
      if (sb.blockId.trim().toUpperCase() == code) {
        return sb;
      }
    }
    return null;
  }

  /// Formats `change_in_storage_m3` in MCM (M m³) with explicit sign, returning
  /// `'—'` when null so null values are never converted to 0.
  static String formatStorageMcm(double? changeInStorageM3) {
    if (changeInStorageM3 == null) return '—';
    final mcm = changeInStorageM3 / 1e6;
    final sign = mcm > 0 ? '+' : '';
    return '$sign${mcm.toStringAsFixed(2)} M m³';
  }

  static List<String> availableStates({
    required List<KeralaBlock> keralaBlocks,
    required LiveStationsResult liveStations,
  }) {
    final states = <String>{};
    if (keralaBlocks.isNotEmpty) {
      states.add('Kerala');
    }
    if (liveStations.isAvailable) {
      for (final s in liveStations.stations) {
        if (s.state.trim().isNotEmpty) {
          states.add(s.state.trim());
        }
      }
    }
    final list = states.toList()..sort();
    if (list.remove('Kerala')) {
      list.insert(0, 'Kerala');
    }
    return list;
  }

  static List<String> districtsForState({
    required String state,
    required List<KeralaBlock> keralaBlocks,
    required LiveStationsResult liveStations,
  }) {
    final districts = <String>{};
    if (state.toLowerCase() == 'kerala') {
      for (final b in keralaBlocks) {
        if (b.displayDistrict.isNotEmpty) {
          districts.add(b.displayDistrict);
        }
      }
    }
    if (liveStations.isAvailable) {
      for (final s in liveStations.stations) {
        if (s.state.trim().toLowerCase() == state.toLowerCase() &&
            s.district.trim().isNotEmpty) {
          districts.add(toTitleCase(s.district.trim()));
        }
      }
    }
    return districts.toList()..sort();
  }

  static List<KeralaBlock> filterBlocks({
    required String state,
    String? district,
    String? blockCode,
    required List<KeralaBlock> keralaBlocks,
  }) {
    if (state.toLowerCase() != 'kerala') return const [];
    final targetDistrict =
        district != null && district.isNotEmpty ? canonicalDistrictKey(district) : null;
    return keralaBlocks.where((b) {
      if (targetDistrict != null &&
          canonicalDistrictKey(b.displayDistrict) != targetDistrict) {
        return false;
      }
      if (blockCode != null && blockCode.isNotEmpty && b.code != blockCode) {
        return false;
      }
      return true;
    }).toList();
  }

  static List<Station> filterStations({
    required String state,
    String? district,
    required LiveStationsResult liveStations,
  }) {
    if (!liveStations.isAvailable) return const [];
    return liveStations.stations
        .where((s) {
          if (s.state.trim().toLowerCase() != state.toLowerCase()) {
            return false;
          }
          if (district != null &&
              district.isNotEmpty &&
              s.district.trim().toLowerCase() != district.toLowerCase()) {
            return false;
          }
          return true;
        })
        .map((m) => m.toEntity())
        .toList();
  }

  static BlockClassificationCounts classifyBlocks(List<KeralaBlock> blocks) {
    int safe = 0;
    int semi = 0;
    int crit = 0;
    for (final b in blocks) {
      if (b.isCriticalOrWorse) {
        crit++;
      } else if (b.isSemiCritical) {
        semi++;
      } else if (b.isSafe) {
        safe++;
      }
    }
    return BlockClassificationCounts(
      total: blocks.length,
      safe: safe,
      semiCritical: semi,
      critical: crit,
    );
  }

  static List<DistrictPriorityRow> districtPriorities(
    List<KeralaBlock> blocks,
  ) {
    final grouped = <String, List<KeralaBlock>>{};
    for (final b in blocks) {
      grouped.putIfAbsent(b.displayDistrict, () => []).add(b);
    }

    final rows = grouped.entries.map((entry) {
      final counts = classifyBlocks(entry.value);
      final attention = counts.semiCritical + counts.critical;
      final share = counts.total == 0 ? 0.0 : attention / counts.total;
      final String priority;
      if (counts.critical > 0 || share >= 0.4) {
        priority = 'High';
      } else if (attention > 0) {
        priority = 'Moderate';
      } else {
        priority = 'Low';
      }

      return DistrictPriorityRow(
        district: entry.key,
        totalBlocks: counts.total,
        attentionBlocks: attention,
        criticalBlocks: counts.critical,
        semiCriticalBlocks: counts.semiCritical,
        safeBlocks: counts.safe,
        trendLabel: null,
        priorityLabel: priority,
      );
    }).toList();

    rows.sort((a, b) {
      final byCritical = b.criticalBlocks.compareTo(a.criticalBlocks);
      if (byCritical != 0) return byCritical;
      final byAttention = b.attentionBlocks.compareTo(a.attentionBlocks);
      if (byAttention != 0) return byAttention;
      return a.district.compareTo(b.district);
    });

    return rows;
  }
}
