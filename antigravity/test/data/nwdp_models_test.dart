import 'package:flutter_test/flutter_test.dart';
import 'package:nova/data/models/nwdp_models.dart';
import 'package:nova/presentation/stakeholders/stakeholder_providers.dart';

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

    test('SevenDayForecastResponse parses actual_data, latest_observation, and persistence forecast', () {
      final resp = SevenDayForecastResponse.fromJson({
        'source': 'NWDP',
        'station_id': 'NWDP_GUJ_B15BD25A9EC0',
        'station_name': 'ABHY_BK_109',
        'district': 'Banaskantha',
        'state': 'Gujarat',
        'forecast_type': '7_day',
        'actual_data': [
          {'date': '2026-12-08', 'gwl': -51.5, 'readings_count': 4},
          {'date': '2026-12-15', 'gwl': -52.34, 'readings_count': 1},
        ],
        'latest_observation': {
          'timestamp': '2026-12-15T00:00:00',
          'groundwater_level_m': -52.34,
        },
        'forecast': {
          'forecast_horizon_days': 7,
          'predicted_groundwater_level_m': -52.34,
          'method': 'persistence',
          'description': 'Forecast equals the latest observed groundwater level.',
          'forecast_timestamp': '2026-12-22T00:00:00',
        },
      });

      expect(resp.source, 'NWDP');
      expect(resp.stationName, 'ABHY_BK_109');
      expect(resp.actualData.length, 2);
      expect(resp.actualData.first.readingsCount, 4);
      expect(resp.latestObservation.groundwaterLevelM, closeTo(-52.34, 1e-6));
      expect(resp.forecast.forecastHorizonDays, 7);
      expect(resp.forecast.predictedGroundwaterLevelM, closeTo(-52.34, 1e-6));
      expect(resp.forecast.method, 'persistence');
      expect(resp.forecast.forecastTimestamp, DateTime(2026, 12, 22));
    });

    test('Kerala district canonicalization prevents Kozhikode/Kasaragod duplicates', () {
      final stations = [
        const NwdpStation(id: '1', station: 'S1', state: 'Kerala', district: 'KOZHIKODE'),
        const NwdpStation(id: '2', station: 'S2', state: 'Kerala', district: 'KASARAGOD'),
        const NwdpStation(id: '3', station: 'S3', state: 'Kerala', district: 'ERNAKULAM'),
      ];
      final districts = StakeholderAnalyticsHelper.districtsFromNwdp(
        state: 'Kerala',
        stations: stations,
      );
      expect(districts, ['Ernakulam', 'Kasaragod', 'Kozhikode']);
      expect(
        StakeholderAnalyticsHelper.stationsForDistrict(stations, 'KOZHIKKODE')
            .map((e) => e.id),
        ['1'],
      );
    });

    test('parses ThirtyDayForecastResponse with latest date and feature metadata', () {
      final resp = ThirtyDayForecastResponse.fromJson({
        'source': 'NWDP',
        'station_id': 'NWDP_TAM_81B3D505D4A6',
        'station_name': 'A. Karisalkulam Kuruvikulam Tenkasi Tamil Nadu',
        'district': 'Tenkasi',
        'state': 'Tamil Nadu',
        'forecast_type': '30_day',
        'actual_data': [
          {'date': '2026-12-16', 'gwl': -5.978, 'readings_count': 4},
        ],
        'latest_observation': {
          'date': '2026-12-16',
          'groundwater_level_m': -5.978,
        },
        'forecast': {
          'forecast_horizon_days': 30,
          'predicted_groundwater_level_m': -6.343260765075684,
          'forecast_timestamp': '2027-01-15',
          'method': 'xgboost',
          'unit': 'metres',
        },
        'feature_metadata': {
          'feature_count': 14,
          'daily_observations': 90,
          'calendar_days': 90,
        },
      });

      expect(resp.source, 'NWDP');
      expect(resp.forecastType, '30_day');
      expect(resp.actualData.length, 1);
      expect(resp.latestObservation.rawTimestamp, '2026-12-16');
      expect(resp.latestObservation.timestamp, DateTime(2026, 12, 16));
      expect(resp.latestObservation.groundwaterLevelM, -5.978);
      expect(resp.forecast.forecastHorizonDays, 30);
      expect(resp.forecast.method, 'xgboost');
      expect(resp.forecast.unit, 'metres');
      expect(resp.forecast.forecastTimestamp, DateTime(2027, 1, 15));
      expect(resp.featureMetadata.featureCount, 14);
      expect(resp.featureMetadata.dailyObservations, 90);
      expect(resp.featureMetadata.calendarDays, 90);
    });

    test('parses StationDayPairResponse including null today or null yesterday', () {
      final both = StationDayPairResponse.fromJson({
        'source': 'NWDP',
        'station_id': 'NWDP_KER_01',
        'station_name': 'Kottayam Test',
        'state': 'Kerala',
        'district': 'KOTTAYAM',
        'today': {'gwl': -3.68, 'timestamp': '2026-12-17T18:00:00'},
        'yesterday': {'gwl': -3.72, 'timestamp': '2026-12-16T18:00:00'},
      });
      expect(both.today?.gwl, -3.68);
      expect(both.today?.timestamp, DateTime(2026, 12, 17, 18, 0));
      expect(both.yesterday?.gwl, -3.72);
      expect(both.yesterday?.timestamp, DateTime(2026, 12, 16, 18, 0));

      final missingToday = StationDayPairResponse.fromJson({
        'source': 'NWDP',
        'station_id': 'NWDP_KER_01',
        'station_name': 'Kottayam Test',
        'state': 'Kerala',
        'district': 'KOTTAYAM',
        'today': null,
        'yesterday': {'gwl': -3.72, 'timestamp': '2026-12-16T18:00:00'},
      });
      expect(missingToday.today, isNull);
      expect(missingToday.yesterday?.gwl, -3.72);

      final missingYesterday = StationDayPairResponse.fromJson({
        'source': 'NWDP',
        'station_id': 'NWDP_KER_01',
        'station_name': 'Kottayam Test',
        'state': 'Kerala',
        'district': 'KOTTAYAM',
        'today': {'gwl': -3.68, 'timestamp': '2026-12-17T18:00:00'},
        'yesterday': null,
      });
      expect(missingYesterday.today?.gwl, -3.68);
      expect(missingYesterday.yesterday, isNull);
    });

    test('parses CropGuidanceResponse with station_readings and recommended_crops', () {
      final resp = CropGuidanceResponse.fromJson({
        'source': 'NWDP',
        'state': 'Kerala',
        'district': 'KOTTAYAM',
        'groundwater_summary': {
          'state': 'Kerala',
          'district': 'KOTTAYAM',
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
              'station_name': '11',
              'gwl': -3.727,
              'timestamp': '2026-12-16T18:00:00',
            },
          ],
        },
        'crop_recommendations': {
          'status': 'OK',
          'input': {'gwl_m_below_ground': 4.21, 'month': 12},
          'season': {
            'name': 'Rabi',
            'months': 'November to February',
            'note': 'Cool dry season.',
          },
          'water_availability': {
            'band': 'High',
            'meaning': 'Water is close to the surface.',
            'season_effect': 'No change.',
            'effective_band': 'High',
            'allowed_water_needs': ['Low', 'Medium', 'High'],
          },
          'recommended_crops': [
            {
              'crop': 'Chickpea',
              'water_need': 'Low',
              'water_need_detail': 'Low water need, not yet confirmed by an expert',
              'reason': 'Suggested for this groundwater level and season.',
            },
          ],
          'not_recommended_crops': [],
          'advisories': ['Check soil before sowing.'],
          'notes': [],
          'rules_version': 'crop-guidance-rules-1.0.0',
          'disclaimer': 'General guidance only.',
        },
      });

      expect(resp.state, 'Kerala');
      expect(resp.district, 'KOTTAYAM');
      expect(resp.depthBelowGroundM, 4.21);
      expect(resp.groundwaterSummary.stationsUsed, 11);
      expect(resp.groundwaterSummary.totalDistrictStations, 19);
      expect(resp.groundwaterSummary.stationReadings.length, 1);
      expect(resp.groundwaterSummary.stationReadings.first.gwl, -3.727);
      expect(resp.cropRecommendations.season.name, 'Rabi');
      expect(resp.cropRecommendations.waterAvailability.band, 'High');
      expect(resp.cropRecommendations.recommendedCrops.first.crop, 'Chickpea');
      expect(resp.cropRecommendations.disclaimer, 'General guidance only.');
    });

    test('parses CropGuidanceResponse safely when recommendation lists are empty', () {
      final resp = CropGuidanceResponse.fromJson({
        'source': 'NWDP',
        'state': 'Kerala',
        'district': 'KOTTAYAM',
        'groundwater_summary': {
          'state': 'Kerala',
          'district': 'KOTTAYAM',
          'groundwater_level_m': -25.0,
          'aggregation_method': 'median',
          'total_district_stations': 2,
          'stations_used': 1,
          'stations_excluded_stale': 0,
          'stations_excluded_invalid': 1,
          'latest_reading_timestamp': '2026-12-16T18:00:00',
          'maximum_reading_age_days': 30,
          'station_readings': [],
        },
        'crop_recommendations': {
          'status': 'OK',
          'input': {'gwl_m_below_ground': 25.0, 'month': 12},
          'season': {'name': 'Rabi', 'months': 'November to February', 'note': ''},
          'water_availability': {
            'band': 'Critical',
            'meaning': 'Deep water.',
            'season_effect': '',
            'effective_band': 'Critical',
            'allowed_water_needs': [],
          },
          'recommended_crops': [],
          'not_recommended_crops': [],
          'advisories': [],
          'notes': [],
          'rules_version': '1.0.0',
          'disclaimer': 'Check locally.',
        },
      });

      expect(resp.cropRecommendations.recommendedCrops, isEmpty);
      expect(resp.cropRecommendations.notRecommendedCrops, isEmpty);
      expect(resp.groundwaterSummary.stationReadings, isEmpty);
      expect(resp.cropRecommendations.advisories, isEmpty);
    });
  });
}
