import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter_compass/flutter_compass.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'dart:async';
import 'dart:math';

class CampusMap extends StatefulWidget {
  const CampusMap({Key? key}) : super(key: key);

  @override
  _CampusMapState createState() => _CampusMapState();
}

class _CampusMapState extends State<CampusMap> {
  final LatLng? _fallbackCenter = const LatLng(14.6091, 121.0223); // Only used as fallback
  
  final MapController _mapController = MapController();
  final List<Marker> _markers = [];
  final List<LatLng> _walkingPath = [];
  bool _followUser = false;
  double _currentZoom = 17.0;
  double? _currentHeading;
  List<LatLng> _routePoints = [];
  
  // Add an empty list for campus locations to fix the reference error
  final List<Map<String, dynamic>> _campusLocations = [];
  
  StreamSubscription<Position>? _positionStreamSubscription;
  StreamSubscription<CompassEvent>? _compassSubscription;
  LatLng? _currentUserLocation;

  // Navigation state variables
  bool _isNavigating = false;
  List<LatLng> _originalRoutePoints = [];
  List<LatLng> _remainingRoutePoints = [];
  LatLng? _destinationPoint;
  double _arrivalThreshold = 20; // meters
  bool _mapInitiallyMoved = false;

  @override
  void initState() {
    super.initState();
    // Get the user location first before doing anything else
    _getCurrentLocation().then((_) {
      _initializeLocationTracking();
      _initializeCompass();
    });
  }
  
  // Get current location and center the map
  Future<void> _getCurrentLocation() async {
    try {
      // Show loading indicator
      // Note: Can't use ScaffoldMessenger here because the context isn't ready yet
      
      // Request location with high accuracy and timeout
      final position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: const Duration(seconds: 10)
      );
      
      setState(() {
        _currentUserLocation = LatLng(position.latitude, position.longitude);
        
        // Center map on user location only on first load
        if (_currentUserLocation != null && !_mapInitiallyMoved) {
          _mapController.move(_currentUserLocation!, _currentZoom);
          _mapInitiallyMoved = true; // Set flag to prevent further auto-centering
          // Don't enable follow mode by default
          _followUser = false;
        }
      });
      
      // Don't return position, just return void as the function signature requires
    } catch (e) {
      debugPrint('Error getting current location: $e');
      // If there's an error getting the location, try the location stream instead
      _initializeLocationTracking();
    }
  }

  void _initializeLocationTracking() async {
    bool serviceEnabled;
    LocationPermission permission;

    serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      return;
    }

    permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        return;
      }
    }
    
    if (permission == LocationPermission.deniedForever) {
      return;
    }

    _positionStreamSubscription = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 5,
      ),
    ).listen((Position position) {
      setState(() {
        _currentUserLocation = LatLng(position.latitude, position.longitude);
        
        // Update navigation path if we're in navigation mode
        if (_isNavigating && _remainingRoutePoints.isNotEmpty) {
          _updateNavigationPath(_currentUserLocation!);
        }
      });
      
      // Only center the map if we're in follow mode or actively navigating
      if ((_followUser || _isNavigating) && _currentUserLocation != null) {
        _mapController.move(_currentUserLocation!, _currentZoom);
      }
      
      // Check if user has reached destination
      if (_isNavigating && _destinationPoint != null) {
        _checkArrival(_currentUserLocation!, _destinationPoint!);
      }
    });
  }

  void _initializeCompass() {
    _compassSubscription = FlutterCompass.events?.listen((event) {
      setState(() {
        _currentHeading = event.heading;
      });
    });
  }

  // Simple search implementation - update to search OpenStreetMap instead of campus locations
  void _searchCampus(String query) {
    if (query.isEmpty) return;
    
    // Since we don't have predefined campus locations, just show a message
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Searching OpenStreetMap not implemented yet'))
    );
    
    // In a real app, you would:
    // 1. Call the OpenStreetMap Nominatim API or similar geocoding service
    // 2. Display the results in a list
    // 3. Allow the user to select a result to navigate to
  }

  // Enhanced walking path generation that uses OSRM for accurate road-following routes
  void _getWalkingPathTo(LatLng destination) {
    if (_currentUserLocation == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Current location not available')),
      );
      return;
    }
    
    // Clear any previous navigation session
    setState(() {
      _walkingPath.clear();
      _routePoints.clear();
      _remainingRoutePoints.clear();
      _originalRoutePoints.clear();
      _destinationPoint = destination;
      
      // Show loading indicator while fetching the route
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Calculating walking route...'))
      );
      
      // Call the OSRM API for accurate road-following routes
      _fetchOsrmRoute(_currentUserLocation!, destination)
        .then((routePoints) {
          setState(() {
            if (routePoints.isEmpty) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Could not find a walking route'))
              );
              return;
            }
            
            _routePoints = routePoints;
            _originalRoutePoints = List.from(routePoints);
            _remainingRoutePoints = List.from(routePoints);
            _isNavigating = true;
            
            // Enable follow mode ONLY during navigation
            _followUser = true;
            
            // Notify user that navigation has started
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Navigation started! Follow the blue path.'))
            );
          });
        })
        .catchError((error) {
          debugPrint('Error fetching OSRM route: $error');
          // Use createBetterSimulatedPath instead of _createSimpleWalkingPath
          final fallbackRoute = _createBetterSimulatedPath(_currentUserLocation!, destination);
          setState(() {
            _routePoints = fallbackRoute;
          });
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Using simplified route due to routing service error'))
          );
        });
    });
  }
  
  // Call to the OSRM API to get real walking paths that follow roads
  Future<List<LatLng>> _fetchOsrmRoute(LatLng start, LatLng end) async {
    // Use a public OSRM instance
    final String baseUrl = 'https://router.project-osrm.org/route/v1';
    final String profile = 'foot'; // Use 'foot' for walking routes
    
    // Construct the API URL with coordinates
    final url = '$baseUrl/$profile/${start.longitude},${start.latitude};${end.longitude},${end.latitude}';
    final queryParams = '?overview=full&geometries=polyline&steps=true&alternatives=false';
    
    try {
      final response = await http.get(Uri.parse('$url$queryParams'));
      
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        
        // Check if the route was found
        if (data['code'] != 'Ok' || data['routes'].isEmpty) {
          return [];
        }
        
        // Extract the route geometry
        final String encodedPolyline = data['routes'][0]['geometry'];
        final List<LatLng> decodedPoints = _decodePolyline(encodedPolyline);
        
        return decodedPoints;
      } else {
        debugPrint('OSRM API error: ${response.statusCode} - ${response.body}');
        throw Exception('Failed to fetch route: ${response.statusCode}');
      }
    } catch (e) {
      debugPrint('Exception during OSRM API call: $e');
      throw e;
    }
  }
  
  // Algorithm to decode Google's encoded polyline format
  // https://developers.google.com/maps/documentation/utilities/polylinealgorithm
  List<LatLng> _decodePolyline(String encoded) {
    List<LatLng> points = [];
    int index = 0, len = encoded.length;
    int lat = 0, lng = 0;
    
    while (index < len) {
      int b, shift = 0, result = 0;
      
      // Decode latitude
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      
      int dlat = ((result & 1) != 0 ? ~(result >> 1) : (result >> 1));
      lat += dlat;
      
      // Decode longitude
      shift = 0;
      result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      
      int dlng = ((result & 1) != 0 ? ~(result >> 1) : (result >> 1));
      lng += dlng;
      
      // Convert to LatLng and add to points
      points.add(LatLng(lat / 1e5, lng / 1e5));
    }
    
    return points;
  }
  
  // Fallback method to create a better simulated path using grid pattern
  List<LatLng> _createBetterSimulatedPath(LatLng start, LatLng end) {
    final List<LatLng> points = [start];
    
    // Calculate route using a "stair" pattern to simulate street grid
    // First go most of the way horizontally (east/west)
    final horizontalPoint = LatLng(
      start.latitude,
      start.longitude + (end.longitude - start.longitude) * 0.8
    );
    points.add(horizontalPoint);
    
    // Then go vertically (north/south)
    final verticalPoint = LatLng(
      end.latitude,
      horizontalPoint.longitude
    );
    points.add(verticalPoint);
    
    // Finally go the rest of the way horizontally to the destination
    points.add(end);
    
    // Don't update state here, let the caller do that
    return points;
  }

  // Update navigation path as user moves
  void _updateNavigationPath(LatLng userLocation) {
    if (_remainingRoutePoints.isEmpty) return;
    
    // Find the closest point on the route to the user's current location
    int closestPointIndex = 0;
    double closestDistance = double.infinity;
    
    for (int i = 0; i < _remainingRoutePoints.length; i++) {
      final distance = _calculateDistance(userLocation, _remainingRoutePoints[i]);
      if (distance < closestDistance) {
        closestDistance = distance;
        closestPointIndex = i;
      }
    }
    
    // If user is close to a point on the route (within 15 meters),
    // remove all previous points up to that point
    if (closestDistance < 15 && closestPointIndex > 0) {
      setState(() {
        _remainingRoutePoints = _remainingRoutePoints.sublist(closestPointIndex);
        _routePoints = _remainingRoutePoints;
      });
    }
  }
  
  // Calculate distance between two points in meters
  double _calculateDistance(LatLng point1, LatLng point2) {
    return Geolocator.distanceBetween(
      point1.latitude, point1.longitude, 
      point2.latitude, point2.longitude
    );
  }
  
  // Check if user has arrived at destination
  void _checkArrival(LatLng userLocation, LatLng destination) {
    double distance = _calculateDistance(userLocation, destination);
    
    if (distance <= _arrivalThreshold) {
      // User has arrived
      if (_isNavigating) {
        _showArrivalDialog();
        _stopNavigation();
      }
    }
  }
  
  // Show arrival dialog
  void _showArrivalDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('You have arrived!'),
        content: const Text('You have reached your destination.'),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(context).pop();
            },
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }
  
  // Stop navigation mode
  void _stopNavigation() {
    setState(() {
      _isNavigating = false;
      _routePoints.clear();
      _remainingRoutePoints.clear();
      _originalRoutePoints.clear();
      _destinationPoint = null;
      _followUser = false; // Disable follow mode when navigation stops
    });
  }

  @override
  void dispose() {
    _positionStreamSubscription?.cancel();
    _compassSubscription?.cancel();
    _mapController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Campus Map'),
        actions: [
          IconButton(
            icon: Icon(_followUser ? Icons.gps_fixed : Icons.gps_not_fixed),
            onPressed: () {
              setState(() {
                _followUser = !_followUser;
                if (_followUser && _currentUserLocation != null) {
                  // Only move map when user explicitly toggles follow mode
                  _mapController.move(_currentUserLocation!, _currentZoom);
                }
              });
            },
            tooltip: 'Toggle location tracking',
          ),
        ],
      ),
      body: Column(
        children: [
          // Show navigation banner when navigating
          if (_isNavigating)
            Container(
              padding: const EdgeInsets.all(8),
              color: Colors.blue.shade50,
              child: Row(
                children: [
                  const Icon(Icons.navigation, color: Colors.blue),
                  const SizedBox(width: 8),
                  const Expanded(child: Text('Navigation in progress...')),
                  TextButton(
                    onPressed: _stopNavigation,
                    child: const Text('CANCEL', style: TextStyle(color: Colors.red)),
                  ),
                ],
              ),
            ),
          
          // Search bar - hide when navigating
          if (!_isNavigating)
            Padding(
              padding: const EdgeInsets.all(8.0),
              child: TextField(
                decoration: const InputDecoration(
                  hintText: 'Search for locations',
                  prefixIcon: Icon(Icons.search),
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (value) {
                  _searchCampus(value);
                },
              ),
            ),
          
          // Map
          Expanded(
            child: Stack(
              children: [
                FlutterMap(
                  mapController: _mapController,
                  options: MapOptions(
                    // Use current location as center if available, otherwise fall back to campus center
                    initialCenter: _currentUserLocation ?? _fallbackCenter!,
                    initialZoom: _currentZoom,
                    onTap: (tapPosition, point) {
                      // Show dialog to get directions to this point
                      showDialog(
                        context: context,
                        builder: (context) => AlertDialog(
                          title: const Text('Selected Location'),
                          content: const Text('What would you like to do?'),
                          actions: [
                            TextButton(
                              onPressed: () {
                                Navigator.pop(context);
                              },
                              child: const Text('Cancel'),
                            ),
                            TextButton(
                              onPressed: () {
                                _getWalkingPathTo(point);
                                Navigator.pop(context);
                              },
                              child: const Text('Get Directions'),
                            ),
                          ],
                        ),
                      );
                    },
                    onPositionChanged: (position, hasGesture) {
                      setState(() {
                        _currentZoom = position.zoom;
                      });
                    },
                    maxZoom: 18.0,
                    interactionOptions: const InteractionOptions(
                      // Remove enableScrollWheel and enableMultiFingerGestureRace
                      // Use flags instead for flutter_map 7.0.0-dev.1
                      flags: InteractiveFlag.all,
                    ),
                  ),
                  children: [
                    // Base map layer
                    TileLayer(
                      urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      userAgentPackageName: 'com.example.app',
                    ),
                    
                    // Tegola server layer (uncomment and update URL when your Tegola server is ready)
                    // TileLayer(
                    //   urlTemplate: 'http://your-tegola-server-url/maps/your-map-name/{z}/{x}/{y}.pbf',
                    //   userAgentPackageName: 'com.example.app',
                    // ),
                    
                    // Campus-specific tiles (from assets)
                    TileLayer(
                      urlTemplate: 'assets/tiles/school_tiles/{z}/{x}/{y}.png',
                      userAgentPackageName: 'com.example.app',
                      tileProvider: AssetTileProvider(),
                    ),
                    
                    // Walking path polyline - improved styling for better visibility
                    if (_routePoints.isNotEmpty)
                      PolylineLayer(
                        polylines: [
                          Polyline(
                            points: _routePoints,
                            color: Colors.blue,
                            strokeWidth: 5.0,
                          ),
                        ],
                      ),
                      
                    // Add start and end markers for the route if _routePoints is not empty
                    if (_routePoints.isNotEmpty && _destinationPoint != null)
                      MarkerLayer(
                        markers: [
                          // Destination marker
                          Marker(
                            point: _destinationPoint!,
                            child: const Icon(
                              Icons.place, // Changed from location_on for variety
                              color: Colors.red,
                              size: 40,
                            ),
                            width: 40,
                            height: 40,
                          ),
                        ],
                      ),
                    
                    // Remove the MarkerLayer for campus POI markers since we're not using them
                    
                    // Current user location marker
                    if (_currentUserLocation != null)
                      MarkerLayer(
                        markers: [
                          Marker(
                            point: _currentUserLocation!,
                            child: Container(
                              decoration: BoxDecoration(
                                color: Colors.blue.withOpacity(0.7),
                                shape: BoxShape.circle,
                                border: Border.all(color: Colors.white, width: 2),
                              ),
                              child: _currentHeading != null
                                  ? Transform.rotate(
                                      angle: (_currentHeading! * (pi / 180)),
                                      child: const Icon(
                                        Icons.navigation,
                                        color: Colors.white,
                                        size: 20,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.my_location,
                                      color: Colors.white,
                                      size: 20,
                                    ),
                            ),
                            width: 30,
                            height: 30,
                          ),
                        ],
                      ),
                  ],
                ),
                
                // Show loading indicator while waiting for location
                if (_currentUserLocation == null)
                  const Center(
                    child: Card(
                      color: Colors.white,
                      elevation: 4,
                      child: Padding(
                        padding: EdgeInsets.all(16),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircularProgressIndicator(),
                            SizedBox(height: 16),
                            Text('Getting your location...'),
                          ],
                        ),
                      ),
                    ),
                  ),
                
                // Show distance remaining when navigating
                if (_isNavigating && _currentUserLocation != null && _destinationPoint != null)
                  Positioned(
                    bottom: 80,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: Card(
                        color: Colors.white,
                        elevation: 4,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
                          child: Text(
                            'Distance remaining: ${_calculateDistance(_currentUserLocation!, _destinationPoint!).toStringAsFixed(0)} meters',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
      floatingActionButton: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          // Cancel navigation button (only when navigating)
          if (_isNavigating)
            FloatingActionButton(
              onPressed: _stopNavigation,
              heroTag: 'cancelNav',
              backgroundColor: Colors.red,
              child: const Icon(Icons.close),
              tooltip: 'Cancel navigation',
            ),
          
          const SizedBox(height: 10),
          
          // My location button
          FloatingActionButton(
            onPressed: () {
              // Go to user's location instead of campus center
              if (_currentUserLocation != null) {
                _mapController.move(_currentUserLocation!, 17.0);
              } else {
                // If user location is not available, request it again
                _getCurrentLocation();
                
                // Show a message to the user
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Getting your current location...'))
                );
              }
            },
            heroTag: 'center',
            // Change icon from home to my_location to better represent functionality
            child: const Icon(Icons.my_location),
            tooltip: 'Go to my location',
          ),
          const SizedBox(height: 10),
          FloatingActionButton(
            onPressed: () {
              setState(() {
                _currentZoom += 1;
                _mapController.move(_mapController.camera.center, _currentZoom);
              });
            },
            heroTag: 'zoomIn',
            child: const Icon(Icons.add),
          ),
          const SizedBox(height: 10),
          FloatingActionButton(
            onPressed: () {
              setState(() {
                _currentZoom -= 1;
                _mapController.move(_mapController.camera.center, _currentZoom);
              });
            },
            heroTag: 'zoomOut',
            child: const Icon(Icons.remove),
          ),
        ],
      ),
    );
  }
}
