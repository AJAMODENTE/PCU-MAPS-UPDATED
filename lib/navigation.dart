import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:geolocator/geolocator.dart';

void main() {
  runApp(MyApp());
}

class MyApp extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Accurate Navigation',
      theme: ThemeData(
        primarySwatch: Colors.blue,
      ),
      home: NavigationPage(),
    );
  }
}

class NavigationPage extends StatefulWidget {
  @override
  _NavigationPageState createState() => _NavigationPageState();
}

class _NavigationPageState extends State<NavigationPage> {
  LatLng? _userLocation;
  List<LatLng> _routePoints = [];
  List<LatLng> _turnPoints = [];
  final String _accessToken = 'sk.eyJ1IjoiY2hhbm95IiwiYSI6ImNtOTg3ZDRjMjAwMTAycnNibGVmbGtpNmkifQ.QlMwYbwS78t5lb_oGCJBNg'; // Ensure correct API key
  final FocusNode _searchFocusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _getUserLocation();
    _startLocationUpdates();
  }

  @override
  void dispose() {
    _searchFocusNode.dispose();
    super.dispose();
  }

  Future<void> _getUserLocation() async {
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      await Geolocator.openLocationSettings();
      return;
    }

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        return;
      }
    }

    if (permission == LocationPermission.deniedForever) {
      return;
    }

    Position position = await Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.bestForNavigation);
    setState(() {
      _userLocation = LatLng(position.latitude, position.longitude);
    });
  }

  void _startLocationUpdates() {
    Geolocator.getPositionStream(locationSettings: const LocationSettings(accuracy: LocationAccuracy.bestForNavigation))
        .listen((Position position) {
      setState(() {
        _userLocation = LatLng(position.latitude, position.longitude);
      });
    });
  }

  Future<void> _searchAndNavigate(String destination) async {
    FocusScope.of(context).unfocus(); // Dismiss keyboard on submit
    if (_userLocation == null) {
      await _getUserLocation();
    }

    final LatLng origin = _userLocation!;

    try {
      // Geocoding API to get destination coordinates
      final geocodeUrl =
          'https://api.mapbox.com/geocoding/v5/mapbox.places/${Uri.encodeComponent(destination)}.json?access_token=$_accessToken';
      print('Geocoding URL: $geocodeUrl'); // Debugging: Print the Geocoding URL
      final geocodeResponse = await http.get(Uri.parse(geocodeUrl));

      if (geocodeResponse.statusCode == 200) {
        final geocodeData = json.decode(geocodeResponse.body);
        if (geocodeData['features'].isNotEmpty) {
          final destinationCoords = geocodeData['features'][0]['geometry']['coordinates'];
          final LatLng destinationLatLng = LatLng(
            (destinationCoords[1] as num).toDouble(),
            (destinationCoords[0] as num).toDouble(),
          );

          // Directions API to get the shortest route with accurate snapping
          final directionsUrl =
          'https://api.mapbox.com/directions/v5/mapbox/driving-traffic/${origin.longitude},${origin.latitude};${destinationLatLng.longitude},${destinationLatLng.latitude}?geometries=geojson&steps=true&access_token=$_accessToken';
          print('Directions URL: $directionsUrl'); // Debugging: Print the Directions URL
          final directionsResponse = await http.get(Uri.parse(directionsUrl));

          if (directionsResponse.statusCode == 200) {
            final directionsData = json.decode(directionsResponse.body);
            final route = directionsData['routes'][0]['geometry']['coordinates'] as List;
            final steps = directionsData['routes'][0]['legs'][0]['steps'] as List;

            setState(() {
              _routePoints = route.map<LatLng>((point) {
                final List coords = point as List;
                return LatLng(
                  (coords[1] as num).toDouble(),
                  (coords[0] as num).toDouble(),
                );
              }).toList();

              _turnPoints = steps.map<LatLng>((step) {
                final maneuver = step['maneuver'];
                final location = maneuver['location'] as List;
                return LatLng(
                  (location[1] as num).toDouble(),
                  (location[0] as num).toDouble(),
                );
              }).toList();
            });
          } else {
            print('Directions API Error: ${directionsResponse.body}');
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Failed to fetch route data. Status code: ${directionsResponse.statusCode}')),
            );
          }
        } else {
          print('No results found for the entered destination.');
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('No results found for the entered destination.')),
          );
        }
      } else {
        print('Geocoding API Error: ${geocodeResponse.body}');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to fetch location data. Status code: ${geocodeResponse.statusCode}')),
        );
      }
    } catch (e) {
      print('Unexpected Error: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('An error occurred: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          focusNode: _searchFocusNode,
          decoration: const InputDecoration(
            hintText: 'Enter destination...',
            border: InputBorder.none,
          ),
          onSubmitted: (value) {
            _searchAndNavigate(value);
          },
        ),
      ),
      body: Stack(
        children: [
          FlutterMap(
            options: MapOptions(
              center: _userLocation ?? LatLng(14.291791, 120.959998),
              zoom: 18.0,
              maxZoom: 22.0,
              rotation: 0.0,
              interactiveFlags: InteractiveFlag.drag |
                  InteractiveFlag.pinchMove |
                  InteractiveFlag.pinchZoom |
                  InteractiveFlag.doubleTapZoom |
                  InteractiveFlag.rotate, // Enable rotation by pinching
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://api.mapbox.com/styles/v1/mapbox/streets-v11/tiles/{z}/{x}/{y}?access_token=$_accessToken',
                additionalOptions: {
                  'accessToken': _accessToken,
                  'id': 'mapbox/streets-v11',
                },
                maxZoom: 22.0,
                userAgentPackageName: 'com.example.app',
              ),
              if (_userLocation != null)
                MarkerLayer(
                  markers: [
                    Marker(
                      point: _userLocation!,
                      builder: (ctx) => const Icon(
                        Icons.my_location,
                        color: Colors.blue,
                        size: 30.0,
                      ),
                    ),
                  ],
                ),
              if (_routePoints.isNotEmpty)
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: _routePoints,
                      strokeWidth: 4.0,
                      color: Colors.blue,
                    ),
                  ],
                ),
              if (_turnPoints.isNotEmpty)
                MarkerLayer(
                  markers: _turnPoints
                      .map((point) => Marker(
                            point: point,
                            builder: (ctx) => const Icon(
                              Icons.location_on,
                              color: Colors.red,
                              size: 30.0,
                            ),
                          ))
                      .toList(),
                ),
            ],
          ),
        ],
      ),
    );
  }
}