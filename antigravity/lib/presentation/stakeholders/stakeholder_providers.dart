import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/datasources/groundwater_remote_data_source.dart';
import '../../domain/entities/kerala_block.dart';
import '../../domain/entities/station.dart';
import 'stakeholder_models.dart';

/// Live DWLR stations without silent mock fallback.
final liveStationsProvider = FutureProvider<LiveStationsResult>((ref) async {
  final ds = ref.watch(groundwaterRemoteDataSourceProvider);
  return ds.fetchLiveStations();
});

/// Provisional model-derived (HGB) recharge estimate for a state/district.
final provisionalRechargeProvider = FutureProvider.family<
    RechargeEstimationResult, ({String? state, String? district})>(
  (ref, args) async {
    final ds = ref.watch(groundwaterRemoteDataSourceProvider);
    return ds.fetchProvisionalRecharge(
      state: args.state,
      district: args.district,
    );
  },
);

/// District/state alerts from the existing `POST /alerts` endpoint.
final districtAlertsProvider = FutureProvider.family<Map<String, dynamic>?,
    ({String state, String district})>(
  (ref, args) async {
    final ds = ref.watch(groundwaterRemoteDataSourceProvider);
    return ds.getAlerts(args.state, args.district);
  },
);

/// Trend plot URLs from `/trend/weekly`, `/trend/monthly`, and `/trend/sens-slope`.
final researcherTrendsProvider = FutureProvider.family<TrendEndpointsResult,
    ({String state, String district})>(
  (ref, args) async {
    final ds = ref.watch(groundwaterRemoteDataSourceProvider);
    final results = await Future.wait([
      ds.getWeeklyTrend(args.state, args.district),
      ds.getMonthlyTrend(args.state, args.district),
      ds.getSensSlopeTrend(args.state, args.district),
    ]);

    bool serverErr = false;
    String? clean(String? raw) {
      if (raw == 'SERVER_ERROR') {
        serverErr = true;
        return null;
      }
      return raw;
    }

    return TrendEndpointsResult(
      weeklyImageUrl: clean(results[0]),
      monthlyImageUrl: clean(results[1]),
      sensSlopeImageUrl: clean(results[2]),
      hasServerError: serverErr,
    );
  },
);

/// Shared aggregation helpers so all stakeholder views use identical logic.
class StakeholderAnalyticsHelper {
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
    // Put Kerala first so it remains the natural default.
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
          districts.add(s.district.trim());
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
    return keralaBlocks.where((b) {
      if (district != null &&
          district.isNotEmpty &&
          b.displayDistrict.toLowerCase() != district.toLowerCase()) {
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
        trendLabel: null, // No live per-district slope endpoint wired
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
