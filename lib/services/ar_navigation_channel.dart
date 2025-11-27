import 'dart:convert';
import 'package:flutter/services.dart';
// Optional: If using permission_handler or geolocator, import their types conditionally.
// This file avoids hard dependency on a specific permission enum; use dynamic instead.

/// Flutter <-> Android MethodChannel helper for AR navigation
class ArNavigationChannel {
  static const MethodChannel _chan = MethodChannel('com.example.argps2/ar');

  /// Launch native AR view with a route.
  /// [route] is a list of [lat, lon] pairs.
  static Future<void> startAr(
    List<List<double>> route, {
    String? routeMetaJson,
    double? destLat,
    double? destLon,
    String? destName,
    String? destId,
    bool? geospatialMode,
  }) async {
    // Request precise/background location permissions in Flutter side as well
    // before launching AR to ensure best GPS accuracy.
    await _chan.invokeMethod('startAR', {
      'routeJson': jsonEncode(route),
      if (routeMetaJson != null) 'routeMetaJson': routeMetaJson,
      if (destLat != null) 'destLat': destLat,
      if (destLon != null) 'destLon': destLon,
      if (destName != null) 'destName': destName,
      if (destId != null) 'destId': destId,
      if (geospatialMode != null) 'geospatialMode': geospatialMode,
    });
  }

  /// Ensure precise location by enabling bestForNavigation and requesting permission.
  /// Call this from Flutter before entering AR.
  static Future<void> ensurePreciseLocation(
    Future<dynamic> Function() requestPermission,
    Future<void> Function() enableService,
  ) async {
    // Intentionally delegate to app's location/permission flow.
    // Geolocator supports LocationSettings with accuracy: LocationAccuracy.bestForNavigation.
    await enableService();
    await requestPermission();
  }

  /// Push latest fused GPS lat/lon.
  static Future<void> updateGps(double lat, double lon) async {
    await _chan.invokeMethod('updateGps', {
      'lat': lat,
      'lon': lon,
    });
  }

  /// Push current heading in degrees (0..360, true north).
  static Future<void> updateHeading(double headingDeg) async {
    await _chan.invokeMethod('updateHeading', {
      'headingDeg': headingDeg,
    });
  }

  /// Refresh the route during an active AR session (re-routing).
  static Future<void> updateRoute(
    List<List<double>> route, {
    double? destLat,
    double? destLon,
    String? destName,
    String? destId,
  }) async {
    await _chan.invokeMethod('updateRoute', {
      'routeJson': jsonEncode(route),
      if (destLat != null) 'destLat': destLat,
      if (destLon != null) 'destLon': destLon,
      if (destName != null) 'destName': destName,
      if (destId != null) 'destId': destId,
    });
  }
}
