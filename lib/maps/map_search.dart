import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'campus_pois.dart'; // <-- import your local POI list

class MapSearch {
  final BuildContext context;
  final Function(LatLng) onLocationSelected;
  
  MapSearch(this.context, this.onLocationSelected);
  
  // Search campus locations from the offline list
  Future<List<Map<String, dynamic>>> searchCampus(String query) async {
    final List<Map<String, dynamic>> results = [];

    try {
      // Filter local POIs
      for (final poi in campusPOIs) {
        final name = poi['name']?.toString().toLowerCase() ?? '';
        final description = poi['description']?.toString().toLowerCase() ?? '';
        
        if (name.contains(query.toLowerCase()) ||
            description.contains(query.toLowerCase())) {
          results.add(poi);
        }
      }

      return results;
    } catch (e) {
      print('Error searching campus: $e');
      return [];
    }
  }

  // Show search result UI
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
                  Navigator.pop(context);

                  final lat = result['lat'];
                  final lng = result['lng'];
                  if (lat != null && lng != null) {
                    onLocationSelected(LatLng(lat, lng));
                  }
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

  // Entry point for triggering a search
  void performSearch(String query) {
    if (query.isEmpty) return;
    showSearchResults(query);
  }
}
