import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter_compass/flutter_compass.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'map_search.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'dart:async';
import 'dart:math';

class CampusMap extends StatefulWidget {
  const CampusMap({super.key});

  @override
  _CampusMapState createState() => _CampusMapState();
}

class _CampusMapState extends State<CampusMap> {
  final LatLng _fallbackCenter = const LatLng(14.6091, 121.0223); // Only used as fallback
  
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
  final double _arrivalThreshold = 20; // meters
  bool _mapInitiallyMoved = false;

  // Search state variables
  List<Map<String, dynamic>> _searchResults = [];
  bool _isSearching = false;
  String? _selectedLocationName;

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
      // Check if the widget is still mounted before calling setState
      if (mounted) {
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
      }
    }, onError: (e) {
      debugPrint('Position stream error: $e');
    });
  }

  void _initializeCompass() {
    try {
      _compassSubscription = FlutterCompass.events?.listen((event) {
        // Check if the widget is still mounted before calling setState
        if (mounted) {
          setState(() {
            _currentHeading = event.heading;
          });
        }
      }, onError: (e) {
        debugPrint('Compass error: $e');
      });
    } catch (e) {
      debugPrint('Error initializing compass: $e');
    }
  }

  // Updated search implementation that uses the correct callback signature
  void _searchCampus(String query) {
    // First clear any previous search results
    setState(() {
      _searchResults = [];
      _isSearching = true;
    });
    
    // Create the MapSearch instance with the correct callback signature
    final mapSearch = MapSearch(
      context, 
      (LatLng selectedLocation) {
        // Hide search results when a location is selected
        setState(() {
          _searchResults = [];
          _isSearching = false;
          _destinationPoint = selectedLocation;
        });
        
        // Move the map to the found location
        _mapController.move(selectedLocation, 18.0);
        
        // Automatically start navigation to the selected location
        if (_currentUserLocation != null) {
          _getWalkingPathTo(selectedLocation);
        } else {
          // If user location isn't available, show an error message
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Please wait for your location to be determined'),
            ),
          );
          
          _getCurrentLocation();
        }
      },
    );

    // Call performSearch and handle the results 
    mapSearch.performSearch(query);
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
      rethrow;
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
  
  // Calculate distance along the remaining path
  double _calculatePathDistance(List<LatLng> pathPoints) {
    double totalDistance = 0;
    for (int i = 0; i < pathPoints.length - 1; i++) {
      totalDistance += _calculateDistance(pathPoints[i], pathPoints[i + 1]);
    }
    return totalDistance;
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
    // Ensure all subscriptions are properly cancelled
    if (_positionStreamSubscription != null) {
      _positionStreamSubscription!.cancel();
    }
    if (_compassSubscription != null) {
      _compassSubscription!.cancel();
    }
    _mapController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: !_isNavigating
          ? TextField(
              decoration: const InputDecoration(
                hintText: 'Search for locations',
                prefixIcon: Icon(Icons.search),
                fillColor: Colors.white,
                filled: true,
                contentPadding: EdgeInsets.symmetric(vertical: 0),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.all(Radius.circular(8)),
                ),
              ),
              onSubmitted: (value) {
                _searchCampus(value);
              },
            )
          : const Text('Navigation'),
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
      body: Stack(
        children: [
          // Make map take up the entire body area
          Positioned.fill(
            child: FlutterMap(
              mapController: _mapController,
              options: MapOptions(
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
                  flags: InteractiveFlag.all,
                ),
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.example.app',
                ),
                
                TileLayer(
                  urlTemplate: 'assets/tiles/school_tiles/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.example.app',
                  tileProvider: AssetTileProvider(),
                ),
                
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
                  
                if (_routePoints.isNotEmpty && _destinationPoint != null)
                  MarkerLayer(
                    markers: [
                      Marker(
                        point: _destinationPoint!,
                        child: const Icon(
                          Icons.place,
                          color: Colors.red,
                          size: 40,
                        ),
                        width: 40,
                        height: 40,
                      ),
                    ],
                  ),
                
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
          ),
          
          // Distance remaining bubble - floating above the map
          if (_isNavigating && _currentUserLocation != null && _destinationPoint != null)
            Positioned(
              top: 10,  // Position it at the top with a small gap
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.2),
                        blurRadius: 4,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.directions_walk, color: Colors.blue),
                      const SizedBox(width: 8),
                      Text(
                        '${_calculatePathDistance(_remainingRoutePoints).toStringAsFixed(0)} meters remaining',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            
          // Search results container - floating above the map
          if (_isSearching && _searchResults.isNotEmpty)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: Container(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(context).size.height * 0.3,
                ),
                child: Card(
                  margin: const EdgeInsets.symmetric(horizontal: 8.0),
                  elevation: 4.0,
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: _searchResults.length,
                    separatorBuilder: (context, index) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final result = _searchResults[index];
                      return ListTile(
                        title: Text(result['name'] ?? 'Unknown location'),
                        subtitle: Text(result['description'] ?? ''),
                        leading: const Icon(Icons.place),
                        onTap: () async {
                          // Handle selection by calling the MapSearch callback
                          final location = LatLng(
                            result['latitude'] as double,
                            result['longitude'] as double,
                          );
                          
                          setState(() {
                            _destinationPoint = location;
                            _selectedLocationName = result['name'];
                            _searchResults = []; // Clear search results
                            _isSearching = false;
                          });
                          
                          // First show the destination
                          _mapController.move(location, 18.0);
                          
                          // Show a brief message about the destination
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('Selected: ${_selectedLocationName ?? "Destination"}'),
                              duration: const Duration(milliseconds: 1500),
                            ),
                          );
                          
                          // Wait for 1.5 seconds to let the user see the destination
                          await Future.delayed(const Duration(milliseconds: 1500));
                          
                          // Then center the map on the user's location if available
                          if (_currentUserLocation != null) {
                            _mapController.move(_currentUserLocation!, 18.0);
                            
                            // Short delay before starting navigation
                            await Future.delayed(const Duration(milliseconds: 500));
                          }
                          
                          // Start navigation
                          _getWalkingPathTo(location);
                        },
                      );
                    },
                  ),
                ),
              ),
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
              tooltip: 'Cancel navigation',
              child: const Icon(Icons.close),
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
            tooltip: 'Go to my location',
            // Change icon from home to my_location to better represent functionality
            child: const Icon(Icons.my_location),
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
