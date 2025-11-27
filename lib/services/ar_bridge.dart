import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class ARBridge {
  // Platform channel shared with MainActivity
  static const MethodChannel _channel = MethodChannel('com.example.argps2/ar');

  // Start AR with a route as a list of [lat, lon] pairs. Optionally include destination extras.
  static Future<void> startAR({
    required List<List<double>> routeLatLon,
    List<Map<String, dynamic>>? routeMeta,
    double? userLat,
    double? userLon,
    double? destLat,
    double? destLon,
    String? destName,
    String? destId,
    bool lockOrigin = true,
  }) async {
    if (!Platform.isAndroid) {
      debugPrint('AR is only available on Android in this project.');
      return;
    }
    final routeJson = jsonEncode(routeLatLon);
    final routeMetaJson = routeMeta != null ? jsonEncode(routeMeta) : null;
    try {
      await _channel.invokeMethod('startAR', {
        'routeJson': routeJson,
        if (routeMetaJson != null) 'routeMetaJson': routeMetaJson,
        if (userLat != null) 'userLat': userLat,
        if (userLon != null) 'userLon': userLon,
        if (destLat != null) 'destLat': destLat,
        if (destLon != null) 'destLon': destLon,
        if (destName != null) 'destName': destName,
        if (destId != null) 'destId': destId,
        'lockOrigin': lockOrigin,
      });
    } on PlatformException catch (e) {
      debugPrint('Failed to start AR: ${e.code} ${e.message}');
      rethrow;
    }
  }

  // Start AR in debug mode without a selected destination or route.
  // Android will inject three fixed test coordinates; if userLat/userLon is
  // provided, the origin will be locked to that location for stability.
  static Future<void> startARDebug({
    double? userLat,
    double? userLon,
  }) async {
    if (!Platform.isAndroid) {
      debugPrint('AR is only available on Android in this project.');
      return;
    }
    try {
      await _channel.invokeMethod('startARDebug', {
        if (userLat != null) 'userLat': userLat,
        if (userLon != null) 'userLon': userLon,
      });
    } on PlatformException catch (e) {
      debugPrint('Failed to start AR (debug): ${e.code} ${e.message}');
      rethrow;
    }
  }

  // Push continuous GPS updates to native AR (lat/lon in WGS84 degrees).
  static Future<void> updateGps({required double lat, required double lon}) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('updateGps', {
        'lat': lat,
        'lon': lon,
      });
    } catch (e) {
      debugPrint('updateGps failed: $e');
    }
  }

  // Push device heading (degrees, 0..360, clockwise from true North) to blend with AR sensors.
  static Future<void> updateHeadingDeg(double headingDeg) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('updateHeading', {
        'headingDeg': headingDeg,
      });
    } catch (e) {
      debugPrint('updateHeading failed: $e');
    }
  }

  // Example wiring (pseudo-usage):
  //
  // GPT5: Improve AR arrow placement accuracy
  // - Convert route GPS to local AR coordinates using origin at user location
  // - Align with compass heading
  // - Smooth GPS noise
  // - Space arrows along the path at 2–3m intervals
  // - Ensure destination marker is fixed to last route coordinate
  //
  // Future<StreamSubscription?> attachStreams({
  //   required Stream<({double latitude, double longitude})> gps,
  //   Stream<double>? headingDeg,
  // }) async {
  //   final subs = <StreamSubscription>[];
  //   subs.add(gps.listen((p) => ARBridge.updateGps(lat: p.latitude, lon: p.longitude)));
  //   if (headingDeg != null) {
  //     subs.add(headingDeg.listen((h) => ARBridge.updateHeadingDeg(h)));
  //   }
  //   return StreamZip(subs.map((s) => s.asStream())).listen((_) {});
  // }
}
