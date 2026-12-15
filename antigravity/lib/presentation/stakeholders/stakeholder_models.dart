import 'package:flutter/material.dart';

enum StakeholderRole {
  farmers,
  policymakers,
  researchers,
  citizens,
}

extension StakeholderRoleX on StakeholderRole {
  String get id => switch (this) {
        StakeholderRole.farmers => 'farmers',
        StakeholderRole.policymakers => 'policymakers',
        StakeholderRole.researchers => 'researchers',
        StakeholderRole.citizens => 'citizens',
      };

  String get title => switch (this) {
        StakeholderRole.farmers => 'Farmers',
        StakeholderRole.policymakers => 'Policymakers',
        StakeholderRole.researchers => 'Researchers',
        StakeholderRole.citizens => 'Citizens',
      };

  String get dashboardTitle => switch (this) {
        StakeholderRole.farmers => 'Farmer Dashboard',
        StakeholderRole.policymakers => 'Policymaker Dashboard',
        StakeholderRole.researchers => 'Researcher Dashboard',
        StakeholderRole.citizens => 'Citizen Dashboard',
      };

  String get cardSubtitle => switch (this) {
        StakeholderRole.farmers =>
          'Crop, irrigation and groundwater guidance.',
        StakeholderRole.policymakers =>
          'Regional status and intervention priorities.',
        StakeholderRole.researchers =>
          'Scientific trends, forecasts and data quality.',
        StakeholderRole.citizens =>
          'Local water awareness and conservation.',
      };

  IconData get icon => switch (this) {
        StakeholderRole.farmers => Icons.agriculture,
        StakeholderRole.policymakers => Icons.account_balance,
        StakeholderRole.researchers => Icons.science,
        StakeholderRole.citizens => Icons.people,
      };

  /// Stakeholder accent colors (used only as accents within AquaViz's blue-and-white theme).
  Color get accentColor => switch (this) {
        StakeholderRole.farmers => const Color(0xFF16A34A),
        StakeholderRole.policymakers => const Color(0xFF1D4ED8),
        StakeholderRole.researchers => const Color(0xFF7C3AED),
        StakeholderRole.citizens => const Color(0xFFEA580C),
      };

  Color get softTint => switch (this) {
        StakeholderRole.farmers => const Color(0xFFECFDF5),
        StakeholderRole.policymakers => const Color(0xFFEFF6FF),
        StakeholderRole.researchers => const Color(0xFFF5F3FF),
        StakeholderRole.citizens => const Color(0xFFFFF7ED),
      };

  Color get borderTint => switch (this) {
        StakeholderRole.farmers => const Color(0xFFBBF7D0),
        StakeholderRole.policymakers => const Color(0xFFBFDBFE),
        StakeholderRole.researchers => const Color(0xFFDDD6FE),
        StakeholderRole.citizens => const Color(0xFFFED7AA),
      };

  String get routePath => '/stakeholders/$id';

  static StakeholderRole? fromId(String? value) {
    if (value == null) return null;
    for (final role in StakeholderRole.values) {
      if (role.id == value.toLowerCase()) return role;
    }
    return null;
  }
}

class DistrictPriorityRow {
  const DistrictPriorityRow({
    required this.district,
    required this.totalBlocks,
    required this.attentionBlocks,
    required this.criticalBlocks,
    required this.semiCriticalBlocks,
    required this.safeBlocks,
    this.trendLabel,
    required this.priorityLabel,
  });

  final String district;
  final int totalBlocks;
  final int attentionBlocks;
  final int criticalBlocks;
  final int semiCriticalBlocks;
  final int safeBlocks;
  final String? trendLabel;
  final String priorityLabel;
}

class BlockClassificationCounts {
  const BlockClassificationCounts({
    required this.total,
    required this.safe,
    required this.semiCritical,
    required this.critical,
  });

  final int total;
  final int safe;
  final int semiCritical;
  final int critical;

  double ratioFor(int count) => total == 0 ? 0.0 : (count / total).clamp(0.0, 1.0);
}

class TrendEndpointsResult {
  const TrendEndpointsResult({
    this.weeklyImageUrl,
    this.monthlyImageUrl,
    this.sensSlopeImageUrl,
    this.hasServerError = false,
  });

  final String? weeklyImageUrl;
  final String? monthlyImageUrl;
  final String? sensSlopeImageUrl;
  final bool hasServerError;
}
