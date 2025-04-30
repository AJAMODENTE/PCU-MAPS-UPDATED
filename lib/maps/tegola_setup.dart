import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';

class TegolaConfig {
  // Configure your Tegola server URL
  static const String tegolaServerUrl = "http://your-tegola-server-url";
  
  // Change this to your campus center coordinates
  static const LatLng campusCenter = LatLng(14.6091, 121.0223);
  
  // Tegola map service name
  static const String mapServiceName = "your-map-name";

  // Check if Tegola server is available
  static Future<bool> isTegolaServerAvailable() async {
    try {
      final response = await http.head(Uri.parse(tegolaServerUrl))
          .timeout(const Duration(seconds: 5));
      return response.statusCode == 200;
    } catch (e) {
      debugPrint("Tegola server check failed: $e");
      return false;
    }
  }
  
  // Get Tegola tile layer
  static TileLayer getTegolaLayer() {
    return TileLayer(
      urlTemplate: "$tegolaServerUrl/maps/$mapServiceName/{z}/{x}/{y}.pbf",
      userAgentPackageName: "com.example.app",
    );
  }
  
  // Get OpenStreetMap tile layer as fallback
  static TileLayer getOsmLayer() {
    return TileLayer(
      urlTemplate: "https://tile.openstreetmap.org/{z}/{x}/{y}.png",
      userAgentPackageName: "com.example.app",
    );
  }
  
  // Get campus POIs from Tegola server or local asset
  static Future<List<Map<String, dynamic>>> getCampusPOIs() async {
    try {
      final response = await http
          .get(Uri.parse("$tegolaServerUrl/api/pois"))
          .timeout(const Duration(seconds: 5));
      
      if (response.statusCode == 200) {
        final List<dynamic> data = json.decode(response.body);
        return List<Map<String, dynamic>>.from(data);
      }
    } catch (e) {
      debugPrint("Failed to fetch POIs from server: $e");
    }
    
    // Return default POIs if server is unavailable
    return [
      {
        'name': 'Main Building',
        'latLng': campusCenter,
        'category': 'academic'
      },
      // Add more default POIs for your campus
    ];
  }
  
  // Get walking paths from Tegola server or local asset
  static Future<List<List<LatLng>>> getWalkingPaths() async {
    try {
      final response = await http
          .get(Uri.parse("$tegolaServerUrl/api/paths"))
          .timeout(const Duration(seconds: 5));
      
      if (response.statusCode == 200) {
        final List<dynamic> pathsData = json.decode(response.body);
        return pathsData.map<List<LatLng>>((path) {
          return (path['points'] as List).map<LatLng>((point) {
            return LatLng(point['lat'], point['lng']);
          }).toList();
        }).toList();
      }
    } catch (e) {
      debugPrint("Failed to fetch walking paths from server: $e");
    }
    
    // Return empty list if server is unavailable
    return [];
  }
  
  // Get path between two points
  static Future<List<LatLng>> getPathBetween(LatLng start, LatLng end) async {
    try {
      final response = await http.get(
        Uri.parse(
          "$tegolaServerUrl/api/route?start_lat=${start.latitude}&start_lng=${start.longitude}" +
          "&end_lat=${end.latitude}&end_lng=${end.longitude}"
        )
      ).timeout(const Duration(seconds: 10));
      
      if (response.statusCode == 200) {
        final List<dynamic> points = json.decode(response.body)['points'];
        return points.map<LatLng>((point) {
          return LatLng(point['lat'], point['lng']);
        }).toList();
      }
    } catch (e) {
      debugPrint("Failed to get path: $e");
    }
    
    // Return direct line if path cannot be fetched
    return [start, end];
  }
}
