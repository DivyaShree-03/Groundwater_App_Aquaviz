import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'citizens_dashboard_view.dart';
import 'farmers_dashboard_view.dart';
import 'policymakers_dashboard_view.dart';
import 'researchers_dashboard_view.dart';
import 'stakeholder_models.dart';

/// Routed screen wrapper for opening any stakeholder dashboard directly
/// (e.g., from Mobile Stakeholder Insights cards or deep links).
class StakeholderScreen extends StatelessWidget {
  const StakeholderScreen({
    super.key,
    required this.role,
  });

  final StakeholderRole role;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(role.title),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/home');
            }
          },
        ),
      ),
      body: switch (role) {
        StakeholderRole.farmers => const FarmersDashboardView(),
        StakeholderRole.policymakers => const PolicymakersDashboardView(),
        StakeholderRole.researchers => const ResearchersDashboardView(),
        StakeholderRole.citizens => const CitizensDashboardView(),
      },
    );
  }
}
