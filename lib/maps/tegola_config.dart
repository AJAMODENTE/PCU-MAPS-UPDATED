import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';

class TegolaMapConfig {
  // Replace with your Tegola server URL
  static const String tegolaServerUrl = 'https://your-tegola-server-url';
  
  // Map styling configuration (adjust as needed)
  static const Map<String, dynamic> mapStyle = {
    'buildings': {
      'color': '#AAAAAA',
      'fillColor': '#CCCCCC',
      'fillOpacity': 0.8,
      'weight': 1
    },
    'paths': {
      'color': '#8B4513',
      'weight': 2,
      'opacity': 1
    },
    'roads': {
      'color': '#FFFFFF',
      'weight': 3,
      'outlineColor': '#000000',
      'outlineWidth': 1
    },
    'pois': {
      'color': '#FF0000',
      'radius': 6
    },
    'water': {
      'fillColor': '#B3D1FF',
      'fillOpacity': 0.8
    },
    'green': {
      'fillColor': '#90EE90',
      'fillOpacity': 0.6
    }
  };
  
  // Campus bounds (replace with your actual campus boundary coordinates)
  static final LatLngBounds campusBounds = LatLngBounds(
    LatLng(14.605, 121.018), // Southwest corner
    LatLng(14.612, 121.025)  // Northeast corner
  );

  // Function to fetch campus POIs from your server or database
  static Future<List<Map<String, dynamic>>> getCampusPOIs() async {
    try {
      // Replace this with your actual API endpoint
      final response = await http.get(
        Uri.parse('$tegolaServerUrl/api/pois'),
      );
      
      if (response.statusCode == 200) {
        final List<dynamic> data = json.decode(response.body);
        return data.map((poi) => poi as Map<String, dynamic>).toList();
      }
      
      // Return some default POIs if API call fails
      return [
        {
          'name': 'Main Building',
          'lat': 14.6091,
          'lng': 121.0223,
          'category': 'building',
          'description': 'Main administrative building'
        },
        {
          'name': 'Library',
          'lat': 14.6095,
          'lng': 121.0225,
          'category': 'academic',
          'description': 'University library'
        },
        // Add more default POIs
      ];
    } catch (e) {
      print('Error fetching POIs: $e');
      return [];
    }
  }

  // Function to fetch walking paths
  static Future<List<List<LatLng>>> getWalkingPaths() async {
    try {
      // Replace this with your actual API endpoint
      final response = await http.get(
        Uri.parse('$tegolaServerUrl/api/paths'),
      );
      
      if (response.statusCode == 200) {
        final List<dynamic> data = json.decode(response.body);
        return data.map((path) {
          final List<dynamic> points = path['points'];
          return points.map((point) => 
            LatLng(point['lat'] as double, point['lng'] as double)
          ).toList();
        }).toList();
      }
      
      // Return some default paths if API call fails
      return [
        [
          LatLng(14.6091, 121.0223),
          LatLng(14.6093, 121.0224),
          LatLng(14.6095, 121.0225)
        ],
        // Add more default paths
      ];
    } catch (e) {
      print('Error fetching walking paths: $e');
      return [];
    }
  }
  
  // Function to get TileLayerOptions for Tegola server
  static TileLayer getTileLayer() {
    return TileLayer(
      urlTemplate: '$tegolaServerUrl/maps/campus/{z}/{x}/{y}.pbf',
      userAgentPackageName: 'com.example.app',
      additionalOptions: const {
        'style': 'default',
      },
    );
  }
}
