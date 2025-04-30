import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';

class TegolaIntegration {
  // Define your Tegola server URL here
  static const String tegolaServerUrl = 'http://your-tegola-server-url';

  // Get tile layer for Tegola
  static TileLayer getTegolaLayer({
    required String mapName,
    required String apiKey, // If your Tegola server requires authentication
  }) {
    return TileLayer(
      urlTemplate: '$tegolaServerUrl/maps/$mapName/{z}/{x}/{y}.pbf',
      userAgentPackageName: 'com.example.app',
      additionalOptions: {
        'apiKey': apiKey,
      },
    );
  }

  // Get offline tile layer (for cached Tegola tiles)
  static TileLayer getOfflineTileLayer() {
    return TileLayer(
      urlTemplate: 'assets/tiles/offline_tiles/{z}/{x}/{y}.png',
      userAgentPackageName: 'com.example.app',
      tileProvider:  AssetTileProvider(),
    );
  }
  
  // Get points of interest from Tegola server
  static Future<List<Map<String, dynamic>>> getPOIs() async {
    try {
      final response = await http.get(
        Uri.parse('$tegolaServerUrl/api/pois'),
        headers: {'Content-Type': 'application/json'},
      ).timeout(const Duration(seconds: 5));
      
      if (response.statusCode == 200) {
        final List<dynamic> data = json.decode(response.body);
        return data.map((poi) => Map<String, dynamic>.from(poi)).toList();
      }
      
      return [];
    } catch (e) {
      debugPrint('Error fetching POIs: $e');
      return [];
    }
  }
  
  // Get walking paths from Tegola server
  static Future<List<List<LatLng>>> getWalkingPaths() async {
    try {
      final response = await http.get(
        Uri.parse('$tegolaServerUrl/api/paths'),
        headers: {'Content-Type': 'application/json'},
      ).timeout(const Duration(seconds: 5));
      
      if (response.statusCode == 200) {
        final List<dynamic> data = json.decode(response.body);
        return data.map((path) {
          final List<dynamic> points = path['points'];
          return points.map((point) => LatLng(
            point['lat'] as double, 
            point['lng'] as double
          )).toList();
        }).toList();
      }
      
      return [];
    } catch (e) {
      debugPrint('Error fetching walking paths: $e');
      return [];
    }
  }
  
  // Get directions between two points
  static Future<List<LatLng>> getDirections(LatLng start, LatLng end) async {
    try {
      final response = await http.get(
        Uri.parse(
          '$tegolaServerUrl/api/directions?'
          'start_lat=${start.latitude}&start_lng=${start.longitude}'
          '&end_lat=${end.latitude}&end_lng=${end.longitude}'
        ),
        headers: {'Content-Type': 'application/json'},
      ).timeout(const Duration(seconds: 10));
      
      if (response.statusCode == 200) {
        final Map<String, dynamic> data = json.decode(response.body);
        final List<dynamic> routePoints = data['points'];
        
        return routePoints.map((point) => LatLng(
          point['lat'] as double,
          point['lng'] as double
        )).toList();
      }
      
      // Fallback: return direct line from start to end
      return [start, end];
    } catch (e) {
      debugPrint('Error fetching directions: $e');
      // Fallback: return direct line from start to end
      return [start, end];
    }
  }
}
