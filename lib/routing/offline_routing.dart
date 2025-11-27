import 'dart:math' as math;
import 'package:maplibre_gl/maplibre_gl.dart';

/// Minimal placeholder for your offline routing logic integration.
/// Replace internals with your existing A* / graph structures.
class OfflineRouting {
  static bool _loaded = false;

  static Future<void> ensureGraphLoaded() async {
    if (!_loaded) {
      // TODO: load your actual graph from GeoJSON / MBTiles custom table.
      _loaded = true;
    }
  }

  static List<LatLng> calculateOfflineRoute(LatLng start, LatLng end) {
    if (!_loaded) {
      throw StateError('Graph not loaded');
    }
    // Placeholder: straight line; replace with your pathfinder.
    return [start, end];
  }

  static List<String> getDirections(List<LatLng> route) {
    if (route.length < 2) return ['Already there'];
    final distance = _distance(route.first, route.last).round();
    return [
      'Start walking',
      'Continue for ${distance}m',
      'Arrive at destination',
    ];
  }

  static double _distance(LatLng a, LatLng b) {
    const r = 6371000.0;
    final dLat = (b.latitude - a.latitude) * math.pi / 180.0;
    final dLon = (b.longitude - a.longitude) * math.pi / 180.0;
    final lat1 = a.latitude * math.pi / 180.0;
    final lat2 = b.latitude * math.pi / 180.0;
    final h = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1) * math.cos(lat2) * math.sin(dLon / 2) * math.sin(dLon / 2);
    final c = 2 * math.atan2(math.sqrt(h), math.sqrt(1 - h));
    return r * c;
  }
}
