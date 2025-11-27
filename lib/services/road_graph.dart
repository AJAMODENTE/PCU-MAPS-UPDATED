import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:maplibre_gl/maplibre_gl.dart';
import 'mbtiles_loader.dart';

class RoadGraph {
  final Map<LatLng, List<LatLng>> adjacency;
  RoadGraph(this.adjacency);

  factory RoadGraph.fromSegments(List<List<LatLng>> segments) {
    final adj = <LatLng, List<LatLng>>{};
    for (final segment in segments) {
      for (int i = 0; i < segment.length - 1; i++) {
        final a = segment[i];
        final b = segment[i + 1];
        adj.putIfAbsent(a, () => <LatLng>[]).add(b);
        adj.putIfAbsent(b, () => <LatLng>[]).add(a);
      }
    }
    return RoadGraph(adj);
  }
}

double _roundCoord(double d) => double.parse(d.toStringAsFixed(6));

Future<RoadGraph> loadRoadGraph({String assetPath = 'assets/maps/pcu.geojson'}) async {
  // Try local copied file first (ensures same version style uses); fallback to asset bundle.
  String? raw;
  try {
    final dir = await MBTilesLoader.ensureMapsDir();
    final file = File('${dir.path}/pcu.geojson');
    if (await file.exists()) raw = await file.readAsString();
  } catch (e) {
    debugPrint('RoadGraph: failed reading local geojson: $e');
  }
  raw ??= await rootBundle.loadString(assetPath);

  dynamic decoded;
  try {
    decoded = json.decode(raw);
  } catch (e) {
    debugPrint('RoadGraph: JSON decode failed: $e');
    return RoadGraph.fromSegments(const []);
  }

  final segments = <List<LatLng>>[];
  int malformedCount = 0;
  int parsedLineStrings = 0;
  int parsedMultiLineStrings = 0;
  int nonRoadSkipped = 0;

  // Road classes we'll accept if we can't infer layer reliably
  const roadClasses = {
    'motorway',
    'trunk',
    'primary',
    'secondary',
    'tertiary',
    'minor',
    'residential',
    'service',
  };

  void collect(dynamic node, {String? currentLayer}) {
    try {
      if (node is Map) {
        final type = node['type'];

        // If this is a FeatureCollection, recurse into its features.
        if (type == 'FeatureCollection') {
          // Some FeatureCollections carry a logical layer name here.
          final props = node['properties'];
          String? nextLayer = currentLayer;
          if (props is Map) {
            final layerProp = props['layer'];
            if (layerProp is String) {
              nextLayer = layerProp; // e.g., 'transportation', 'waterway', etc.
            }
          }
          final feats = node['features'];
          if (feats is List) {
            for (final child in feats) {
              collect(child, currentLayer: nextLayer);
            }
          } else {
            malformedCount++;
          }
          return;
        }

        // If this is a Feature, inspect geometry.
        if (type == 'Feature') {
          final props = node['properties'];
          final geom = node['geometry'];
          if (geom is! Map) {
            malformedCount++;
            return;
          }

          final gType = geom['type'];
          final coords = geom['coordinates'];

          // Decide if this feature is a road-like path we should include.
          bool isRoad = false;
          String? clazz;
          if (props is Map) {
            final highway = props['highway'];
            final c = props['class'];
            if (c is String) clazz = c;
            // Prefer explicit highway tag, else class in known road classes, else currentLayer == transportation
            if (highway != null) {
              isRoad = true;
            } else if (clazz != null && roadClasses.contains(clazz)) {
              isRoad = true;
            } else if (currentLayer == 'transportation') {
              isRoad = true;
            }
          } else if (currentLayer == 'transportation') {
            isRoad = true;
          }

          // Exclude clear non-road classes even if mislayered
          if (clazz == 'river' || clazz == 'stream' || clazz == 'canal') {
            isRoad = false;
          }

          if (!isRoad) {
            nonRoadSkipped++;
            return;
          }

          if (gType == 'LineString' && coords is List) {
            final seg = <LatLng>[];
            for (final c in coords) {
              if (c is List && c.length >= 2) {
                final x = c[0];
                final y = c[1];
                if (x is num && y is num) {
                  final lat = _roundCoord(y.toDouble());
                  final lon = _roundCoord(x.toDouble());
                  seg.add(LatLng(lat, lon));
                }
              }
            }
            if (seg.length >= 2) {
              segments.add(seg);
              parsedLineStrings++;
            }
            return;
          }

          if (gType == 'MultiLineString' && coords is List) {
            for (final part in coords) {
              if (part is List) {
                final seg = <LatLng>[];
                for (final c in part) {
                  if (c is List && c.length >= 2) {
                    final x = c[0];
                    final y = c[1];
                    if (x is num && y is num) {
                      final lat = _roundCoord(y.toDouble());
                      final lon = _roundCoord(x.toDouble());
                      seg.add(LatLng(lat, lon));
                    }
                  }
                }
                if (seg.length >= 2) {
                  segments.add(seg);
                  parsedMultiLineStrings++;
                }
              }
            }
            return;
          }

          // Ignore non-line geometries
          return;
        }

        // Unknown map node type: try to dive into a 'features' array if present
        final feats = node['features'];
        if (feats is List) {
          for (final child in feats) {
            collect(child, currentLayer: currentLayer);
          }
        } else {
          // Nothing more to do.
        }
        return;
      }

      // If it's a list, walk each element.
      if (node is List) {
        for (final child in node) {
          collect(child, currentLayer: currentLayer);
        }
        return;
      }

      // Any other type is malformed for our purposes
      malformedCount++;
    } catch (e) {
      malformedCount++;
    }
  }

  // Kick off collection from root
  collect(decoded, currentLayer: null);

  debugPrint('RoadGraph: segments=${segments.length}, lineStrings=$parsedLineStrings, multi=$parsedMultiLineStrings, malformed=$malformedCount, nonRoadSkipped=$nonRoadSkipped');
  return RoadGraph.fromSegments(segments);
}

double _haversine(LatLng a, LatLng b) {
  const R = 6371000.0; // meters
  final dLat = (b.latitude - a.latitude) * math.pi / 180.0;
  final dLon = (b.longitude - a.longitude) * math.pi / 180.0;
  final lat1 = a.latitude * math.pi / 180.0;
  final lat2 = b.latitude * math.pi / 180.0;
  final h = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(lat1) * math.cos(lat2) * math.sin(dLon / 2) * math.sin(dLon / 2);
  return R * 2 * math.atan2(math.sqrt(h), math.sqrt(1 - h));
}

LatLng _nearestNode(RoadGraph graph, LatLng p) {
  double minDist = double.infinity;
  LatLng? nearest;
  for (final node in graph.adjacency.keys) {
    final d = _haversine(node, p);
    if (d < minDist) {
      minDist = d;
      nearest = node;
    }
  }
  return nearest ?? p; // fallback to input point if graph is empty
}

List<LatLng> findShortestPath(RoadGraph graph, LatLng start, LatLng end) {
  final s = _nearestNode(graph, start);
  final t = _nearestNode(graph, end);
  final startSnapDist = _haversine(start, s);
  final endSnapDist = _haversine(end, t);
  if (graph.adjacency.isEmpty) {
    debugPrint('RoadGraph: adjacency empty - cannot route');
    return const [];
  }
  // If either point is too far from the road network (e.g., >150m) abort to avoid nonsense straight lines.
  if (startSnapDist > 150 || endSnapDist > 150) {
    debugPrint('RoadGraph: snap distances too large (start=${startSnapDist.toStringAsFixed(1)}m, end=${endSnapDist.toStringAsFixed(1)}m)');
    return const [];
  }

  final open = <LatLng>{s};
  final cameFrom = <LatLng, LatLng?>{};
  final g = <LatLng, double>{};
  final f = <LatLng, double>{};
  for (final n in graph.adjacency.keys) {
    g[n] = double.infinity;
    f[n] = double.infinity;
  }
  g[s] = 0;
  f[s] = _haversine(s, t);

  while (open.isNotEmpty) {
    // node in open with lowest f
    LatLng current = open.reduce((a, b) => (f[a] ?? double.infinity) < (f[b] ?? double.infinity) ? a : b);
    if (current == t) {
      // reconstruct path
      final path = <LatLng>[];
      LatLng? c = current;
      while (c != null) {
        path.insert(0, c);
        c = cameFrom[c];
      }
      // prepend/append original points if far from snapped nodes
      if (_haversine(start, s) > 2) path.insert(0, start);
      if (_haversine(end, t) > 2) path.add(end);
      return path;
    }
    open.remove(current);
    for (final nb in graph.adjacency[current] ?? const <LatLng>[]) {
      final tentative = (g[current] ?? double.infinity) + _haversine(current, nb);
      if (tentative < (g[nb] ?? double.infinity)) {
        cameFrom[nb] = current;
        g[nb] = tentative;
        f[nb] = tentative + _haversine(nb, t);
        open.add(nb);
      }
    }
  }
  return <LatLng>[];
}
