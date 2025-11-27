import 'package:geolocator/geolocator.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'dart:math' as math;

class LocationUtils {
  // Check if location services are enabled and permissions granted
  static Future<bool> checkLocationPermissions() async {
    bool serviceEnabled;
    LocationPermission permission;
    
    // Check if location service is enabled
    serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      return false;
    }
    
    // Check location permissions
    permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        return false;
      }
    }
    
    if (permission == LocationPermission.deniedForever) {
      return false;
    }
    
    return true;
  }
  
  // Get current location
  static Future<Position?> getCurrentLocation() async {
    try {
      bool hasPermission = await checkLocationPermissions();
      if (!hasPermission) return null;
      
      return await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );
    } catch (e) {
      print('Error getting current location: $e');
      return null;
    }
  }
  
  // Start listening to location changes
  static Stream<Position> getLocationStream() {
    return Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 5, // Update every 5 meters
      ),
    );
  }
  
  // Convert Position to LatLng
  static LatLng? positionToLatLng(Position? position) {
    if (position == null) return null;
    return LatLng(position.latitude, position.longitude);
  }
  
  // Check if a location is within Alta subdivision bounds
  static bool isWithinAltaBounds(LatLng location) {
    // Define PCU campus boundaries (update these coordinates as needed for PCU)
    const double northBound = 14.577000;
    const double southBound = 14.573000;
    const double eastBound = 120.987000;
    const double westBound = 120.983000;

    return location.latitude >= southBound &&
           location.latitude <= northBound &&
           location.longitude >= westBound &&
           location.longitude <= eastBound;
  }
  
  // Get Alta subdivision center
  static LatLng getAltaCenter() {
    // PCU campus center
    return const LatLng(14.575000, 120.985000);
  }
  
  // Format coordinates for display
  static String formatCoordinates(LatLng location, {int decimals = 6}) {
    return '${location.latitude.toStringAsFixed(decimals)}, ${location.longitude.toStringAsFixed(decimals)}';
  }
  
  // Calculate bearing between two points
  static double calculateBearing(LatLng from, LatLng to) {
    double lat1 = from.latitude * (math.pi / 180);
    double lat2 = to.latitude * (math.pi / 180);
    double deltaLng = (to.longitude - from.longitude) * (math.pi / 180);
    
    double x = math.sin(deltaLng) * math.cos(lat2);
    double y = math.cos(lat1) * math.sin(lat2) - math.sin(lat1) * math.cos(lat2) * math.cos(deltaLng);
    
    double bearing = (math.atan2(x, y) * 180 / math.pi);
    return (bearing + 360) % 360;
  }
  
  // Calculate distance between two positions
  static double calculateDistanceFromPositions(Position pos1, Position pos2) {
    return Geolocator.distanceBetween(
      pos1.latitude,
      pos1.longitude,
      pos2.latitude,
      pos2.longitude,
    );
  }
}

// Extension method for easier distance calculation
extension LatLngExtension on LatLng {
  double distanceTo(LatLng other) {
    return Geolocator.distanceBetween(
      latitude,
      longitude,
      other.latitude,
      other.longitude,
    );
  }
}