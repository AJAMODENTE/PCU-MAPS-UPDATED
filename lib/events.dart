import 'dart:async';
import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models/poi.dart' as campus_poi;
import 'screens/offline_map_screen.dart';

class EventsPage extends StatefulWidget {
  const EventsPage({super.key});

  @override
  State<EventsPage> createState() => _EventsPageState();
}

class _EventsPageState extends State<EventsPage> {
  static const String _eventsCacheKey = 'events_page_cache_v1';

  final DatabaseReference _eventsRef = FirebaseDatabase.instance.ref('events');
  final Connectivity _connectivity = Connectivity();
  final TextEditingController _searchController = TextEditingController();

  StreamSubscription<DatabaseEvent>? _eventsSubscription;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;
  Timer? _statusTimer;

  bool _isConnected = true;
  bool _isLoadingInitial = true;
  bool _isRefreshing = false;

  Map<String, dynamic> _eventsData = {};
  String? _eventsFingerprint;
  List<String> _allTags = [];
  String _searchQuery = '';
  String? _selectedTag;

  String? _statusMessage;
  Color? _statusColor;
  IconData? _statusIcon;
  bool _statusPersistent = false;

  @override
  void initState() {
    super.initState();
    _initializePage();
  }

  @override
  void dispose() {
    _statusTimer?.cancel();
    _eventsSubscription?.cancel();
    _connectivitySubscription?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _initializePage() async {
    await _loadCachedEvents();
    final connected = await _checkConnectivity();

    if (!mounted) {
      return;
    }

    if (!connected) {
      if (_isLoadingInitial) {
        setState(() {
          _isLoadingInitial = false;
        });
      }
      _showOfflineBanner();
    } else {
      await _refreshEvents(showStatusOnSuccess: false);
      _startLiveUpdates();
    }

    _connectivitySubscription =
        _connectivity.onConnectivityChanged.listen(_handleConnectivityChange);
  }

  Future<bool> _checkConnectivity() async {
    try {
      final result = await _connectivity.checkConnectivity();
      final statuses = _normalizeConnectivityResults(result);
      final connected = statuses.any((status) => status != ConnectivityResult.none);

      if (mounted) {
        setState(() {
          _isConnected = connected;
        });
      }

      return connected;
    } catch (e) {
      debugPrint('Error checking connectivity: $e');
      if (mounted) {
        setState(() {
          _isConnected = false;
        });
      }
      return false;
    }
  }

  Future<void> _loadCachedEvents() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final cachedPayload = prefs.getString(_eventsCacheKey);

      if (cachedPayload == null) {
        return;
      }

      final decoded = jsonDecode(cachedPayload);
      if (decoded is Map) {
        final normalized = Map<String, dynamic>.from(decoded);
        final tags = _extractTags(normalized);

        if (!mounted) {
          return;
        }

        setState(() {
          _eventsData = normalized;
          _eventsFingerprint = cachedPayload;
          _allTags = tags;
          _isLoadingInitial = false;
        });
      }
    } catch (e) {
      debugPrint('Error loading cached events: $e');
    }
  }

  Future<void> _handleConnectivityChange(List<ConnectivityResult> results) async {
    final hasConnection = results.any((status) => status != ConnectivityResult.none);

    if (!mounted) {
      return;
    }

    if (hasConnection) {
      final wasDisconnected = !_isConnected;
      setState(() {
        _isConnected = true;
      });

      if (wasDisconnected) {
        _clearStatusMessage();
        _startLiveUpdates();
        await _refreshEvents(showStatusOnSuccess: true);
      }
    } else {
      setState(() {
        _isConnected = false;
      });
      _stopLiveUpdates();
      _showOfflineBanner();
    }
  }

  List<ConnectivityResult> _normalizeConnectivityResults(dynamic raw) {
    if (raw is ConnectivityResult) {
      return [raw];
    }
    if (raw is List<ConnectivityResult>) {
      return raw;
    }
    return const [ConnectivityResult.none];
  }

  void _startLiveUpdates() {
    _eventsSubscription?.cancel();
    _eventsSubscription = _eventsRef.onValue.listen((event) async {
      final raw = event.snapshot.value;
      if (raw is Map) {
        await _cacheEvents(Map<dynamic, dynamic>.from(raw), useSetState: true);
      }
    }, onError: (error) {
      debugPrint('Live updates error: $error');
    });
  }

  void _stopLiveUpdates() {
    _eventsSubscription?.cancel();
    _eventsSubscription = null;
  }

  Future<void> _cacheEvents(
    Map<dynamic, dynamic> rawData, {
    bool useSetState = false,
  }) async {
    final normalized = _normalizeEventsMap(rawData);
    final encoded = jsonEncode(normalized);

    if (_eventsFingerprint != encoded) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_eventsCacheKey, encoded);
      } catch (e) {
        debugPrint('Error caching events: $e');
      }
    }

    final tags = _extractTags(normalized);

    if (!mounted) {
      _eventsData = normalized;
      _eventsFingerprint = encoded;
      _allTags = tags;
      return;
    }

    if (useSetState) {
      setState(() {
        _eventsData = normalized;
        _eventsFingerprint = encoded;
        _allTags = tags;
        _isLoadingInitial = false;
      });
    } else {
      _eventsData = normalized;
      _eventsFingerprint = encoded;
      _allTags = tags;
    }
  }

  Future<void> _refreshEvents({bool showStatusOnSuccess = true}) async {
    if (_isRefreshing) {
      return;
    }

    if (!mounted) {
      return;
    }

    if (!_isConnected) {
      await Future<void>.delayed(const Duration(milliseconds: 600));
      _showOfflineBanner();
      return;
    }

    setState(() {
      _isRefreshing = true;
    });

    try {
      final snapshot = await _eventsRef.once();
      final data = snapshot.snapshot.value as Map?;

      if (data != null) {
        await _cacheEvents(Map<dynamic, dynamic>.from(data), useSetState: true);
        if (showStatusOnSuccess) {
          _showEventsUpdatedBanner();
        }
      } else {
        if (mounted) {
          setState(() {
            _eventsData = {};
            _eventsFingerprint = null;
            _allTags = [];
          });
        }
      }
    } catch (e) {
      debugPrint('Error refreshing events: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isRefreshing = false;
          _isLoadingInitial = false;
        });
      }
    }
  }

  void _showOfflineBanner() {
    _showStatus(
      'Currently offline. Showing saved events.',
      color: Colors.orange,
      icon: Icons.wifi_off,
      persistent: true,
    );
  }

  void _showEventsUpdatedBanner() {
    _showStatus(
      'Events updated',
      color: Colors.blue,
      icon: Icons.check_circle_outline,
    );
  }

  void _showStatus(
    String message, {
    Color? color,
    IconData? icon,
    Duration duration = const Duration(seconds: 4),
    bool persistent = false,
  }) {
    _statusTimer?.cancel();

    if (!mounted) {
      return;
    }

    setState(() {
      _statusMessage = message;
      _statusColor = color;
      _statusIcon = icon;
      _statusPersistent = persistent;
    });

    if (!persistent) {
      _statusTimer = Timer(duration, _clearStatusMessage);
    }
  }

  void _clearStatusMessage() {
    _statusTimer?.cancel();
    _statusTimer = null;

    if (!mounted) {
      return;
    }

    setState(() {
      _statusMessage = null;
      _statusColor = null;
      _statusIcon = null;
      _statusPersistent = false;
    });
  }

  // Enhanced method to sanitize search input with better SQL injection protection
  String _sanitizeSearchInput(String input) {
    final removedTags = input.replaceAll(RegExp(r'<[^>]*>'), '');
    final noSqlInjection = _removeSqlInjectionPatterns(removedTags);
    final sanitized =
        noSqlInjection.replaceAll(RegExp(r'[^\w\s\-.,?!@#%&()\[\]:;]'), '');
    return sanitized.length > 100 ? sanitized.substring(0, 100) : sanitized;
  }

  String _removeSqlInjectionPatterns(String input) {
    if (input.isEmpty) return input;

    final lowerInput = input.toLowerCase();

    final injectionPatterns = [
      r'\bselect\b',
      r'\bfrom\b',
      r'\bwhere\b',
      r'\bdrop\b',
      r'\bdelete\b',
      r'\binsert\b',
      r'\bupdate\b',
      r'\bor\b',
      r'\band\b',
      r'\bunion\b',
      r'\bexec\b',
      r'\bexecute\b',
      r'\balter\b',
      r'\bcreate\b',
      r'\bdatabase\b',
      r"'.*?=.*?'",
      r'".*?=.*?"',
      r'--',
      r'/\*',
      r'\*/',
      r'1\s*=\s*1',
      r"'\s*or\s*'",
      r'"\s*or\s*"',
      r"'\s*;\s*",
      r'"\s*;\s*',
    ];

    if (injectionPatterns.any((pattern) => RegExp(pattern).hasMatch(lowerInput))) {
      debugPrint('Potential SQL injection attempt detected');
      return input
          .replaceAll(RegExp(r"'", caseSensitive: false), '')
          .replaceAll(RegExp(r'"', caseSensitive: false), '')
          .replaceAll(RegExp(r';', caseSensitive: false), '')
          .replaceAll(RegExp(r'=', caseSensitive: false), 'equals')
          .replaceAll(RegExp(r'\bOR\b', caseSensitive: false), '')
          .replaceAll(RegExp(r'\bAND\b', caseSensitive: false), '')
          .replaceAll(RegExp(r'--', caseSensitive: false), '')
          .replaceAll(RegExp(r'/\*|\*/', caseSensitive: false), '');
    }

    return input;
  }

  Map<String, dynamic> _normalizeEventsMap(Map<dynamic, dynamic> rawData) {
    final normalized = <String, dynamic>{};
    rawData.forEach((key, value) {
      if (key != null) {
        normalized[key.toString()] = value;
      }
    });
    return normalized;
  }

  List<String> _extractTags(Map<dynamic, dynamic> data) {
    final tagsSet = <String>{};
    data.forEach((_, value) {
      if (value is Map) {
        final eventType = value['event_type']?.toString() ?? '';
        if (eventType.isNotEmpty) {
          tagsSet.add(eventType);
        }
      }
    });
    final tags = tagsSet.toList()..sort();
    return tags;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final searchBackground = isDark
        ? colorScheme.surfaceContainerHighest.withOpacity(0.45)
        : colorScheme.surfaceContainerHighest.withOpacity(0.9);
    final hintColor = colorScheme.onSurface.withOpacity(0.6);
    final textColor = colorScheme.onSurface;
    final iconColor = colorScheme.onSurfaceVariant.withOpacity(isDark ? 0.9 : 0.7);
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(color: textColor.withOpacity(0.9)),
        titleSpacing: 0,
        title: Container(
          decoration: BoxDecoration(
            color: searchBackground,
            borderRadius: BorderRadius.circular(24),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 4),
          alignment: Alignment.center,
          child: TextField(
            controller: _searchController,
            style: TextStyle(color: textColor),
            cursorColor: colorScheme.primary,
            decoration: InputDecoration(
              hintText: 'Search events...',
              hintStyle: TextStyle(color: hintColor),
              prefixIcon: Icon(Icons.search, color: iconColor),
              border: InputBorder.none,
              suffixIcon: _searchController.text.isNotEmpty
                  ? IconButton(
                      icon: Icon(Icons.clear, color: iconColor),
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
              setState(() {
                _searchQuery = _sanitizeSearchInput(value);
                if (_searchQuery != value) {
                  final currentPosition =
                      _searchController.selection.baseOffset.clamp(0, _searchQuery.length);
                  _searchController.value = TextEditingValue(
                    text: _searchQuery,
                    selection: TextSelection.collapsed(offset: currentPosition),
                  );
                }
              });
            },
          ),
        ),
        actions: [
          IconButton(
            icon: Icon(
              Icons.filter_alt_outlined,
              color: _selectedTag != null ? colorScheme.primary : textColor,
            ),
            onPressed: _showTagFilterDialog,
            tooltip: 'Filter by tags',
          ),
          IconButton(
            icon: Icon(Icons.refresh, color: textColor),
            onPressed: () {
              _refreshEvents(showStatusOnSuccess: true);
            },
            tooltip: 'Refresh events',
          ),
        ],
      ),
      body: Column(
        children: [
          _buildStatusBanner(),
          Expanded(child: _buildBody()),
        ],
      ),
    );
  }

  Widget _buildStatusBanner() {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      child: _statusMessage == null
          ? const SizedBox.shrink()
          : Container(
              key: ValueKey<String>(_statusMessage!),
              width: double.infinity,
              color: (_statusColor ?? Colors.blue).withOpacity(0.12),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  if (_statusIcon != null)
                    Icon(
                      _statusIcon,
                      color: _statusColor ?? Colors.blue,
                      size: 18,
                    ),
                  if (_statusIcon != null) const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _statusMessage!,
                      style: TextStyle(
                        color: _statusColor ?? Colors.blue,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (!_statusPersistent)
                    IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      color: _statusColor ?? Colors.blue,
                      onPressed: _clearStatusMessage,
                      tooltip: 'Dismiss',
                    ),
                ],
              ),
            ),
    );
  }

  Widget _buildBody() {
    if (_isLoadingInitial && _eventsData.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_eventsData.isEmpty && !_isConnected) {
      return RefreshIndicator(
        onRefresh: () => _refreshEvents(showStatusOnSuccess: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.zero,
          children: [
            const SizedBox(height: 80),
            _buildNoConnectionMessage(),
          ],
        ),
      );
    }

    final filteredEvents = _filteredEventEntries();
    return _buildEventsList(filteredEvents);
  }

  Widget _buildEventsList(
    List<MapEntry<String, Map<String, dynamic>>> events,
  ) {
    if (events.isEmpty) {
      final hasSearchFilter = _searchQuery.isNotEmpty || _selectedTag != null;
      return RefreshIndicator(
        onRefresh: () => _refreshEvents(showStatusOnSuccess: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 80),
          children: [
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.event_busy,
                  size: 64,
                  color: Colors.grey,
                ),
                const SizedBox(height: 16),
                Text(
                  hasSearchFilter
                      ? 'No matching events found'
                      : 'No upcoming or ongoing events',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  hasSearchFilter
                      ? 'Try different search terms or filters'
                      : 'Check back later for new events',
                  style: const TextStyle(color: Colors.grey),
                  textAlign: TextAlign.center,
                ),
                if (hasSearchFilter)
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
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => _refreshEvents(showStatusOnSuccess: true),
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: events.length,
        padding: const EdgeInsets.all(10),
        itemBuilder: (context, index) {
          final event = events[index].value;

          final title = event['event_title'] ?? 'No Title';
          final description = event['event_description'] ?? 'No Description';
          final date = event['selected_date'] ?? 'No Date';
          final startTime = event['start_time'] ?? '';
          final endTime = event['end_time'] ?? '';
          final eventType = event['event_type'] ?? 'Event';
          final location = event['location'] ?? 'TBA';
          final imageUrl = event['image_url'] ?? '';

          String navigationTarget = location;
          final poiCatalog = [...campus_poi.defaultPOIs];
          final normalizedLocation = location.trim().toLowerCase();
          campus_poi.POI? matchedPOI;

          for (final poi in poiCatalog) {
            if (poi.name.toLowerCase() == normalizedLocation) {
              matchedPOI = poi;
              break;
            }
          }

          if (matchedPOI == null) {
            for (final poi in poiCatalog) {
              if (poi.id.toLowerCase() == normalizedLocation) {
                matchedPOI = poi;
                break;
              }
            }
          }

          if (matchedPOI == null) {
            for (final poi in poiCatalog) {
              final lowerName = poi.name.toLowerCase();
              if (lowerName.contains(normalizedLocation) ||
                  normalizedLocation.contains(lowerName)) {
                matchedPOI = poi;
                break;
              }
            }
          }

          if (matchedPOI != null) {
            navigationTarget = matchedPOI.name;
          }

          final displayLocation = navigationTarget;
          final timeRange =
              startTime.isNotEmpty && endTime.isNotEmpty ? '$startTime - $endTime' : 'Time TBA';
          final eventStatus = _getEventStatus(date, startTime, endTime);

          return GestureDetector(
            onTap: () async {
              final shouldNavigate = await showDialog<bool>(
                context: context,
                builder: (context) {
                  return AlertDialog(
                    title: const Text('Navigate to location?'),
                    content: Text(
                      'Do you want to navigate to "$displayLocation" on the campus map?',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(false),
                        child: const Text('Cancel'),
                      ),
                      ElevatedButton(
                        onPressed: () => Navigator.of(context).pop(true),
                        child: const Text('Navigate'),
                      ),
                    ],
                  );
                },
              );

              if (shouldNavigate == true) {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => OfflineMapScreen(
                      initialPoi: matchedPOI,
                      initialSearchQuery: matchedPOI == null ? displayLocation : null,
                      autoStartNavigation: matchedPOI != null,
                    ),
                  ),
                );
              }
            },
            child: Card(
              elevation: 4,
              margin: const EdgeInsets.only(bottom: 20),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: double.infinity,
                    height: 180,
                    child: imageUrl.isNotEmpty
                        ? _buildCorrectImageWidget(imageUrl, eventType)
                        : Image.asset(
                            'assets/default_image/pcuu.jpg',
                            fit: BoxFit.cover,
                            errorBuilder: (context, error, stackTrace) {
                              return _buildPlaceholder(eventType);
                            },
                          ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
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
                        Row(
                          children: [
                            const Icon(
                              Icons.calendar_today,
                              size: 16,
                              color: Colors.blue,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              date,
                              style: const TextStyle(color: Colors.black87),
                            ),
                            const SizedBox(width: 16),
                            const Icon(
                              Icons.access_time,
                              size: 16,
                              color: Colors.blue,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              timeRange,
                              style: const TextStyle(color: Colors.black87),
                            ),
                          ],
                        ),
                        if (location.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              const Icon(
                                Icons.location_on,
                                size: 16,
                                color: Colors.blue,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        displayLocation,
                                        style:
                                            const TextStyle(color: Colors.black87),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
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
            ),
          );
        },
      ),
    );
  }

  void _showTagFilterDialog() {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Filter by Event Type'),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView(
              shrinkWrap: true,
              children: [
                ListTile(
                  title: const Text('All Events'),
                  selected: _selectedTag == null,
                  onTap: () {
                    setState(() {
                      _selectedTag = null;
                    });
                    Navigator.pop(context);
                  },
                ),
                ..._allTags.map(
                  (tag) => ListTile(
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
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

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
              onPressed: () => _refreshEvents(showStatusOnSuccess: true),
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

  Widget _buildCorrectImageWidget(String imageUrl, String eventType) {
    if (imageUrl.startsWith('data:image')) {
      try {
        final commaIndex = imageUrl.indexOf(',');
        if (commaIndex != -1) {
          final base64String = imageUrl.substring(commaIndex + 1);
          return Image.memory(
            base64Decode(base64String),
            fit: BoxFit.cover,
            errorBuilder: (context, error, stackTrace) => _buildPlaceholder(eventType),
          );
        }
      } catch (_) {
        return _buildPlaceholder(eventType);
      }
    }

    if (imageUrl.startsWith('http://') || imageUrl.startsWith('https://')) {
      return Image.network(
        imageUrl,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) => _buildPlaceholder(eventType),
      );
    }

    if (imageUrl.startsWith('assets/')) {
      return Image.asset(
        imageUrl,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) => Image.asset(
          'assets/default_image/pcuu.jpg',
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) => _buildPlaceholder(eventType),
        ),
      );
    }

    return Image.asset(
      'assets/default_image/pcuu.jpg',
      fit: BoxFit.cover,
      errorBuilder: (context, error, stackTrace) => _buildPlaceholder(eventType),
    );
  }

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

  Widget _buildEventStatusBadge(String status) {
    late final Color badgeColor;
    late final String label;
    late final IconData icon;

    switch (status) {
      case 'upcoming':
        badgeColor = Colors.blue;
        label = 'Incoming';
        icon = Icons.update;
        break;
      case 'ongoing':
        badgeColor = Colors.green;
        label = 'Ongoing';
        icon = Icons.sync;
        break;
      default:
        return const SizedBox.shrink();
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

  String _getEventStatus(String dateStr, String startTimeStr, String endTimeStr) {
    try {
      final now = DateTime.now();

      if (dateStr.isEmpty || startTimeStr.isEmpty || endTimeStr.isEmpty) {
        return 'upcoming';
      }

      DateTime? eventDate;
      if (dateStr.contains('/')) {
        final parts = dateStr.split('/');
        if (parts.length == 3) {
          eventDate = DateTime(int.parse(parts[2]), int.parse(parts[0]), int.parse(parts[1]));
        }
      } else if (dateStr.contains('-')) {
        final parts = dateStr.split('-');
        if (parts.length == 3) {
          eventDate = DateTime(int.parse(parts[0]), int.parse(parts[1]), int.parse(parts[2]));
        }
      }

      if (eventDate == null) {
        return 'upcoming';
      }

      final eventStartTime = _parseTimeString(startTimeStr, eventDate);
      final eventEndTime = _parseTimeString(endTimeStr, eventDate);

      if (eventStartTime == null || eventEndTime == null) {
        return 'upcoming';
      }

      if (now.isBefore(eventStartTime)) {
        return 'upcoming';
      }
      if (now.isAfter(eventStartTime) && now.isBefore(eventEndTime)) {
        return 'ongoing';
      }
      return 'past';
    } catch (e) {
      debugPrint('Error determining event status: $e');
      return 'upcoming';
    }
  }

  DateTime? _parseTimeString(String timeStr, DateTime date) {
    final standardTimeRegExp = RegExp(r'(\d{1,2}):(\d{2})\s*(AM|PM)', caseSensitive: false);
    final match = standardTimeRegExp.firstMatch(timeStr);

    if (match != null) {
      var hour = int.parse(match.group(1)!);
      final minute = int.parse(match.group(2)!);
      final period = match.group(3)!.toUpperCase();

      if (period == 'PM' && hour < 12) {
        hour += 12;
      } else if (period == 'AM' && hour == 12) {
        hour = 0;
      }

      return DateTime(date.year, date.month, date.day, hour, minute);
    }

    final militaryTimeRegExp = RegExp(r'(\d{1,2}):(\d{2})');
    final militaryMatch = militaryTimeRegExp.firstMatch(timeStr);

    if (militaryMatch != null) {
      final hour = int.parse(militaryMatch.group(1)!);
      final minute = int.parse(militaryMatch.group(2)!);
      return DateTime(date.year, date.month, date.day, hour, minute);
    }

    return null;
  }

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

    return Colors.teal;
  }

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

    return Icons.event;
  }

  List<MapEntry<String, Map<String, dynamic>>> _filteredEventEntries() {
    final entries = _eventsData.entries
        .where((entry) => entry.value is Map)
        .map(
          (entry) => MapEntry(
            entry.key,
            Map<String, dynamic>.from(entry.value as Map),
          ),
        )
        .toList();

    var activeEvents = entries.where((entry) {
      final event = entry.value;
      final status = _getEventStatus(
        event['selected_date'] ?? '',
        event['start_time'] ?? '',
        event['end_time'] ?? '',
      );
      return status != 'past';
    }).toList();

    if (_searchQuery.isNotEmpty) {
      final sanitizedQuery = _sanitizeSearchInput(_searchQuery).toLowerCase();
      activeEvents = activeEvents.where((entry) {
        final event = entry.value;
        final title = (event['event_title']?.toString() ?? '').toLowerCase();
        final description = (event['event_description']?.toString() ?? '').toLowerCase();
        final location = (event['location']?.toString() ?? '').toLowerCase();
        return title.contains(sanitizedQuery) ||
            description.contains(sanitizedQuery) ||
            location.contains(sanitizedQuery);
      }).toList();
    }

    if (_selectedTag != null) {
      activeEvents = activeEvents.where((entry) {
        final event = entry.value;
        final eventType = (event['event_type'] ?? '').toString();
        return eventType == _selectedTag;
      }).toList();
    }

    activeEvents.sort((a, b) => _compareEvents(a.value, b.value));

    return activeEvents;
  }

  int _compareEvents(Map<dynamic, dynamic> eventA, Map<dynamic, dynamic> eventB) {
    final statusA = _getEventStatus(
      eventA['selected_date'] ?? '',
      eventA['start_time'] ?? '',
      eventA['end_time'] ?? '',
    );
    final statusB = _getEventStatus(
      eventB['selected_date'] ?? '',
      eventB['start_time'] ?? '',
      eventB['end_time'] ?? '',
    );

    if (statusA != statusB) {
      if (statusA == 'ongoing') return -1;
      if (statusB == 'ongoing') return 1;
      return statusA.compareTo(statusB);
    }

    try {
      final dateA = _parseEventDate(eventA['selected_date'] ?? '');
      final dateB = _parseEventDate(eventB['selected_date'] ?? '');

      if (dateA != null && dateB != null) {
        final dateComparison = dateA.compareTo(dateB);
        if (dateComparison != 0) {
          return dateComparison;
        }
      }

      final effectiveDate = dateA ?? dateB ?? DateTime.now();
      final startTimeA = _parseTimeString(eventA['start_time'] ?? '', effectiveDate);
      final startTimeB = _parseTimeString(eventB['start_time'] ?? '', effectiveDate);

      if (startTimeA != null && startTimeB != null) {
        final startComparison = startTimeA.compareTo(startTimeB);
        if (startComparison != 0) {
          return startComparison;
        }
      }

      final endTimeA = _parseTimeString(eventA['end_time'] ?? '', effectiveDate);
      final endTimeB = _parseTimeString(eventB['end_time'] ?? '', effectiveDate);

      if (endTimeA != null && endTimeB != null) {
        return endTimeA.compareTo(endTimeB);
      }
    } catch (e) {
      debugPrint('Error comparing events: $e');
    }

    return 0;
  }

  DateTime? _parseEventDate(String dateStr) {
    if (dateStr.isEmpty) {
      return null;
    }

    try {
      if (dateStr.contains('/')) {
        final parts = dateStr.split('/');
        if (parts.length != 3) return null;
        return DateTime(int.parse(parts[2]), int.parse(parts[0]), int.parse(parts[1]));
      } else if (dateStr.contains('-')) {
        final parts = dateStr.split('-');
        if (parts.length != 3) return null;
        return DateTime(int.parse(parts[0]), int.parse(parts[1]), int.parse(parts[2]));
      }
    } catch (e) {
      debugPrint('Error parsing date: $e');
    }

    return null;
  }

}
