import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'campus_pois.dart';

class MapSearch {
  final BuildContext context;
  final Function(LatLng) onLocationSelected;
  
  MapSearch(this.context, this.onLocationSelected);
  
  // Original performSearch that doesn't return results
  void performSearch(String query) {
    final results = performSearchWithResults(query);
    
    // Process the results
    if (results.isNotEmpty) {
      // For automatic selection, we'll just use the callback with the first result
      final firstResult = results[0];
      final location = LatLng(
        firstResult['lat'] as double,
        firstResult['lng'] as double,
      );
      
      // Notify using the callback
      onLocationSelected(location);
    }
  }
  
  // New method that returns the results
  List<Map<String, dynamic>> performSearchWithResults(String query) {
    if (query.isEmpty) {
      return [];
    }
    
    query = query.toLowerCase();
    final results = <Map<String, dynamic>>[];
    
    // Search through campus POIs for matching locations
    for (final poi in campusPOIs) {
      final name = poi['name'].toString().toLowerCase();
      final description = poi['description'].toString().toLowerCase();
      
      if (name.contains(query) || query.contains(name) || description.contains(query)) {
        // Deep clone the POI to avoid modifying the original
        final result = Map<String, dynamic>.from(poi);
        results.add(result);
      }
    }
    
    // Debug print the results
    debugPrint('Found ${results.length} results for "$query"');
    for (final result in results) {
      debugPrint(' - ${result['name']}: ${result['lat']}, ${result['lng']}');
    }
    
    return results;
  }
}
