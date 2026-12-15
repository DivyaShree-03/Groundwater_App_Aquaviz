import 'package:latlong2/latlong.dart';

/// Assessment block parsed from `assets/data/kerala_blocks.geojson`.
///
/// Note: Groundwater assessment [category] (Safe / Semi Critical / Critical /
/// Over-Exploited) is stored separately from water-level change ([dh]) and
/// calculated storage change, which are only available when paired telemetry
/// exists.
class KeralaBlock {
  const KeralaBlock({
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

  String get displayName => _toTitleCase(block);
  String get displayDistrict => _toTitleCase(district);

  /// Canonical classification bucket used across Policymaker/Citizen/Farmer views.
  String get normalizedCategory {
    final lower = category.trim().toLowerCase();
    if (lower.contains('over')) return 'Over-Exploited';
    if (lower.contains('semi')) return 'Semi-Critical';
    if (lower.contains('critical')) return 'Critical';
    if (lower.contains('safe')) return 'Safe';
    return category.trim().isEmpty ? 'Unknown' : _toTitleCase(category);
  }

  bool get isSafe => normalizedCategory == 'Safe';
  bool get isSemiCritical => normalizedCategory == 'Semi-Critical';
  bool get isCriticalOrWorse =>
      normalizedCategory == 'Critical' ||
      normalizedCategory == 'Over-Exploited';
  bool get needsAttention => isSemiCritical || isCriticalOrWorse;

  static String _toTitleCase(String input) {
    return input
        .trim()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .map((word) =>
            word[0].toUpperCase() + word.substring(1).toLowerCase())
        .join(' ');
  }
}
