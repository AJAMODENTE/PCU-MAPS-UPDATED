import 'dart:math';

import 'package:maplibre_gl/maplibre_gl.dart';

import '../models/poi_model.dart' as popup_poi;

/// Curated subset of building POIs that are allowed to show the detailed
/// draggable bottom sheet when the user taps the building polygon.
///
/// If a tapped building does not appear in this list, the tap will be ignored
/// (no popup sheet) even if the vector tile provides its geometry.
final List<popup_poi.POI> popupBuildingPOIs = _buildPopupBuildingPOIs();

List<popup_poi.POI> _buildPopupBuildingPOIs() => [
  popup_poi.POI(
    id: 'new_academic_building',
    name: 'New Academic Building',
    category: 'Building',
    latitude: 14.293072,
    longitude: 120.959601,
    description: 'College and Senior High School Building',
    address: 'Philippine Christian University',
    imagePath: 'assets/maps/images/newAcad.jpg',
  ),
  popup_poi.POI(
    id: 'junior_high_school_building',
    name: 'Junior High School Building',
    category: 'Building',
    latitude: 14.292350,
    longitude: 120.959953,
    description: 'Building of Junior High School Students',
    address: 'Philippine Christian University',
    imagePath: 'assets/maps/images/jhs.jpg',
  ),
  popup_poi.POI(
    id: 'senior_high_school_building',
    name: 'Senior High School Building',
    category: 'Building',
    latitude: 14.291793,
    longitude: 120.960114,
    description: 'Building of Senior High School Students',
    address: 'Philippine Christian University',
    imagePath: 'assets/maps/images/shs.jpg',
  ),
  popup_poi.POI(
    id: 'senior_high_school_office',
    name: 'Senior High School Office',
    category: 'Building',
    latitude: 14.291892,
    longitude: 120.960379,
    description: 'Senior High School Administrative Office',
    address: 'Philippine Christian University',
    imagePath: 'assets/maps/images/shs.jpg',
  ),
  popup_poi.POI(
    id: 'elementary_building',
    name: 'Elementary Building',
    category: 'Building',
    latitude: 14.290696,
    longitude: 120.960280,
    description: 'Building of Elementary Students',
    address: 'Philippine Christian University',
    imagePath: 'assets/maps/images/elementary.jpg',
  ),
  popup_poi.POI(
    id: 'college_building',
    name: 'College Building',
    category: 'Building',
    latitude: 14.288887,
    longitude: 120.963421,
    description: 'Building of College Students',
    address: 'Philippine Christian University',
    imagePath: 'assets/college.jpg',
  ),
  popup_poi.POI(
    id: 'cthm_building',
    name: 'CTHM Building',
    category: 'Building',
    latitude: 14.289191,
    longitude: 120.963222,
    description: 'Mock Hotel Building',
    address: 'Philippine Christian University',
    imagePath: 'assets/maps/images/cthm.jpg',
    pano360: 'cthm360.jpg',
  ),
  popup_poi.POI(
    id: 'cafeteria',
    name: 'Cafeteria',
    category: 'Foods',
    latitude: 14.289059,
    longitude: 120.963078,
    description: 'Cafeteria for Students and Staff',
    address: 'Philippine Christian University',
    imagePath: 'assets/maps/images/cafeteria.jpg',
    pano360: 'cafeteria360.jpg',
  ),
  popup_poi.POI(
    id: 'clinic',
    name: 'Clinic',
    category: 'Building',
    latitude: 14.291806,
    longitude: 120.960551,
    description: 'University Clinic',
    address: 'Philippine Christian University',
    imagePath: 'assets/maps/images/clinic.jpg',
    pano360: 'clinic360.jpg',
  ),
  popup_poi.POI(
    id: 'gymnasium',
    name: 'Gymnasium',
    category: 'Gymnasium',
    latitude: 14.290915,
    longitude: 120.960409,
    description: 'PCU Gymnasium',
    address: 'Philippine Christian University',
    imagePath: 'assets/maps/images/gymnasium.jpg',
    pano360: 'gymnasium360.jpg',
  ),
  popup_poi.POI(
    id: 'gso_office',
    name: 'GSO Office',
    category: 'Building',
    latitude: 14.290660,
    longitude: 120.960098,
    description: 'General Services Office',
    address: 'Philippine Christian University',
    imagePath: 'assets/maps/images/gso.jpg',
    pano360: 'gso360.jpg',
  ),
  popup_poi.POI(
    id: 'shed',
    name: 'Shed',
    category: 'Shed',
    latitude: 14.291923,
    longitude: 120.959891,
    description: 'Waiting Shed for Students',
    address: 'Philippine Christian University',
    imagePath: 'assets/maps/images/shed.jpg',
    pano360: 'shed360.jpg',
  ),
  popup_poi.POI(
    id: 'old_gymnasium',
    name: 'Old Gymnasium',
    category: 'Gymnasium',
    latitude: 14.292147,
    longitude: 120.960395,
    description: 'Covered Court',
    address: 'Philippine Christian University',
    imagePath: 'assets/maps/images/court.jpg',
    pano360: 'court360.jpg',
  ),
];

/// Convenience lookup by normalized name or id for the curated popup list.
popup_poi.POI? findPopupBuildingPOI(String nameOrId) {
  final norm = nameOrId
      .toLowerCase()
      .replaceAll('_', ' ')
      .replaceAll('-', ' ')
      .trim();

  const Map<String, String> synonyms = {
    'college': 'college_building',
    'college bldg': 'college_building',
    'college building': 'college_building',
    'cthm': 'cthm_building',
    'mock hotel': 'cthm_building',
    'hotel': 'cthm_building',
    'shs': 'senior_high_school_building',
    'senior high': 'senior_high_school_building',
    'senior high school': 'senior_high_school_building',
    'jhs': 'junior_high_school_building',
    'junior high': 'junior_high_school_building',
    'junior high school': 'junior_high_school_building',
    'elementary': 'elementary_building',
    'gym': 'gymnasium',
    'gymnasium': 'gymnasium',
    'old gym': 'old_gymnasium',
    'old gymnasium': 'old_gymnasium',
    'gso': 'gso_office',
    'gso office': 'gso_office',
    'clinic': 'clinic',
    'shed': 'shed',
    'cafeteria': 'cafeteria',
  };

  final byName = popupBuildingPOIs.where(
    (p) => p.name.toLowerCase().trim() == norm,
  );
  if (byName.isNotEmpty) return byName.first;

  final byId = popupBuildingPOIs.where(
    (p) => p.id
        .toLowerCase()
        .replaceAll('_', ' ')
        .replaceAll('-', ' ')
        .trim() == norm,
  );
  if (byId.isNotEmpty) return byId.first;

  for (final entry in synonyms.entries) {
    final key = entry.key;
    if (norm == key || norm.contains(key)) {
      final targetId = entry.value;
      try {
        final poi = popupBuildingPOIs.firstWhere((p) => p.id == targetId);
        return poi;
      } catch (_) {
        // continue searching
      }
    }
  }
  return null;
}

/// Find the nearest curated popup POI to the given location, within [maxMeters].
popup_poi.POI? findNearestPopupBuildingPOI(LatLng at, double maxMeters) {
  popup_poi.POI? best;
  double bestMeters = double.infinity;
  for (final p in popupBuildingPOIs) {
    final d = _haversineMeters(at.latitude, at.longitude, p.latitude, p.longitude);
    if (d < bestMeters) {
      bestMeters = d;
      best = p;
    }
  }
  if (best != null && bestMeters <= maxMeters) {
    return best;
  }
  return null;
}

double _haversineMeters(double lat1, double lon1, double lat2, double lon2) {
  const earthRadiusMeters = 6371000.0;
  final dLat = _deg2rad(lat2 - lat1);
  final dLon = _deg2rad(lon2 - lon1);
  final a =
      (sin(dLat / 2) * sin(dLat / 2)) +
      cos(_deg2rad(lat1)) * cos(_deg2rad(lat2)) *
          (sin(dLon / 2) * sin(dLon / 2));
  final c = 2 * atan2(sqrt(a), sqrt(1 - a));
  return earthRadiusMeters * c;
}

double _deg2rad(double deg) => deg * (pi / 180.0);
