import 'dart:async';
import 'ar_bridge.dart';

/// Helper to stream GPS/heading into native AR continuously.
///
/// Provide your own streams (e.g., from geolocator for GPS and flutter_compass for heading),
/// and this class will forward them to the native layer at a safe cadence.
class ARSync {
  StreamSubscription? _gpsSub;
  StreamSubscription? _headingSub;

  /// Start AR with the given route (list of [lat, lon]) and destination extras, then attach streams.
  Future<void> startAndAttach({
    required List<List<double>> routeLatLon,
    double? destLat,
    double? destLon,
    String? destName,
    String? destId,
    required Stream<({double latitude, double longitude})> gpsStream,
    Stream<double>? headingDegStream,
  }) async {
    await ARBridge.startAR(
      routeLatLon: routeLatLon,
      destLat: destLat,
      destLon: destLon,
      destName: destName,
      destId: destId,
    );
    _gpsSub = gpsStream.listen((p) {
      ARBridge.updateGps(lat: p.latitude, lon: p.longitude);
    });
    if (headingDegStream != null) {
      _headingSub = headingDegStream.listen((h) {
        // Normalize to 0..360
        double hh = h % 360.0;
        if (hh < 0) hh += 360.0;
        ARBridge.updateHeadingDeg(hh);
      });
    }
  }

  Future<void> detach() async {
    await _gpsSub?.cancel();
    await _headingSub?.cancel();
    _gpsSub = null;
    _headingSub = null;
  }
}
