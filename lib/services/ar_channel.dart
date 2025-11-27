import 'dart:convert';
import 'package:flutter/services.dart';

/// Simple interop to start the native AR activity.
///
/// Route points are provided as a list of [lat, lon] pairs.
class ArChannel {
  static const _channel = MethodChannel('com.example.argps2/ar');

  /// Launches the Android AR activity with the given route.
  ///
  /// Provide [route] as a list of [latitude, longitude] pairs in degrees.
  static Future<bool> startArNavigation(List<List<double>> route) async {
    assert(route.isNotEmpty, 'Route must not be empty');
    final json = jsonEncode(route);
    final ok = await _channel.invokeMethod<bool>('startAR', {
      'routeJson': json,
    });
    return ok ?? false;
  }
}
