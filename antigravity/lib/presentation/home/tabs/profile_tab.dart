import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/layout/content_frame.dart';
import '../../../core/theme/app_theme.dart';
import '../../auth/login_controller.dart';
import '../../common/widgets/custom_card.dart';

class ProfileTab extends ConsumerWidget {
  const ProfileTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);

    return SingleChildScrollView(
      child: ContentFrame.narrow(
        verticalPadding: AppTheme.spacingM,
        child: Column(
          children: [
            FutureBuilder<Map<String, String?>>(
              future: ref.read(loginControllerProvider.notifier).getUserInfo(),
              builder: (context, snapshot) {
                final email = snapshot.data?['email'] ?? 'Not signed in';
                final rawName = snapshot.data?['name'];
                final name = (rawName != null && rawName.trim().isNotEmpty)
                    ? rawName.trim()
                    : 'Guest User';

                return CustomCard(
                  type: CustomCardType.gradient,
                  gradientColors: [
                    theme.colorScheme.primary,
                    theme.colorScheme.secondary,
                  ],
                  child: Column(
                    children: [
                      CircleAvatar(
                        radius: 44,
                        backgroundColor: Colors.white,
                        child: Text(
                          name[0].toUpperCase(),
                          style: TextStyle(
                            fontSize: 40,
                            fontWeight: FontWeight.bold,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ),
                      const SizedBox(height: AppTheme.spacingM),
                      Text(
                        name,
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: AppTheme.spacingXS),
                      Text(
                        email,
                        style: TextStyle(
                          fontSize: 14,
                          color: Colors.white.withValues(alpha: 0.9),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: AppTheme.spacingL),
            CustomCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.groups_2_outlined),
                    title: const Text('Stakeholder Insights'),
                    subtitle: const Text(
                      'Farmers, Policymakers, Researchers & Citizens views',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => context.push('/community'),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.analytics_outlined),
                    title: const Text('Trend Analytics'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => context.push('/analytics'),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.sensors),
                    title: const Text('DWLR Stations'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => context.push('/stations'),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.settings_outlined),
                    title: const Text('Settings'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => context.push('/settings'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
