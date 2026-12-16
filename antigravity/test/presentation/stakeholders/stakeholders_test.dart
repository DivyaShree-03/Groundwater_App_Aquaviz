import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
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
import 'package:nova/presentation/map/map_controller.dart' as app_map;
import 'package:nova/presentation/stakeholders/citizens_dashboard_view.dart';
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

List<Override> _testOverrides() => [
      homeControllerProvider.overrideWith(_FakeHomeController.new),
      app_map.mapControllerProvider.overrideWith(_FakeMapController.new),
      keralaBlocksProvider.overrideWith((ref) async => _sampleBlocks),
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
    expect(find.text('Kerala'), findsOneWidget);
    expect(find.text('All States'), findsNothing);
    expect(find.text('Water Levels'), findsOneWidget);
    // Logo + title centered in top AppBar
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.byIcon(Icons.water_drop)),
      findsOneWidget,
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
      'ResearchersDashboardView renders Forecast Horizon 7/30 days and unavailable metrics',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 900);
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
    expect(find.text('RMSE'), findsOneWidget);
    expect(find.textContaining('Provisional Recharge Estimate'), findsNothing);

    // Tapping 30 Days updates selection without errors
    await tester.tap(find.text('30 Days'));
    await tester.pumpAndSettle();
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
      'Clicking anywhere on Dashboard map card navigates to /map via GoRouter',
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
    await tester.pumpAndSettle();

    expect(find.text('Full Map Route'), findsOneWidget);
  });
}
