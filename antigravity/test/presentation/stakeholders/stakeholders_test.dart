import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nova/core/theme/app_theme.dart';
import 'package:nova/data/datasources/groundwater_remote_data_source.dart';
import 'package:nova/data/datasources/kerala_blocks_data_source.dart';
import 'package:nova/data/models/nwdp_models.dart';
import 'package:nova/data/repositories/nwdp_providers.dart';
import 'package:nova/domain/entities/critical_state.dart';
import 'package:nova/domain/entities/kerala_block.dart';
import 'package:nova/domain/entities/region_summary.dart';
import 'package:nova/domain/entities/station.dart';
import 'package:nova/presentation/home/home_controller.dart';
import 'package:nova/presentation/home/home_screen.dart';
import 'package:nova/presentation/home/tabs/dashboard_tab.dart';
import 'package:nova/presentation/map/map_controller.dart' as app_map;
import 'package:nova/presentation/map/map_screen.dart';
import 'package:nova/presentation/stakeholders/citizens_dashboard_view.dart';
import 'package:nova/presentation/stakeholders/export/groundwater_pdf_exporter.dart';
import 'package:nova/presentation/stakeholders/farmers_dashboard_view.dart';
import 'package:nova/presentation/stakeholders/policymakers_dashboard_view.dart';
import 'package:nova/presentation/stakeholders/researchers_dashboard_view.dart';
import 'package:nova/presentation/stakeholders/stakeholder_models.dart';
import 'package:nova/presentation/stakeholders/stakeholder_providers.dart';
import 'package:nova/presentation/stakeholders/stakeholder_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeHomeController extends HomeController {
  @override
  Future<RegionSummary> build() async {
    return const RegionSummary(
      regionType: 'National',
      regionName: 'India',
      stationCount: 5260,
      stationsOnline: 5100,
      percentageCritical: 12.0,
      percentageWarning: 18.0,
      percentageNormal: 70.0,
      overallTrend: 'stable',
      averageGWLevel: -12.5,
      criticalDistrictsCount: 38,
      topCriticalStates: [
        CriticalState(
          stateName: 'Tamil Nadu',
          criticalDistrictsCount: 18,
          value: -1.8,
        ),
      ],
      narrativeSummary: 'Summary.',
    );
  }
}

final _sampleBlocks = <KeralaBlock>[
  const KeralaBlock(
    code: 'KL001',
    block: 'TUNERI',
    district: 'KOZHIKKODE',
    category: 'Safe',
    aquifer: 'Gneiss',
    sy: 1.5,
    areaKm2: 163.2,
    rings: [],
  ),
  const KeralaBlock(
    code: 'KL002',
    block: 'KANNUR',
    district: 'KANNUR',
    category: 'Semi Critical',
    aquifer: 'Laterite',
    sy: 2.5,
    areaKm2: 123.7,
    rings: [],
  ),
  const KeralaBlock(
    code: 'KL003',
    block: 'CHITTUR',
    district: 'PALAKKAD',
    category: 'Critical',
    aquifer: 'Charnockite',
    sy: 3.0,
    areaKm2: 200.0,
    rings: [],
  ),
];

class _FakeMapController extends app_map.MapController {
  @override
  Future<List<Station>> build() async => [
        Station(
          id: '1',
          name: 'Kochi Port',
          code: 'KL002',
          latitude: 9.9312,
          longitude: 76.2673,
          state: 'Kerala',
          district: 'Ernakulam',
          status: 'semi critical',
          lastUpdatedAt: DateTime(2026, 12, 15),
          latestWaterLevel: -12.4,
        ),
      ];
}

List<Override> _testOverrides({List<KeralaBlock>? blocks}) => [
      homeControllerProvider.overrideWith(_FakeHomeController.new),
      app_map.mapControllerProvider.overrideWith(_FakeMapController.new),
      keralaBlocksProvider.overrideWith((ref) async => blocks ?? _sampleBlocks),
      liveStationsProvider.overrideWith(
        (ref) async => const LiveStationsResult(
          stations: [],
          isAvailable: false,
          errorMessage: 'Offline in test',
        ),
      ),
      provisionalRechargeProvider.overrideWith(
        (ref, args) async => const RechargeEstimationResult(
          isAvailable: false,
          errorMessage: 'Offline in test',
        ),
      ),
      districtAlertsProvider.overrideWith((ref, args) async => null),
      researcherTrendsProvider.overrideWith(
        (ref, args) async => const TrendEndpointsResult(),
      ),
      nwdpStatesProvider.overrideWith(
        (ref) async => const NwdpStatesResponse(
          source: 'NWDP',
          totalStates: 1,
          states: ['Kerala'],
        ),
      ),
      nwdpStatusProvider.overrideWith(
        (ref) async => const NwdpStatus(source: 'NWDP', cache: {}),
      ),
      nwdpStationsByStateProvider.overrideWith(
        (ref, state) async => const <NwdpStation>[],
      ),
      nwdpReadingsByStateProvider.overrideWith(
        (ref, state) async => const <NwdpReading>[],
      ),
      nwdpStateReadingsWithStatusProvider.overrideWith(
        (ref, state) async => NwdpStateReadingsState(
          stateName: state,
          readings: const <NwdpReading>[],
          isRefreshPending: false,
        ),
      ),
      nwdpSummaryByStateProvider.overrideWith(
        (ref, state) async => NwdpSummary(
          source: 'NWDP',
          state: state,
          totalStations: 0,
          stationsWithReadings: 0,
          stationsWithoutReadings: 0,
        ),
      ),
      nwdpKeralaStorageChangeProvider.overrideWith(
        (ref, district) async => NwdpStorageChangeResponse(
          state: 'Kerala',
          district: district,
          totalBlocks: 0,
          data: const <NwdpStorageBlock>[],
        ),
      ),
    ];

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
      'Mobile bottom nav has 5 exact items and Community opens Stakeholder Insights',
      (tester) async {
    tester.view.physicalSize = const Size(400, 850);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final router = GoRouter(
      initialLocation: '/home',
      routes: [
        GoRoute(
          path: '/home',
          builder: (_, __) => const HomeScreen(),
        ),
        GoRoute(
          path: '/stakeholders/:role',
          builder: (_, state) {
            final role = StakeholderRoleX.fromId(state.pathParameters['role']) ??
                StakeholderRole.farmers;
            return StakeholderScreen(role: role);
          },
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: _testOverrides(),
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    final bar =
        tester.widget<BottomNavigationBar>(find.byType(BottomNavigationBar));
    expect(
      bar.items.map((e) => e.label).toList(),
      ['Dashboard', 'Map', 'Live Data', 'Community', 'Profile'],
    );

    await tester.tap(
      find.descendant(
        of: find.byType(BottomNavigationBar),
        matching: find.text('Community'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Stakeholder Insights'), findsOneWidget);
    expect(find.text('Farmers'), findsOneWidget);
    expect(find.text('Policymakers'), findsOneWidget);
    expect(find.text('Researchers'), findsOneWidget);
    expect(find.text('Citizens'), findsOneWidget);
    expect(find.text('Kerala groundwater at a glance'), findsOneWidget);
    expect(find.text('3'), findsOneWidget); // 3 sample blocks

    // Tapping Farmers opens Farmer Dashboard
    await tester.tap(find.text('Farmers'));
    await tester.pumpAndSettle();
    expect(find.text('Farmer Advisory'), findsOneWidget);
    expect(find.text('Farmer Dashboard'), findsNothing);
    expect(find.text('Seasonal Alerts'), findsNothing);
  });

  testWidgets(
      'Web sidebar exposes Farmers, Policymakers, Researchers and Citizens directly',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 850);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: _testOverrides(),
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(BottomNavigationBar), findsNothing);
    final sidebar = find.byKey(const Key('web_sidebar'));
    expect(sidebar, findsOneWidget);

    // Web sidebar structure: Dashboard, Map, Live Data, expandable Stakeholder Views, Settings (no Analytics)
    expect(find.descendant(of: sidebar, matching: find.text('Dashboard')), findsOneWidget);
    expect(find.descendant(of: sidebar, matching: find.text('Map')), findsOneWidget);
    expect(find.descendant(of: sidebar, matching: find.text('Live Data')), findsOneWidget);
    expect(find.descendant(of: sidebar, matching: find.text('Analytics')), findsNothing);
    expect(find.descendant(of: sidebar, matching: find.text('Stakeholder Views')), findsOneWidget);
    expect(find.descendant(of: sidebar, matching: find.text('Farmers')), findsOneWidget);
    expect(find.descendant(of: sidebar, matching: find.text('Policymakers')), findsOneWidget);
    expect(find.descendant(of: sidebar, matching: find.text('Researchers')), findsOneWidget);
    expect(find.descendant(of: sidebar, matching: find.text('Citizens')), findsOneWidget);
    expect(find.descendant(of: sidebar, matching: find.text('Settings')), findsOneWidget);
    expect(find.descendant(of: sidebar, matching: find.text('Community')), findsNothing);
    expect(find.descendant(of: sidebar, matching: find.text('AquaViz')), findsNothing);
    expect(find.text('Welcome'), findsOneWidget);
    expect(find.textContaining('Welcome,'), findsNothing);
    // Kerala is the default selection while All States is in the State dropdown
    final stateDropdown = find.byWidgetPredicate(
      (w) => w is DropdownButton<String> && w.value == 'Kerala',
    );
    expect(stateDropdown, findsOneWidget);
    expect(find.text('Water Levels'), findsOneWidget);
    expect(find.text('NWDP latest reporting cycle'), findsOneWidget);
    expect(find.text('NWDP reporting cycle'), findsNothing);
    // Logo + title centered in top AppBar, search action removed
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.byIcon(Icons.water_drop)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.byIcon(Icons.search)),
      findsNothing,
    );

    // Sidebar stretches from the AppBar bottom without vertical centering gap
    final appBarRect = tester.getRect(find.byType(AppBar));
    final sidebarRect = tester.getRect(sidebar);
    final dashboardNavRect = tester.getRect(
      find.descendant(of: sidebar, matching: find.text('Dashboard')),
    );
    expect(sidebarRect.top, closeTo(appBarRect.bottom, 0.5));
    expect(sidebarRect.height, closeTo(850 - appBarRect.bottom, 0.5));
    expect(dashboardNavRect.top - sidebarRect.top, lessThanOrEqualTo(24));

    final sidebarContainer = tester.widget<Container>(sidebar);
    final sidebarContext = tester.element(sidebar);
    final expectedSidebarColor = Color.alphaBlend(
      Theme.of(sidebarContext).colorScheme.primary.withValues(alpha: 0.08),
      Theme.of(sidebarContext).colorScheme.surface,
    );
    final sidebarDecoration = sidebarContainer.decoration as BoxDecoration;
    expect(sidebarDecoration.color, expectedSidebarColor);
    expect(
      sidebarDecoration.border,
      const Border(top: BorderSide(color: Colors.white, width: 1)),
    );

    // Collapsing and expanding Stakeholder Views works cleanly
    await tester.tap(find.descendant(of: sidebar, matching: find.text('Stakeholder Views')));
    await tester.pumpAndSettle();
    expect(find.descendant(of: sidebar, matching: find.text('Farmers')), findsNothing);
    await tester.tap(find.descendant(of: sidebar, matching: find.text('Stakeholder Views')));
    await tester.pumpAndSettle();
    expect(find.descendant(of: sidebar, matching: find.text('Farmers')), findsOneWidget);

    // Live Data view matches Image 3 without Rainfall or Evapotranspiration
    await tester.tap(find.descendant(of: sidebar, matching: find.text('Live Data')));
    await tester.pumpAndSettle();
    expect(find.text('Dynamic Real-Time Analysis'), findsOneWidget);
    expect(find.text('Provisional Recharge Estimate (HGB)'), findsOneWidget);
    expect(find.text('Recent Station Readings'), findsOneWidget);
    expect(find.textContaining('Rainfall'), findsNothing);
    expect(find.textContaining('Evapotranspiration'), findsNothing);

    await tester.tap(find.descendant(of: sidebar, matching: find.text('Policymakers')));
    await tester.pumpAndSettle();
    expect(find.text('Policymaker Dashboard'), findsNothing);
    expect(find.text('Block Classification Distribution'), findsOneWidget);
    expect(find.text('District-wise Intervention Priority'), findsOneWidget);
    expect(find.text('Suggested Interventions'), findsOneWidget);
    expect(find.text('Community Water Concerns'), findsNothing);
    expect(find.text('Open groundwater governance map'), findsNothing);

    await tester.tap(find.descendant(of: sidebar, matching: find.text('Researchers')));
    await tester.pumpAndSettle();
    expect(find.text('Researcher Dashboard'), findsNothing);
    expect(find.text('Forecast Horizon'), findsOneWidget);
    expect(find.text('7 Days'), findsOneWidget);
    expect(find.text('30 Days'), findsOneWidget);
    expect(find.text('90 Days'), findsNothing);
    expect(find.text('Groundwater Trend'), findsOneWidget);
    expect(find.text('Forecast Analysis'), findsOneWidget);
    expect(find.textContaining('Provisional Recharge Estimate'), findsNothing);

    await tester.tap(find.descendant(of: sidebar, matching: find.text('Citizens')));
    await tester.pumpAndSettle();
    expect(find.text('Citizen Dashboard'), findsNothing);
    expect(find.text('Water Situation in Your Area'), findsOneWidget);
    expect(find.text('Water Calculators'), findsOneWidget);
    expect(find.text('Seasonal Water Alert'), findsNothing);
    expect(find.text('Water-Saving Challenge'), findsNothing);
    expect(find.text('Explore Groundwater Map'), findsNothing);
  });

  testWidgets(
      'FarmersDashboardView renders missing telemetry as em-dash without inventing fake data',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: _testOverrides(),
        child: const MaterialApp(
          home: Scaffold(body: FarmersDashboardView()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('— m'), findsOneWidget);
    expect(find.text('— m³'), findsOneWidget);
    expect(find.text('Explore groundwater map'), findsNothing);
    expect(find.byIcon(Icons.open_in_new), findsNothing);
  });

  testWidgets(
      'PolicymakersDashboardView renders block classifications and priority table',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: _testOverrides(),
        child: const MaterialApp(
          home: Scaffold(body: PolicymakersDashboardView()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('3'), findsOneWidget); // Blocks monitored
    expect(find.text('1'), findsWidgets); // 1 Critical block
    expect(find.text('Policymaker Dashboard'), findsNothing);
    expect(find.text('Community Water Concerns'), findsNothing);
    expect(find.text('Open groundwater governance map'), findsNothing);
  });

  testWidgets(
      'ResearchersDashboardView renders static evaluation metrics, hides Sen\'s Slope and RMSE',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: _testOverrides(),
        child: const MaterialApp(
          home: Scaffold(body: ResearchersDashboardView()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Researcher Dashboard'), findsNothing);
    expect(find.text('7 Days'), findsOneWidget);
    expect(find.text('30 Days'), findsOneWidget);
    expect(find.text('90 Days'), findsNothing);
    expect(find.text('Groundwater Trend'), findsOneWidget);
    expect(find.text('Forecast Analysis'), findsOneWidget);
    expect(find.text("Sen's Slope (Trend)"), findsNothing);
    expect(find.text('RMSE'), findsNothing);
    expect(find.text('Combined forecasting performance'), findsOneWidget);
    expect(find.text('0.858'), findsOneWidget);
    expect(find.text('0.1345 m'), findsOneWidget);
    expect(find.text('Average R²'), findsOneWidget);
    expect(find.text('Average MAE'), findsOneWidget);
    expect(find.textContaining('Provisional Recharge Estimate'), findsNothing);

    // Tapping 30 Days updates selection without errors
    await tester.tap(find.text('30 Days'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'CitizensDashboardView renders calculators and citizen awareness cards',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: _testOverrides(),
        child: const MaterialApp(
          home: Scaffold(body: CitizensDashboardView()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Citizen Dashboard'), findsNothing);
    expect(find.text('Water Situation in Your Area'), findsOneWidget);
    expect(find.text('Tank Storage'), findsOneWidget);
    expect(find.text('Rainwater Harvesting'), findsOneWidget);
    expect(find.text('Seasonal Water Alert'), findsNothing);
    expect(find.text('Water-Saving Challenge'), findsNothing);
    expect(find.text('Explore Groundwater Map'), findsNothing);
  });

  testWidgets(
      'Clicking Dashboard map card keeps navbar and opens Map view inside HomeScreen',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final router = GoRouter(
      initialLocation: '/home',
      routes: [
        GoRoute(
          path: '/home',
          builder: (_, __) => const HomeScreen(),
        ),
        GoRoute(
          path: '/map',
          builder: (_, __) => const Scaffold(
            body: Center(child: Text('Full Map Route')),
          ),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: _testOverrides(),
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(FlutterMap), findsOneWidget);
    await tester.ensureVisible(find.byType(FlutterMap));
    await tester.tapAt(tester.getCenter(find.byType(FlutterMap)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Full Map Route'), findsNothing);
    expect(find.byKey(const Key('web_sidebar')), findsOneWidget);
    final mapScreen = tester.widget<MapScreen>(find.byType(MapScreen));
    expect(mapScreen.showAppBar, isFalse);
  });

  testWidgets(
      'Clicking Dashboard map card on mobile keeps bottom navbar and opens Map view',
      (tester) async {
    tester.view.physicalSize = const Size(400, 850);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: _testOverrides(),
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byType(FlutterMap));
    await tester.tapAt(tester.getCenter(find.byType(FlutterMap)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    final bar =
        tester.widget<BottomNavigationBar>(find.byType(BottomNavigationBar));
    expect(bar.currentIndex, 1);
    final mapScreen = tester.widget<MapScreen>(find.byType(MapScreen));
    expect(mapScreen.showAppBar, isFalse);
  });

  testWidgets(
      'Standalone DashboardTab without onOpenMap falls back to /map route',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final router = GoRouter(
      initialLocation: '/dashboard',
      routes: [
        GoRoute(
          path: '/dashboard',
          builder: (_, __) => const Scaffold(body: DashboardTab()),
        ),
        GoRoute(
          path: '/map',
          builder: (_, __) => const Scaffold(
            body: Center(child: Text('Full Map Route')),
          ),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: _testOverrides(),
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byType(FlutterMap));
    await tester.tapAt(tester.getCenter(find.byType(FlutterMap)));
    await tester.pumpAndSettle();

    expect(find.text('Full Map Route'), findsOneWidget);
  });

  for (final width in [400.0, 700.0, 1000.0, 1280.0, 1440.0, 1600.0, 1920.0]) {
    testWidgets(
        'Live Data tab renders without overflow at ${width.toInt()}dp wide',
        (tester) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: _testOverrides(),
          child: MaterialApp(
            theme: width >= 1280
                ? AppTheme.getTheme(AppThemeType.nova, false)
                : null,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(width >= 1600 ? 1.15 : 1.0),
              ),
              child: child!,
            ),
            home: const HomeScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final sidebar = find.byKey(const Key('web_sidebar'));
      if (tester.any(sidebar)) {
        await tester.tap(
          find.descendant(of: sidebar, matching: find.text('Live Data')),
        );
      } else {
        await tester.tap(
          find.descendant(
            of: find.byType(BottomNavigationBar),
            matching: find.text('Live Data'),
          ),
        );
      }
      await tester.pumpAndSettle();

      expect(find.text('Provisional Recharge Estimate (HGB)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
      'State dropdown keeps Kerala default and choosing All States shows 28 States & 8 UTs on Dashboard',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: _testOverrides(),
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
    await tester.pumpAndSettle();

    final stateDropdown = find.byWidgetPredicate(
      (w) => w is DropdownButton<String> && w.value == 'Kerala',
    );
    expect(stateDropdown, findsOneWidget);

    await tester.tap(stateDropdown);
    await tester.pumpAndSettle();

    expect(find.text('All States'), findsWidgets);
    await tester.tap(find.text('All States').last);
    await tester.pumpAndSettle();

    expect(find.text('28 States & 8 UTs'), findsOneWidget);
    expect(find.text('All India coverage'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Researchers Observation Pair toggles Bar Graph and Export Sheet exposes working PDF export',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final sampleReading = NwdpReading(
      id: 'KL_ST_01',
      station: 'Aluva Station',
      state: 'Kerala',
      district: 'ERNAKULAM',
      latitude: 10.1,
      longitude: 76.3,
      latest: NwdpObservation(
        gwl: -4.25,
        rawTimestamp: '2026-12-17 06:00',
        timestamp: DateTime(2026, 12, 17, 6, 0),
      ),
      previous: NwdpObservation(
        gwl: -4.60,
        rawTimestamp: '2026-12-16 06:00',
        timestamp: DateTime(2026, 12, 16, 6, 0),
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ..._testOverrides(),
          nwdpStateReadingsWithStatusProvider.overrideWith(
            (ref, state) async => NwdpStateReadingsState(
              stateName: state,
              readings: [sampleReading],
              isRefreshPending: false,
            ),
          ),
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.15),
            ),
            child: child!,
          ),
          home: const Scaffold(body: ResearchersDashboardView()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Observation Pair: Aluva Station'), findsOneWidget);
    final barToggle =
        find.byKey(const Key('observation_pair_bar_graph_toggle'));
    expect(barToggle, findsOneWidget);
    expect(find.byKey(const Key('observation_pair_bar_chart')), findsNothing);

    await tester.tap(barToggle);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('observation_pair_bar_chart')), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Open Export Report sheet and verify Export as PDF button is enabled
    final exportBtn = find.text('Export Report (PDF / CSV)');
    await tester.ensureVisible(exportBtn);
    await tester.tap(exportBtn);
    await tester.pumpAndSettle();

    expect(find.text('PDF unavailable'), findsNothing);
    final pdfBtnFinder = find.byKey(const Key('export_as_pdf_button'));
    expect(pdfBtnFinder, findsOneWidget);
    expect(find.text('Export as PDF'), findsOneWidget);

    final pdfBytes = await buildGroundwaterReportPdfBytes(
      state: 'Kerala',
      district: null,
      horizonLabel: '7 Days (Persistence)',
      blocks: _sampleBlocks,
      readings: [sampleReading],
    );
    expect(ascii.decode(pdfBytes.take(5).toList()), '%PDF-');
  });

  testWidgets(
      'Policymakers District-wise Intervention Priority table renders CGWB Priority within card bounds',
      (tester) async {
    const realisticBlocks = <KeralaBlock>[
      KeralaBlock(
        code: 'KL001',
        block: 'NEYYATTINKARA',
        district: 'THIRUVANANTHAPURAM',
        category: 'Semi Critical',
        aquifer: 'Laterite',
        sy: 2.0,
        areaKm2: 140.0,
        rings: [],
      ),
      KeralaBlock(
        code: 'KL002',
        block: 'NEDUMANGAD',
        district: 'THIRUVANANTHAPURAM',
        category: 'Safe',
        aquifer: 'Gneiss',
        sy: 1.5,
        areaKm2: 150.0,
        rings: [],
      ),
      KeralaBlock(
        code: 'KL003',
        block: 'VARKALA',
        district: 'THIRUVANANTHAPURAM',
        category: 'Safe',
        aquifer: 'Laterite',
        sy: 2.0,
        areaKm2: 120.0,
        rings: [],
      ),
      KeralaBlock(
        code: 'KL004',
        block: 'CHITTUR',
        district: 'PALAKKAD',
        category: 'Critical',
        aquifer: 'Charnockite',
        sy: 3.0,
        areaKm2: 200.0,
        rings: [],
      ),
    ];

    for (final width in [1440.0, 1280.0]) {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: _testOverrides(blocks: realisticBlocks),
          child: const MaterialApp(home: HomeScreen()),
        ),
      );
      await tester.pumpAndSettle();

      final sidebar = find.byKey(const Key('web_sidebar'));
      await tester.tap(
        find.descendant(of: sidebar, matching: find.text('Policymakers')),
      );
      await tester.pumpAndSettle();

      final tableFinder = find.byType(DataTable);
      expect(tableFinder, findsOneWidget);
      expect(find.text('CGWB Priority'), findsOneWidget);
      expect(find.text('High'), findsWidgets);
      expect(find.text('Moderate'), findsWidgets);

      final tableRect = tester.getRect(tableFinder);
      final scrollRect = tester.getRect(
        find.ancestor(
          of: tableFinder,
          matching: find.byType(SingleChildScrollView),
        ).first,
      );
      expect(tableRect.width, lessThanOrEqualTo(scrollRect.width + 0.5));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets(
      'FarmersDashboardView Crop Guidance skips API at All Districts, queries current month at District, shows details, loading, and cold cache states',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final calledQueries = <CropGuidanceQuery>[];
    final completer = Completer<CropGuidanceResponse>();

    final baseOverrides = _testOverrides()
        .where((o) => true)
        .toList()
      ..addAll([
        nwdpStationsByStateProvider.overrideWith(
          (ref, state) async => const [
            NwdpStation(
              id: 'NWDP_KER_11',
              station: 'Station Eleven',
              state: 'Kerala',
              district: 'KOTTAYAM',
            ),
          ],
        ),
        cropGuidanceProvider.overrideWith((ref, query) {
          calledQueries.add(query);
          return completer.future;
        }),
      ]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: baseOverrides,
        child: const MaterialApp(
          home: Scaffold(body: FarmersDashboardView()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // All Districts selected initially -> no crop API call made.
    expect(calledQueries, isEmpty);
    expect(find.text('Select a district to view crop guidance.'), findsOneWidget);

    // Select District Kottayam -> loading state shown & currentMonth sent automatically.
    await tester.tap(find.text('All Districts'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kottayam').last);
    await tester.pump();

    expect(calledQueries.length, 1);
    expect(calledQueries.single.stateName, 'Kerala');
    expect(calledQueries.single.district, 'Kottayam');
    expect(calledQueries.single.month, DateTime.now().month);
    expect(find.text('Loading recommendations...'), findsOneWidget);

    // Complete with real-shaped response -> compact preview & details sheet.
    completer.complete(
      CropGuidanceResponse.fromJson({
        'source': 'NWDP',
        'state': 'Kerala',
        'district': 'Kottayam',
        'groundwater_summary': {
          'state': 'Kerala',
          'district': 'Kottayam',
          'groundwater_level_m': -4.21,
          'aggregation_method': 'median',
          'total_district_stations': 19,
          'stations_used': 11,
          'stations_excluded_stale': 3,
          'stations_excluded_invalid': 5,
          'latest_reading_timestamp': '2026-12-16T18:00:00',
          'maximum_reading_age_days': 30,
          'station_readings': [
            {
              'station_id': 'NWDP_KER_11',
              'station_name': 'Station Eleven',
              'gwl': -3.727,
              'timestamp': '2026-12-16T18:00:00',
            },
          ],
        },
        'crop_recommendations': {
          'status': 'OK',
          'input': {'gwl_m_below_ground': 4.21, 'month': DateTime.now().month},
          'season': {
            'name': 'Rabi',
            'months': 'November to February',
            'note': 'Cool winter season.',
          },
          'water_availability': {
            'band': 'High',
            'meaning': 'Water is close to the surface.',
            'season_effect': 'No season shift.',
            'effective_band': 'High',
            'allowed_water_needs': ['Low', 'Medium', 'High'],
          },
          'recommended_crops': [
            {
              'crop': 'Chickpea',
              'water_need': 'Low',
              'water_need_detail': 'Low water need, not yet confirmed by an expert',
              'reason': 'Grows on stored soil moisture.',
            },
            {
              'crop': 'Mustard',
              'water_need': 'Low',
              'water_need_detail': 'Low water need, not yet confirmed by an expert',
              'reason': 'Needs few irrigations.',
            },
            {
              'crop': 'Lentil',
              'water_need': 'Low',
              'water_need_detail': 'Low water need, not yet confirmed by an expert',
              'reason': 'Needs little irrigation.',
            },
            {
              'crop': 'Wheat',
              'water_need': 'Medium',
              'water_need_detail': 'Medium water need',
              'reason': 'Moderate irrigation.',
            },
          ],
          'not_recommended_crops': [],
          'advisories': [],
          'notes': [],
          'rules_version': 'crop-guidance-rules-1.0.0',
          'disclaimer': 'General guidance only. Verify with local Krishi Vigyan Kendra.',
        },
      }),
    );
    await tester.pumpAndSettle();

    expect(find.text('4.21 m below ground'), findsOneWidget);
    expect(find.text('High'), findsOneWidget);
    expect(find.text('Chickpea'), findsOneWidget);
    expect(find.text('+ 1 more'), findsOneWidget);

    // Open expanded details sheet.
    await tester.ensureVisible(find.text('View guidance'));
    await tester.tap(find.text('View guidance'));
    await tester.pumpAndSettle();

    final sheetScrollable = find.byType(Scrollable).last;
    await tester.scrollUntilVisible(
      find.text('Stations used for this guidance (1)'),
      250,
      scrollable: sheetScrollable,
    );
    expect(find.text('Stations used for this guidance (1)'), findsOneWidget);
    await tester.tap(find.text('Stations used for this guidance (1)'));
    await tester.pumpAndSettle();
    expect(find.text('-3.727 m'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('General guidance only. Verify with local Krishi Vigyan Kendra.'),
      250,
      scrollable: sheetScrollable,
    );
    expect(
      find.text('General guidance only. Verify with local Krishi Vigyan Kendra.'),
      findsOneWidget,
    );

    // Close details & test error / cold-cache state cleanly.
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
  });

  testWidgets('FarmersDashboardView Crop Guidance shows clean cold-cache error state',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ..._testOverrides(),
          nwdpStationsByStateProvider.overrideWith(
            (ref, state) async => const [
              NwdpStation(
                id: 'NWDP_KER_11',
                station: 'Station Eleven',
                state: 'Kerala',
                district: 'KOTTAYAM',
              ),
            ],
          ),
          cropGuidanceProvider.overrideWith(
            (ref, query) => Future<CropGuidanceResponse>.error(
              const NwdpApiException(
                statusCode: 404,
                message:
                    'No valid and recent groundwater readings are available for KOTTAYAM, Kerala. Please try again after the NWDP cache has been refreshed.',
              ),
            ),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(body: FarmersDashboardView()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('All Districts'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kottayam').last);
    await tester.pumpAndSettle();

    expect(find.text('Crop guidance temporarily unavailable'), findsOneWidget);
    expect(
      find.text('Groundwater readings for this district are still being refreshed.'),
      findsOneWidget,
    );
  });
}
