import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_marker_cluster/flutter_map_marker_cluster.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nova/data/models/nwdp_models.dart';
import 'package:nova/data/repositories/nwdp_providers.dart';
import 'package:nova/domain/entities/station.dart';
import 'package:nova/presentation/map/map_controller.dart' as app_map;
import 'package:nova/presentation/map/map_screen.dart';

class _FakeMapController extends app_map.MapController {
  @override
  FutureOr<List<Station>> build() {
    return [
      Station(
        id: '1',
        name: 'Test Station',
        code: 'TS001',
        latitude: 10.0,
        longitude: 76.5,
        state: 'Kerala',
        district: 'Ernakulam',
        status: 'safe',
        lastUpdatedAt: DateTime(2026, 1, 1),
        latestWaterLevel: 5.2,
      ),
    ];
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
  });

  tearDown(() {
    rootBundle.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      null,
    );
  });

  testWidgets(
      'MapScreen toggles to Block Volume mode, hides Aquifer/Specific Yield/Area, and docks side panel at expanded widths',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          app_map.mapControllerProvider.overrideWith(_FakeMapController.new),
          nwdpStatesProvider.overrideWith(
            (ref) async => const NwdpStatesResponse(
              source: 'NWDP',
              totalStates: 1,
              states: ['Kerala'],
            ),
          ),
          nwdpKeralaStorageChangeProvider.overrideWith(
            (ref, district) async => const NwdpStorageChangeResponse(
              state: 'Kerala',
              totalBlocks: 0,
              data: <NwdpStorageBlock>[],
            ),
          ),
        ],
        child: const MaterialApp(home: MapScreen(showAppBar: false)),
      ),
    );

    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    // Embedded map inside HomeScreen has no inner "Station Map" AppBar/back arrow.
    expect(find.text('Station Map'), findsNothing);
    expect(find.byIcon(Icons.arrow_back), findsNothing);

    expect(find.text('Stations'), findsOneWidget);
    expect(find.text('Block Volume'), findsOneWidget);
    expect(find.text('Water Levels'), findsOneWidget);
    expect(find.byType(MarkerClusterLayerWidget), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is PolygonLayer), findsNothing);

    // Segmented control caps at 560 wide on medium+ viewports.
    final toggleRect = tester.getRect(
      find.byWidgetPredicate((w) => w is SegmentedButton),
    );
    expect(toggleRect.width, lessThanOrEqualTo(560.0));

    await tester.tap(find.text('Block Volume'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(MarkerClusterLayerWidget), findsNothing);
    expect(find.text('Volume Change (MCM)'), findsOneWidget);
    expect(find.text('152 Kerala blocks'), findsOneWidget);
    expect(find.text('All of India (all stations)'), findsNothing);

    final polygonLayer = tester.widget<PolygonLayer>(
      find.byWidgetPredicate((w) => w is PolygonLayer),
    );
    expect(polygonLayer.polygons.length, greaterThan(152));

    // Tap near the center of Kerala (1000px wide => expanded => 400dp right side panel).
    await tester.tapAt(tester.getCenter(find.byType(FlutterMap)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.textContaining('District'), findsOneWidget);
    expect(find.text('Change in Volume'), findsOneWidget);
    expect(find.text('Water Level (dh)'), findsOneWidget);
    expect(find.textContaining('Aquifer:'), findsNothing);
    expect(find.textContaining('Specific Yield:'), findsNothing);
    expect(find.textContaining('Area:'), findsNothing);

    // Side panel is docked at right with width 400 at expanded width (1000dp).
    expect(find.byIcon(Icons.close), findsOneWidget);
    final panelRect =
        tester.getRect(find.byKey(const Key('block_volume_side_panel')));
    expect(panelRect.width, 400.0);
    expect(panelRect.right, 1000.0);
  });

  testWidgets(
      'MapScreen shows bottom sheet without Aquifer/Specific Yield/Area at compact width',
      (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          app_map.mapControllerProvider.overrideWith(_FakeMapController.new),
          nwdpStatesProvider.overrideWith(
            (ref) async => const NwdpStatesResponse(
              source: 'NWDP',
              totalStates: 1,
              states: ['Kerala'],
            ),
          ),
          nwdpKeralaStorageChangeProvider.overrideWith(
            (ref, district) async => const NwdpStorageChangeResponse(
              state: 'Kerala',
              totalBlocks: 0,
              data: <NwdpStorageBlock>[],
            ),
          ),
        ],
        child: const MaterialApp(home: MapScreen(showAppBar: false)),
      ),
    );

    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    await tester.tap(find.text('Block Volume'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Volume Change (MCM)'), findsOneWidget);

    // Wait until GeoJSON parsing finishes
    for (var i = 0; i < 20; i++) {
      if (find.text('152 Kerala blocks').evaluate().isNotEmpty) break;
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump();
    }

    expect(find.text('152 Kerala blocks'), findsOneWidget);

    await tester.tapAt(tester.getCenter(find.byType(FlutterMap)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byKey(const Key('block_volume_side_panel')), findsNothing);
    expect(find.textContaining('District'), findsOneWidget);
    expect(find.text('Change in Volume'), findsOneWidget);
    expect(find.text('Water Level (dh)'), findsOneWidget);
    expect(find.textContaining('Aquifer:'), findsNothing);
    expect(find.textContaining('Specific Yield:'), findsNothing);
    expect(find.textContaining('Area:'), findsNothing);
  });

  testWidgets(
      'MapScreen station popup lazily loads TODAY and YESTERDAY day-pair observations',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    int dayPairCalls = 0;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          app_map.mapControllerProvider.overrideWith(_FakeMapController.new),
          nwdpStatesProvider.overrideWith(
            (ref) async => const NwdpStatesResponse(
              source: 'NWDP',
              totalStates: 1,
              states: ['Kerala'],
            ),
          ),
          stationDayPairProvider.overrideWith(
            (ref, query) async {
              dayPairCalls++;
              return StationDayPairResponse(
                source: 'NWDP',
                stationId: query.stationId,
                stationName: 'Test Station',
                state: query.stateName,
                district: 'Ernakulam',
                today: null,
                yesterday: StationDailyObservation(
                  gwl: -3.72,
                  rawTimestamp: '2026-12-16T18:00:00',
                  timestamp: DateTime(2026, 12, 16, 18, 0),
                ),
              );
            },
          ),
        ],
        child: const MaterialApp(home: MapScreen(showAppBar: false)),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    // Day-pair must NOT be called before clicking a station marker.
    expect(dayPairCalls, 0);

    final pinFinder = find.byIcon(Icons.location_on);
    expect(pinFinder, findsOneWidget);

    await tester.tap(pinFinder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(dayPairCalls, 1);
    expect(find.text('TODAY'), findsOneWidget);
    expect(find.text('YESTERDAY'), findsOneWidget);
    expect(find.text('No observation available'), findsOneWidget);
    expect(find.text('-3.72 m'), findsOneWidget);
    expect(find.textContaining('16 Dec 2026'), findsOneWidget);
  });

  testWidgets(
      'MapScreen filters start collapsed, expand <= 420dp, and collapse via Done/arrow',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          app_map.mapControllerProvider.overrideWith(_FakeMapController.new),
          nwdpStatesProvider.overrideWith(
            (ref) async => const NwdpStatesResponse(
              source: 'NWDP',
              totalStates: 1,
              states: ['Kerala'],
            ),
          ),
        ],
        child: const MaterialApp(home: MapScreen(showAppBar: false)),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    final pillFinder = find.byKey(const Key('map_filters_collapsed_pill'));
    expect(pillFinder, findsOneWidget);
    expect(find.text('Filters'), findsOneWidget);
    expect(find.text('Done'), findsNothing);
    expect(tester.getRect(pillFinder).height, lessThanOrEqualTo(48.0));

    // Tap collapsed pill -> expands panel <= 420dp wide.
    await tester.tap(pillFinder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final panelFinder = find.byKey(const ValueKey('expanded_map_filters'));
    expect(panelFinder, findsOneWidget);
    expect(tester.getRect(panelFinder).width, lessThanOrEqualTo(420.0));
    expect(find.text('Clear filters'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);

    // Done button collapses panel.
    await tester.tap(find.text('Done'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(pillFinder, findsOneWidget);
    expect(find.text('Done'), findsNothing);

    // Expand again and collapse via arrow icon.
    await tester.tap(pillFinder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('map_filters_collapse_arrow')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(pillFinder, findsOneWidget);
  });
}
