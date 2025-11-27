import 'dart:io';
import 'package:flutter/material.dart';
import 'package:dio/dio.dart';
import 'package:archive/archive_io.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter/services.dart';

/// Bootstrap helper to copy any bundled sample hotspots into place once at startup (before runApp).
class _HotspotBootstrap {
  static bool _ran = false;
  static Future<void> ensureSampleHotspots() async {
    if (_ran) return;
    _ran = true;
    try {
      final docs = await getApplicationDocumentsDirectory();
      final floors = ['firstFloor', 'secondFloor', 'thirdFloor'];
      for (final floor in floors) {
        final dir = Directory('${docs.path}/StreetView/collegeBuilding/$floor');
        if (!await dir.exists()) continue; // not downloaded yet
        final target = File('${dir.path}/hotspots.json');
        if (await target.exists()) continue; // user already has one
        final asset = 'assets/hotspots/collegeBuilding/$floor/hotspots.json';
        try {
          final data = await rootBundle.loadString(asset);
          await target.create(recursive: true);
          await target.writeAsString(data);
          // ignore: avoid_print
          print('Seed hotspots.json installed for collegeBuilding/$floor');
        } catch (_) {
          // asset might not exist for this floor
        }
      }
    } catch (_) {
      // ignore silently; asset may not be bundled yet
    }
  }
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  _HotspotBootstrap.ensureSampleHotspots();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'StreetView Assets',
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: Colors.indigo,
        brightness: Brightness.light,
      ),
      home: const HomePage(),
    );
  }
}

/// Data model: each floor/section can have required + optional parts (full HTTPS URLs)
class FloorPackage {
  final String name; // folder name e.g. "firstFloor"
  final String title; // display title
  final String part1; // required zip (HTTPS URL)
  final String? part2; // optional zip (HTTPS URL)

  const FloorPackage({
    required this.name,
    required this.title,
    required this.part1,
    this.part2,
  });

  List<String> get parts => [part1, if (part2 != null) part2!];
}

/// Data model: a building with floors (manifest.json no longer used)
class BuildingPackage {
  final String name; // e.g. "collegeBuilding"
  final String title; // display title
  final List<FloorPackage> floors;
  final String? imageAsset; // e.g. assets/college.jpg
  final String? description; // optional blurb shown on the building card
  final List<RoomSeed>? seedRooms; // optional hardcoded rooms for this building

  const BuildingPackage({
    required this.name,
    required this.title,
    required this.floors,
    this.imageAsset,
    this.description,
    this.seedRooms,
  });
}

class RoomInfo {
  final String id; // e.g., "101"
  final String name; // e.g., "Room 101"
  final String floor; // e.g., "firstFloor"
  final String buildingName; // e.g., "collegeBuilding"
  final String buildingTitle; // e.g., "College Building"
  const RoomInfo({
    required this.id,
    required this.name,
    required this.floor,
    required this.buildingName,
    required this.buildingTitle,
  });
}

// Lightweight seed for rooms defined in code (fallback when manifest has none)
class RoomSeed {
  final String id;
  final String name;
  final String floor; // should match a FloorPackage.name
  const RoomSeed({required this.id, required this.name, required this.floor});
}

class HomePage extends StatefulWidget {
  final String? initialBuildingName; // Provided by map deep-link to auto-open
  const HomePage({super.key, this.initialBuildingName});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  static const platform = MethodChannel('streetview_channel');
  StateSetter?
  _progressDialogSet; // to rebuild the progress dialog while downloading

  // Buildings configuration (add more buildings as you upload)
  static const List<BuildingPackage> buildings = [
    BuildingPackage(
      name: "collegeBuilding",
      title: "College Building",
      floors: [
        FloorPackage(
          name: "firstFloor",
          title: "First Floor",
          part1:
              "https://pub-839651d350214453b7c7880cd7715f67.r2.dev/zips/collegeBuilding/firstFloor.zip",
        ),
        FloorPackage(
          name: "secondFloor",
          title: "Second Floor",
          part1:
              "https://pub-839651d350214453b7c7880cd7715f67.r2.dev/zips/collegeBuilding/secondFloor.zip",
        ),
        FloorPackage(
          name: "thirdFloor",
          title: "Third Floor",
          part1:
              "https://pub-839651d350214453b7c7880cd7715f67.r2.dev/zips/collegeBuilding/thirdFloor.zip",
        ),
      ],
      // TODO: Set your building header image here (stored under assets/)
      imageAsset: "assets/college.jpg",
      description: "Main Building for College Students",
    ),
    // Add more buildings below by copying the block above and changing name/title/URLs
    BuildingPackage(
      name: "jhsBuilding",
      title: "Junior High School Building",
      floors: [
        FloorPackage(
          name: "firstFloor",
          title: "First Floor",
          part1:
              "https://pub-839651d350214453b7c7880cd7715f67.r2.dev/zips/jhs/firstFloor.zip",
        ),
        FloorPackage(
          name: "secondFloor",
          title: "Second Floor",
          part1:
              "https://pub-839651d350214453b7c7880cd7715f67.r2.dev/zips/jhs/secondFloor.zip",
        ),
        FloorPackage(
          name: "thirdFloor",
          title: "Third Floor",
          part1:
              "https://pub-839651d350214453b7c7880cd7715f67.r2.dev/zips/jhs/thirdFloor.zip",
        ),
      ],
      // TODO: Set your building header image here (stored under assets/)
      imageAsset: "assets/jhs.jpg",
      description:
          "Main Building for Junior High School Courses and Administration",
    ),
    BuildingPackage(
      name: "newAcadBuilding",
      title: "New Academic Building 1",
      floors: [
        FloorPackage(
          name: "underGround",
          title: "Underground Floor",
          part1:
              "https://pub-839651d350214453b7c7880cd7715f67.r2.dev/zips/nab/underGround.zip",
        ),
        FloorPackage(
          name: "firstFloor",
          title: "First Floor",
          part1:
              "https://pub-839651d350214453b7c7880cd7715f67.r2.dev/zips/nab/firstFloor.zip",
        ),
        FloorPackage(
          name: "secondFloor",
          title: "Second Floor",
          part1:
              "https://pub-839651d350214453b7c7880cd7715f67.r2.dev/zips/nab/secondFloor.zip",
        ),
        FloorPackage(
          name: "thirdFloor",
          title: "Third Floor",
          part1:
              "https://pub-839651d350214453b7c7880cd7715f67.r2.dev/zips/nab/thirdFloor.zip",
        ),
        FloorPackage(
          name: "fourthFloor",
          title: "Fourth Floor",
          part1:
              "https://pub-839651d350214453b7c7880cd7715f67.r2.dev/zips/nab/fourthFloor.zip",
        ),
        FloorPackage(
          name: "fifthFloor",
          title: "Fifth Floor",
          part1:
              "https://pub-839651d350214453b7c7880cd7715f67.r2.dev/zips/nab/fifthFloor.zip",
        ),
        FloorPackage(
          name: "sixthFloor",
          title: "Sixth Floor",
          part1:
              "https://pub-839651d350214453b7c7880cd7715f67.r2.dev/zips/nab/sixthFloor.zip",
        ),
        FloorPackage(
          name: "seventhFloor",
          title: "Seventh Floor",
          part1:
              "https://pub-839651d350214453b7c7880cd7715f67.r2.dev/zips/nab/seventhFloor.zip",
        ),
      ],
      // TODO: Set your building header image here (stored under assets/)
      imageAsset: "assets/new_academic.jpg",
      description: "Main building for College and Senior Highschool Students",
    ),
    BuildingPackage(
      name: "shsBuilding",
      title: "Senior High School Building",
      floors: [
        FloorPackage(
          name: "firstFloor",
          title: "First Floor",
          part1:
              "https://pub-839651d350214453b7c7880cd7715f67.r2.dev/zips/shs/firstFloor.zip",
        ),
      ],
      // TODO: Set your building header image here (stored under assets/)
      imageAsset: "assets/shs.jpg",
      description:
          "Main building for senior high school courses and administration",
    ),
    BuildingPackage(
      name: "elemBuilding",
      title: "Elementary Building",
      floors: [
        FloorPackage(
          name: "firstFloor",
          title: "First Floor",
          part1:
              "https://pub-839651d350214453b7c7880cd7715f67.r2.dev/zips/elem/firstFloor.zip",
        ),
        FloorPackage(
          name: "secondFloor",
          title: "Second Floor",
          part1:
              "https://pub-839651d350214453b7c7880cd7715f67.r2.dev/zips/elem/secondFloor.zip",
        ),
      ],
      // TODO: Set your building header image here (stored under assets/)
      imageAsset: "assets/elementary.jpg",
      description: "Main Building for Elementary Students",
    ),
  ];

  bool _busy = false;
  double _progress = 0.0;
  String? _currentTask;
  String? _activeBuilding; // name of building being processed
  bool _progressDialogOpen = false;
  String _searchQuery = '';
  final TextEditingController _searchCtrl = TextEditingController();
  List<RoomInfo>? _allRoomsIndex; // loaded on first search

  Future<int> _getFreeBytes() async {
    try {
      final val = await platform.invokeMethod('getFreeBytes');
      if (val is int) return val;
      if (val is double) return val.toInt();
      return 0;
    } catch (_) {
      return 0;
    }
  }

  Future<String> _appDirPath() async {
    final dir = await getApplicationDocumentsDirectory();
    return dir.path;
  }

  Future<String> _streetViewRoot() async {
    final base = await _appDirPath();
    final root = Directory("$base/StreetView");
    if (!await root.exists()) {
      await root.create(recursive: true);
    }
    return root.path;
  }

  // For early testing: copy bundled hotspots.json (if present) into internal storage if user hasn't downloaded ZIP yet.
  Future<void> copySampleHotspotsIfMissing(
    String buildingName,
    String floorName,
  ) async {
    try {
      final root = await _streetViewRoot();
      final destDir = Directory("$root/$buildingName/$floorName");
      if (!await destDir.exists()) {
        return; // floor folder appears only after download; skip
      }
      final destFile = File("${destDir.path}/hotspots.json");
      if (await destFile.exists()) return; // already have
      final assetPath =
          'assets/hotspots/$buildingName/$floorName/hotspots.json';
      final data = await rootBundle.loadString(assetPath);
      await destFile.writeAsString(data);
      debugPrint('Sample hotspots copied for $buildingName/$floorName');
    } catch (_) {
      // silently ignore if asset missing
    }
  }

  Future<List<RoomInfo>> _loadRoomsForBuilding(BuildingPackage building) async {
    // manifest.json is no longer used; discover rooms by scanning image files per floor,
    // and optionally include any seedRooms provided in code.
    final root = await _streetViewRoot();
    final results = <RoomInfo>[];

    // Scan floors for image files and create RoomInfo entries
    const exts = {'.jpg', '.jpeg', '.png', '.webp'};
    for (final f in building.floors) {
      final dir = Directory("$root/${building.name}/${f.name}");
      if (!await dir.exists()) continue;
      await for (final ent in dir.list()) {
        if (ent is File) {
          final name =
              ent.uri.pathSegments.isEmpty ? '' : ent.uri.pathSegments.last;
          final dot = name.lastIndexOf('.');
          final ext = dot >= 0 ? name.substring(dot).toLowerCase() : '';
          if (ext.isEmpty || !exts.contains(ext)) continue;
          final id = dot > 0 ? name.substring(0, dot) : name;
          results.add(
            RoomInfo(
              id: id,
              name: id,
              floor: f.name,
              buildingName: building.name,
              buildingTitle: building.title,
            ),
          );
        }
      }
    }

    // Add seed rooms if specified
    if (building.seedRooms != null && building.seedRooms!.isNotEmpty) {
      for (final s in building.seedRooms!) {
        results.add(
          RoomInfo(
            id: s.id,
            name: s.name,
            floor: s.floor,
            buildingName: building.name,
            buildingTitle: building.title,
          ),
        );
      }
    }

    return results;
  }

  // ignore: unused_element
  Future<void> _ensureRoomsIndex() async {
    if (_allRoomsIndex != null) return;
    final list = <RoomInfo>[];
    for (final b in buildings) {
      final rooms = await _loadRoomsForBuilding(b);
      list.addAll(rooms);
    }
    setState(() => _allRoomsIndex = list);
  }

  // ---------- Download helpers (HEAD preflight, resume, ZIP validation) ----------

  // Check first bytes for ZIP signatures
  bool _looksLikeZip(List<int> bytes) {
    if (bytes.length < 4) return false;
    // ZIP local file header: 50 4B 03 04
    // Empty archive EOCD:    50 4B 05 06
    // Spanned archive:       50 4B 07 08
    final b0 = bytes[0], b1 = bytes[1];
    return b0 == 0x50 && b1 == 0x4B;
  }

  // (Removed Google Drive interstitial detection; R2 returns proper binaries for public objects.)

  Future<void> _downloadZipWithChecks({
    required Dio dio,
    required String url, // full HTTPS URL to the ZIP
    required String zipPath,
    required String labelForUI,
  }) async {
    if (!(url.startsWith('http://') || url.startsWith('https://'))) {
      throw Exception('Invalid URL for $labelForUI');
    }

    // Preflight HEAD to know size (if server supports it)
    int? totalBytes;
    try {
      final head = await dio.head(
        url,
        options: Options(
          followRedirects: true,
          validateStatus: (s) => s != null && s < 400,
        ),
      );
      final len = head.headers.value('content-length');
      if (len != null) totalBytes = int.tryParse(len);
    } catch (_) {}

    // Free space check (only if we know size)
    if (totalBytes != null) {
      final free = await _getFreeBytes();
      // leave 100MB safety headroom
      const safety = 100 * 1024 * 1024;
      if (free < totalBytes + safety) {
        throw Exception(
          "Not enough free space. Need ~${(totalBytes / (1024 * 1024)).toStringAsFixed(0)}MB",
        );
      }
    }

    // Resumable download with Range support
    final file = File(zipPath);
    int downloaded = 0;
    if (await file.exists()) {
      downloaded = await file.length();
    } else {
      await file.parent.create(recursive: true);
    }

    final sink = file.openWrite(mode: FileMode.append);
    try {
      final resp = await dio.get<ResponseBody>(
        url,
        options: Options(
          responseType: ResponseType.stream,
          followRedirects: true,
          validateStatus: (code) => code != null && code < 400,
          headers: {
            'User-Agent': 'Mozilla/5.0',
            'Accept': '*/*',
            if (downloaded > 0) 'Range': 'bytes=$downloaded-',
          },
        ),
      );

      final stream = resp.data!.stream;
      int received = downloaded;
      final respLenStr = resp.headers.value('content-length');
      final respLen = respLenStr != null ? int.tryParse(respLenStr) : null;
      final contentLength =
          totalBytes ?? (respLen != null ? downloaded + respLen : 0);

      await for (final chunk in stream) {
        received += chunk.length;
        sink.add(chunk);
        if (contentLength > 0) {
          setState(() {
            _progress = received / contentLength;
            _currentTask =
                "$labelForUI ${(_progress * 100).toStringAsFixed(0)}%";
          });
          // also rebuild the progress dialog if shown
          _progressDialogSet?.call(() {});
        }
      }
    } finally {
      await sink.close();
    }

    // 'file' already refers to the downloaded file
    if (!await file.exists()) {
      throw Exception("$labelForUI failed: ZIP file not created.");
    }
    final bytes = await file.readAsBytes();
    if (!_looksLikeZip(bytes)) {
      throw Exception("$labelForUI failed: Downloaded content is not a ZIP.");
    }
  }

  Future<void> _safeUnzip({
    required String zipPath,
    required String outDir,
    required String labelForUI,
  }) async {
    try {
      final bytes = await File(zipPath).readAsBytes();
      final archive = ZipDecoder().decodeBytes(bytes);

      for (final file in archive) {
        final filePath = "$outDir/${file.name}";
        if (file.isFile) {
          File(filePath)
            ..createSync(recursive: true)
            ..writeAsBytesSync(file.content as List<int>);
        } else {
          Directory(filePath).createSync(recursive: true);
        }
      }
    } on Exception catch (e) {
      // Typical error message is "could not find the end of central directory record"
      throw Exception("$labelForUI unzip failed: $e");
    } finally {
      // cleanup zip always
      try {
        final f = File(zipPath);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
  }

  // ------------------------------------------------------

  Future<void> _downloadAndExtractFloor(
    String buildingName,
    FloorPackage floor,
  ) async {
    final root = await _streetViewRoot();
    final outDir = "$root/$buildingName/${floor.name}";
    await Directory(outDir).create(recursive: true);

    final dio = Dio();
    final parts = floor.parts;

    for (int i = 0; i < parts.length; i++) {
      final fileId = parts[i];
      final zipPath = "$root/${buildingName}_${floor.name}_part${i + 1}.zip";
      final partLabel = "${floor.title} (part ${i + 1}/${parts.length})";

      // 🔒 Download with ZIP/HTML checks
      await _downloadZipWithChecks(
        dio: dio,
        url: fileId,
        zipPath: zipPath,
        labelForUI: partLabel,
      );

      // 🔓 Safe unzip with clear errors
      await _safeUnzip(zipPath: zipPath, outDir: outDir, labelForUI: partLabel);
    }

    // ✅ Check if at least one file exists inside the floor folder
    final contents = await Directory(outDir).list().toList();
    if (contents.isEmpty) {
      throw Exception("${floor.title} failed: No files extracted!");
    }

    // After successful extraction, seed sample hotspots (if bundled) for this floor.
    await copySampleHotspotsIfMissing(buildingName, floor.name);
  }

  // (Manifest download removed)

  // 🔎 Post-download checker: verifies folders/files exist
  Future<String> _verifyBuildingLayout(BuildingPackage building) async {
    final rootPath = await _streetViewRoot();
    final buildingDir = Directory("$rootPath/${building.name}");
    if (!await buildingDir.exists()) return "${building.title} folder missing";

    final issues = <String>[];

    for (final f in building.floors) {
      final dir = Directory("${buildingDir.path}/${f.name}");
      if (!await dir.exists()) {
        issues.add("${f.title} folder missing");
        continue;
      }
      final items = await dir.list().toList();
      if (items.isEmpty) {
        issues.add("${f.title} folder is empty");
      }
    }

    if (issues.isEmpty) {
      return "OK";
    } else {
      return issues.join(" • ");
    }
  }

  Future<void> _downloadBuilding(BuildingPackage building) async {
    try {
      setState(() {
        _busy = true;
        _progress = 0.0;
        _currentTask = "Starting…";
        _activeBuilding = building.name;
      });

      final root = await _streetViewRoot();
      final buildingDir = "$root/${building.name}";
      await Directory(buildingDir).create(recursive: true);

      // then all floors for this building
      for (final floor in building.floors) {
        await _downloadAndExtractFloor(building.name, floor);
      }

      // 🔎 Verify structure & show result
      final result = await _verifyBuildingLayout(building);
      if (!mounted) return;
      if (result == "OK") {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("${building.title} downloaded ✔")),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Downloaded with issues: $result")),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text("Error: $e")));
    } finally {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _currentTask = null;
        _activeBuilding = null;
      });
      // close any progress dialog if open
      if (_progressDialogOpen) {
        Navigator.of(context, rootNavigator: true).pop();
        _progressDialogOpen = false;
      }
      _progressDialogSet = null;
    }
  }

  Future<bool> _isBuildingReady(BuildingPackage building) async {
    final result = await _verifyBuildingLayout(building);
    return result == "OK";
  }

  Future<void> _promptAndMaybeDownload(BuildingPackage building) async {
    final ready = await _isBuildingReady(building);
    if (ready) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("${building.title} assets are present.")),
      );
      return;
    }

    final proceed = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: const Text('Assets not found'),
            content: Text(
              'You have not downloaded the images for ${building.title}. Download to continue.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Download'),
              ),
            ],
          ),
    );

    if (proceed != true) return;

    // Show a progress dialog and start downloading
    // The dialog will rebuild via _progressDialogSet when _progress/_currentTask change
    // ignore: use_build_context_synchronously
    _progressDialogOpen = true;
    showDialog(
      context: context,
      useRootNavigator: true,
      barrierDismissible: false,
      builder:
          (context) => StatefulBuilder(
            builder: (context, setState) {
              _progressDialogSet = setState;
              return AlertDialog(
                title: Text('Downloading ${building.title}'),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LinearProgressIndicator(
                      value: _progress == 0 ? null : _progress,
                    ),
                    const SizedBox(height: 8),
                    Text(_currentTask ?? 'Starting…'),
                  ],
                ),
              );
            },
          ),
    );

    await _downloadBuilding(building);

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${building.title} download complete.')),
    );
  }

  // Try to resolve an actual panorama filename for a room by probing the floor folder
  Future<String?> _resolveImageFilename({
    required String building,
    required String floor,
    required String id,
  }) async {
    final root = await _streetViewRoot();
    final dir = Directory("$root/$building/$floor");
    if (!await dir.exists()) return null;

    // Preferred extensions
    const exts = ["jpg", "jpeg", "png", "webp"];

    // 1) Direct file with common extensions
    for (final ext in exts) {
      final f = File("${dir.path}/$id.$ext");
      if (await f.exists()) return "$id.$ext";
    }

    // 2) If id already includes an extension
    final direct = File("${dir.path}/$id");
    if (await direct.exists()) {
      final name =
          direct.uri.pathSegments.isNotEmpty
              ? direct.uri.pathSegments.last
              : id;
      return name;
    }

    // 3) Scan folder and match base name (case-insensitive)
    final lcId = id.toLowerCase();
    await for (final ent in dir.list()) {
      if (ent is File) {
        final name =
            ent.uri.pathSegments.isNotEmpty ? ent.uri.pathSegments.last : null;
        if (name == null) continue;
        final dot = name.lastIndexOf('.');
        final base = dot > 0 ? name.substring(0, dot) : name;
        if (base.toLowerCase() == lcId) {
          return name; // return filename only
        }
      }
    }
    return null;
  }

  // ignore: unused_element
  Future<void> _openRoom(RoomInfo room) async {
    final b = buildings.firstWhere(
      (bb) => bb.name == room.buildingName,
      orElse: () => buildings.first,
    );
    await _promptAndMaybeDownload(b);
    final ready = await _isBuildingReady(b);
    if (!ready || !mounted) return;

    try {
      await platform.invokeMethod('openRoom', {
        'building': room.buildingName,
        'floor': room.floor,
        // Pass blank to start at first image; when mappings are ready, we’ll pass the specific filename
        'image':
            await _resolveImageFilename(
              building: room.buildingName,
              floor: room.floor,
              id: room.id,
            ) ??
            "",
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Failed to open viewer: $e')));
    }
  }

  void _onSearchChanged(String v) async {
    setState(() => _searchQuery = v.trim());
  }

  // ----- Direct-open helpers: open first image of first floor -----
  FloorPackage _pickFirstFloor(BuildingPackage b) {
    // Prefer an explicitly named "firstFloor"; otherwise, the first listed
    final firstIdx = b.floors.indexWhere(
      (f) => f.name.toLowerCase() == 'firstfloor',
    );
    return firstIdx >= 0 ? b.floors[firstIdx] : b.floors.first;
  }

  @override
  void initState() {
    super.initState();
    // Proactively remove any previously downloaded Outside assets for privacy
    _removeOutsideFolderIfExists();
    // If launched with an initial building deep link, defer opening until first frame
    if (widget.initialBuildingName != null &&
        widget.initialBuildingName!.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _openInitialIfProvided(widget.initialBuildingName!);
      });
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _openInitialIfProvided(String buildingName) async {
    // Multi-floor buildings are defined in the static buildings list
    try {
      final b = buildings.firstWhere(
        (bb) => bb.name == buildingName,
        orElse:
            () => buildings.firstWhere(
              (bb) => bb.name == 'collegeBuilding',
              orElse: () => buildings.first,
            ),
      );
      await _openBuildingAtFirstFloor(b);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not open building: $e')));
    }
  }

  Future<void> _removeOutsideFolderIfExists() async {
    try {
      final root = await _streetViewRoot();
      final dir = Directory("$root/collegeBuilding/outside");
      if (await dir.exists()) {
        await dir.delete(recursive: true);
        debugPrint('Removed outside folder: ${dir.path}');
      }
    } catch (e) {
      debugPrint('Outside cleanup skipped: $e');
    }
  }

  Future<String?> _firstImageInFloor(String building, String floor) async {
    final root = await _streetViewRoot();
    final dir = Directory("$root/$building/$floor");
    if (!await dir.exists()) return null;
    final allowed = {'.jpg', '.jpeg', '.png', '.webp'};
    final files = <File>[];
    await for (final e in dir.list()) {
      if (e is File) {
        final name = e.uri.pathSegments.isEmpty ? '' : e.uri.pathSegments.last;
        final dot = name.lastIndexOf('.');
        if (dot > 0 && allowed.contains(name.substring(dot).toLowerCase())) {
          files.add(e);
        }
      }
    }
    if (files.isEmpty) return null;
    files.sort(
      (a, b) => a.uri.pathSegments.last.toLowerCase().compareTo(
        b.uri.pathSegments.last.toLowerCase(),
      ),
    );
    return files.first.uri.pathSegments.last;
  }

  Future<void> _openBuildingAtFirstFloor(BuildingPackage b) async {
    await _promptAndMaybeDownload(b);
    final ready = await _isBuildingReady(b);
    if (!ready) return;
    final floor = _pickFirstFloor(b);
    final firstImage = await _firstImageInFloor(b.name, floor.name) ?? "";
    try {
      await platform.invokeMethod('openRoom', {
        'building': b.name,
        'floor': floor.name,
        'image': firstImage,
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Failed to open viewer: $e')));
    }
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
    return Scaffold(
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
            onChanged: _onSearchChanged,
            style: TextStyle(color: searchTextColor),
            cursorColor: colorScheme.primary,
            decoration: InputDecoration(
              hintText: 'Search buildings',
              hintStyle: TextStyle(color: searchHintColor),
              prefixIcon: Icon(Icons.search, color: searchIconColor),
              suffixIcon:
                  _searchQuery.isEmpty
                      ? null
                      : IconButton(
                        icon: Icon(Icons.clear, color: searchIconColor),
                        onPressed: () {
                          _searchCtrl.clear();
                          _onSearchChanged('');
                        },
                      ),
              border: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
            ),
          ),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child:
                _searchQuery.isEmpty
                    ? ListView.separated(
                      padding: const EdgeInsets.all(16),
                      physics: const BouncingScrollPhysics(),
                      itemCount: buildings.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 12),
                      itemBuilder: (context, i) {
                        final b = buildings[i];
                        return _BuildingCard(
                          building: b,
                          onTap:
                              _busy
                                  ? null
                                  : () async {
                                    await _openBuildingAtFirstFloor(b);
                                  },
                          active: _activeBuilding == b.name,
                        );
                      },
                    )
                    : Builder(
                      builder: (context) {
                        final matches =
                            buildings
                                .where(
                                  (b) => b.title.toLowerCase().contains(
                                    _searchQuery.toLowerCase(),
                                  ),
                                )
                                .toList();
                        if (matches.isEmpty) {
                          return const Center(
                            child: Text('No matching buildings'),
                          );
                        }
                        return ListView.separated(
                          padding: const EdgeInsets.all(16),
                          physics: const BouncingScrollPhysics(),
                          itemCount: matches.length,
                          separatorBuilder:
                              (_, __) => const SizedBox(height: 12),
                          itemBuilder: (context, i) {
                            final b = matches[i];
                            return _BuildingCard(
                              building: b,
                              onTap:
                                  _busy
                                      ? null
                                      : () async {
                                        await _openBuildingAtFirstFloor(b);
                                      },
                              active: _activeBuilding == b.name,
                            );
                          },
                        );
                      },
                    ),
          ),
        ],
      ),
    );
  }
}

// Simple building card UI (clickable)
class _BuildingCard extends StatelessWidget {
  final BuildingPackage building;
  final VoidCallback? onTap;
  final bool active;

  const _BuildingCard({
    required this.building,
    required this.onTap,
    required this.active,
  });

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).colorScheme.surface;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Ink(
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.06),
              blurRadius: 12,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Image banner
            ClipRRect(
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(16),
                topRight: Radius.circular(16),
              ),
              child: _BuildingHeaderImage(assetPath: building.imageAsset),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    building.title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 20,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Icon(Icons.apartment, size: 18),
                      const SizedBox(width: 6),
                      Text("${building.floors.length} floors"),
                      if (active) ...[
                        const SizedBox(width: 12),
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ],
                    ],
                  ),
                  if ((building.description ?? '').isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      building.description!,
                      style: TextStyle(
                        color: Theme.of(
                          context,
                        ).textTheme.bodyMedium?.color?.withOpacity(0.9),
                      ),
                    ),
                  ],
                  const SizedBox(height: 4),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BuildingHeaderImage extends StatelessWidget {
  final String? assetPath; // e.g., assets/college.jpg
  const _BuildingHeaderImage({this.assetPath});

  @override
  Widget build(BuildContext context) {
    Widget child;
    if (assetPath != null) {
      child = Image.asset(
        assetPath!,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _placeholder(),
      );
    } else {
      child = _placeholder();
    }

    return AspectRatio(aspectRatio: 16 / 9, child: child);
  }

  Widget _placeholder() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFFEEF2FF), Color(0xFFE0E7FF)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: const Center(
        child: Icon(Icons.landscape, size: 48, color: Color(0xFF64748B)),
      ),
    );
  }
}

// Grid of rooms across all buildings filtered by query
// ignore: unused_element
class _RoomsSearchList extends StatelessWidget {
  final List<RoomInfo> results;
  final void Function(RoomInfo) onTapRoom;
  const _RoomsSearchList({required this.results, required this.onTapRoom});

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: results.length,
      itemBuilder: (context, index) {
        final room = results[index];
        return Card(
          margin: const EdgeInsets.only(bottom: 12),
          elevation: 2,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          child: ListTile(
            contentPadding: const EdgeInsets.all(16),
            title: Text(
              room.name,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 4),
                Text('🏢 Floor: ${room.floor}'),
                Text('📍 ${room.buildingTitle}'),
              ],
            ),
            leading: const CircleAvatar(child: Icon(Icons.meeting_room)),
            onTap: () => onTapRoom(room),
          ),
        );
      },
    );
  }
}

class _RoomTile extends StatelessWidget {
  final RoomInfo room;
  final VoidCallback onTap;
  const _RoomTile({required this.room, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).colorScheme.surfaceContainerHighest;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Ink(
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(room.name, style: Theme.of(context).textTheme.titleMedium),
              const Spacer(),
              Text(
                room.buildingTitle,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              Text(
                'Floor: ${room.floor}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// Building rooms page with its own search and grid
class BuildingRoomsPage extends StatefulWidget {
  final BuildingPackage building;
  final Future<void> Function() ensureReady; // will prompt/download if needed
  final Future<List<RoomInfo>> Function() loadRooms;
  final void Function(RoomInfo) openRoom;
  const BuildingRoomsPage({
    super.key,
    required this.building,
    required this.ensureReady,
    required this.loadRooms,
    required this.openRoom,
  });

  @override
  State<BuildingRoomsPage> createState() => _BuildingRoomsPageState();
}

class _BuildingRoomsPageState extends State<BuildingRoomsPage> {
  String _query = '';
  late Future<List<RoomInfo>> _roomsFuture;

  @override
  void initState() {
    super.initState();
    _roomsFuture = widget.loadRooms();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.building.title)),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: TextField(
              onChanged: (v) => setState(() => _query = v.trim()),
              decoration: InputDecoration(
                hintText: 'Search rooms in ${widget.building.title}',
                prefixIcon: const Icon(Icons.search),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
              ),
            ),
          ),
          Expanded(
            child: FutureBuilder<List<RoomInfo>>(
              future: _roomsFuture,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                final rooms =
                    (snap.data ?? const <RoomInfo>[])
                        .where(
                          (r) =>
                              _query.isEmpty ||
                              r.name.toLowerCase().contains(
                                _query.toLowerCase(),
                              ),
                        )
                        .toList();
                if (rooms.isEmpty) {
                  return const Center(child: Text('No rooms found.'));
                }
                return Padding(
                  padding: const EdgeInsets.all(16),
                  child: GridView.builder(
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          mainAxisSpacing: 12,
                          crossAxisSpacing: 12,
                          childAspectRatio: 1.6,
                        ),
                    itemCount: rooms.length,
                    itemBuilder: (context, i) {
                      final room = rooms[i];
                      return _RoomTile(
                        room: room,
                        onTap: () async {
                          widget.openRoom(room);
                        },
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
