import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nova/core/theme/app_theme.dart';
import 'package:nova/core/theme/theme_provider.dart';
import 'package:nova/domain/entities/critical_state.dart';
import 'package:nova/domain/entities/region_summary.dart';
import 'package:nova/presentation/home/home_controller.dart';
import 'package:nova/presentation/home/home_screen.dart';
import 'package:nova/presentation/settings/settings_provider.dart';
import 'package:nova/presentation/settings/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubHomeController extends HomeController {
  @override
  Future<RegionSummary> build() async {
    return const RegionSummary(
      regionType: 'National',
      regionName: 'India',
      stationCount: 5260,
      stationsOnline: 4980,
      percentageCritical: 10.0,
      percentageWarning: 20.0,
      percentageNormal: 70.0,
      overallTrend: 'stable',
      averageGWLevel: -12.5,
      criticalDistrictsCount: 12,
      topCriticalStates: [
        CriticalState(
          stateName: 'Tamil Nadu',
          criticalDistrictsCount: 4,
          value: -1.5,
        ),
      ],
      narrativeSummary: 'Test summary',
    );
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'user_name': 'Hidden User',
      'user_email': 'hidden@example.com',
    });
  });

  group('SettingsNotifier', () {
    test('loads defaults and persists updated settings', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final initialState = container.read(settingsProvider);
      expect(initialState.textSize, AppTextSize.medium);
      expect(initialState.language, 'English');
      expect(initialState.criticalLevelAlerts, true);
      expect(initialState.autoSyncData, true);

      final notifier = container.read(settingsProvider.notifier);
      await notifier.setTextSize(AppTextSize.large);
      await notifier.setLanguage('Hindi');
      await notifier.setCriticalLevelAlerts(false);
      await notifier.setAutoSyncData(false);
      await notifier.setDailySummaryDigest(true);

      final updated = container.read(settingsProvider);
      expect(updated.textSize, AppTextSize.large);
      expect(updated.language, 'Hindi');
      expect(updated.criticalLevelAlerts, false);
      expect(updated.autoSyncData, false);
      expect(updated.dailySummaryDigest, true);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt(SettingsNotifier.textSizeKey), AppTextSize.large.index);
      expect(prefs.getString(SettingsNotifier.languageKey), 'Hindi');
      expect(prefs.getBool(SettingsNotifier.criticalAlertsKey), false);
      expect(prefs.getBool(SettingsNotifier.autoSyncKey), false);
      expect(prefs.getBool(SettingsNotifier.dailyDigestKey), true);
    });
  });

  group('SettingsScreen', () {
    Widget buildTestApp() {
      final router = GoRouter(
        initialLocation: '/settings',
        routes: [
          GoRoute(
            path: '/settings',
            builder: (context, state) => const SettingsScreen(),
          ),
          GoRoute(
            path: '/login',
            builder: (context, state) => const Scaffold(
              body: Center(child: Text('Login Route')),
            ),
          ),
        ],
      );

      return ProviderScope(
        overrides: [
          homeControllerProvider.overrideWith(() => _StubHomeController()),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            final themeState = ref.watch(themeNotifierProvider);
            final settingsState = ref.watch(settingsProvider);
            return MaterialApp.router(
              theme: AppTheme.getTheme(themeState.themeType, false),
              darkTheme: AppTheme.getTheme(themeState.themeType, true),
              themeMode:
                  themeState.isDarkMode ? ThemeMode.dark : ThemeMode.light,
              builder: (context, child) {
                return MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler:
                        TextScaler.linear(settingsState.textSize.scaleFactor),
                  ),
                  child: child ?? const SizedBox.shrink(),
                );
              },
              routerConfig: router,
            );
          },
        ),
      );
    }

    testWidgets('renders requested sections without profile info', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      // Sections & items (scroll down for lower sections)
      expect(find.text('Display'), findsOneWidget);
      expect(find.text('Dark mode'), findsOneWidget);
      expect(find.text('Text size'), findsOneWidget);

      expect(find.text('Language and Alerts'), findsOneWidget);
      expect(find.text('Language'), findsOneWidget);
      expect(find.text('Critical level alerts'), findsOneWidget);
      expect(find.text('Notification preferences'), findsOneWidget);

      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pumpAndSettle();

      expect(find.text('Data'), findsOneWidget);
      expect(find.text('Auto-sync data'), findsOneWidget);
      expect(find.text('Last updated'), findsOneWidget);

      expect(find.text('Support'), findsOneWidget);
      expect(find.text('Help and support'), findsOneWidget);
      expect(find.text('About Aquaviz'), findsOneWidget);
      expect(find.text('v1.0.0'), findsOneWidget);

      // Separate red Log out button
      await tester.ensureVisible(find.text('Log out'));
      await tester.pumpAndSettle();
      expect(find.text('Log out'), findsOneWidget);

      // No profile/user information shown
      expect(find.text('Hidden User'), findsNothing);
      expect(find.text('hidden@example.com'), findsNothing);
      expect(find.text('Edit profile'), findsNothing);
      expect(find.text('Change Role'), findsNothing);
    });

    testWidgets('functional controls update state and open sheets', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(buildTestApp());
      await tester.pumpAndSettle();

      // Toggle Dark mode
      await tester.tap(find.text('Dark mode'));
      await tester.pumpAndSettle();
      final switchTile = tester.widget<SwitchListTile>(
        find.widgetWithText(SwitchListTile, 'Dark mode'),
      );
      expect(switchTile.value, true);

      // Change Text size to Large
      await tester.tap(find.text('Text size'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Large'));
      await tester.pumpAndSettle();
      expect(find.text('Large'), findsOneWidget);

      // Change Language to Hindi
      await tester.tap(find.text('Language'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hindi'));
      await tester.pumpAndSettle();
      expect(find.text('Hindi'), findsOneWidget);

      // Toggle Notification preferences
      await tester.tap(find.text('Notification preferences'));
      await tester.pumpAndSettle();
      expect(find.text('Threshold breach alerts'), findsOneWidget);
      await tester.tap(find.text('Daily summary digest'));
      await tester.pumpAndSettle();
      final digestSwitch = tester.widget<SwitchListTile>(
        find.widgetWithText(SwitchListTile, 'Daily summary digest'),
      );
      expect(digestSwitch.value, true);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      // Trigger Last updated sync
      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Last updated'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Last updated'));
      await tester.pumpAndSettle();
      expect(find.text('Groundwater data synced'), findsOneWidget);

      // Open Help and support sheet
      await tester.ensureVisible(find.text('Help and support'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Help and support'));
      await tester.pumpAndSettle();
      expect(find.text('DWLR Station Monitoring'), findsOneWidget);
      await tester.ensureVisible(find.text('Close'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      // Open About Aquaviz dialog
      await tester.ensureVisible(find.text('About Aquaviz'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('About Aquaviz'));
      await tester.pumpAndSettle();
      expect(find.text('Aquaviz'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      // Log out navigates to /login
      await tester.ensureVisible(find.text('Log out'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Log out'));
      await tester.pumpAndSettle();
      expect(find.text('Login Route'), findsOneWidget);
    });
  });

  group('HomeScreen Profile & Settings navigation', () {
    testWidgets('mobile bottom nav keeps Profile and opens Settings from Profile',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            homeControllerProvider.overrideWith(() => _StubHomeController()),
          ],
          child: const MaterialApp(
            home: HomeScreen(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));

      final bottomNav = find.byType(BottomNavigationBar);
      expect(find.descendant(of: bottomNav, matching: find.text('Profile')), findsOneWidget);
      expect(find.descendant(of: bottomNav, matching: find.text('Community')), findsOneWidget);
      expect(find.descendant(of: bottomNav, matching: find.text('Settings')), findsNothing);

      await tester.tap(find.descendant(of: bottomNav, matching: find.text('Profile')));
      await tester.pumpAndSettle();

      expect(find.text('Settings'), findsOneWidget);
    });
  });
}
