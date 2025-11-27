import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:geolocator/geolocator.dart';
import '../services/mbtiles_loader.dart';
import '../services/location_service.dart';
import '../services/map_search.dart';
import '../models/poi.dart' as base_poi;
import '../models/poi_model.dart' as popup_poi;
import '../services/road_graph.dart';
import '../services/route_persistence.dart';
import '../services/ar_bridge.dart';
import '../services/pcu_popup_pois.dart' as popup_data;
import '../street_view.dart';
import '../routing/road_only_builder.dart';

typedef POI = base_poi.POI;

class OfflineMapScreen extends StatefulWidget {
  final POI? initialPoi;
  final String? initialSearchQuery;
  final bool autoStartNavigation;
  final bool autoStartAr;

  const OfflineMapScreen({
    super.key,
    this.initialPoi,
    this.initialSearchQuery,
    this.autoStartNavigation = false,
    this.autoStartAr = false,
  });

  @override
  State<OfflineMapScreen> createState() => _OfflineMapScreenState();
}

class _OfflineMapScreenState extends State<OfflineMapScreen> {
  MapLibreMapController? _controller;
  String? _styleString;
  bool _loading = true;
  String? _error;
  LatLng? _current;
  bool _initialized = false;
  Brightness? _lastBrightness;
  Symbol? _destinationSymbol;
  Timer? _etaTicker;
  double? _etaSpeedMps;
  DateTime? _lastEtaSpeedUpdate;

  // Updated default center to requested coordinates (campus center)
  final LatLng _defaultCenter = const LatLng(14.320095188762759, 121.01200978183529);

  static const List<String> _monthNames = <String>[
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  // Search state
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  List<POI> _results = [];
  bool _showResults = false;
  POI? _selectedDestination; // retained for future destination marker / navigation state
  String? _routeLineId; // current route line layer id
  bool _suppressSearch = false; // avoid popup re-opening on selection
  bool _initialNavigationTriggered = false;

  // Routing
  RoadGraph? _roadGraph;
  List<LatLng> _activeRoute = const [];

  StreamSubscription<Position>? _positionSubscription;
  LatLng? _lastSpeedSampleLocation;
  DateTime? _lastSpeedSampleTime;
  double? _smoothedSpeedMps;
  double? _remainingDistanceMeters;
  DateTime? _arrivalEstimate;

  bool get _navigationActive => _activeRoute.length >= 2 && _selectedDestination != null;

  // Route arrows overlay
  final List<Symbol> _routeArrowSymbols = [];
  bool _arrowImageAdded = false;

  // Densification spacing for arrows and AR (meters)
  static const double _arrowSpacingM = 10.0;
  static const double _defaultWalkingSpeedMps = 1.4; // average human walking speed

  static const MethodChannel _streetViewChannel = MethodChannel('streetview_channel');
  Map<String, String>? _singlePanoManifest;
  Future<void>? _singlePanoManifestFuture;

  Future<void> _startArView() async {
    if (!_navigationActive) {
      if (!mounted) return;
      final bool isDark = Theme.of(context).brightness == Brightness.dark;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: isDark ? const Color(0xFF111827) : null,
          content: Text(
            'Start navigation first to enter AR.',
            style: isDark ? const TextStyle(color: Colors.white) : null,
          ),
        ),
      );
      return;
    }
    try {
      // Lock user start location once for AR (avoid origin drift); fallback to first route point.
      final lockedUser = _current ?? _activeRoute.first;
      // Build road-only AR route starting at precise projection onto road (no user connector)
      final roadOnly = buildRoadOnlyRoute(
        user: lockedUser,
        roadRoute: _activeRoute,
        minStartDistanceMeters: 5.0,
        densifySpacingMeters: _arrowSpacingM,
      );
      final routePayload = <Map<String, dynamic>>[];
      for (int i = 0; i < roadOnly.length; i++) {
        final p = roadOnly[i];
        final brng = (i < roadOnly.length - 1)
            ? _bearingBetween(p, roadOnly[i + 1])
            : (i > 0 ? _bearingBetween(roadOnly[i - 1], p) : 0.0);
        routePayload.add({
          'lat': p.latitude,
          'lon': p.longitude,
          'bearingDeg': brng,
          'cardinal': _cardinal(brng),
        });
      }
      final dest = _selectedDestination;
      final routeLatLon = roadOnly.map((p) => [p.latitude, p.longitude]).toList();
      await ARBridge.startAR(
        routeLatLon: routeLatLon,
        routeMeta: routePayload,
        userLat: lockedUser.latitude,
        userLon: lockedUser.longitude,
        destLat: dest?.latitude,
        destLon: dest?.longitude,
        destName: dest?.name,
        destId: dest?.id,
      );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to start AR: $e')),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(_onSearchChanged);
    _searchFocusNode.addListener(_onSearchFocusChange);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final brightness = Theme.of(context).brightness;
    if (!_initialized) {
      _initialized = true;
      _lastBrightness = brightness;
      _init(brightness);
    } else if (_lastBrightness != brightness) {
      _lastBrightness = brightness;
      _reloadStyle(brightness);
    }
  }

  @override
  void dispose() {
    _searchCtrl.removeListener(_onSearchChanged);
    _searchCtrl.dispose();
    _searchFocusNode.removeListener(_onSearchFocusChange);
    _searchFocusNode.dispose();
    _positionSubscription?.cancel();
    _stopEtaTicker();
    super.dispose();
  }

  Future<void> _init(Brightness brightness) async {
    try {
      // Try to get permissions, but don't fail map init if location plugins aren't ready yet.
      try {
        await LocationService.ensurePermissions();
      } catch (_) {
        // Swallow plugin init errors; we'll continue without a current location.
      }

      await MBTilesLoader.copyCoreAssets();
      final style = await MBTilesLoader.patchedStyleString(brightness: brightness);

      // Try to get a current position, but tolerate failure and center to default.
      var pos = await LocationService.getCurrentPosition();
      final graph = await loadRoadGraph();
      setState(() {
        _styleString = style;
        _loading = false;
        _current = pos != null ? LatLng(pos.latitude, pos.longitude) : null;
        _roadGraph = graph;
      });
      _ensurePositionStream();

      final desiredBrightness = _lastBrightness;
      if (desiredBrightness != null && desiredBrightness != brightness) {
        await _reloadStyle(desiredBrightness);
      }

      final initialQuery = widget.initialPoi?.name ?? widget.initialSearchQuery;
      if (initialQuery != null && initialQuery.isNotEmpty) {
        _suppressSearch = true;
        _searchCtrl.text = initialQuery;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _suppressSearch = false;
        });
      }

      _scheduleInitialNavigationIfNeeded();
    } catch (e) {
      setState(() {
        _error = 'Failed to initialize offline map: $e';
        _loading = false;
      });
    }
  }

  Future<void> _reloadStyle(Brightness brightness) async {
    if (_loading) return;
    try {
      final style = await MBTilesLoader.patchedStyleString(brightness: brightness);
      if (!mounted) return;
      // Ensure the live map swaps styles when brightness changes mid-session.
      if (_controller != null) {
        await _controller!.setStyle(style);
      }
      setState(() {
        _styleString = style;
      });
    } catch (e) {
      debugPrint('Failed to reload map style: $e');
    }
  }

  void _removeDestinationSymbol() {
    if (_controller == null || _destinationSymbol == null) {
      _destinationSymbol = null;
      return;
    }
    try {
      _controller!.removeSymbol(_destinationSymbol!);
    } catch (_) {}
    _destinationSymbol = null;
  }

  Future<void> _placeDestinationSymbol(POI poi) async {
    if (_controller == null) return;
    try {
      final sym = await _controller!.addSymbol(
        SymbolOptions(
          geometry: LatLng(poi.latitude, poi.longitude),
          iconImage: 'marker-15',
          iconSize: 1.2,
          textField: poi.name,
          textOffset: const Offset(0, 1.2),
        ),
      );
      _destinationSymbol = sym;
    } catch (_) {}
  }

  void _handleStyleLoaded() {
    if (!mounted) return;
    _arrowImageAdded = false;
    _routeArrowSymbols.clear();
    _destinationSymbol = null;
    if (_activeRoute.length >= 2) {
      _drawRouteLine(_activeRoute);
      _ensureArrowImage().then((_) => _dropRouteArrows(_activeRoute));
    }
    final dest = _selectedDestination;
    if (dest != null) {
      _placeDestinationSymbol(dest);
    }
  }

  void _clearRoute() {
    if (_routeLineId != null && _controller != null) {
      try {
        _controller!.removeLayer(_routeLineId!);
        _controller!.removeSource('src_${_routeLineId!}');
      } catch (_) {}
      _routeLineId = null;
    }
    // Remove route arrows
    _clearRouteArrows();
    _removeDestinationSymbol();
    FocusScope.of(context).unfocus();
    _searchFocusNode.unfocus();
    _suppressSearch = true;
    _searchCtrl.clear();
    setState(() {
      _selectedDestination = null;
      _activeRoute = const [];
      _results = [];
      _showResults = false;
      _remainingDistanceMeters = null;
      _arrivalEstimate = null;
      _etaSpeedMps = null;
      _lastEtaSpeedUpdate = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _suppressSearch = false;
    });
    _stopEtaTicker();
  }

  void _scheduleInitialNavigationIfNeeded() {
    if (!mounted) return;
    if (_initialNavigationTriggered) return;
    if (!widget.autoStartNavigation) return;
    final poi = widget.initialPoi;
    if (poi == null) return;
    if (_controller == null || _roadGraph == null) return;

    _initialNavigationTriggered = true;
    _suppressSearch = true;
    _searchCtrl.text = poi.name;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _onSelectPOI(poi, autoLaunchAr: widget.autoStartAr).whenComplete(() {
        _suppressSearch = false;
      });
    });
  }

  void _ensurePositionStream() {
    if (_positionSubscription != null) return;
    try {
      _positionSubscription = LocationService.positionStream(distanceFilter: 1).listen(
        _handlePositionUpdate,
        onError: (Object error) {
          debugPrint('Location stream error: $error');
        },
      );
    } catch (e) {
      debugPrint('Failed to subscribe to location updates: $e');
    }
  }

  void _handlePositionUpdate(Position pos) {
    final LatLng latestLocation = LatLng(pos.latitude, pos.longitude);
    final DateTime now = DateTime.now();

    double? candidateSpeed;
    final double reportedSpeed = pos.speed;
    if (reportedSpeed.isFinite && !reportedSpeed.isNaN && reportedSpeed > 0.0) {
      candidateSpeed = reportedSpeed;
    }

    if (_lastSpeedSampleLocation != null && _lastSpeedSampleTime != null) {
      final double deltaSeconds = now.difference(_lastSpeedSampleTime!).inMilliseconds / 1000.0;
      if (deltaSeconds >= 1.0) {
        final double deltaMeters = _distance(_lastSpeedSampleLocation!, latestLocation);
        if (deltaMeters > 0.25) {
          final double instantaneousSpeed = deltaMeters / deltaSeconds;
          if (instantaneousSpeed.isFinite && !instantaneousSpeed.isNaN) {
            candidateSpeed = candidateSpeed != null
                ? (candidateSpeed + instantaneousSpeed) / 2.0
                : instantaneousSpeed;
          }
        }
      }
    }

    double? updatedSpeed = _smoothedSpeedMps;
    if (candidateSpeed != null) {
      const double smoothingFactor = 0.25;
      updatedSpeed = updatedSpeed == null
          ? candidateSpeed
          : (updatedSpeed * (1 - smoothingFactor)) + (candidateSpeed * smoothingFactor);
    }

    ({double remainingMeters, Duration eta, DateTime arrival})? metrics;
    if (_navigationActive) {
      final double speedForEta = _updateEtaSpeed(updatedSpeed, now);
      var computed = _calculateNavigationMetrics(latestLocation, speedForEta, now);
      final previousRemaining = _remainingDistanceMeters;
      if (previousRemaining != null && computed.remainingMeters > previousRemaining) {
        final double adjustedRemaining = math.min(computed.remainingMeters, previousRemaining + 2.0);
        if (adjustedRemaining < computed.remainingMeters) {
          final int adjustedSeconds = math.max(1, (adjustedRemaining / speedForEta).round());
          final Duration adjustedEta = Duration(seconds: adjustedSeconds);
          computed = (
            remainingMeters: adjustedRemaining,
            eta: adjustedEta,
            arrival: now.add(adjustedEta),
          );
        }
      }
      metrics = computed;
    }

    if (!mounted) return;

    setState(() {
      _current = latestLocation;
      _smoothedSpeedMps = updatedSpeed;
      _remainingDistanceMeters = metrics?.remainingMeters;
      _arrivalEstimate = metrics?.arrival;
    });

    _lastSpeedSampleLocation = latestLocation;
    _lastSpeedSampleTime = now;
    if (_navigationActive) {
      _startEtaTicker();
    }
  }
  ({double remainingMeters, Duration eta, DateTime arrival}) _calculateNavigationMetrics(
    LatLng userPosition,
    double speedMetersPerSecond,
    DateTime timestamp,
  ) {
    final double remaining = _computeRemainingDistanceMeters(userPosition);
    final double effectiveSpeed = speedMetersPerSecond <= 0 ? _defaultWalkingSpeedMps : speedMetersPerSecond;
    final int etaSeconds = math.max(1, (remaining / effectiveSpeed).round());
    final Duration eta = Duration(seconds: etaSeconds);
    final DateTime arrival = timestamp.add(eta);
    return (remainingMeters: remaining, eta: eta, arrival: arrival);
  }

  void _refreshNavigationEstimates({LatLng? userPosition, DateTime? timestamp}) {
    if (!_navigationActive) {
      if (!mounted) return;
      setState(() {
        _remainingDistanceMeters = null;
        _arrivalEstimate = null;
      });
      return;
    }

    final LatLng anchor = userPosition ?? _current ?? _activeRoute.first;
    final DateTime now = timestamp ?? DateTime.now();
    _etaSpeedMps ??= _defaultWalkingSpeedMps;
    _lastEtaSpeedUpdate ??= now;
    final double effectiveSpeed = _etaSpeedFor(now);
    var metrics = _calculateNavigationMetrics(anchor, effectiveSpeed, now);
    final previousRemaining = _remainingDistanceMeters;
    if (previousRemaining != null && metrics.remainingMeters > previousRemaining) {
      final double adjustedRemaining = math.min(metrics.remainingMeters, previousRemaining + 2.0);
      if (adjustedRemaining < metrics.remainingMeters) {
        final int adjustedSeconds = math.max(1, (adjustedRemaining / effectiveSpeed).round());
        final Duration adjustedEta = Duration(seconds: adjustedSeconds);
        metrics = (
          remainingMeters: adjustedRemaining,
          eta: adjustedEta,
          arrival: now.add(adjustedEta),
        );
      }
    }

    if (!mounted) return;
    setState(() {
      _remainingDistanceMeters = metrics.remainingMeters;
      _arrivalEstimate = metrics.arrival;
    });
  }

  double _updateEtaSpeed(double? observedSpeed, DateTime sampleTime) {
    final double previous = _etaSpeedMps ?? _defaultWalkingSpeedMps;
    double candidate = previous;
    if (observedSpeed != null && observedSpeed.isFinite && !observedSpeed.isNaN) {
      candidate = observedSpeed.clamp(0.1, 3.0).toDouble();
    }
    final double limited = candidate.clamp(previous - 0.6, previous + 0.6);
    const double smoothingFactor = 0.35;
    final double blended = previous + (limited - previous) * smoothingFactor;
    _etaSpeedMps = blended.clamp(0.2, 3.0).toDouble();
    _lastEtaSpeedUpdate = sampleTime;
    return _etaSpeedMps!;
  }

  double _etaSpeedFor(DateTime timestamp) {
    final double base = _etaSpeedMps ?? _defaultWalkingSpeedMps;
    if (_lastEtaSpeedUpdate == null) {
      return base;
    }
    final int secondsSince = timestamp.difference(_lastEtaSpeedUpdate!).inSeconds;
    if (secondsSince <= 3) {
      return base;
    }
    final double decaySteps = (secondsSince - 3) / 3.0;
    final double decayed = base * math.pow(0.85, decaySteps);
    final double clamped = decayed.clamp(0.2, _defaultWalkingSpeedMps).toDouble();
    _etaSpeedMps = clamped;
    return clamped;
  }

  void _startEtaTicker() {
    if (_etaTicker != null) return;
    _etaTicker = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        _stopEtaTicker();
        return;
      }
      if (!_navigationActive) {
        _stopEtaTicker();
        return;
      }
      _refreshNavigationEstimates(timestamp: DateTime.now());
    });
  }

  void _stopEtaTicker() {
    _etaTicker?.cancel();
    _etaTicker = null;
  }

  void _onSearchFocusChange() {
    if (_searchFocusNode.hasFocus) return;
    if (!_showResults) return;
    setState(() {
      _showResults = false;
    });
  }

  void _onSearchChanged() {
    if (_suppressSearch) return;
    final q = _searchCtrl.text.trim();
    if (q.isEmpty) {
      setState(() {
        _results = [];
        _showResults = false;
      });
      return;
    }
    final hits = MapSearchService.search(q);
    setState(() {
      _results = hits;
      _showResults = true;
    });
  }

  Future<void> _onSelectPOI(POI poi, {bool autoLaunchAr = false}) async {
    FocusScope.of(context).unfocus();
    _ensurePositionStream();
    setState(() {
      _selectedDestination = poi;
      _showResults = false;
      _suppressSearch = true;
      _searchCtrl.text = poi.name;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _suppressSearch = false);
    if (_controller == null) return;
    final pos = await LocationService.getCurrentPosition();
    if (pos == null) return;
    _current = LatLng(pos.latitude, pos.longitude);

    // Remove previous route line if exists
    if (_routeLineId != null) {
      try {
        _controller!.removeLayer(_routeLineId!);
        _controller!.removeSource('src_${_routeLineId!}');
      } catch (_) {}
      _routeLineId = null;
    }
    // Remove any existing route arrows
    _clearRouteArrows();

    // Also add/update a destination point annotation
    _removeDestinationSymbol();
    await _placeDestinationSymbol(poi);

    // Compute road-constrained route using A*
    List<LatLng> route = [];
    if (_roadGraph != null) {
      route = findShortestPath(_roadGraph!, _current!, LatLng(poi.latitude, poi.longitude));
    }
    if (route.isEmpty) {
      // Do NOT draw a straight line through buildings. Show a message and return.
      if (mounted) {
        final bool isDark = Theme.of(context).brightness == Brightness.dark;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: isDark ? const Color(0xFF111827) : null,
            content: Text(
              'No walking route found using offline roads.',
              style: isDark ? const TextStyle(color: Colors.white) : null,
            ),
          ),
        );
      }
      return;
    }
    if (mounted) {
      setState(() {
        _activeRoute = route; // keep route for future AR handoff
      });
    } else {
      _activeRoute = route;
    }
    // Persist for AR/native handoff
    await RoutePersistence.save(route);
    // Draw highlighted route line and drop arrows along it
    await _drawRouteLine(route);
    await _ensureArrowImage();
    await _dropRouteArrows(route);
    _refreshNavigationEstimates(userPosition: _current ?? route.first);
    _startEtaTicker();

    if (autoLaunchAr && mounted && _activeRoute.length >= 2) {
      await _startArView();
    }

    // Center camera near route midpoint
    final mid = route[route.length ~/ 2];
    _controller!.animateCamera(CameraUpdate.newLatLngZoom(mid, 17));
  }

  // ---------- Map arrow overlay helpers ----------
  Future<void> _drawRouteLine(List<LatLng> route) async {
    if (_controller == null || route.length < 2) return;
    const lineId = 'route_line';
    const sourceId = 'src_route_line';
    // Remove any existing
    try {
      await _controller!.removeLayer(lineId);
    } catch (_) {}
    try {
      await _controller!.removeSource(sourceId);
    } catch (_) {}
    final coords = route.map((p) => [p.longitude, p.latitude]).toList();
    final geojson = {
      'type': 'FeatureCollection',
      'features': [
        {
          'type': 'Feature',
          'properties': {},
          'geometry': {
            'type': 'LineString',
            'coordinates': coords,
          }
        }
      ]
    };
    await _controller!.addSource(sourceId, GeojsonSourceProperties(data: geojson));
    await _controller!.addLineLayer(
      sourceId,
      lineId,
      const LineLayerProperties(
        lineColor: '#FF5722',
        lineWidth: 4.0,
        lineOpacity: 0.9,
      ),
    );
    _routeLineId = lineId;
  }

  Future<void> _ensureArrowImage() async {
    if (_arrowImageAdded || _controller == null) return;
    try {
      final bytes = await _buildArrowPng(
        size: 64,
        color: const Color(0xFF1E88E5),
        strokeColor: Colors.white,
      );
      await _controller!.addImage('route-arrow', bytes);
      _arrowImageAdded = true;
    } catch (_) {}
  }

  Future<Uint8List> _buildArrowPng({int size = 64, required Color color, Color? strokeColor}) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final w = size.toDouble();
    final h = size.toDouble();
    final center = Offset(w / 2, h / 2);
    // Draw transparent background
    final bg = Paint()..color = const Color(0x00000000);
    canvas.drawRect(Rect.fromLTWH(0, 0, w, h), bg);
    // Arrow path pointing up (north). We'll rotate per-symbol via iconRotate.
    final path = Path();
    final shaftW = w * 0.18;
    final shaftH = h * 0.42;
    final headH = h * 0.30;
    final gap = h * 0.04;
    final top = h * 0.12;
    // Head triangle
    path.moveTo(center.dx, top);
    path.lineTo(center.dx - w * 0.22, top + headH);
    path.lineTo(center.dx - shaftW / 2 - gap, top + headH);
    // Left shoulder into shaft
    path.lineTo(center.dx - shaftW / 2 - gap, top + headH + gap);
    path.lineTo(center.dx - shaftW / 2, top + headH + gap);
    path.lineTo(center.dx - shaftW / 2, top + headH + gap + shaftH);
    path.lineTo(center.dx + shaftW / 2, top + headH + gap + shaftH);
    path.lineTo(center.dx + shaftW / 2, top + headH + gap);
    path.lineTo(center.dx + shaftW / 2 + gap, top + headH + gap);
    path.lineTo(center.dx + shaftW / 2 + gap, top + headH);
    // Right shoulder and back to head
    path.lineTo(center.dx + w * 0.22, top + headH);
    path.close();

    if (strokeColor != null) {
      final stroke = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.06
        ..color = strokeColor
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round;
      canvas.drawPath(path, stroke);
    }
    final fill = Paint()
      ..style = PaintingStyle.fill
      ..color = color;
    canvas.drawPath(path, fill);

    final img = await recorder.endRecording().toImage(size, size);
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    return bytes!.buffer.asUint8List();
  }

  Future<void> _dropRouteArrows(List<LatLng> route) async {
    if (_controller == null || route.length < 2) return;
    // Densify
    final samples = _densifyRoute(route, _arrowSpacingM);
    // Place symbols with bearing
    for (int i = 0; i < samples.length; i++) {
      final p = samples[i];
      final bearing = (i < samples.length - 1)
          ? _bearingBetween(p, samples[i + 1])
          : (i > 0 ? _bearingBetween(samples[i - 1], p) : 0.0);
      try {
        final sym = await _controller!.addSymbol(
          SymbolOptions(
            geometry: p,
            iconImage: 'route-arrow',
            iconSize: 0.8,
            iconRotate: bearing,
          ),
        );
        _routeArrowSymbols.add(sym);
      } catch (_) {}
    }
  }

  void _clearRouteArrows() {
    if (_controller == null || _routeArrowSymbols.isEmpty) return;
    try {
      _controller!.removeSymbols(_routeArrowSymbols);
    } catch (_) {}
    _routeArrowSymbols.clear();
  }

  Future<void> _handleMapTap(math.Point<double> point, LatLng lngLat) async {
    if (_controller == null) return;

    bool dismissedUi = false;
    if (_searchFocusNode.hasFocus) {
      _searchFocusNode.unfocus();
      FocusScope.of(context).unfocus();
      dismissedUi = true;
    }
    if (_showResults) {
      setState(() {
        _showResults = false;
      });
      dismissedUi = true;
    }
    if (dismissedUi) return;

    List<dynamic> features = const [];
    try {
      features = await _controller!.queryRenderedFeatures(
        point,
        const ['building', '3d-buildings', 'building-names'],
        null,
      );
      if (features.isEmpty) {
        features = await _controller!.queryRenderedFeatures(point, const <String>[], null);
      }
    } catch (e) {
      debugPrint('queryRenderedFeatures failed: $e');
      return;
    }
    if (features.isEmpty) return;

    final picked = _pickBuildingFeature(features);
    if (picked == null) return;

    final props = Map<String, dynamic>.from(picked['properties'] ?? {});
    final rawName = props['name'] ?? props['building'] ?? picked['id'];
    final buildingName = (rawName ?? 'Building').toString();
    final center = _featureCenterOrTap(picked, lngLat);

    final popupPoi = popup_data.findPopupBuildingPOI(buildingName) ??
      popup_data.findNearestPopupBuildingPOI(center, 30);
    if (popupPoi == null) return;

    _showBuildingSheet(popupPoi);
  }

  Map<String, dynamic>? _pickBuildingFeature(List<dynamic> features) {
    for (final feature in features) {
      if (feature is Map) {
        final map = Map<String, dynamic>.from(feature as Map<Object?, Object?>);
        final props = Map<String, dynamic>.from(map['properties'] ?? {});
        final layerInfo = map['layer'];
        final layerId = layerInfo is Map
            ? (layerInfo['id'] ?? '').toString().toLowerCase()
            : '';
        final sourceLayer = (map['sourceLayer'] ?? '').toString().toLowerCase();
        final hasBuildingProp = props.containsKey('building') ||
            props['type'] == 'building' ||
            props.containsKey('render_height') ||
            props.containsKey('render_min_height');
        final isBuildingLayer = layerId.contains('build') || sourceLayer.contains('build');
        if (hasBuildingProp || isBuildingLayer) {
          return map;
        }
      }
    }
    final first = features.first;
    if (first is Map) {
      return Map<String, dynamic>.from(first as Map<Object?, Object?>);
    }
    return null;
  }

  LatLng _featureCenterOrTap(Map<String, dynamic>? feature, LatLng fallback) {
    if (feature == null) return fallback;
    try {
      final geometry = feature['geometry'];
      if (geometry is Map) {
        final type = (geometry['type'] ?? '').toString();
        final coords = geometry['coordinates'];
        if (type == 'Polygon' && coords is List && coords.isNotEmpty) {
          final outer = coords.first;
          if (outer is List && outer.isNotEmpty) {
            final ring = outer
                .whereType<List>()
                .map<List<double>>((coord) {
                  if (coord.length >= 2) {
                    final lon = (coord[0] as num).toDouble();
                    final lat = (coord[1] as num).toDouble();
                    return <double>[lon, lat];
                  }
                  return <double>[fallback.longitude, fallback.latitude];
                })
                .toList();
            if (ring.isNotEmpty) return _centroidOfLinearRing(ring);
          }
        } else if (type == 'MultiPolygon' && coords is List) {
          final centers = <LatLng>[];
          for (final poly in coords) {
            if (poly is List && poly.isNotEmpty) {
              final outer = poly.first;
              if (outer is List && outer.isNotEmpty) {
                final ring = outer
                    .whereType<List>()
                    .map<List<double>>((coord) {
                      if (coord.length >= 2) {
                        final lon = (coord[0] as num).toDouble();
                        final lat = (coord[1] as num).toDouble();
                        return <double>[lon, lat];
                      }
                      return <double>[fallback.longitude, fallback.latitude];
                    })
                    .toList();
                if (ring.isNotEmpty) centers.add(_centroidOfLinearRing(ring));
              }
            }
          }
          if (centers.isNotEmpty) {
            final avgLat = centers.map((p) => p.latitude).reduce((a, b) => a + b) / centers.length;
            final avgLon = centers.map((p) => p.longitude).reduce((a, b) => a + b) / centers.length;
            return LatLng(avgLat, avgLon);
          }
        }
      }
    } catch (e) {
      debugPrint('feature center failed: $e');
    }
    return fallback;
  }

  LatLng _centroidOfLinearRing(List<List<double>> ring) {
    if (ring.isEmpty) return _defaultCenter;
    double area = 0;
    double cx = 0;
    double cy = 0;
    for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
      final x0 = ring[j][0];
      final y0 = ring[j][1];
      final x1 = ring[i][0];
      final y1 = ring[i][1];
      final f = x0 * y1 - x1 * y0;
      area += f;
      cx += (x0 + x1) * f;
      cy += (y0 + y1) * f;
    }
    area *= 0.5;
    if (area.abs() < 1e-6) {
      final avgLon = ring.map((p) => p[0]).reduce((a, b) => a + b) / ring.length;
      final avgLat = ring.map((p) => p[1]).reduce((a, b) => a + b) / ring.length;
      return LatLng(avgLat, avgLon);
    }
    cx /= (6 * area);
    cy /= (6 * area);
    return LatLng(cy, cx);
  }

  void _showBuildingSheet(popup_poi.POI popupPoi) {
    FocusScope.of(context).unfocus();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) {
        final description = popupPoi.description;
        final address = popupPoi.address;
        final imageAsset = popupPoi.imagePath;
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.apartment, color: Colors.black54),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          popupPoi.name,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: imageAsset != null
                        ? Image.asset(
                            imageAsset,
                            height: 180,
                            width: double.infinity,
                            fit: BoxFit.cover,
                            filterQuality: FilterQuality.high,
                            errorBuilder: (context, error, stackTrace) {
                              return Container(
                                height: 180,
                                alignment: Alignment.center,
                                color: Colors.black12,
                                child: const Icon(Icons.image_not_supported),
                              );
                            },
                          )
                        : Container(
                            height: 180,
                            alignment: Alignment.center,
                            color: Colors.black12,
                            child: const Icon(Icons.image, color: Colors.black45),
                          ),
                  ),
                  if (description != null && description.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      description,
                      style: const TextStyle(fontSize: 14, color: Colors.black87),
                    ),
                  ] else if (address != null && address.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      address,
                      style: const TextStyle(fontSize: 14, color: Colors.black54),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.streetview),
                          label: const Text('Street View'),
                          onPressed: () {
                            Navigator.pop(ctx);
                            _openStreetViewFromPopup(popupPoi);
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ElevatedButton.icon(
                          icon: const Icon(Icons.navigation),
                          label: const Text('Navigate'),
                          onPressed: () {
                            Navigator.pop(ctx);
                            _onSelectPOI(_toBasePOI(popupPoi));
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  POI _toBasePOI(popup_poi.POI poi) {
    return POI(
      id: poi.id,
      name: poi.name,
      latitude: poi.latitude,
      longitude: poi.longitude,
      category: poi.category,
      description: poi.description ?? poi.address,
      imageAsset: poi.imagePath,
    );
  }

  Future<void> _ensureSinglePanoManifestLoaded() async {
    if (_singlePanoManifest != null) return;
    final pending = _singlePanoManifestFuture;
    if (pending != null) {
      await pending;
      return;
    }

    Future<void> loader() async {
      try {
        final raw = await _streetViewChannel.invokeMethod<String>('getSingleManifest');
        if (raw == null || raw.isEmpty) {
          _singlePanoManifest = <String, String>{};
          return;
        }
        final decoded = json.decode(raw);
        if (decoded is Map) {
          final map = <String, String>{};
          decoded.forEach((dynamic key, dynamic value) {
            if (key == 'route_name') return;
            if (key is String && value is String && value.isNotEmpty) {
              map[key] = value;
            }
          });
          _singlePanoManifest = map;
        } else {
          _singlePanoManifest = <String, String>{};
        }
      } catch (e) {
        _singlePanoManifest ??= <String, String>{};
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Street View manifest unavailable: $e')),
          );
        }
      } finally {
        _singlePanoManifestFuture = null;
      }
    }

    final future = loader();
    _singlePanoManifestFuture = future;
    await future;
  }

  void _openStreetViewFromPopup(popup_poi.POI poi) async {
    final id = poi.id;

    const multiMap = {
      'college_building': 'collegeBuilding',
      'junior_high_school_building': 'jhsBuilding',
      'new_academic_building': 'newAcadBuilding',
      'senior_high_school_building': 'shsBuilding',
      'elementary_building': 'elemBuilding',
    };

    if (multiMap.containsKey(id)) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => StreetViewPage(initialBuildingName: multiMap[id]),
        ),
      );
      return;
    }

    await _ensureSinglePanoManifestLoaded();
    final singleImageMap = _singlePanoManifest ?? const <String, String>{};
    const fallbackSingles = <String, String>{
      'gso_office': 'gso360.jpg',
      'shed': 'shed360.jpg',
      'gymnasium': 'gymnasium360.jpg',
      'cthm_building': 'cthm360.jpg',
      'old_gymnasium': 'court360.jpg',
      'clinic': 'clinic360.jpg',
      'cafeteria': 'cafeteria360.jpg',
    };
    final mergedSingles = Map<String, String>.from(singleImageMap);
    for (final entry in fallbackSingles.entries) {
      mergedSingles.putIfAbsent(entry.key, () => entry.value);
    }

    final pano = poi.pano360;

    Future<void> openSingleImage(String image) async {
      try {
        await _streetViewChannel.invokeMethod('openRoom', {
          'building': 'single',
          'floor': 'single',
          'image': image,
        });
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to open Street View: $e')),
        );
      }
    }

    if (pano != null && pano.isNotEmpty) {
      await openSingleImage(pano);
      return;
    }

    final fallbackImage = mergedSingles[id];
    if (fallbackImage != null && fallbackImage.isNotEmpty) {
      await openSingleImage(fallbackImage);
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Street View not configured for ${poi.name}')),
    );
  }

  // ---------- Geometry helpers ----------
  List<LatLng> _densifyRoute(List<LatLng> pts, double spacingMeters) {
    if (pts.length < 2) return pts;
    final out = <LatLng>[];
    out.add(pts.first);
    double remainder = 0.0;
    for (int i = 1; i < pts.length; i++) {
      final a = pts[i - 1];
      final b = pts[i];
      final seg = _distance(a, b);
      double dist = spacingMeters - remainder;
      while (dist <= seg) {
        final t = dist / seg;
        out.add(_lerpLatLng(a, b, t));
        dist += spacingMeters;
      }
      remainder = (remainder + seg) % spacingMeters;
    }
    if (out.last != pts.last) out.add(pts.last);
    return out;
  }

  LatLng _lerpLatLng(LatLng a, LatLng b, double t) {
    return LatLng(a.latitude + (b.latitude - a.latitude) * t, a.longitude + (b.longitude - a.longitude) * t);
  }

  double _distance(LatLng a, LatLng b) {
    const r = 6371000.0;
    final dLat = (b.latitude - a.latitude) * math.pi / 180.0;
    final dLon = (b.longitude - a.longitude) * math.pi / 180.0;
    final lat1 = a.latitude * math.pi / 180.0;
    final lat2 = b.latitude * math.pi / 180.0;
    final h = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1) * math.cos(lat2) * math.sin(dLon / 2) * math.sin(dLon / 2);
    final c = 2 * math.atan2(math.sqrt(h), math.sqrt(1 - h));
    return r * c;
  }

  double _computeRemainingDistanceMeters(LatLng userPosition) {
    if (_activeRoute.length < 2) return 0.0;

    double bestDistanceSq = double.infinity;
    LatLng? bestProjection;
    int bestSegmentIndex = 1;

    for (int i = 1; i < _activeRoute.length; i++) {
      final segmentStart = _activeRoute[i - 1];
      final segmentEnd = _activeRoute[i];
      final projection = _projectOntoSegment(segmentStart, segmentEnd, userPosition);
      if (projection.distanceSquared < bestDistanceSq) {
        bestDistanceSq = projection.distanceSquared;
        bestProjection = projection.projectedPoint;
        bestSegmentIndex = i;
      }
    }

    double remaining = 0.0;
    if (bestProjection != null) {
      remaining += _distance(bestProjection, _activeRoute[bestSegmentIndex]);
      for (int j = bestSegmentIndex; j < _activeRoute.length - 1; j++) {
        remaining += _distance(_activeRoute[j], _activeRoute[j + 1]);
      }
    } else {
      remaining = _routeDistanceMeters(_activeRoute);
    }

    if (!remaining.isFinite || remaining.isNaN) {
      return 0.0;
    }
    return math.max(0.0, remaining);
  }

  ({LatLng projectedPoint, double distanceSquared}) _projectOntoSegment(
    LatLng start,
    LatLng end,
    LatLng point,
  ) {
    final ui.Offset segmentOffset = _offsetMeters(start, end);
    final ui.Offset pointOffset = _offsetMeters(start, point);
    final double segmentLengthSq = segmentOffset.dx * segmentOffset.dx + segmentOffset.dy * segmentOffset.dy;
    double t = 0.0;
    if (segmentLengthSq > 0.0) {
      t = ((pointOffset.dx * segmentOffset.dx) + (pointOffset.dy * segmentOffset.dy)) / segmentLengthSq;
      t = t.clamp(0.0, 1.0);
    }
    final ui.Offset projectionOffset = ui.Offset(segmentOffset.dx * t, segmentOffset.dy * t);
    final LatLng projectedLatLng = _offsetToLatLng(start, projectionOffset);
    final double dx = pointOffset.dx - projectionOffset.dx;
    final double dy = pointOffset.dy - projectionOffset.dy;
    final double distanceSq = dx * dx + dy * dy;
    return (projectedPoint: projectedLatLng, distanceSquared: distanceSq);
  }

  ui.Offset _offsetMeters(LatLng origin, LatLng target) {
    const double earthRadius = 6371000.0;
    final double lat1 = origin.latitude * math.pi / 180.0;
    final double lat2 = target.latitude * math.pi / 180.0;
    final double lon1 = origin.longitude * math.pi / 180.0;
    final double lon2 = target.longitude * math.pi / 180.0;
    final double dLat = lat2 - lat1;
    final double dLon = lon2 - lon1;
    final double x = dLon * math.cos((lat1 + lat2) / 2.0) * earthRadius;
    final double y = dLat * earthRadius;
    return ui.Offset(x, y);
  }

  LatLng _offsetToLatLng(LatLng origin, ui.Offset offset) {
    const double earthRadius = 6371000.0;
    final double latRad = origin.latitude * math.pi / 180.0;
    final double cosLat = math.cos(latRad).abs() < 1e-6 ? 1e-6 : math.cos(latRad);
    final double lat = origin.latitude + (offset.dy / earthRadius) * 180.0 / math.pi;
    final double lon = origin.longitude + (offset.dx / (earthRadius * cosLat)) * 180.0 / math.pi;
    return LatLng(lat, lon);
  }

  double _routeDistanceMeters(List<LatLng> route) {
    if (route.length < 2) return 0.0;
    double total = 0.0;
    for (int i = 1; i < route.length; i++) {
      total += _distance(route[i - 1], route[i]);
    }
    return total;
  }

  String _formatDistanceMeters(double meters) {
    final int rounded = meters.round();
    return '$rounded m';
  }

  String _formatArrivalTime(BuildContext context, DateTime arrival) {
    final DateTime now = DateTime.now();
    final String timeLabel = _formatClockTimeWithSuffix(arrival);

    final DateTime today = DateTime(now.year, now.month, now.day);
    final DateTime arrivalDate = DateTime(arrival.year, arrival.month, arrival.day);
    final int dayDelta = arrivalDate.difference(today).inDays;

    if (dayDelta == 0) {
      return timeLabel;
    }
    if (dayDelta == 1) {
      return 'Tomorrow $timeLabel';
    }
    if (dayDelta == -1) {
      return 'Yesterday $timeLabel';
    }

    final String month = _monthNames[arrival.month - 1];
    final String datePart = arrival.year == now.year
        ? '$month ${arrival.day}'
        : '$month ${arrival.day}, ${arrival.year}';
    return '$datePart $timeLabel';
  }

  String _formatClockTimeWithSuffix(DateTime timestamp) {
    int hour = timestamp.hour % 12;
    if (hour == 0) {
      hour = 12;
    }
    final String minute = timestamp.minute.toString().padLeft(2, '0');
    final String suffix = timestamp.hour >= 12 ? 'PM' : 'AM';
    return '$hour:$minute $suffix';
  }

  double _bearingBetween(LatLng a, LatLng b) {
    final lat1 = a.latitude * (math.pi / 180.0);
    final lon1 = a.longitude * (math.pi / 180.0);
    final lat2 = b.latitude * (math.pi / 180.0);
    final lon2 = b.longitude * (math.pi / 180.0);
    final y = math.sin(lon2 - lon1) * math.cos(lat2);
    final x = math.cos(lat1) * math.sin(lat2) - math.sin(lat1) * math.cos(lat2) * math.cos(lon2 - lon1);
    final brng = math.atan2(y, x) * (180.0 / math.pi);
    final d = (brng + 360.0) % 360.0;
    return d;
  }

  String _cardinal(double bearing) {
    const dirs = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];
    final idx = ((bearing + 22.5) / 45.0).floor() % 8;
    return dirs[idx];
  }

  Widget _buildResultsOverlay() {
    if (!_showResults || _results.isEmpty) return const SizedBox.shrink();
    return Positioned(
      top: 0,
      left: 8,
      right: 8,
      child: Card(
        margin: EdgeInsets.zero,
        elevation: 4,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(bottom: Radius.circular(20)),
        ),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 280),
          child: ListView.separated(
            padding: EdgeInsets.zero,
            itemCount: _results.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final poi = _results[i];
              return ListTile(
                leading: const Icon(Icons.place),
                title: Text(poi.name),
                subtitle: Text(poi.category ?? ''),
                onTap: () => _onSelectPOI(poi),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildSelectedDestinationChip() {
    final dest = _selectedDestination;
    if (dest == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final bool hasRoute = _activeRoute.length >= 2;
    final double? remainingMeters = _remainingDistanceMeters ??
      (hasRoute ? _computeRemainingDistanceMeters(_current ?? _activeRoute.first) : null);
    final DateTime? arrivalEstimate = _arrivalEstimate ?? (remainingMeters != null
      ? DateTime.now().add(
        Duration(seconds: math.max(1, (remainingMeters / _defaultWalkingSpeedMps).round())),
        )
      : null);
    final String? distanceValue = remainingMeters != null ? _formatDistanceMeters(remainingMeters) : null;
    final String arrivalLabel = arrivalEstimate != null ? _formatArrivalTime(context, arrivalEstimate) : '—';
    final Color containerColor = isDark ? const Color(0xFF111827) : colorScheme.surface;
    final Color borderColor = isDark ? Colors.white.withOpacity(0.08) : Colors.black.withOpacity(0.08);
    final Color distanceColor = isDark ? Colors.white.withOpacity(0.75) : colorScheme.onSurfaceVariant;
    final Color etaCaptionColor = isDark ? Colors.white.withOpacity(0.6) : colorScheme.onSurfaceVariant;

    return Positioned(
      bottom: 16,
      left: 12,
      right: 84,
      child: SizedBox(
        height: 164,
        child: Material(
          color: containerColor,
          elevation: isDark ? 12 : 6,
          shadowColor: Colors.black.withOpacity(isDark ? 0.5 : 0.18),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: borderColor),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      height: 48,
                      width: 48,
                      decoration: BoxDecoration(
                        color: colorScheme.primary.withOpacity(isDark ? 0.25 : 0.12),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Icon(Icons.navigation_rounded, color: colorScheme.primary),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Text(
                        dest.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                Expanded(
                  child: Align(
                    alignment: Alignment.bottomLeft,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: distanceValue != null
                              ? Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      distanceValue,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodyMedium?.copyWith(
                                        color: distanceColor,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'remaining',
                                      style: theme.textTheme.bodySmall?.copyWith(color: distanceColor),
                                    ),
                                  ],
                                )
                              : Text(
                                  'Distance unavailable',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(color: distanceColor),
                                ),
                        ),
                        const SizedBox(width: 12),
                        ConstrainedBox(
                          constraints: const BoxConstraints(minWidth: 92),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                'Arrive by',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: etaCaptionColor,
                                  letterSpacing: 0.8,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                arrivalLabel,
                                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                                textAlign: TextAlign.right,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final searchBackground = isDark
        ? colorScheme.surfaceContainerHighest.withOpacity(0.55)
        : colorScheme.surfaceContainerHighest.withOpacity(0.9);
    final searchTextColor = colorScheme.onSurface;
    final searchHintColor = searchTextColor.withOpacity(0.6);
    final searchIconColor = colorScheme.onSurfaceVariant.withOpacity(isDark ? 0.9 : 0.7);
    final darkButtonBase = const Color(0xFF2B2B2B);
    final darkButtonMuted = const Color(0xFF3A3A3A);
    final darkButtonLabel = Colors.white.withOpacity(0.92);
    final darkButtonLabelMuted = Colors.white.withOpacity(0.65);
    final arActiveBackground = isDark ? darkButtonBase : const Color(0xFF5DA9FD);
    final arInactiveBackground = isDark ? darkButtonMuted : const Color(0xFFE1F0FF);
    final arActiveForeground = isDark ? darkButtonLabel : Colors.white;
    final arInactiveForeground = isDark ? darkButtonLabelMuted : const Color(0xFF1565C0);
    final recenterBackground = isDark ? darkButtonBase : const Color(0xFFE1F0FF);
    final recenterForeground = isDark ? darkButtonLabel : const Color(0xFF1565C0);
    if (_loading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    if (_error != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Offline Map')),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, color: Colors.red, size: 48),
              const SizedBox(height: 12),
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                onPressed: () {
                  setState(() {
                    _loading = true;
                    _error = null;
                  });
                  final brightness = Theme.of(context).brightness;
                  _lastBrightness = brightness;
                  _init(brightness);
                },
                icon: const Icon(Icons.refresh),
                label: const Text('Retry'),
              )
            ],
          ),
        ),
      );
    }

    return Scaffold(
      // Keep the map from shrinking when the keyboard appears to avoid jank
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        titleSpacing: 8,
        title: Container(
          height: 42,
          decoration: BoxDecoration(
            color: searchBackground,
            borderRadius: BorderRadius.circular(24),
          ),
          alignment: Alignment.center,
          child: TextField(
            controller: _searchCtrl,
            focusNode: _searchFocusNode,
            style: TextStyle(color: searchTextColor),
            cursorColor: colorScheme.primary,
            decoration: InputDecoration(
              hintText: 'Search destination',
              hintStyle: TextStyle(color: searchHintColor),
              prefixIcon: Icon(Icons.search, color: searchIconColor),
              border: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            ),
            textInputAction: TextInputAction.search,
            onSubmitted: (_) {
              if (_results.length == 1) _onSelectPOI(_results.first);
            },
          ),
        ),
      ),
      body: Stack(
        children: [
          MapLibreMap(
            styleString: _styleString!,
            initialCameraPosition: CameraPosition(
              target: _current ?? _defaultCenter,
              zoom: 18.5,
              tilt: 45.0,
            ),
            myLocationEnabled: true,
            onMapClick: _handleMapTap,
            onStyleLoadedCallback: _handleStyleLoaded,
            onMapCreated: (c) {
              _controller = c;
              // Ensure initial camera centers correctly even if _current is null.
              // Some devices require a post-frame camera update for the first render.
              WidgetsBinding.instance.addPostFrameCallback((_) {
                _scheduleInitialNavigationIfNeeded();
                final target = _current ?? _defaultCenter;
                _controller?.moveCamera(CameraUpdate.newLatLng(target));
              });
              Future.delayed(const Duration(milliseconds: 450), _scheduleInitialNavigationIfNeeded);
            },
          ),
          _buildResultsOverlay(),
          _buildSelectedDestinationChip(),
        ],
      ),
      floatingActionButton: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (_navigationActive)
            Padding(
              padding: const EdgeInsets.only(bottom: 12.0),
              child: FloatingActionButton(
                heroTag: 'cancel_nav',
                backgroundColor: Colors.red.shade600,
                foregroundColor: Colors.white,
                tooltip: 'Cancel navigation',
                onPressed: _clearRoute,
                child: const Icon(Icons.close),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(bottom: 12.0),
            child: FloatingActionButton(
              heroTag: 'ar_nav',
              onPressed: () async {
                if (!_navigationActive) {
                  if (!mounted) return;
                  final bool isDark = Theme.of(context).brightness == Brightness.dark;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      backgroundColor: isDark ? const Color(0xFF111827) : null,
                      content: Text(
                        'Start navigation first to enter AR.',
                        style: isDark ? const TextStyle(color: Colors.white) : null,
                      ),
                    ),
                  );
                  return;
                }
                await _startArView();
              },
              backgroundColor: _navigationActive ? arActiveBackground : arInactiveBackground,
              foregroundColor: _navigationActive ? arActiveForeground : arInactiveForeground,
              child: const Text(
                'AR',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.5,
                ),
              ),
            ),
          ),
          FloatingActionButton(
            heroTag: 'recenter',
            onPressed: () async {
              final pos = await LocationService.getCurrentPosition();
              if (pos != null && _controller != null && mounted) {
                _current = LatLng(pos.latitude, pos.longitude);
                _controller!.animateCamera(
                  CameraUpdate.newLatLngZoom(
                    LatLng(pos.latitude, pos.longitude),
                    19,
                  ),
                );
              }
            },
            backgroundColor: recenterBackground,
            foregroundColor: recenterForeground,
            child: const Icon(Icons.my_location),
          ),
        ],
      ),
    );
  }
}
