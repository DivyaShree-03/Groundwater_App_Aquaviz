import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../domain/entities/kerala_block.dart';

/// Loads and caches the bundled Kerala assessment block polygons & metadata
/// from `assets/data/kerala_blocks.geojson` for both MapScreen and Stakeholder views.
class KeralaBlocksRepository {
  List<KeralaBlock>? _cached;

  Future<List<KeralaBlock>> loadBlocks() async {
    if (_cached != null) return _cached!;

    final raw = await rootBundle.loadString('assets/data/kerala_blocks.geojson');
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final features = decoded['features'] as List<dynamic>? ?? const [];

    final parsed = <KeralaBlock>[];
    for (final item in features) {
      final feature = item as Map<String, dynamic>;
      final props = feature['properties'] as Map<String, dynamic>;
      final geometry = feature['geometry'] as Map<String, dynamic>;

      final geomType = geometry['type'] as String;
      final coords = geometry['coordinates'] as List<dynamic>;
      final List<List<List<LatLng>>> rings;
      if (geomType == 'Polygon') {
        rings = [_parsePolygonRings(coords)];
      } else if (geomType == 'MultiPolygon') {
        rings = coords
            .map((poly) => _parsePolygonRings(poly as List<dynamic>))
            .toList();
      } else {
        continue;
      }

      parsed.add(
        KeralaBlock(
          code: (props['block_id'] ?? props['code'] ?? '').toString(),
          block: (props['block_name'] ?? props['block'] ?? '').toString(),
          district: (props['district'] ?? '').toString(),
          category: (props['category'] ?? '').toString(),
          aquifer: (props['aquifer'] ?? '').toString(),
          sy: ((props['specific_yield'] ?? props['sy']) as num?)?.toDouble() ??
              0.0,
          areaKm2:
              ((props['area_sq_km'] ?? props['area_km2']) as num?)?.toDouble() ??
                  0.0,
          rings: rings,
        ),
      );
    }

    _cached = parsed;
    return parsed;
  }

  List<List<LatLng>> _parsePolygonRings(List<dynamic> polygonCoords) {
    return polygonCoords
        .map((ring) => _parseRing(ring as List<dynamic>))
        .toList();
  }

  List<LatLng> _parseRing(List<dynamic> ringCoords) {
    return ringCoords.map((point) {
      final coords = point as List<dynamic>;
      return LatLng(
        (coords[1] as num).toDouble(),
        (coords[0] as num).toDouble(),
      );
    }).toList();
  }
}

final keralaBlocksRepositoryProvider = Provider<KeralaBlocksRepository>((ref) {
  return KeralaBlocksRepository();
});

final keralaBlocksProvider = FutureProvider<List<KeralaBlock>>((ref) async {
  return ref.watch(keralaBlocksRepositoryProvider).loadBlocks();
});
