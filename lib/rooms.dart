import 'package:flutter/material.dart';
import 'package:panorama_viewer/panorama_viewer.dart';
import 'dart:async'; // Import for Timer
import 'package:flutter/services.dart'; // For TextInputFormatter

class RoomsPage extends StatefulWidget {
  const RoomsPage({super.key});

  @override
  State<RoomsPage> createState() => _RoomsPageState();
}

class _RoomsPageState extends State<RoomsPage> {
  // List of buildings
  final List<Map<String, dynamic>> _buildings = [
    {
      'name': 'New Academic Building',
      // HIGHLIGHT: Here you set the maximum floor for this building
      'floors': 7, // Change this number to set the maximum floor (e.g., 7)
      'description': 'Contains modern classrooms and faculty offices',
      'image': 'assets/building_images/new_academic.jpg', // Updated to use actual image path
      'color': Colors.blue.shade700,
      'fallbackIcon': Icons.school, // Keep icon as fallback
    },
    {
      'name': 'Junior Highschool Building',
      // HIGHLIGHT: Here you set the maximum floor for this building
      'floors': 3, // Change this number to set the maximum floor
      'description': 'Dedicated to junior high school students and activities',
      'image': 'assets/building_images/jhs.jpg', // Updated to use actual image path
      'color': Colors.green.shade600,
      'fallbackIcon': Icons.menu_book, // Keep icon as fallback
    },
    {
      'name': 'Senior Highschool Building',
      // HIGHLIGHT: Here you set the maximum floor for this building
      'floors': 1, // Change this number to set the maximum floor
      'description': 'Houses classrooms and laboratories for senior high students',
      'image': 'assets/building_images/shs.jpg', // Updated to use actual image path
      'color': Colors.orange.shade700,
      'fallbackIcon': Icons.science, // Keep icon as fallback
    },
    {
      'name': 'College Building',
      // HIGHLIGHT: Here you set the maximum floor for this building
      'floors': 3, // Change this number to set the maximum floor
      'description': 'Main building for college courses and administration',
      'image': 'assets/building_images/college.jpg', // Updated to use actual image path
      'color': Colors.purple.shade600,
      'fallbackIcon': Icons.account_balance, // Keep icon as fallback
    },
    {
      'name': 'Elementary Building',
      // HIGHLIGHT: Here you set the maximum floor for this building
      'floors': 2, // Change this number to set the maximum floor
      'description': 'Building for elementary school students',
      'image': 'assets/building_images/elementary.jpg', // Updated to use actual image path
      'color': Colors.pink.shade600,
      'fallbackIcon': Icons.account_balance, // Keep icon as fallback
    },
    // HIGHLIGHT: Add more buildings here with their respective maximum floors
    // {
    //   'name': 'New Building Name',
    //   'floors': N, // Set the number of floors for this building
    //   'description': 'Description of the building',
    //   'image': 'assets/building_images/image_name.png',
    //   'color': Colors.someColor.shade700,
    //   'fallbackIcon': Icons.some_icon,
    // },
  ];

  // Add search controller and search state variables
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  bool _isSearchingRooms = false;
  List<Map<String, dynamic>> _searchResults = [];
  List<String> _allTags = [];
  String? _selectedTag;
  
  // Add search throttling
  Timer? _searchDebounceTimer;
  final int _searchDebounceTime = 300; // milliseconds
  
  // Add input validation constants
  static const int _maxSearchLength = 50; // Reasonable max length for search
  static final RegExp _allowedCharsRegExp = RegExp(r'^[a-zA-Z0-9\s\-_.,()]*$');
  
  // Safe character input filter - allows typing only safe characters
  static final allowedInputFilter = FilteringTextInputFormatter.allow(
    RegExp(r'[a-zA-Z0-9\s\-_.,?!@#%&()\[\]:;]')
  );
  
  // Enhanced method to sanitize search input with better SQL injection protection
  String _sanitizeSearchInput(String input) {
    // Just trim the input since we're already preventing harmful characters
    // through the input formatter
    final trimmed = input.trim();
    
    // Limit length to prevent DoS-type attacks
    return trimmed.length > _maxSearchLength ? trimmed.substring(0, _maxSearchLength) : trimmed;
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
      debugPrint('Potential SQL injection attempt detected');
      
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
  
  // Updated to include enhanced sanitization and throttling
  void _performSearch(String query) {
    // Cancel any previous timer
    _searchDebounceTimer?.cancel();
    
    // Validate input first - if invalid, don't process further
    if (query.length > _maxSearchLength || !_allowedCharsRegExp.hasMatch(query)) {
      setState(() {
        // Clear results if input is invalid
        _searchQuery = '';
        _isSearchingRooms = false;
        _searchResults = [];
      });
      return;
    }
    
    // Set a new timer to delay the search
    _searchDebounceTimer = Timer(Duration(milliseconds: _searchDebounceTime), () {
      // Apply enhanced sanitization to the input
      final sanitizedQuery = _sanitizeSearchInput(query);
      
      if (sanitizedQuery != _searchQuery) {
        setState(() {
          _searchQuery = sanitizedQuery;
          
          if (_searchQuery.isEmpty) {
            _isSearchingRooms = false;
            _searchResults = [];
            return;
          }
          
          // First try to match building names
          final filteredBuildings = _buildings.where((building) {
            final name = building['name'].toString().toLowerCase();
            final description = building['description'].toString().toLowerCase();
            final searchQuery = _searchQuery.toLowerCase();
            
            return name.contains(searchQuery) || description.contains(searchQuery);
          }).toList();
          
          // If we find matching buildings, show them
          if (filteredBuildings.isNotEmpty) {
            _isSearchingRooms = false;
            _searchResults = [];
            return;
          }
          
          // Otherwise, search for rooms across all buildings
          _isSearchingRooms = true;
          _searchResults = [];
          
          // Search in each building for matching rooms
          for (final building in _buildings) {
            final rooms = _generateRoomsForBuilding(building);
            
            final matchingRooms = rooms.where((room) {
              final roomName = room['name'].toString().toLowerCase();
              final floor = room['floor'].toString().toLowerCase();
              final searchQuery = _searchQuery.toLowerCase();
              
              return roomName.contains(searchQuery) || floor.contains(searchQuery);
            }).toList();
            
            // Add building information to each matching room
            for (final room in matchingRooms) {
              room['building'] = building;
            }
            
            _searchResults.addAll(matchingRooms);
          }
        });
      }
    });
  }
  
  // Generate rooms for a specific building
  List<Map<String, dynamic>> _generateRoomsForBuilding(Map<String, dynamic> building) {
    final List<Map<String, dynamic>> rooms = [];
    final buildingName = building['name'];
    final numFloors = building['floors'];
    
    // Generate classrooms for each floor
    for (int floor = 1; floor <= numFloors; floor++) {
      // Regular classrooms
      for (int roomNum = 1; roomNum <= 5; roomNum++) {
        rooms.add({
          'name': 'Room ${floor}0$roomNum',
          'floor': '${_getOrdinal(floor)} Floor',
        });
      }
      
      // Add special rooms based on building type
      if (buildingName.contains('College')) {
        if (floor == 1) {
          rooms.add({
            'name': 'Faculty Room ${floor}10',
            'floor': '${_getOrdinal(floor)} Floor',
          });
        }
        if (floor == 2) {
          rooms.add({
            'name': 'Computer Lab ${floor}11',
            'floor': '${_getOrdinal(floor)} Floor',
          });
        }
      } else if (buildingName.contains('Senior')) {
        if (floor == 1) {
          rooms.add({
            'name': 'Science Lab ${floor}11',
            'floor': '${_getOrdinal(floor)} Floor',
          });
        }
      } else if (buildingName.contains('Junior')) {
        if (floor == 1) {
          rooms.add({
            'name': 'Activity Center ${floor}12',
            'floor': '${_getOrdinal(floor)} Floor',
          });
        }
      } else if (buildingName.contains('Academic')) {
        if (floor == 1) {
          rooms.add({
            'name': 'Conference Hall ${floor}15',
            'floor': '${_getOrdinal(floor)} Floor',
          });
        }
      }
    }
    
    return rooms;
  }
  
  // Helper function to get ordinal suffix (1st, 2nd, 3rd, etc.)
  String _getOrdinal(int number) {
    if (number == 1) return '1st';
    if (number == 2) return '2nd';
    if (number == 3) return '3rd';
    return '${number}th';
  }
  
  @override
  void initState() {
    super.initState();
    // Initialize search controller
    _searchController.addListener(() {
      if (_searchController.text != _searchQuery) {
        _performSearch(_searchController.text);
      }
    });
  }
  
  @override
  void dispose() {
    // Cancel any pending search timer when widget is disposed
    _searchDebounceTimer?.cancel();
    // Dispose of the search controller
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final List<Map<String, dynamic>> buildingsToShow = 
        _isSearchingRooms || _searchResults.isNotEmpty ? [] : 
        _searchQuery.isEmpty ? _buildings :
        _buildings.where((building) {
          final name = building['name'].toString().toLowerCase();
          final description = building['description'].toString().toLowerCase();
          final searchQuery = _searchQuery.toLowerCase();
          
          return name.contains(searchQuery) || description.contains(searchQuery);
        }).toList();
        
    return Scaffold(
      appBar: AppBar(
        title: const Text('Buildings & Rooms'),
        backgroundColor: Colors.white, // Changed from white to gray
      ),
      body: Column(
        children: [
          // Updated search bar with gray color and circular shape
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: TextField(
              controller: _searchController,
              maxLength: _maxSearchLength,
              inputFormatters: [
                // Only allow safe characters - silently prevents harmful characters
                allowedInputFilter,
              ],
              decoration: InputDecoration(
                hintText: 'Search buildings or room numbers...',
                prefixIcon: const Icon(Icons.search),
                filled: true,
                fillColor: Colors.grey[200], // Gray background color
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(30), // Circular shape
                  borderSide: BorderSide.none, // Remove borders
                ),
                contentPadding: const EdgeInsets.symmetric(vertical: 0),
                // Hide the counter text but keep the max length validation
                counterText: '',
                // Add a clear button to easily reset the search
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                          _performSearch('');
                        },
                      )
                    : null,
              ),
            ),
          ),
          
          // Search results - if searching for rooms
          if (_isSearchingRooms)
            Expanded(
              child: _searchResults.isEmpty
                ? const Center(child: Text('No matching rooms found'))
                : ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: _searchResults.length,
                    itemBuilder: (context, index) {
                      final room = _searchResults[index];
                      final building = room['building'];
                      
                      return Card(
                        margin: const EdgeInsets.only(bottom: 12),
                        elevation: 2,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: ListTile(
                          contentPadding: const EdgeInsets.all(16),
                          title: Text(
                            room['name'],
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(height: 4),
                              Text('🏢 ${room['floor']}'),
                              Text('📍 ${building['name']}'),
                            ],
                          ),
                          leading: CircleAvatar(
                            backgroundColor: building['color'].withOpacity(0.2),
                            child: Icon(
                              room['name'].contains('Computer') ? Icons.computer :
                              room['name'].contains('Lab') ? Icons.science :
                              room['name'].contains('Faculty') ? Icons.people :
                              room['name'].contains('Conference') ? Icons.meeting_room :
                              room['name'].contains('Activity') ? Icons.extension :
                              Icons.door_front_door,
                              color: building['color'],
                            ),
                          ),
                          onTap: () {
                            // Navigate to the StreetView page for this room
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) => StreetViewPage(
                                  building: building,
                                  room: room['name'],
                                ),
                              ),
                            );
                          },
                        ),
                      );
                    },
                  ),
            )
          else
            // Buildings list - updated to use images instead of icons
            Expanded(
              child: buildingsToShow.isEmpty
                  ? const Center(child: Text('No buildings found'))
                  : ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: buildingsToShow.length,
                      itemBuilder: (context, index) {
                        final building = buildingsToShow[index];
                        
                        return Card(
                          margin: const EdgeInsets.only(bottom: 16),
                          elevation: 4,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(15),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) => BuildingRoomsPage(building: building),
                                ),
                              );
                            },
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                // Building image - updated to use actual images with error handling
                                SizedBox(
                                  height: 150, // Made taller to better show the image
                                  child: Image.asset(
                                    building['image'],
                                    fit: BoxFit.cover,
                                    errorBuilder: (context, error, stackTrace) {
                                      // Fallback to a colored container with icon if image fails to load
                                      return Container(
                                        color: building['color'],
                                        child: Center(
                                          child: Icon(
                                            building['fallbackIcon'],
                                            size: 60,
                                            color: Colors.white,
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                                
                                Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        building['name'],
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 20,
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      Text('🏢 ${building['floors']} floors'),
                                      const SizedBox(height: 4),
                                      Text(building['description']),
                                      const SizedBox(height: 8),
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.end,
                                        children: [
                                          TextButton.icon(
                                            icon: const Icon(Icons.arrow_forward),
                                            label: const Text('View Rooms'),
                                            onPressed: () {
                                              Navigator.push(
                                                context,
                                                MaterialPageRoute(
                                                  builder: (context) => BuildingRoomsPage(building: building),
                                                ),
                                              );
                                            },
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
        ],
      ),
    );
  }
}

// Updated BuildingRoomsPage class
class BuildingRoomsPage extends StatelessWidget {
  final Map<String, dynamic> building;
  final String? highlightedRoom;
  
  const BuildingRoomsPage({super.key, required this.building, this.highlightedRoom});
  
  // Generate rooms for the building - now with custom room definitions instead of auto-generation
  List<Map<String, dynamic>> _generateRooms() {
    final List<Map<String, dynamic>> rooms = [];
    final buildingName = building['name'];
    
    // Define your custom rooms for each building here
    if (buildingName.contains('College')) {
      // College Building Rooms - Add your custom rooms here
      rooms.addAll([
        {'name': 'Room 301', 'floor': '3rd Floor'},
        {'name': 'Room 302', 'floor': '3rd Floor'},
        {'name': 'Room 303', 'floor': '3rd Floor'},
        {'name': 'Room 304', 'floor': '3rd Floor'},
        {'name': 'Room 305', 'floor': '3rd Floor'},
        {'name': 'Room 305', 'floor': '3rd Floor'},
        {'name': 'Room 306', 'floor': '3rd Floor'},
        {'name': 'Room 307', 'floor': '3rd Floor'},
        {'name': 'Room 308', 'floor': '3rd Floor'},
        {'name': 'Room 309', 'floor': '3rd Floor'},
        {'name': 'Room 310', 'floor': '3nd Floor'},
        
        // Add more college building rooms as needed
      ]);
    } else if (buildingName.contains('Senior')) {
      // Senior High Building Rooms - Add your custom rooms here
      rooms.addAll([
        {'name': 'Room 101', 'floor': '1st Floor'},
        {'name': 'Room 102', 'floor': '1st Floor'},
        {'name': 'Science Lab 111', 'floor': '1st Floor'},
        // Add more senior high rooms as needed
      ]);
    } else if (buildingName.contains('Junior')) {
      // Junior High Building Rooms - Add your custom rooms here
      rooms.addAll([
        {'name': 'Room 101', 'floor': '1st Floor'},
        {'name': 'Room 102', 'floor': '1st Floor'},
        {'name': 'Activity Center 112', 'floor': '1st Floor'},
        // Add more junior high rooms as needed
      ]);
    } else if (buildingName.contains('Academic')) {
      // New Academic Building Rooms - Add your custom rooms here
      rooms.addAll([
        {'name': 'Room 101', 'floor': '1st Floor'},
        {'name': 'Room 102', 'floor': '1st Floor'},
        {'name': 'Conference Hall', 'floor': '7th Floor'},
        // Add more academic building rooms as needed
      ]);
    } else if (buildingName.contains('Elementary')) {
      // Elementary Building Rooms - Add your custom rooms here
      rooms.addAll([
        {'name': 'Room 101', 'floor': '1st Floor'},
        {'name': 'Room 102', 'floor': '1st Floor'},
        {'name': 'Library 110', 'floor': '1st Floor'},
        // Add more elementary rooms as needed
      ]);
    } else {
      // Default empty list for any other buildings
      // Add custom rooms for any new buildings here
    }
    
    return rooms;
  }
  
  // Helper function to get ordinal suffix (1st, 2nd, 3rd, etc.)
  String _getOrdinal(int number) {
    if (number == 1) return '1st';
    if (number == 2) return '2nd';
    if (number == 3) return '3rd';
    return '${number}th';
  }

  @override
  Widget build(BuildContext context) {
    final rooms = _generateRooms();
    
    // Scroll to the highlighted room if provided
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (highlightedRoom != null) {
        // Find the index of the highlighted room
        final index = rooms.indexWhere((room) => room['name'] == highlightedRoom);
        if (index >= 0) {
          // Show a snackbar indicating the highlighted room
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Found: $highlightedRoom'),
              duration: const Duration(seconds: 2),
            ),
          );
        }
      }
    });
    
    return Scaffold(
      appBar: AppBar(
        title: Text(building['name']),
        backgroundColor: building['color'],
        foregroundColor: Colors.white,
      ),
      body: Column(
        children: [
          // Building info card
          Container(
            width: double.infinity,
            color: building['color'].withOpacity(0.1),
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  building['name'],
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: building['color'],
                  ),
                ),
                const SizedBox(height: 8),
                Text('${building['floors']} floors • ${rooms.length} rooms'),
              ],
            ),
          ),
          
          // Rooms list - simplified cards
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: rooms.length,
              itemBuilder: (context, index) {
                final room = rooms[index];
                final isHighlighted = room['name'] == highlightedRoom;
                
                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  elevation: isHighlighted ? 4 : 2,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: isHighlighted ? BorderSide(color: building['color'], width: 2) : BorderSide.none,
                  ),
                  child: ListTile(
                    contentPadding: const EdgeInsets.all(12),
                    title: Text(
                      room['name'],
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                        color: isHighlighted ? building['color'] : null,
                      ),
                    ),
                    subtitle: Text('🏢 ${room['floor']}'),
                    leading: CircleAvatar(
                      backgroundColor: building['color'].withOpacity(0.2),
                      child: Icon(
                        room['name'].contains('Computer') ? Icons.computer :
                        room['name'].contains('Lab') ? Icons.science :
                        room['name'].contains('Faculty') ? Icons.people :
                        room['name'].contains('Conference') ? Icons.meeting_room :
                        room['name'].contains('Activity') ? Icons.extension :
                        Icons.door_front_door,
                        color: building['color'],
                      ),
                    ),
                    onTap: () {
                      // Navigate to the StreetView page for this room
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => StreetViewPage(
                            building: building,
                            room: room['name'],
                          ),
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// Updated StreetView page to use simplified asset structure
class StreetViewPage extends StatefulWidget {
  final Map<String, dynamic> building;
  final String room;
  
  const StreetViewPage({
    super.key, 
    required this.building, 
    required this.room,
  });

  @override
  State<StreetViewPage> createState() => _StreetViewPageState();
}

class _StreetViewPageState extends State<StreetViewPage> {
  int _currentImageIndex = 1; // Start with image 1
  bool _hasNextImage = true;
  bool _hasPreviousImage = false;
  bool _panoramaExists = true; // Track if the panorama image exists
  
  String _getBuildingFolderName() {
    // Convert building name to a folder-friendly format
    if (widget.building['name'].contains('New Academic')) {
      return 'new_academic_building';
    } else if (widget.building['name'].contains('Junior')) {
      return 'junior_highschool_building';
    } else if (widget.building['name'].contains('Senior')) {
      return 'senior_highschool_building';
    } else if (widget.building['name'].contains('College')) {
      return 'college_building';
    } else if (widget.building['name'].contains('Elementary')) {
      return 'elementary_building';
    } else {
      // fallback
      return widget.building['name'].toLowerCase().replaceAll(' ', '_');
    }
  }
  
  String _getRoomNumber() {
    // Extract the room number from the room name (e.g., "Room 101" -> "101")
    return widget.room.replaceAll(RegExp(r'[^0-9]'), '');
  }

  // Modified to use the new simplified asset path structure
  String _getCurrentPanoramaPath([int? imageIndex]) {
    final buildingFolder = _getBuildingFolderName();
    final roomNumber = _getRoomNumber();
    final index = imageIndex ?? _currentImageIndex;
    
    // New path structure:
    // assets/
    //   360/
    //     building_folder_name/  (e.g., college_building)
    //       101_1.jpg           (Room 101, first panorama view)
    //       101_2.jpg           (Room 101, second panorama view)
    //       102_1.jpg           (Room 102, first panorama view)
    //       ...
    return 'assets/360/$buildingFolder/${roomNumber}_$index.jpg';
  }

  // Check if an image at the specified index exists
  Future<bool> _checkImageExists(int index) async {
    final path = _getCurrentPanoramaPath(index);
    
    try {
      // Try to load the asset
      await DefaultAssetBundle.of(context).load(path);
      return true;
    } catch (e) {
      debugPrint('Asset not found: $path');
      return false;
    }
  }
  
  // Update navigation button states with improved error handling
  Future<void> _updateNavigationState() async {
    try {
      // First, check if the current panorama exists
      final currentExists = await _checkImageExists(_currentImageIndex);
      
      // Only check for next/previous if the current one exists
      final hasNext = currentExists ? await _checkImageExists(_currentImageIndex + 1) : false;
      final hasPrevious = _currentImageIndex > 1;
      
      if (mounted) {
        setState(() {
          _hasNextImage = hasNext;
          _hasPreviousImage = hasPrevious;
          _panoramaExists = currentExists;
        });
      }
    } catch (e) {
      // Handle any errors in the update process
      debugPrint('Error checking panorama images: $e');
      if (mounted) {
        setState(() {
          _panoramaExists = false;
        });
      }
    }
  }

  @override
  void initState() {
    super.initState();
    // Check for panorama availability on load
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Show loading indicator
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Loading panorama...'),
          duration: Duration(seconds: 1),
        )
      );
      
      _updateNavigationState();
    });
  }

  // Navigate to the next panorama image
  void _nextImage() async {
    if (_hasNextImage) {
      setState(() {
        _currentImageIndex++;
        // Enable back button immediately since we're moving forward
        _hasPreviousImage = true;
        // Temporarily disable next button until we check
        _hasNextImage = false;
        // Set panorama to loading state
        _panoramaExists = true; // Optimistic update
      });
      
      // Update navigation state for the new image
      _updateNavigationState();
    }
  }
  
  // Navigate to the previous panorama image
  void _previousImage() {
    if (_hasPreviousImage) {
      setState(() {
        _currentImageIndex--;
        
        // Update button states immediately
        _hasPreviousImage = _currentImageIndex > 1;
        // Always enable next button since we're going back
        _hasNextImage = true;
        // Set panorama to loading state
        _panoramaExists = true; // Optimistic update
      });
      
      // Check if the image actually exists
      _updateNavigationState();
    }
  }

  @override
  Widget build(BuildContext context) {
    final panoramaPath = _getCurrentPanoramaPath();
    
    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.room} - View $_currentImageIndex'),
        backgroundColor: widget.building['color'],
        foregroundColor: Colors.white,
      ),
      body: Stack(
        children: [
          // 360° panorama viewer with robust error handling
          if (_panoramaExists)
            PanoramaViewer(
              animSpeed: 0.0,
              child: Image.asset(
                panoramaPath,
                errorBuilder: (context, error, stackTrace) {
                  debugPrint('Failed to load panorama: $panoramaPath');
                  // Set state to show error widget
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) {
                      setState(() {
                        _panoramaExists = false;
                      });
                    }
                  });
                  return const SizedBox(); // Empty widget while waiting for state update
                },
              ),
            )
          else
            // Show error state if we know panorama doesn't exist
            _buildImageErrorWidget(),
          
          // Navigation buttons - Positioned just above the room info panel
          Positioned(
            left: 0,
            right: 0,
            bottom: 120, // Adjusted to be just above the info panel
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // Previous image button (with down arrow)
                Padding(
                  padding: const EdgeInsets.only(left: 16.0),
                  child: FloatingActionButton(
                    onPressed: _hasPreviousImage ? _previousImage : null,
                    backgroundColor: _hasPreviousImage 
                        ? widget.building['color'] 
                        : Colors.grey.withOpacity(0.5),
                    heroTag: 'previous',
                    child: const Icon(
                      Icons.arrow_downward,
                    ),
                  ),
                ),
                
                // Next image button (with up arrow)
                Padding(
                  padding: const EdgeInsets.only(right: 16.0),
                  child: FloatingActionButton(
                    onPressed: _hasNextImage ? _nextImage : null,
                    backgroundColor: _hasNextImage 
                        ? widget.building['color'] 
                        : Colors.grey.withOpacity(0.5),
                    heroTag: 'next',
                    child: const Icon(
                      Icons.arrow_upward,
                    ),
                  ),
                ),
              ],
            ),
          ),
          
          // Info panel at the bottom
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: Container(
              padding: const EdgeInsets.all(16),
              color: Colors.black45,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.room,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '${widget.building['name']}',
                        style: const TextStyle(color: Colors.white70),
                      ),
                      // Display current view number - simplified to just show "View X"
                      Text(
                        'View $_currentImageIndex',
                        style: const TextStyle(color: Colors.white70),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (_panoramaExists) ...[
                        const Icon(Icons.zoom_out_map, color: Colors.white70),
                        const SizedBox(width: 8),
                        const Text(
                          'Drag to look around, pinch to zoom',
                          style: TextStyle(color: Colors.white70),
                        ),
                      ] else
                        const Text(
                          'Image not available',
                          style: TextStyle(color: Colors.white70),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
  
  // Updated error widget to show the new file structure
  Widget _buildImageErrorWidget() {
    final roomNumber = _getRoomNumber();
    final buildingFolder = _getBuildingFolderName();
    
    return Center(
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: Colors.black54,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.panorama_photosphere,
              color: Colors.white,
              size: 64,
            ),
            const SizedBox(height: 16),
            const Text(
              '360° panorama not available',
              style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Room: ${widget.room} in ${widget.building['name']}',
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 16,
              ),
            ),
            const SizedBox(height: 24),
            const Text(
              'To add panoramas:',
              style: TextStyle(color: Colors.white70),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.black38,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '1. Create folder: assets/360/$buildingFolder/',
                    style: const TextStyle(
                      color: Colors.white,
                      fontFamily: 'monospace',
                      fontSize: 10,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '2. Add image: ${roomNumber}_1.jpg, ${roomNumber}_2.jpg, etc.',
                    style: const TextStyle(
                      color: Colors.white,
                      fontFamily: 'monospace',
                      fontSize: 10,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '3. For example: assets/360/$buildingFolder/${roomNumber}_1.jpg',
                    style: const TextStyle(
                      color: Colors.white,
                      fontFamily: 'monospace',
                      fontSize: 10,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    '4. Add paths to pubspec.yaml assets',
                    style: TextStyle(
                      color: Colors.white,
                      fontFamily: 'monospace',
                      fontSize: 10,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
