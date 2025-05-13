import 'package:flutter/material.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:connectivity_plus/connectivity_plus.dart'; // Add this import for connectivity checking
import 'dart:convert'; // Add this import for base64 decoding
import 'dart:async'; // Add this import for Timer class
import 'maps/campus_map.dart'; // Add import for navigation page
import 'maps/campus_pois.dart'; // Import POIs for location checking

class EventsPage extends StatefulWidget {
  const EventsPage({super.key});

  @override
  State<EventsPage> createState() => _EventsPageState();
}

class _EventsPageState extends State<EventsPage> {
  final DatabaseReference _eventsRef = FirebaseDatabase.instance.ref('events');
  bool _isConnected = true; // Track connection status
  final Connectivity _connectivity = Connectivity(); // Connectivity instance
  
  // Add search controller and search state variables
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  List<String> _allTags = [];
  String? _selectedTag;

  // Enhanced method to sanitize search input with better SQL injection protection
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

  @override
  void initState() {
    super.initState();
    _checkConnectivity(); // Check connectivity when page loads
    _loadAllTags(); // Load all available tags
  }

  @override
  void dispose() {
    _searchController.dispose(); // Dispose the controller
    super.dispose();
  }

  // New method to load all tags from events
  Future<void> _loadAllTags() async {
    if (!_isConnected) return;
    
    try {
      final snapshot = await _eventsRef.once();
      final data = snapshot.snapshot.value as Map?;
      
      if (data != null) {
        final Set<String> tagsSet = {};
        
        data.forEach((key, value) {
          final event = value as Map;
          final eventType = event['event_type']?.toString() ?? '';
          if (eventType.isNotEmpty) {
            tagsSet.add(eventType);
          }
        });
        
        setState(() {
          _allTags = tagsSet.toList()..sort();
        });
      }
    } catch (e) {
      debugPrint('Error loading tags: $e');
    }
  }

  // Check if the device is connected to the internet
  Future<void> _checkConnectivity() async {
    try {
      var connectivityResult = await _connectivity.checkConnectivity();
      setState(() {
        _isConnected = connectivityResult != ConnectivityResult.none;
      });
    } catch (e) {
      setState(() {
        _isConnected = false;
      });
      debugPrint('Error checking connectivity: $e');
    }
  }

  // Method to refresh the page and check connectivity again
  Future<void> _refreshPage() async {
    await _checkConnectivity();
    // This will trigger a rebuild which will fetch events if connected
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.white,
        leading: BackButton(), // Keep back button
        title: TextField(
          controller: _searchController,
          decoration: InputDecoration(
            hintText: 'Search events...',
            border: InputBorder.none,
            hintStyle: TextStyle(color: Colors.grey),
            suffixIcon: _searchController.text.isNotEmpty 
                ? IconButton(
                    icon: Icon(Icons.clear),
                    onPressed: () {
                      setState(() {
                        _searchController.clear();
                        _searchQuery = '';
                        _selectedTag = null;
                      });
                    },
                  )
                : null,
          ),
          onChanged: (value) {
            // Sanitize the input before setting the search query
            setState(() {
              _searchQuery = _sanitizeSearchInput(value);
              
              // If the value was sanitized to something different, update the controller
              // to show the sanitized version (without triggering another onChanged)
              if (_searchQuery != value) {
                // Preserve cursor position
                final currentPosition = _searchController.selection.baseOffset;
                _searchController.value = TextEditingValue(
                  text: _searchQuery,
                  selection: TextSelection.collapsed(
                    offset: currentPosition <= _searchQuery.length ? currentPosition : _searchQuery.length
                  ),
                );
              }
            });
          },
        ),
        actions: [
          // Add tag filter button
          IconButton(
            icon: Icon(Icons.tag, color: _selectedTag != null ? Colors.blue : null),
            onPressed: () {
              _showTagFilterDialog();
            },
            tooltip: 'Filter by tags',
          ),
          // Keep refresh button
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () {
              setState(() {
                // This will trigger a rebuild to refresh the events
                debugPrint('Manually refreshing events...');
              });
            },
            tooltip: 'Refresh events',
          ),
        ],
      ),
      body: _isConnected 
        ? _buildEventsContent() 
        : _buildNoConnectionMessage(),
    );
  }

  // Show dialog to select tag filter
  void _showTagFilterDialog() {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text('Filter by Event Type'),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView(
              shrinkWrap: true,
              children: [
                ListTile(
                  title: Text('All Events'),
                  selected: _selectedTag == null,
                  onTap: () {
                    setState(() {
                      _selectedTag = null;
                    });
                    Navigator.pop(context);
                  },
                ),
                ...(_allTags.map((tag) => ListTile(
                  title: Text(tag),
                  selected: _selectedTag == tag,
                  trailing: Icon(
                    _getIconForEventType(tag),
                    color: _getColorForEventType(tag),
                    size: 20,
                  ),
                  onTap: () {
                    setState(() {
                      _selectedTag = tag;
                    });
                    Navigator.pop(context);
                  },
                )).toList()),
              ],
            ),
          ),
        );
      }
    );
  }

  // UI for when there is no internet connection
  Widget _buildNoConnectionMessage() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.wifi_off,
              size: 80,
              color: Colors.grey,
            ),
            const SizedBox(height: 16),
            const Text(
              'Cannot access events page right now',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            const Text(
              'Try checking your internet connection and try again',
              style: TextStyle(
                fontSize: 16,
                color: Colors.grey,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 32),
            ElevatedButton.icon(
              onPressed: _refreshPage,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // UI for displaying events when connected
  Widget _buildEventsContent() {
    return StreamBuilder<DatabaseEvent>(
      stream: _eventsRef.onValue,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        if (snapshot.hasError) {
          return Center(child: Text('Error: ${snapshot.error}'));
        }

        if (!snapshot.hasData || snapshot.data!.snapshot.value == null) {
          return const Center(child: Text('No events found.'));
        }

        // Add current timestamp to force refresh of event statuses
        final currentTime = DateTime.now();
        debugPrint('Refreshing events status at: ${currentTime.toIso8601String()}');

        final data = snapshot.data!.snapshot.value as Map;
        final allEventsList = data.entries.toList();
        
        // Filter out past events - only show upcoming and ongoing events
        var activeEventsList = allEventsList.where((entry) {
          final event = entry.value as Map;
          final eventStatus = _getEventStatus(
            event['selected_date'] ?? '', 
            event['start_time'] ?? '',
            event['end_time'] ?? ''
          );
          return eventStatus != 'past'; // Filter out past events
        }).toList();
        
        // Apply search filter if query is not empty
        if (_searchQuery.isNotEmpty) {
          activeEventsList = activeEventsList.where((entry) {
            final event = entry.value as Map;
            // Apply the same sanitization to our comparison to ensure consistency
            final sanitizedQuery = _sanitizeSearchInput(_searchQuery).toLowerCase();
            
            // Make sure to treat all values as strings and handle potential nulls
            final title = (event['event_title']?.toString() ?? '').toLowerCase();
            final description = (event['event_description']?.toString() ?? '').toLowerCase();
            final location = (event['location']?.toString() ?? '').toLowerCase();
            
            return title.contains(sanitizedQuery) || 
                  description.contains(sanitizedQuery) ||
                  location.contains(sanitizedQuery);
          }).toList();
        }
        
        // Apply tag filter if selected
        if (_selectedTag != null) {
          activeEventsList = activeEventsList.where((entry) {
            final event = entry.value as Map;
            final eventType = (event['event_type'] ?? '').toString();
            return eventType == _selectedTag;
          }).toList();
        }
        
        // Sort events: Ongoing first, then upcoming, with nearest date/time first within each category
        activeEventsList.sort((a, b) {
          return _compareEvents(a.value as Map, b.value as Map);
        });
        
        // Show message when no active events
        if (activeEventsList.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.event_busy,
                  size: 64,
                  color: Colors.grey,
                ),
                const SizedBox(height: 16),
                Text(
                  _searchQuery.isNotEmpty || _selectedTag != null
                      ? 'No matching events found'
                      : 'No upcoming or ongoing events',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  _searchQuery.isNotEmpty || _selectedTag != null
                      ? 'Try different search terms or filters'
                      : 'Check back later for new events',
                  style: const TextStyle(color: Colors.grey),
                ),
                if (_searchQuery.isNotEmpty || _selectedTag != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: ElevatedButton(
                      onPressed: () {
                        setState(() {
                          _searchController.clear();
                          _searchQuery = '';
                          _selectedTag = null;
                        });
                      },
                      child: const Text('Clear Search'),
                    ),
                  ),
              ],
            ),
          );
        }

        return ListView.builder(
          itemCount: activeEventsList.length,
          padding: const EdgeInsets.all(10),
          itemBuilder: (context, index) {
            final event = activeEventsList[index].value as Map;
            
            // Extract all event details
            final title = event['event_title'] ?? 'No Title';
            final description = event['event_description'] ?? 'No Description';
            final date = event['selected_date'] ?? 'No Date';
            final startTime = event['start_time'] ?? '';
            final endTime = event['end_time'] ?? '';
            final department = event['department'] ?? '';
            final course = event['course'] ?? '';
            final eventType = event['event_type'] ?? 'Event';
            final location = event['location'] ?? 'TBA';
            final imageUrl = event['image_url'] ?? '';
            
            // Extract building information - this is the key part for navigation
            final buildingName = _extractBuildingName(location);
            
            // Format the time range
            final timeRange = startTime.isNotEmpty && endTime.isNotEmpty
                ? '$startTime - $endTime'
                : 'Time TBA';

            // Get event status (upcoming or ongoing)
            final eventStatus = _getEventStatus(date, startTime, endTime);
            
            // Make the whole card clickable
            return GestureDetector(
              onTap: () {
                // Navigate to the map with this location
                _navigateToEventLocation(location);
              },
              child: Card(
                elevation: 4,
                margin: const EdgeInsets.only(bottom: 20),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                clipBehavior: Clip.antiAlias, // Ensures the image doesn't overflow
                child: Stack(
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Removed the event header section containing department icon and event type

                        // Handle different image formats more robustly
                        // Changed this part to use the default image when no image URL is present
                        SizedBox(
                          width: double.infinity,
                          height: 180,
                          child: imageUrl.isNotEmpty 
                              ? _buildCorrectImageWidget(imageUrl, eventType) 
                              : Image.asset(
                                  'assets/default_image/pcuu.jpg',
                                  fit: BoxFit.cover,
                                  errorBuilder: (context, error, stackTrace) {
                                    // Fallback to placeholder when the default image also fails
                                    return _buildPlaceholder(eventType);
                                  },
                                ),
                        ),
                        
                        // Event title and description
                        Padding(
                          padding: const EdgeInsets.all(16.0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Event title with status label
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Text(
                                      title,
                                      style: const TextStyle(
                                        fontSize: 20,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  _buildEventStatusBadge(eventStatus),
                                ],
                              ),
                              
                              const SizedBox(height: 8),
                              
                              // Event metadata in a more compact format
                              Row(
                                children: [
                                  const Icon(Icons.calendar_today, size: 16, color: Colors.blue),
                                  const SizedBox(width: 6),
                                  Text(date, style: const TextStyle(color: Colors.black87)),
                                  const SizedBox(width: 16),
                                  const Icon(Icons.access_time, size: 16, color: Colors.blue),
                                  const SizedBox(width: 6),
                                  Text(timeRange, style: const TextStyle(color: Colors.black87)),
                                ],
                              ),
                              
                              if (location.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Row(
                                  children: [
                                    const Icon(Icons.location_on, size: 16, color: Colors.blue),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              location,
                                              style: const TextStyle(color: Colors.black87),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          if (buildingName.isNotEmpty)
                                            const Icon(
                                              Icons.directions,
                                              size: 16,
                                              color: Colors.blue,
                                            ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                              
                              const SizedBox(height: 12),
                              
                              // Event description
                              if (description.isNotEmpty)
                                Text(
                                  description,
                                  style: const TextStyle(fontSize: 15),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
  
  // Add this new helper method to handle different image formats
  Widget _buildCorrectImageWidget(String imageUrl, String eventType) {
    // Handle base64 encoded images
    if (imageUrl.startsWith('data:image')) {
      try {
        final commaIndex = imageUrl.indexOf(',');
        if (commaIndex != -1) {
          final base64String = imageUrl.substring(commaIndex + 1);
          return Image.memory(
            base64Decode(base64String),
            fit: BoxFit.cover,
            errorBuilder: (context, error, stackTrace) {
              // Silent error - just show placeholder
              return _buildPlaceholder(eventType);
            },
          );
        }
      } catch (e) {
        // Silent error - just show placeholder
        return _buildPlaceholder(eventType);
      }
    }
    
    // Handle normal URLs
    if (imageUrl.startsWith('http://') || imageUrl.startsWith('https://')) {
      return Image.network(
        imageUrl,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) {
          // Silent error - just show placeholder
          return _buildPlaceholder(eventType);
        },
      );
    }
    
    // For asset paths, try to load directly
    if (imageUrl.startsWith('assets/')) {
      return Image.asset(
        imageUrl,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) {
          // Fall back to default image if the specified asset doesn't exist
          return Image.asset(
            'assets/default_image/pcuu.jpg',
            fit: BoxFit.cover,
            errorBuilder: (context, error, stackTrace) {
              // If default also fails, use placeholder
              return _buildPlaceholder(eventType);
            },
          );
        },
      );
    }
    
    // For all other cases, use the default image
    return Image.asset(
      'assets/default_image/pcuu.jpg',
      fit: BoxFit.cover,
      errorBuilder: (context, error, stackTrace) {
        // If default image fails, show placeholder
        return _buildPlaceholder(eventType);
      },
    );
  }
  
  // Simple method to create a placeholder with the event type icon
  Widget _buildPlaceholder(String eventType) {
    return Container(
      width: double.infinity,
      height: 120,
      color: Colors.grey.shade200,
      child: Center(
        child: Icon(
          _getIconForEventType(eventType),
          size: 60,
          color: Colors.grey,
        ),
      ),
    );
  }

  // New method to build event status badge
  Widget _buildEventStatusBadge(String status) {
    Color badgeColor;
    String label;
    IconData icon;
    
    switch (status) {
      case 'upcoming':
        badgeColor = Colors.blue;
        label = 'Incoming'; // Changed from "Upcoming" to "Incoming"
        icon = Icons.update;
        break;
      case 'ongoing':
        badgeColor = Colors.green;
        label = 'Ongoing';
        icon = Icons.sync;
        break;
      default:
        return const SizedBox.shrink(); // No badge for past events
    }
    
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: badgeColor.withOpacity(0.2),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: badgeColor, width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: badgeColor),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              color: badgeColor,
              fontWeight: FontWeight.bold,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
  
  // Improved getEventStatus method with more detailed debugging
  String _getEventStatus(String dateStr, String startTimeStr, String endTimeStr) {
    try {
      final now = DateTime.now();
      debugPrint('Current time: ${now.toString()}');
      
      // Return early if we don't have all required information
      if (dateStr.isEmpty || startTimeStr.isEmpty || endTimeStr.isEmpty) {
        debugPrint('Missing required event information');
        return 'upcoming'; 
      }
      
      // Handle multiple date formats (MM/DD/YYYY or YYYY-MM-DD)
      DateTime eventDate;
      if (dateStr.contains('/')) {
        // Parse MM/DD/YYYY format
        final dateParts = dateStr.split('/');
        if (dateParts.length != 3) {
          debugPrint('Invalid date format with slashes: $dateStr');
          return 'upcoming';
        }
        
        eventDate = DateTime(
          int.parse(dateParts[2]),    // Year
          int.parse(dateParts[0]),    // Month
          int.parse(dateParts[1]),    // Day
        );
      } else if (dateStr.contains('-')) {
        // Parse YYYY-MM-DD format
        final dateParts = dateStr.split('-');
        if (dateParts.length != 3) {
          debugPrint('Invalid date format with hyphens: $dateStr');
          return 'upcoming';
        }
        
        eventDate = DateTime(
          int.parse(dateParts[0]),    // Year
          int.parse(dateParts[1]),    // Month
          int.parse(dateParts[2]),    // Day
        );
      } else {
        debugPrint('Unrecognized date format: $dateStr');
        return 'upcoming';
      }
      
      debugPrint('Parsed event date: ${eventDate.toString()}');
      
      // Parse start time and end time
      DateTime? eventStartTime = _parseTimeString(startTimeStr, eventDate);
      if (eventStartTime == null) {
        debugPrint('Could not parse start time: $startTimeStr');
        return 'upcoming';
      }
      
      DateTime? eventEndTime = _parseTimeString(endTimeStr, eventDate);
      if (eventEndTime == null) {
        debugPrint('Could not parse end time: $endTimeStr');
        return 'upcoming';
      }
      
      debugPrint('Event time range: $eventStartTime - $eventEndTime');
      
      // Determine event status
      if (now.isBefore(eventStartTime)) {
        debugPrint('Event status: INCOMING (future event)');
        return 'upcoming';
      } else if (now.isAfter(eventStartTime) && now.isBefore(eventEndTime)) {
        debugPrint('Event status: ONGOING (happening now)');
        return 'ongoing';
      } else {
        debugPrint('Event status: PAST (already ended)');
        return 'past';
      }
    } catch (e) {
      debugPrint('Error determining event status: $e');
      return 'upcoming';
    }
  }
  
  // Helper method to parse time strings like "9:00 AM" or "2:30 PM"
  DateTime? _parseTimeString(String timeStr, DateTime date) {
    // Format like "9:00 AM" or "2:30 PM"
    final standardTimeRegExp = RegExp(r'(\d{1,2}):(\d{2})\s*(AM|PM)', caseSensitive: false);
    
    // Try standard 12-hour format first
    final match = standardTimeRegExp.firstMatch(timeStr);
    
    if (match != null) {
      var hour = int.parse(match.group(1)!);
      final minute = int.parse(match.group(2)!);
      final period = match.group(3)!.toUpperCase();
      
      // Convert to 24-hour format
      if (period == 'PM' && hour < 12) {
        hour += 12;
      } else if (period == 'AM' && hour == 12) {
        hour = 0;
      }
      
      return DateTime(date.year, date.month, date.day, hour, minute);
    }
    
    // Try 24-hour format as fallback (e.g., "14:30")
    final militaryTimeRegExp = RegExp(r'(\d{1,2}):(\d{2})');
    final militaryMatch = militaryTimeRegExp.firstMatch(timeStr);
    
    if (militaryMatch != null) {
      final hour = int.parse(militaryMatch.group(1)!);
      final minute = int.parse(militaryMatch.group(2)!);
      return DateTime(date.year, date.month, date.day, hour, minute);
    }
    
    // Could not parse time
    return null;
  }

  // Helper method to get color based on event type
  Color _getColorForEventType(String eventType) {
    final normalizedType = eventType.toLowerCase();

    if (normalizedType.contains('sports')) {
      return Colors.blue;
    } else if (normalizedType.contains('academic')) {
      return Colors.green;
    } else if (normalizedType.contains('cultural')) {
      return Colors.purple;
    } else if (normalizedType.contains('social')) {
      return Colors.orange;
    } else if (normalizedType.contains('meeting')) {
      return Colors.red;
    }

    // Default color
    return Colors.teal;
  }

  // Helper method to get icon based on event type
  IconData _getIconForEventType(String eventType) {
    final normalizedType = eventType.toLowerCase();

    if (normalizedType.contains('sports')) {
      return Icons.sports;
    } else if (normalizedType.contains('academic')) {
      return Icons.school;
    } else if (normalizedType.contains('cultural')) {
      return Icons.theater_comedy;
    } else if (normalizedType.contains('social')) {
      return Icons.people;
    } else if (normalizedType.contains('meeting')) {
      return Icons.meeting_room;
    }

    // Default icon
    return Icons.event;
  }

  // Helper method to get initials from a string
  String _getInitials(String text) {
    if (text.isEmpty) return '?';

    final words = text.split(' ');
    if (words.length >= 2) {
      return '${words[0][0]}${words[1][0]}';
    } else if (words.length == 1 && words[0].isNotEmpty) {
      return words[0][0];
    }

    return '?';
  }

  // Helper method to get color based on department
  Color _getColorForDepartment(String department) {
    final normalizedDept = department.toLowerCase();

    if (normalizedDept.contains('cot') || normalizedDept.contains('technology')) {
      return Colors.blue;
    } else if (normalizedDept.contains('cob') || normalizedDept.contains('business')) {
      return Colors.green;
    } else if (normalizedDept.contains('coe') || normalizedDept.contains('education')) {
      return Colors.purple;
    } else if (normalizedDept.contains('cas') || normalizedDept.contains('arts')) {
      return Colors.orange;
    }

    // Default color
    return Colors.teal;
  }
  
  // New method to sort events by status and date
  int _compareEvents(Map<dynamic, dynamic> eventA, Map<dynamic, dynamic> eventB) {
    // Get status for both events
    final statusA = _getEventStatus(
      eventA['selected_date'] ?? '', 
      eventA['start_time'] ?? '',
      eventA['end_time'] ?? ''
    );
    
    final statusB = _getEventStatus(
      eventB['selected_date'] ?? '', 
      eventB['start_time'] ?? '',
      eventB['end_time'] ?? ''
    );
    
    // If statuses differ, ongoing comes before upcoming
    if (statusA != statusB) {
      if (statusA == 'ongoing') return -1;
      if (statusB == 'ongoing') return 1;
      return 0; // Should not happen as we filter out past events
    }
    
    try {
      // Parse dates for both events
      final dateA = _parseEventDate(eventA['selected_date'] ?? '');
      final dateB = _parseEventDate(eventB['selected_date'] ?? '');
      
      // If dates are different, sort by earliest date first
      if (dateA != null && dateB != null) {
        final dateCompare = dateA.compareTo(dateB);
        if (dateCompare != 0) {
          return dateCompare;
        }
      }
      
      // If we get here, events are on the same day or have unparseable dates
      
      // For events on the same day, compare start times
      final startTimeA = _parseTimeString(eventA['start_time'] ?? '', dateA ?? DateTime.now());
      final startTimeB = _parseTimeString(eventB['start_time'] ?? '', dateB ?? DateTime.now());
      
      if (startTimeA != null && startTimeB != null) {
        final startCompare = startTimeA.compareTo(startTimeB);
        if (startCompare != 0) {
          return startCompare; // Earlier start time comes first
        }
      }
      
      // If start times are the same, compare end times (earlier ending first)
      final endTimeA = _parseTimeString(eventA['end_time'] ?? '', dateA ?? DateTime.now());
      final endTimeB = _parseTimeString(eventB['end_time'] ?? '', dateB ?? DateTime.now());
      
      if (endTimeA != null && endTimeB != null) {
        return endTimeA.compareTo(endTimeB); // Earlier end time comes first
      }
      
      // If we can't determine order by time, keep original order
      return 0;
    } catch (e) {
      debugPrint('Error comparing event dates: $e');
      return 0;
    }
  }
  
  // Helper method to parse only the date portion without time
  DateTime? _parseEventDate(String dateStr) {
    if (dateStr.isEmpty) return null;
    
    try {
      if (dateStr.contains('/')) {
        // Parse MM/DD/YYYY format
        final dateParts = dateStr.split('/');
        if (dateParts.length != 3) return null;
        
        return DateTime(
          int.parse(dateParts[2]),    // Year
          int.parse(dateParts[0]),    // Month
          int.parse(dateParts[1]),    // Day
        );
      } else if (dateStr.contains('-')) {
        // Parse YYYY-MM-DD format
        final dateParts = dateStr.split('-');
        if (dateParts.length != 3) return null;
        
        return DateTime(
          int.parse(dateParts[0]),    // Year
          int.parse(dateParts[1]),    // Month
          int.parse(dateParts[2]),    // Day
        );
      } 
    } catch (e) {
      debugPrint('Error parsing date: $e');
    }
    
    return null;
  }

  // Helper method to parse event date and time into DateTime object
  DateTime? _parseEventDateTime(String dateStr, String timeStr) {
    try {
      // Handle multiple date formats (MM/DD/YYYY or YYYY-MM-DD)
      DateTime eventDate;
      if (dateStr.isEmpty) return null;
      
      if (dateStr.contains('/')) {
        // Parse MM/DD/YYYY format
        final dateParts = dateStr.split('/');
        if (dateParts.length != 3) return null;
        
        eventDate = DateTime(
          int.parse(dateParts[2]),    // Year
          int.parse(dateParts[0]),    // Month
          int.parse(dateParts[1]),    // Day
        );
      } else if (dateStr.contains('-')) {
        // Parse YYYY-MM-DD format
        final dateParts = dateStr.split('-');
        if (dateParts.length != 3) return null;
        
        eventDate = DateTime(
          int.parse(dateParts[0]),    // Year
          int.parse(dateParts[1]),    // Month
          int.parse(dateParts[2]),    // Day
        );
      } else {
        return null;
      }
      
      // Parse time if provided
      if (timeStr.isNotEmpty) {
        final parsedTime = _parseTimeString(timeStr, eventDate);
        if (parsedTime != null) {
          return parsedTime;
        }
      }
      
      // If time couldn't be parsed, just use the date
      return eventDate;
    } catch (e) {
      debugPrint('Error parsing event date/time: $e');
      return null;
    }
  }

  // Method to extract building name from location string
  String _extractBuildingName(String location) {
    if (location.isEmpty) {
      return '';
    }
    
    // Make a direct check for exact matches first
    for (final poi in campusPOIs) {
      if (location.trim().toLowerCase() == poi['name'].toString().toLowerCase()) {
        debugPrint('Found EXACT match: ${poi['name']}');
        return poi['name'].toString();
      }
    }
    
    // Create a priority-ordered list of buildings to check with stricter matching
    final buildingPriorities = [
      'College Building',
      'New Academic Building',
      'Junior Highschool Building',
      'Senior Highschool Building', 
      'GSO Office',
      'Gymnasium',
      'College of HRM',
      'Elementary Building'
    ];
    
    // Check for strict exact matches against our priority list
    for (final building in buildingPriorities) {
      // Add word boundary check to avoid "College Building" matching with "College Building Parking"
      final pattern = RegExp('\\b${RegExp.escape(building.toLowerCase())}\\b');
      if (pattern.hasMatch(location.toLowerCase())) {
        debugPrint('Found strict match with word boundaries: $building');
        return building;
      }
    }
    
    // Only if we didn't find any strict matches, try with additional backup matches
    for (final building in buildingPriorities) {
      if (location.toLowerCase() == building.toLowerCase()) {
        debugPrint('Found exact match: $building');
        return building;
      }
    }

    // Final fallback: Look at each POI and check for the most specific match
    Map<String, dynamic>? bestMatch;
    int longestMatch = 0;
    
    for (final poi in campusPOIs) {
      final poiName = poi['name'].toString();
      final poiCategory = poi['category'].toString();
      
      // Only consider Buildings and Offices
      if (poiCategory == 'Building' || poiCategory == 'Office') {
        // Check if location contains this POI name
        if (location.toLowerCase().contains(poiName.toLowerCase())) {
          // Take the longest match (most specific)
          if (poiName.length > longestMatch) {
            longestMatch = poiName.length;
            bestMatch = poi;
          }
        }
      }
    }
    
    if (bestMatch != null) {
      debugPrint('Found best partial match: ${bestMatch['name']}');
      return bestMatch['name'].toString();
    }
    
    return '';
  }

  // Method to navigate to a building in the campus map
  void _navigateToBuilding(String buildingName) {
    // Navigate to campus map with the building name as a parameter
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => CampusMap(
          destinationBuilding: buildingName,
          startNavigation: true,
        ),
      ),
    );
  }
  
  // New helper method to navigate to an event location
  void _navigateToEventLocation(String location) {
    // Special case for "College Building" to ensure it doesn't match "College Building Parking"
    if (location.toLowerCase() == "college building".toLowerCase() || 
        location.toLowerCase() == "the college building".toLowerCase()) {
      debugPrint('SPECIAL CASE: Navigating directly to College Building');
      
      // Direct navigation to College Building
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => CampusMap(
            destinationBuilding: "College Building",
            startNavigation: true,
          ),
        ),
      );
      return;
    }
    
    // Regular processing for other buildings
    final buildingName = _extractBuildingName(location);
    
    if (buildingName.isNotEmpty) {
      debugPrint('Navigating to building: $buildingName');
      
      // Navigate to the map with this building name - it will use the same routing system
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => CampusMap(
            destinationBuilding: buildingName,
            startNavigation: true,
          ),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No recognized location in this event'),
        ),
      );
    }
  }
}
