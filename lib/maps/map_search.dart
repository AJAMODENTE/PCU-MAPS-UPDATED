import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'tegola_config.dart';

class MapSearch {
  final BuildContext context;
  final Function(LatLng) onLocationSelected;
  
  MapSearch(this.context, this.onLocationSelected);
  
  // Search campus locations
  Future<List<Map<String, dynamic>>> searchCampus(String query) async {
    // First try the local campus POIs
    final List<Map<String, dynamic>> results = [];
    
    try {
      // Get campus POIs from your server/database
      final pois = await TegolaMapConfig.getCampusPOIs();
      
      // Filter POIs based on search query
      for (final poi in pois) {
        if (poi['name'].toString().toLowerCase().contains(query.toLowerCase()) ||
            (poi['description'] != null && 
             poi['description'].toString().toLowerCase().contains(query.toLowerCase()))) {
          results.add(poi);
        }
      }
      
      return results;
    } catch (e) {
      print('Error searching campus: $e');
      return [];
    }
  }
  
  // Display search results UI
  void showSearchResults(String query) async {
    final results = await searchCampus(query);
    
    if (results.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No results found')),
      );
      return;
    }
    
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Search Results for "$query"'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: results.length,
            itemBuilder: (context, index) {
              final result = results[index];
              return ListTile(
                title: Text(result['name']),
                subtitle: Text(result['description'] ?? ''),
                onTap: () {
                  // Close dialog
                  Navigator.pop(context);
                  
                  // Move map to selected location
                  onLocationSelected(LatLng(
                    result['lat'], 
                    result['lng']
                  ));
                },
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
  
  // Perform search
  void performSearch(String query) {
    if (query.isEmpty) return;
    showSearchResults(query);
  }
}
