import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:flutter/foundation.dart';

/// Simple JSON persistence for the active navigation route so the
/// native AR module can later read it (or Flutter can re-load).
/// Format: { "type": "Feature", "geometry": { "type": "LineString", "coordinates": [[lon,lat], ...] } }
class RoutePersistence {
  static const _fileName = 'active_route.json';

  static Future<File> _routeFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/$_fileName');
  }

  static Future<void> save(List<LatLng> points) async {
    try {
      final file = await _routeFile();
      final data = {
        'type': 'Feature',
        'geometry': {
          'type': 'LineString',
          'coordinates': points.map((p) => [p.longitude, p.latitude]).toList(),
        },
        'properties': {},
      };
      await file.writeAsString(jsonEncode(data));
    } catch (_) {
      // Silent failure is acceptable for now.
    }
  }
  
  // Simple array [[lat,lon], ...] for fast native AR handoff.
  static Future<String?> loadSimpleArrayJson() async {
    try {
      final file = await _routeFile();
      if (!await file.exists()) return null;
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final geom = decoded['geometry'];
      if (geom is! Map) return null;
      if (geom['type'] != 'LineString') return null;
      final coords = geom['coordinates'];
      if (coords is! List) return null;
      final arr = coords
          .whereType<List>()
          .where((c) => c.length >= 2)
          .map((c) => [c[1], c[0]]) // lat, lon order
          .toList();
      return jsonEncode(arr);
    } catch (e) {
      debugPrint('RoutePersistence loadSimpleArrayJson error: $e');
      return null;
    }
  }

  static Future<List<LatLng>> load() async {
    try {
      final file = await _routeFile();
      if (!await file.exists()) return const [];
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const [];
      final geom = decoded['geometry'];
      if (geom is! Map) return const [];
      if (geom['type'] != 'LineString') return const [];
      final coords = geom['coordinates'];
      if (coords is! List) return const [];
      final pts = <LatLng>[];
      for (final c in coords) {
        if (c is List && c.length >= 2 && c[0] is num && c[1] is num) {
          pts.add(LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()));
        }
      }
      return pts;
    } catch (_) {
      return const [];
    }
  }
}
