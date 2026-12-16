import 'package:flutter_test/flutter_test.dart';
import 'package:nova/data/models/nwdp_models.dart';

void main() {
  group('NWDP model parsing', () {
    test('NwdpReading parses string lat/long/gwl and computes latest - previous', () {
      final reading = NwdpReading.fromJson({
        'id': 'NWDP_AND_4E4FB838028E',
        'station': '33/11 KV substation',
        'state': 'Andhra Pradesh',
        'district': 'GUNTUR',
        'lat': '16.29310000',
        'long': '70.57280000',
        'latest': {
          'gwl': '-40.641',
          'timestamp': '2026-07-22 21:00',
        },
        'previous': {
          'gwl': '-40.915',
          'timestamp': '2026-07-22 15:00',
        },
      });

      expect(reading.latitude, closeTo(16.2931, 1e-6));
      expect(reading.longitude, closeTo(70.5728, 1e-6));
      expect(reading.latest?.gwl, closeTo(-40.641, 1e-6));
      expect(reading.previous?.gwl, closeTo(-40.915, 1e-6));
      expect(reading.changeVsPrevious, closeTo(0.274, 1e-6));

      final station = reading.toStationOrNull();
      expect(station, isNotNull);
      expect(station!.status, 'over-exploitation');
      expect(station.lastUpdatedAt, DateTime(2026, 7, 22, 21, 0));
    });

    test('NwdpReading handles missing previous and invalid numbers without throwing', () {
      final reading = NwdpReading.fromJson({
        'id': 'ST_1',
        'station': 'Test',
        'state': 'Kerala',
        'district': 'KOTTAYAM',
        'lat': 'invalid',
        'long': null,
        'latest': {
          'gwl': null,
          'timestamp': '',
        },
        'previous': null,
      });

      expect(reading.latitude, isNull);
      expect(reading.longitude, isNull);
      expect(reading.latest?.gwl, isNull);
      expect(reading.previous, isNull);
      expect(reading.changeVsPrevious, isNull);
      expect(reading.toStationOrNull(), isNull);
    });

    test('NwdpStorageBlock preserves null calculations and missing latest_gwl', () {
      final block = NwdpStorageBlock.fromJson({
        'block_id': 'KL001',
        'block_name': 'VYPEEN',
        'district': 'ERNAKULAM',
        'mean_level_change_m': null,
        'specific_yield': 2.5,
        'block_area_m2': 100000000.0,
        'change_in_storage_m3': null,
        'station_count': 0,
        'latest_observation': null,
        'oldest_previous_observation': null,
      });

      expect(block.meanLevelChangeM, isNull);
      expect(block.changeInStorageM3, isNull);
      expect(block.changeInStorageMcm, isNull);
      expect(block.latestGwl, isNull);
    });

    test('NwdpStatus detects refresh pending when state absent from cache', () {
      final status = NwdpStatus.fromJson({
        'source': 'NWDP',
        'cache': {
          'Andhra Pradesh': {
            'status': 'PARTIAL_SUCCESS',
            'total_stations': 779,
            'successful_readings_this_refresh': 778,
            'cached_station_count': 778,
            'cache_updated_at': '2026-12-15T23:08:46.744244',
          },
        },
      });

      expect(status.isRefreshPendingFor('Andhra Pradesh'), isFalse);
      expect(status.isRefreshPendingFor('andhra pradesh'), isFalse);
      expect(status.isRefreshPendingFor('Kerala'), isTrue);
    });
  });
}
