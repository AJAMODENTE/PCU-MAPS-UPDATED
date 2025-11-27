class POI {
  final String id;
  final String name;
  final String category;
  final double latitude;
  final double longitude;
  final String? description;
  final String? address;
  final String? imagePath;
  /// Optional single-panorama filename (stored under android/app/src/main/assets/panolens).
  final String? pano360;

  const POI({
    required this.id,
    required this.name,
    required this.category,
    required this.latitude,
    required this.longitude,
    this.description,
    this.address,
    this.imagePath,
    this.pano360,
  });
}
