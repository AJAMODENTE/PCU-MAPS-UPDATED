import '../models/poi.dart';

class MapSearchService {
  // Search strictly from the in-app list defined in lib/models/poi.dart
  static List<POI> search(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return [];
    return defaultPOIs.where((poi) {
      final nameHit = poi.name.toLowerCase().contains(q);
      final catHit = (poi.category ?? '').toLowerCase().contains(q);
      final descHit = (poi.description ?? '').toLowerCase().contains(q);
      return nameHit || catHit || descHit;
    }).toList();
  }

  static List<String> suggestions(String query, {int max = 5}) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return [];
    final hits = <String>{};
    for (final poi in defaultPOIs) {
      if (poi.name.toLowerCase().startsWith(q)) hits.add(poi.name);
      final cat = poi.category ?? '';
      if (cat.toLowerCase().startsWith(q) && cat.isNotEmpty) hits.add(cat);
    }
    return hits.take(max).toList();
  }
}
