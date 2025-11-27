import 'dart:math' as math;
import 'package:maplibre_gl/maplibre_gl.dart';

/// Lightweight local projector using equirectangular approximation.
/// Good for short pedestrian distances (< ~5km) near the user.
class _LocalProjector {
  final double lat0Rad;
  final double cosLat0;
  static const double _R = 6378137.0; // WGS84 semi-major (m)
  _LocalProjector(double lat0Deg)
      : lat0Rad = lat0Deg * math.pi / 180.0,
        cosLat0 = math.cos(lat0Deg * math.pi / 180.0);

  /// Convert lat/lon to local (xEast, yNorth) meters.
  List<double> toXY(LatLng p) {
    final latRad = p.latitude * math.pi / 180.0;
    final lonRad = p.longitude * math.pi / 180.0;
    final x = _R * lonRad * cosLat0;
    final y = _R * latRad;
    return [x, y];
  }

  /// Inverse conversion from local (x,y) back to LatLng.
  LatLng toLatLng(double x, double y) {
    final latRad = y / _R;
    final lonRad = (cosLat0 == 0.0 ? 0.0 : x / (_R * cosLat0));
    return LatLng(latRad * 180.0 / math.pi, lonRad * 180.0 / math.pi);
  }
}

/// Result of projecting a point onto a polyline.
class ProjectionResult {
  final LatLng point; // projected point on polyline
  final int segmentIndex; // segment where projection landed
  final double distanceMeters; // perpendicular distance from original point
  ProjectionResult({required this.point, required this.segmentIndex, required this.distanceMeters});
}

/// Project a point P onto the closest point of a polyline (list of LatLng).
ProjectionResult projectOntoPolyline(LatLng p, List<LatLng> poly) {
  if (poly.length < 2) {
    return ProjectionResult(point: poly.isNotEmpty ? poly.first : p, segmentIndex: 0, distanceMeters: 0.0);
  }
  final projector = _LocalProjector(p.latitude);
  final pXY = projector.toXY(p);
  double bestD2 = double.infinity;
  LatLng bestPoint = poly.first;
  int bestSeg = 0;
  for (int i = 0; i < poly.length - 1; i++) {
    final a = poly[i];
    final b = poly[i + 1];
    final aXY = projector.toXY(a);
    final bXY = projector.toXY(b);
    final vx = bXY[0] - aXY[0];
    final vy = bXY[1] - aXY[1];
    final wx = pXY[0] - aXY[0];
    final wy = pXY[1] - aXY[1];
    final segLen2 = vx * vx + vy * vy;
    double t = segLen2 == 0 ? 0 : (wx * vx + wy * vy) / segLen2;
    if (t < 0) {
      t = 0;
    } else if (t > 1) t = 1;
    final projX = aXY[0] + vx * t;
    final projY = aXY[1] + vy * t;
    final dx = pXY[0] - projX;
    final dy = pXY[1] - projY;
    final d2 = dx * dx + dy * dy;
    if (d2 < bestD2) {
      bestD2 = d2;
      bestPoint = projector.toLatLng(projX, projY);
      bestSeg = i;
    }
  }
  return ProjectionResult(point: bestPoint, segmentIndex: bestSeg, distanceMeters: math.sqrt(bestD2));
}

/// Build a road-only AR route starting at the projected point (no user connector).
/// Trims very near points so first visible arrow appears on actual roadway.
List<LatLng> buildRoadOnlyRoute({
  required LatLng user,
  required List<LatLng> roadRoute, // route nodes already on road network
  double minStartDistanceMeters = 5.0,
  double densifySpacingMeters = 10.0,
}) {
  if (roadRoute.length < 2) return roadRoute;
  final proj = projectOntoPolyline(user, roadRoute);
  final startPoint = proj.point;
  // Prepend projected point if different from the first vertex.
  final working = <LatLng>[startPoint, ...roadRoute];
  final densified = _densify(working, densifySpacingMeters);
  final trimmed = <LatLng>[];
  for (final p in densified) {
    final d = _haversine(user, p);
    if (d >= minStartDistanceMeters) trimmed.add(p);
  }
  if (trimmed.length < 2) {
    // Fallback: ensure at least two points
    return densified.length >= 2 ? densified.sublist(0, 2) : densified;
  }
  return trimmed;
}

// --- Internal helpers ---
List<LatLng> _densify(List<LatLng> pts, double spacingM) {
  if (pts.length < 2) return pts;
  final out = <LatLng>[];
  out.add(pts.first);
  double remainder = 0.0;
  for (int i = 1; i < pts.length; i++) {
    final a = pts[i - 1];
    final b = pts[i];
    final seg = _haversine(a, b);
    double dist = spacingM - remainder;
    while (dist <= seg) {
      final t = dist / seg;
      out.add(LatLng(a.latitude + (b.latitude - a.latitude) * t, a.longitude + (b.longitude - a.longitude) * t));
      dist += spacingM;
    }
    remainder = (remainder + seg) % spacingM;
  }
  if (out.last != pts.last) out.add(pts.last);
  return out;
}

double _haversine(LatLng a, LatLng b) {
  const R = 6371000.0;
  final dLat = (b.latitude - a.latitude) * math.pi / 180.0;
  final dLon = (b.longitude - a.longitude) * math.pi / 180.0;
  final lat1 = a.latitude * math.pi / 180.0;
  final lat2 = b.latitude * math.pi / 180.0;
  final h = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(lat1) * math.cos(lat2) * math.sin(dLon / 2) * math.sin(dLon / 2);
  final c = 2 * math.atan2(math.sqrt(h), math.sqrt(1 - h));
  return R * c;
}
