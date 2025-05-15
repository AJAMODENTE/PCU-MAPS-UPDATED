import 'package:flutter/material.dart';
import 'package:flutter/services.dart'; // Add this import for TextInputFormatter
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter_compass/flutter_compass.dart';
import 'map_search.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'dart:async';
import 'dart:math';
import 'campus_pois.dart'; // Import the POIs data

class CampusMap extends StatefulWidget {
  // Add parameters to specify destination and auto-navigation
  final String? destinationBuilding;
  final bool startNavigation;
  // Add a parameter to control if search results should be shown
  final bool showSearchResults;
  
  const CampusMap({
    super.key,
    this.destinationBuilding,
    this.startNavigation = false,
    this.showSearchResults = true, // Default to showing results for manual searches
  });

  @override
  _CampusMapState createState() => _CampusMapState();
}

class _CampusMapState extends State<CampusMap> {
  // Define the center of your campus
  final LatLng _campusCenter = const LatLng(14.291635936048227, 120.9594126062423);
  
  // Replace fallback center with campus center
  final LatLng _fallbackCenter = const LatLng(14.291635936048227, 120.9594126062423);
  
  // Update the bounds to the exact coordinates you provided for a smaller campus box
  final LatLngBounds _campusBounds = LatLngBounds(
    // Southwest corner - combining the lowest latitude and lowest longitude
    LatLng(14.287552082904279, 120.95819997692023),
    // Northeast corner - combining the highest latitude and highest longitude
    LatLng(14.293852568312278, 120.96485185494552),
  );
  
  // Calculate the map dimensions for proper zoom calculation
  final double _mapWidth = 14.293852568312278 - 14.287552082904279; // latitude difference
  final double _mapHeight = 120.96485185494552 - 120.95819997692023; // longitude difference
  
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
  String? _selectedMarker; // Add this missing variable
  bool _initialNavigationCentering = false; // Flag to track if we've centered after starting navigation

  // Search state variables
  List<Map<String, dynamic>> _searchResults = [];
  bool _isSearching = false;
  String? _selectedLocationName;

  // Add a TextEditingController for the search field
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  final List<String> _allTags = [];
  String? _selectedTag;

  // Add a variable to track map rotation angle
  double _mapRotationAngle = 0.0;
  // Add a flag to track if rotation is enabled
  bool _rotationEnabled = false;

  @override
  void initState() {
    super.initState();
    // Get the user location first before doing anything else
    _getCurrentLocation().then((_) {
      _initializeLocationTracking();
      _initializeCompass();
      
      // After getting location, handle automatic search/navigation if needed
      if (widget.destinationBuilding != null && widget.startNavigation) {
        // Slight delay to ensure map is properly initialized
        Future.delayed(const Duration(milliseconds: 500), () {
          _directlyNavigateToBuilding(widget.destinationBuilding!);
        });
      }
    });
  }
  
  // New helper method that directly navigates to a building without showing search results
  void _directlyNavigateToBuilding(String buildingName) {
    // Sanitize the input
    final sanitizedBuildingName = _sanitizeSearchInput(buildingName);
    
    debugPrint('Directly navigating to: $sanitizedBuildingName');
    
    // Find the coordinates for the building using your existing method
    LatLng? destination = _getBuildingCoordinates(sanitizedBuildingName);
    
    if (destination != null) {
      debugPrint('Found building coordinates: ${destination.latitude}, ${destination.longitude}');
      
      // Start navigation to the building using your existing walking path system
      setState(() {
        _selectedMarker = buildingName;
        _destinationPoint = destination;
        _isNavigating = true;
        
        if (_currentUserLocation != null) {
          // Use your existing path calculation directly
          _getWalkingPathTo(destination);
        }
      });
    } else {
      debugPrint('Could not find building: $buildingName');
      
      // Show error if building not found
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Location not found: $buildingName'),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }
  
  // New method to automatically search and navigate
  void _autoSearchAndNavigate(String buildingName) {
    // Sanitize the input
    final sanitizedBuildingName = _sanitizeSearchInput(buildingName);
    
    debugPrint('Auto-searching for building: $sanitizedBuildingName');
    
    // For auto-navigation from events, we want to skip showing search results
    _searchCampusWithoutUI(sanitizedBuildingName);
  }
  
  // Add sanitization methods similar to the ones used in events.dart
  String _sanitizeSearchInput(String input) {
    // Remove any HTML or script tags
    final removedTags = input.replaceAll(RegExp(r'<[^>]*>'), '');
    
    // Remove SQL injection patterns
    final noSqlInjection = _removeSqlInjectionPatterns(removedTags);
    
    // Remove special characters that could be used in injections
    // Keep alphanumeric chars and some safe symbols for legitimate searches
    final sanitized = noSqlInjection.replaceAll(RegExp(r'[^\w\s\-.,?!@#%&()\[\]:;]'), '');
    
    // Limit length to prevent DoS-type attacks with extremely long strings
    return sanitized.length > 100 ? sanitized.substring(0, 100) : sanitized;
  }
  
  // Helper method to remove common SQL injection patterns
  String _removeSqlInjectionPatterns(String input) {
    if (input.isEmpty) return input;
    
    // Convert to lowercase for case-insensitive matching
    String lowerInput = input.toLowerCase();
    
    // List of SQL injection patterns to check
    final injectionPatterns = [
      // Common SQL keywords and operators
      r'\bselect\b', r'\bfrom\b', r'\bwhere\b', r'\bdrop\b', r'\bdelete\b', 
      r'\binsert\b', r'\bupdate\b', r'\bor\b', r'\band\b', r'\bunion\b', 
      r'\bexec\b', r'\bexecute\b', r'\balter\b', r'\bcreate\b', r'\bdatabase\b',
      
      // Common SQL injection pattern fragments
      r"'.*?=.*?'", r'".*?=.*?"', r'--', r'/\*', r'\*/', 
      r'1\s*=\s*1', r"'\s*or\s*'", r'"\s*or\s*"', r"'\s*;\s*", r'"\s*;\s*'
    ];
    
    if (injectionPatterns.any((pattern) => RegExp(pattern).hasMatch(lowerInput))) {
      debugPrint('Potential SQL injection attempt detected in map search');
      
      // Replace common SQL operators and keywords that might be used in injection
      return input
        .replaceAll(RegExp(r"'", caseSensitive: false), "")
        .replaceAll(RegExp(r'"', caseSensitive: false), "")
        .replaceAll(RegExp(r';', caseSensitive: false), "")
        .replaceAll(RegExp(r'=', caseSensitive: false), "equals")
        .replaceAll(RegExp(r'\bOR\b', caseSensitive: false), "")
        .replaceAll(RegExp(r'\bAND\b', caseSensitive: false), "")
        .replaceAll(RegExp(r'--', caseSensitive: false), "")
        .replaceAll(RegExp(r'/\*|\*/', caseSensitive: false), "");
    }
    
    return input;
  }
  
  // New method that searches without showing search UI
  void _searchCampusWithoutUI(String query) {
    // Set the search query for tracking purposes
    _searchQuery = query;
    
    // Sanitize the input using enhanced protection
    final sanitizedQuery = _sanitizeSearchInput(query);
    
    debugPrint('Direct search for: $sanitizedQuery');
    
    final mapSearch = MapSearch(
      context, 
      (LatLng selectedLocation) {
        // No need to update UI for search results
        _destinationPoint = selectedLocation;
        
        // If we have user location, start navigation immediately
        if (_currentUserLocation != null) {
          _getWalkingPathTo(selectedLocation);
        } else {
          // If user location isn't available yet, wait for it
          _getCurrentLocation().then((_) {
            if (_currentUserLocation != null && mounted) {
              _getWalkingPathTo(selectedLocation);
            }
          });
        }
      },
    );
    
    // Rate limiting - prevent excessive searches
    // Add a simple debounce by using current time
    DateTime lastSearchTime = DateTime.now().subtract(const Duration(seconds: 1));
    final now = DateTime.now();
    if (now.difference(lastSearchTime).inMilliseconds < 300) {
      // If searching too quickly, delay or skip this search
      debugPrint('Search rate limited - too many requests');
      return;
    }
    lastSearchTime = now;
    
    // Get results but don't show the UI
    final results = mapSearch.performSearchWithResults(sanitizedQuery);
    
    if (results.isNotEmpty) {
      // Directly use the first result
      final location = LatLng(
        results[0]['lat'] as double,
        results[0]['lng'] as double,
      );
      
      debugPrint('Direct navigation to: ${results[0]['name']}');
      
      // Set destination
      setState(() {
        _destinationPoint = location;
        _selectedLocationName = results[0]['name'];
      });
      
      // Start navigation if user location is available
      if (_currentUserLocation != null) {
        _getWalkingPathTo(location);
      }
    }
  }
  
  // Keep only one _searchCampus method - Remove the duplicate method
  void _searchCampus(String query) {
    // Set the search query for tracking purposes
    _searchQuery = query;
    
    // Sanitize the input using enhanced protection
    final sanitizedQuery = _sanitizeSearchInput(query);
    
    debugPrint('Searching for: $sanitizedQuery');
    
    // First clear any previous search results
    setState(() {
      _searchResults = [];
      _isSearching = true;
    });
    
    // Create the MapSearch instance with the callback
    final mapSearch = MapSearch(
      context, 
      (LatLng selectedLocation) {
        debugPrint('Location found at: ${selectedLocation.latitude}, ${selectedLocation.longitude}');
        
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
          
          _getCurrentLocation().then((_) {
            if (_currentUserLocation != null) {
              _getWalkingPathTo(selectedLocation);
            }
          });
        }
      },
    );
    
    // Call performSearch and get the results
    final results = mapSearch.performSearchWithResults(sanitizedQuery);
    
    // Only show UI for manual searches
    if (widget.showSearchResults) {
      setState(() {
        _searchResults = results;
        _isSearching = results.isNotEmpty;
      });
    } else {
      setState(() {
        _searchResults = [];
        _isSearching = false;
      });
    }
    
    // If there are search results and auto-navigation is requested, select the first one
    if (widget.startNavigation && results.isNotEmpty) {
      // Short delay to allow UI to update
      Future.delayed(const Duration(milliseconds: 300), () {
        final location = LatLng(
          results[0]['lat'] as double,
          results[0]['lng'] as double,
        );
        
        debugPrint('Auto-selecting first result: ${results[0]['name']}');
        
        // Direct navigation without UI interaction
        if (_currentUserLocation != null) {
          setState(() {
            _destinationPoint = location;
            _selectedLocationName = results[0]['name'];
            _searchResults = []; // Clear search results
            _isSearching = false;
          });
          
          // Start navigation
          _getWalkingPathTo(location);
        }
      });
    }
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
        
        // Center map on user location only on first load if within campus bounds
        if (_currentUserLocation != null && !_mapInitiallyMoved) {
          // Check if user location is within campus bounds, if not, use campus center
          if (_isWithinCampusBounds(_currentUserLocation!)) {
            _mapController.move(_currentUserLocation!, _currentZoom);
          } else {
            _mapController.move(_campusCenter, _currentZoom);
          }
          _mapInitiallyMoved = true; // Set flag to prevent further auto-centering
          // Don't enable follow mode by default
          _followUser = false;
        }
      });
      
      // Don't return position, just return void as the function signature requires
    } catch (e) {
      debugPrint('Error getting current location: $e');
      // If there's an error getting the location, center on campus
      setState(() {
        _mapController.move(_campusCenter, _currentZoom);
        _mapInitiallyMoved = true;
      });
      // Try the location stream instead
      _initializeLocationTracking();
    }
  }
  
  // Helper method to check if a location is within campus bounds
  bool _isWithinCampusBounds(LatLng position) {
    return position.latitude >= _campusBounds.south &&
           position.latitude <= _campusBounds.north &&
           position.longitude >= _campusBounds.west &&
           position.longitude <= _campusBounds.east;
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
        
        // Only center the map if follow mode is on, but NOT during navigation
        // This prevents auto-centering when navigation has started
        if (_followUser && _currentUserLocation != null && !_isNavigating) {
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
          
          // Apply rotation directly when navigation is active and rotation is enabled
          if (_isNavigating && _rotationEnabled && _currentHeading != null) {
            _rotateMapToHeading();
          }
        });
      }
    }, onError: (e) {
      debugPrint('Compass error: $e');
    });
  } catch (e) {
    debugPrint('Error initializing compass: $e');
  }
}

// New method to safely rotate the map based on compass heading
void _rotateMapToHeading() {
  if (_currentHeading == null) return;
  
  try {
    // Use moveAndRotate to update rotation without clipping
    // This keeps the same center and zoom but updates rotation
    _mapController.moveAndRotate(
      _mapController.camera.center, 
      _mapController.camera.zoom, 
      -_currentHeading! // Negate for proper orientation
    );
  } catch (e) {
    debugPrint('Error rotating map: $e');
    
    // Fallback for older flutter_map versions
    try {
      _mapController.rotate(-_currentHeading!);
    } catch (e2) {
      debugPrint('Rotation not supported: $e2');
    }
  }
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
    _initialNavigationCentering = false; 
    _rotationEnabled = true; // Enable rotation by default when navigation starts
    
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
          
          // Do NOT enable follow mode during navigation as we don't want auto-centering
          _followUser = false;
          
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
      _initialNavigationCentering = false; // Reset the flag for future navigations
      _rotationEnabled = false; // Disable rotation when navigation stops
    });
  }

  // Method to start navigation to a specified building
  void _navigateToBuilding(String buildingName) {
    // Sanitize the input
    final sanitizedBuildingName = _sanitizeSearchInput(buildingName);
    
    // Find the coordinates for the building
    LatLng? destination = _getBuildingCoordinates(sanitizedBuildingName);
    
    if (destination != null) {
      // Start navigation to the building
      setState(() {
        _selectedMarker = buildingName;
        _destinationPoint = destination;
        _isNavigating = true;
        
        if (_currentUserLocation != null) {
          // Use _getWalkingPathTo instead of _calculateRoute
          _getWalkingPathTo(destination);
        }
      });
      
      // Show a snackbar to indicate navigation has started
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Navigating to $buildingName'),
          duration: const Duration(seconds: 2),
        ),
      );
    } else {
      // Show error if building not found
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Location not found: $buildingName'),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }
  
  // Helper method to get building coordinates - Modified to use campus_pois
  LatLng? _getBuildingCoordinates(String buildingName) {
    // Sanitize the input (in case this is called directly without going through _navigateToBuilding)
    final sanitizedBuildingName = _sanitizeSearchInput(buildingName);
    
    // Use the campus_pois data to find the location
    final normalizedName = sanitizedBuildingName.toLowerCase();
    
    // Search for the building by name in campusPOIs
    for (final poi in campusPOIs) {
      if (poi['name'].toString().toLowerCase() == normalizedName ||
          poi['name'].toString().toLowerCase().contains(normalizedName) ||
          normalizedName.contains(poi['name'].toString().toLowerCase())) {
        
        // Log that we found a matching POI
        debugPrint('Found match: ${poi['name']} for $buildingName');
        
        // Create a LatLng from the POI data
        return LatLng(poi['lat'] as double, poi['lng'] as double);
      }
    }
    
    // If building not found, log it and return null
    debugPrint('No matching POI found for: $buildingName');
    return null;
  }

  @override
  void dispose() {
    // Dispose of the controller when the widget is removed
    _searchController.dispose();
    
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
    // Calculate rotation angle for the map if compass heading is available
    // and rotation is enabled during navigation
    final double rotationAngle = (_isNavigating && _rotationEnabled && _currentHeading != null)
        ? -_currentHeading! * (pi / 180)
        : 0.0;
        
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 1,
        title: !_isNavigating
          ? Container(
              height: 40, // Fixed height for better control
              decoration: BoxDecoration(
                color: Colors.grey[200], // Light grey background
                borderRadius: BorderRadius.circular(20), // Circular corners
              ),
              child: Center( // Add a Center widget to help with vertical alignment
                child: TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    hintText: 'Search for locations',
                    prefixIcon: null,
                    prefixIconConstraints: const BoxConstraints(maxWidth: 10),
                    // Adjust content padding to move text down slightly
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    border: InputBorder.none,
                    hintStyle: const TextStyle(
                      color: Colors.grey,
                      fontSize: 15,
                      // Add a slight offset to move placeholder down if needed
                      height: 1.2,
                    ),
                    isDense: true,
                    suffixIcon: _searchController.text.isEmpty 
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.clear, size: 18),
                          onPressed: () {
                            setState(() {
                              _searchController.clear();
                              _searchQuery = ''; // Clear tracked query
                              FocusScope.of(context).unfocus();
                              _searchResults = [];
                              _isSearching = false;
                            });
                          },
                          padding: EdgeInsets.zero,
                          visualDensity: VisualDensity.compact,
                        ),
                  ),
                  textAlignVertical: TextAlignVertical.center, // Keep this for vertical alignment
                  style: const TextStyle(
                    fontSize: 15,
                    height: 1.2, // Match the height of the hint text
                  ),
                  onChanged: (value) {
                    setState(() {
                      _searchQuery = value; // Update tracked query
                    });
                  },
                  onSubmitted: (value) {
                    // Ensure the value is sanitized before searching
                    _searchCampus(_sanitizeSearchInput(value));
                  },
                  // Add input validation to prevent problematic inputs
                  inputFormatters: [
                    // Limit input length to prevent DoS attacks
                    LengthLimitingTextInputFormatter(100),
                    // Filter out dangerous characters
                    FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9\s\-.,?!@#%&()\[\]:;]')),
                  ],
                ),
              ),
            )
          : Text('To: ${_selectedLocationName ?? _selectedMarker ?? "Destination"}',
              style: const TextStyle(color: Colors.black)),
        iconTheme: const IconThemeData(color: Colors.black),
        actions: [
          IconButton(
            icon: Icon(_followUser ? Icons.gps_fixed : Icons.gps_not_fixed),
            onPressed: () {
              // Turn off follow mode if we're navigating - only manual centering allowed
              setState(() {
                if (_isNavigating) {
                  // During navigation, just center once on button press but don't toggle follow mode
                  if (_currentUserLocation != null) {
                    _mapController.move(_currentUserLocation!, _currentZoom);
                  }
                } else {
                  // Normal toggle behavior when not navigating
                  _followUser = !_followUser;
                  if (_followUser && _currentUserLocation != null) {
                    _mapController.move(_currentUserLocation!, _currentZoom);
                  }
                }
              });
            },
            tooltip: _isNavigating ? 'Center on my location' : 'Toggle location tracking',
          ),
        ],
      ),
      body: Stack(
        children: [
          // Make map take up the entire body area
          Positioned.fill(
            // Remove the Transform.rotate wrapper that was causing clipping
            child: FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: _campusCenter,
                initialZoom: _currentZoom,
                minZoom: 17.0,
                maxZoom: 20.0,
                // We'll handle rotation via the controller directly
                onPositionChanged: (position, hasGesture) {
                  // Only enforce bounds if user is manually moving the map
                  if (hasGesture) {
                    final center = position.center;
                    var newCenter = center;
                    var needsCorrection = false;
                    
                    // Check if we're outside bounds and calculate correction
                    if (center.latitude < _campusBounds.south) {
                      newCenter = LatLng(_campusBounds.south, newCenter.longitude);
                      needsCorrection = true;
                    }
                    if (center.latitude > _campusBounds.north) {
                      newCenter = LatLng(_campusBounds.north, newCenter.longitude);
                      needsCorrection = true;
                    }
                    if (center.longitude < _campusBounds.west) {
                      newCenter = LatLng(newCenter.latitude, _campusBounds.west);
                      needsCorrection = true;
                    }
                    if (center.longitude > _campusBounds.east) {
                      newCenter = LatLng(newCenter.latitude, _campusBounds.east);
                      needsCorrection = true;
                    }
                    
                    // Apply correction if needed
                    if (needsCorrection) {
                      Future.microtask(() {
                        _mapController.move(newCenter, position.zoom);
                      });
                    }
                  }
                  
                  // Update current zoom but limit it to prevent zooming out too far
                  setState(() {
                    _currentZoom = position.zoom;
                  });
                },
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
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.example.app',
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
                          width: 30,
                          height: 30,
                        ),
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
                          // Fix the issue by using the correct keys from the POI data
                          // The error happens because we're looking for 'latitude' but our POIs use 'lat'
                          final double lat = result['lat'] as double;
                          final double lng = result['lng'] as double;
                          final location = LatLng(lat, lng);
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
                          }
                          
                          // Short delay before starting navigation
                          await Future.delayed(const Duration(milliseconds: 500));
                          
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
          // Cancel navigation button - now first (at the top)
          if (_isNavigating)
            FloatingActionButton(
              onPressed: _stopNavigation,
              heroTag: 'cancelNav',
              backgroundColor: Colors.red,
              tooltip: 'Cancel navigation',
              child: const Icon(Icons.close),
            ),
            
          if (_isNavigating) const SizedBox(height: 10),
          
          // Compass rotation toggle button - now second and with updated colors
          if (_isNavigating)
            FloatingActionButton(
              onPressed: () {
                setState(() {
                  _rotationEnabled = !_rotationEnabled;
                  
                  // If disabling rotation, reset the map orientation
                  if (!_rotationEnabled) {
                    try {
                      _mapController.moveAndRotate(
                        _mapController.camera.center,
                        _mapController.camera.zoom,
                        0.0 // Reset to north
                      );
                    } catch (e) {
                      try {
                        _mapController.rotate(0.0);
                      } catch (e2) {
                        debugPrint('Failed to reset rotation: $e2');
                      }
                    }
                  } else if (_currentHeading != null) {
                    // If enabling rotation and we have a heading, apply it immediately
                    _rotateMapToHeading();
                  }
                });
              },
              heroTag: 'toggleRotation',
              backgroundColor: Colors.blue, // Always blue (not conditional on _rotationEnabled)
              foregroundColor: Colors.white, // Set the icon color to white
              tooltip: _rotationEnabled ? 'Disable compass rotation' : 'Enable compass rotation',
              child: Icon(_rotationEnabled ? Icons.compass_calibration : Icons.explore),
            ),
            
          const SizedBox(height: 10),
          
          // My location button
          FloatingActionButton(
            onPressed: () {
              // Go to user's location if available
              if (_currentUserLocation != null) {
                _mapController.move(_currentUserLocation!, _currentZoom);
                // Show a brief success message
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Map centered on your location'),
                    duration: Duration(seconds: 1),
                  )
                );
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
            backgroundColor: Colors.blue,
            foregroundColor: Colors.white,
            tooltip: 'Go to my location',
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
            backgroundColor: Colors.blue, // Change background color to blue
            foregroundColor: Colors.white, // Change icon color to white
            tooltip: 'Zoom In',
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
            backgroundColor: Colors.blue, // Change background color to blue
            foregroundColor: Colors.white, // Change icon color to white
            tooltip: 'Zoom Out',
            child: const Icon(Icons.remove),
          ),
        ],
      ),
    );
  }
  
  // Add a method to calculate the appropriate initial zoom level that fits the bounds
  double _calculateFitZoom(BuildContext context) {
    final Size size = MediaQuery.of(context).size;
    final double aspectRatio = size.width / size.height;
    final double latZoom = log(360 / _mapWidth) / log(2);
    final double lngZoom = log(360 / _mapHeight) / log(2);
    // This is a simplified approach - you might need to fine-tune this
    return min(latZoom, lngZoom);
  }
}
