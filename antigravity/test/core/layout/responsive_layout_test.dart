import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nova/core/layout/breakpoints.dart';
import 'package:nova/core/layout/content_frame.dart';
import 'package:nova/data/datasources/groundwater_remote_data_source.dart';
import 'package:nova/data/datasources/kerala_blocks_data_source.dart';
import 'package:nova/domain/entities/critical_state.dart';
import 'package:nova/domain/entities/region_summary.dart';
import 'package:nova/domain/entities/station.dart';
import 'package:nova/presentation/community/community_page.dart';
import 'package:nova/presentation/home/home_controller.dart';
import 'package:nova/presentation/home/home_screen.dart';
import 'package:nova/presentation/map/map_controller.dart' as app_map;
import 'package:nova/presentation/settings/settings_screen.dart';
import 'package:nova/presentation/stakeholders/stakeholder_providers.dart';

class _FakeMapController extends app_map.MapController {
  @override
  FutureOr<List<Station>> build() async => const [];
}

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
        CriticalState(
          stateName: 'Haryana',
          criticalDistrictsCount: 12,
          value: -1.5,
        ),
      ],
      narrativeSummary: 'National summary.',
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => '.',
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/shared_preferences'),
      (call) async {
        if (call.method == 'getAll') return <String, Object>{};
        return true;
      },
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      null,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/shared_preferences'),
      null,
    );
  });

  test('WindowSizeClass.fromWidth matches Material 3 breakpoints', () {
    expect(WindowSizeClass.fromWidth(400), WindowSizeClass.compact);
    expect(WindowSizeClass.fromWidth(599), WindowSizeClass.compact);
    expect(WindowSizeClass.fromWidth(600), WindowSizeClass.medium);
    expect(WindowSizeClass.fromWidth(700), WindowSizeClass.medium);
    expect(WindowSizeClass.fromWidth(839), WindowSizeClass.medium);
    expect(WindowSizeClass.fromWidth(840), WindowSizeClass.expanded);
    expect(WindowSizeClass.fromWidth(1000), WindowSizeClass.expanded);
    expect(WindowSizeClass.fromWidth(1199), WindowSizeClass.expanded);
    expect(WindowSizeClass.fromWidth(1200), WindowSizeClass.large);
    expect(WindowSizeClass.fromWidth(1400), WindowSizeClass.large);
    expect(WindowSizeClass.fromWidth(1599), WindowSizeClass.large);
    expect(WindowSizeClass.fromWidth(1600), WindowSizeClass.extraLarge);
    expect(WindowSizeClass.fromWidth(1800), WindowSizeClass.extraLarge);
  });

  for (final width in [400.0, 700.0, 1000.0, 1400.0, 1800.0]) {
    testWidgets('HomeScreen responsive layout at ${width.toInt()}dp wide',
        (tester) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            homeControllerProvider.overrideWith(_FakeHomeController.new),
            keralaBlocksProvider.overrideWith((ref) async => const []),
            liveStationsProvider.overrideWith(
              (ref) async => const LiveStationsResult(
                stations: [],
                isAvailable: false,
              ),
            ),
            app_map.mapControllerProvider.overrideWith(_FakeMapController.new),
          ],
          child: const MaterialApp(home: HomeScreen()),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));

      final sizeClass = WindowSizeClass.fromWidth(width);

      if (sizeClass == WindowSizeClass.compact) {
        expect(find.byType(BottomNavigationBar), findsOneWidget);
        expect(find.byKey(const Key('web_sidebar')), findsNothing);
        final bar = tester.widget<BottomNavigationBar>(
          find.byType(BottomNavigationBar),
        );
        expect(bar.items.length, 5);
        expect(
          bar.items.map((i) => i.label).toList(),
          ['Dashboard', 'Map', 'Live Data', 'Community', 'Profile'],
        );
      } else {
        expect(find.byType(BottomNavigationBar), findsNothing);
        final sidebar = find.byKey(const Key('web_sidebar'));
        expect(sidebar, findsOneWidget);
        expect(
          find.descendant(of: sidebar, matching: find.text('Dashboard')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: sidebar, matching: find.text('Analytics')),
          findsNothing,
        );
        expect(
          find.descendant(
            of: sidebar,
            matching: find.text('Stakeholder Views'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: sidebar, matching: find.text('Settings')),
          findsOneWidget,
        );
      }

      // Verify redesigned Dashboard sections and ContentFrame cap.
      final contentFrame = find.byType(ContentFrame).first;
      expect(tester.getRect(contentFrame).width, lessThanOrEqualTo(width));

      expect(find.text('Dynamic Groundwater Analytics'), findsOneWidget);
      expect(find.text('REPORTING STATIONS'), findsOneWidget);
      expect(find.byKey(const Key('dashboard_map_card')), findsOneWidget);
      expect(find.text('ATTENTION'), findsOneWidget);
      expect(find.text('RECENT MONITORING DATA'), findsOneWidget);
    });
  }

  testWidgets(
      'CommunityPage grid uses breakpoint columns and SettingsScreen caps at 840',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await HttpOverrides.runZoned(
      () async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              keralaBlocksProvider.overrideWith((ref) async => const []),
              liveStationsProvider.overrideWith(
                (ref) async => const LiveStationsResult(
                  stations: [],
                  isAvailable: false,
                ),
              ),
            ],
            child: const MaterialApp(home: Scaffold(body: CommunityPage())),
          ),
        );
        await tester.pump();

        final grid = tester.widget<GridView>(find.byType(GridView));
        final delegate =
            grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
        expect(delegate.crossAxisCount, 4);
        expect(delegate.childAspectRatio, greaterThanOrEqualTo(0.85));
      },
      createHttpClient: (_) => _MockHttpClient(),
    );

    await tester.pumpWidget(
      const ProviderScope(
        key: ValueKey('settings_screen_scope'),
        child: MaterialApp(home: SettingsScreen()),
      ),
    );
    await tester.pump();

    final settingsFrame = tester.widget<ContentFrame>(find.byType(ContentFrame));
    expect(settingsFrame.maxWidth, 840);
  });
}

class _MockHttpClient implements HttpClient {
  @override
  bool autoUncompress = true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _MockHttpClientRequest();
}

class _MockHttpClientRequest implements HttpClientRequest {
  @override
  final HttpHeaders headers = _MockHttpHeaders();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<HttpClientResponse> close() async => _MockHttpClientResponse();
}

class _MockHttpHeaders implements HttpHeaders {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MockHttpClientResponse extends Stream<List<int>>
    implements HttpClientResponse {
  static final List<int> _transparentPng = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
  );

  @override
  int get statusCode => HttpStatus.ok;

  @override
  int get contentLength => _transparentPng.length;

  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return Stream<List<int>>.fromIterable([_transparentPng]).listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
