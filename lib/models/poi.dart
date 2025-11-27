class POI {
  final String id;
  final String name;
  final double latitude;
  final double longitude;
  final String? category;
  final String? description;
  final String? imageAsset;

  POI({
    required this.id,
    required this.name,
    required this.latitude,
    required this.longitude,
    this.category,
    this.description,
    this.imageAsset,
  });
}

// Example starter list (replace with your campus data or load dynamically)
final List<POI> defaultPOIs = [
  POI(
    id: 'new_academic_building',
    name: 'New Academic Building',
    latitude: 14.293077, 
    longitude: 120.959599,
    category: 'reference',
  ),
  POI(
    id: 'junior_high_school_building',
    name: 'Junior High School Building',
    latitude: 14.292350, 
    longitude: 120.959953,
    category: 'reference',
  ),
  POI(
    id: 'senior_high_school_building',
    name: 'Senior High School Building',
    latitude: 14.291793, 
    longitude: 120.960114,
    category: 'reference',
  ),
  POI(
    id: 'elementary_building',
    name: 'Elementary Building',
    latitude: 14.290696, 
    longitude: 120.960280,
    category: 'reference',
  ),
   POI(
    id: 'college_building',
    name: 'College Building',
    latitude: 14.288848, 
    longitude: 120.963418,
    category: 'reference',
  ),
  POI(
    id: 'shed',
    name: 'Shed',
    latitude: 14.291947, 
    longitude: 120.959923,
    category: 'reference',
  ),
  POI(
    id: 'gso',
    name: 'GSO',
    latitude: 14.290681, 
    longitude: 120.960143,
    category: 'reference',
  ),
  POI(
    id: 'Gymnasium',
    name: 'Gymnasium',
    latitude: 14.290871,  
    longitude: 120.960403,
    category: 'reference',
  ),
  POI(
    id: 'clinic',
    name: 'Clinic',
    latitude: 14.291840,  
    longitude: 120.960575,
    category: 'reference',
  ),
  POI(
    id: 'court',
    name: 'Court',
    latitude: 14.292113, 
    longitude: 120.960393,
    category: 'reference',
  ),
  POI(
    id: 'cafeteria',
    name: 'Cafeteria',
    latitude: 14.289093, 
    longitude: 120.963131,
    category: 'reference',    
  ),
  POI(
    id: 'cthm',
    name: 'CTHM ',
    latitude: 14.289176, 
    longitude: 120.963233,
    category: 'reference',
  ),
  POI(
    id: 'blue_house',
    name: 'Blue House',
    latitude: 14.319725, 
    longitude: 121.013004,
    category: 'reference',
  ),
  POI(
    id: 'tapat',
    name: 'Tapat',
    latitude: 14.319741, 
    longitude: 121.011548,
    category: 'reference',
  ),
  POI(
    id: 'ibaba',
    name: 'Ibaba',
    latitude: 14.320396, 
    longitude: 121.011830, 
    category: 'reference',
  ),
  POI(
    id: 'cr',
    name: 'CR',
    latitude: 14.320123266179543, 
    longitude: 121.01208419391975,
    category: 'reference',
  ),
  POI(
    id: 'kwarto_ni_papa',
    name: 'Kwarto ni Papa',
    latitude: 14.320127172539003, 
    longitude: 121.01202842308854,
    category: 'reference',
  ),

];
