import 'package:flutter/material.dart';
import 'street_view_user_ui.dart' as svui;

/// Wrapper page used by the app’s navigation to present the user-provided Street View UI.
/// This keeps the provided code verbatim in `street_view_user_ui.dart` without exposing its
/// MyApp/main symbols to the rest of the app, avoiding any naming conflicts.
class StreetViewPage extends StatelessWidget {
  final String? initialBuildingName; // e.g. "collegeBuilding" or "jhsBuilding"
  const StreetViewPage({super.key, this.initialBuildingName});

  @override
  Widget build(BuildContext context) {
    return svui.HomePage(initialBuildingName: initialBuildingName);
  }
}
/*
import 'dart:async';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class StreetViewPage extends StatefulWidget {
  const StreetViewPage({super.key});

  @override
  State<StreetViewPage> createState() => _StreetViewPageState();
}

class _StreetViewPageState extends State<StreetViewPage> {
  static const _channel = MethodChannel('streetview_channel');

  // TODO: Replace the URLs with your actual ZIP endpoints per floor.
  // Expected content: images (.jpg/.png/...) inside the ZIP; they will be extracted to
  //   app_flutter/StreetView/<building>/<floor>/
  static const String _zipBaseUrl = 'https://example.com/pcu-streetview';

  // Canonical IDs expected by the native viewer and WebViewActivity.
  final List<_BuildingDef> _buildings = [
    _BuildingDef(
      id: 'collegeBuilding',
      title: 'College Building',
      bannerAsset: 'assets/building_images/college.jpg',
      floors: [
        _FloorDef(id: 'firstFloor', title: 'First Floor', url: '$_zipBaseUrl/college_firstFloor.zip'),
        _FloorDef(id: 'secondFloor', title: 'Second Floor', url: '$_zipBaseUrl/college_secondFloor.zip'),
        _FloorDef(id: 'thirdFloor', title: 'Third Floor', url: '$_zipBaseUrl/college_thirdFloor.zip'),
        _FloorDef(id: 'fourthFloor', title: 'Fourth Floor', url: '$_zipBaseUrl/college_fourthFloor.zip'),
        _FloorDef(id: 'fifthFloor', title: 'Fifth Floor', url: '$_zipBaseUrl/college_fifthFloor.zip'),
        _FloorDef(id: 'sixthFloor', title: 'Sixth Floor', url: '$_zipBaseUrl/college_sixthFloor.zip'),
      ],
    ),
    _BuildingDef(
      id: 'seniorHighBuilding',
      title: 'Senior High',
      bannerAsset: 'assets/building_images/shs.jpg',
      floors: [
        _FloorDef(id: 'firstFloor', title: 'First Floor', url: '$_zipBaseUrl/shs_firstFloor.zip'),
        _FloorDef(id: 'secondFloor', title: 'Second Floor', url: '$_zipBaseUrl/shs_secondFloor.zip'),
        _FloorDef(id: 'thirdFloor', title: 'Third Floor', url: '$_zipBaseUrl/shs_thirdFloor.zip'),
        _FloorDef(id: 'fourthFloor', title: 'Fourth Floor', url: '$_zipBaseUrl/shs_fourthFloor.zip'),
      ],
    ),
    _BuildingDef(
      id: 'juniorHighBuilding',
      title: 'Junior High',
      bannerAsset: 'assets/building_images/jhs.jpg',
      floors: [
        _FloorDef(id: 'firstFloor', title: 'First Floor', url: '$_zipBaseUrl/jhs_firstFloor.zip'),
        _FloorDef(id: 'secondFloor', title: 'Second Floor', url: '$_zipBaseUrl/jhs_secondFloor.zip'),
        _FloorDef(id: 'thirdFloor', title: 'Third Floor', url: '$_zipBaseUrl/jhs_thirdFloor.zip'),
      ],
    ),
    _BuildingDef(
      id: 'newAcademicBuilding',
      title: 'New Academic',
      bannerAsset: 'assets/building_images/new_academic.jpg',
      floors: [
        _FloorDef(id: 'firstFloor', title: 'First Floor', url: '$_zipBaseUrl/nab_firstFloor.zip'),
        _FloorDef(id: 'secondFloor', title: 'Second Floor', url: '$_zipBaseUrl/nab_secondFloor.zip'),
        _FloorDef(id: 'thirdFloor', title: 'Third Floor', url: '$_zipBaseUrl/nab_thirdFloor.zip'),
        _FloorDef(id: 'fourthFloor', title: 'Fourth Floor', url: '$_zipBaseUrl/nab_fourthFloor.zip'),
        _FloorDef(id: 'fifthFloor', title: 'Fifth Floor', url: '$_zipBaseUrl/nab_fifthFloor.zip'),
        _FloorDef(id: 'sixthFloor', title: 'Sixth Floor', url: '$_zipBaseUrl/nab_sixthFloor.zip'),
      ],
    ),
    _BuildingDef(
      id: 'elementaryBuilding',
      title: 'Elementary',
      bannerAsset: 'assets/building_images/elementary.jpg',
      floors: [
        _FloorDef(id: 'firstFloor', title: 'First Floor', url: '$_zipBaseUrl/elem_firstFloor.zip'),
        _FloorDef(id: 'secondFloor', title: 'Second Floor', url: '$_zipBaseUrl/elem_secondFloor.zip'),
      ],
    ),
  ];

  int? _freeBytes;
  // No persistent error field; show transient snackbars for failures.
  bool _busy = false;
  final Dio _dio = Dio(BaseOptions(connectTimeout: const Duration(seconds: 20), receiveTimeout: const Duration(minutes: 5)));

  // Cache statuses per floor
  final Map<String, _FloorStatus> _statusCache = {};

  @override
  void initState() {
    super.initState();
    _queryFreeBytes();
    _refreshAllStatuses();
  }

  Future<void> _queryFreeBytes() async {
    try {
      final res = await _channel.invokeMethod<int>('getFreeBytes');
      if (!mounted) return;
      setState(() => _freeBytes = res);
    } catch (e) { _showSnack('Free space check failed: $e'); }
  }

  Future<Directory> _svBaseDir() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'StreetView'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<Directory> _floorDir(String buildingId, String floorId) async {
    final base = await _svBaseDir();
    final dir = Directory(p.join(base.path, buildingId, floorId));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<_FloorStatus> _computeStatus(String buildingId, String floorId) async {
    final dir = await _floorDir(buildingId, floorId);
    int images = 0;
    if (await dir.exists()) {
      images = await dir
          .list(recursive: true)
          .where((e) => e is File && _isImageExt(p.extension(e.path)))
          .length;
    }
    return _FloorStatus(installed: images > 0, imageCount: images, dir: dir);
  }

  Future<void> _refreshAllStatuses() async {
    for (final b in _buildings) {
      for (final f in b.floors) {
        final key = '${b.id}/${f.id}';
        _statusCache[key] = await _computeStatus(b.id, f.id);
      }
    }
    if (mounted) setState(() {});
  }

  bool _isImageExt(String ext) {
    final e = ext.toLowerCase().replaceAll('.', '');
    return e == 'jpg' || e == 'jpeg' || e == 'png' || e == 'webp' || e == 'avif';
  }

  Future<void> _downloadFloor(BuildContext context, _BuildingDef b, _FloorDef f) async {
    final url = f.url;
    if (url.isEmpty) {
      _showSnack('No download URL configured for ${b.title} - ${f.title}');
      return;
    }
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Download floor data?'),
        content: Text('Building: ${b.title}\nFloor: ${f.title}\nThis may use significant data and storage.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Download')),
        ],
      ),
    );
    if (confirm != true) return;

    setState(() => _busy = true);
    double progress = 0;
    String status = 'Starting...';
    try {
      final base = await _svBaseDir();
      final tmpDir = Directory(p.join(base.path, '_tmp'));
      if (!await tmpDir.exists()) await tmpDir.create(recursive: true);
      final tmpZip = File(p.join(tmpDir.path, '${b.id}_${f.id}.zip'));

      await showDialog(
        barrierDismissible: false,
        context: context,
        builder: (ctx) {
          // Download then unzip with progress
          () async {
            status = 'Downloading...';
            try {
              await _dio.download(
                url,
                tmpZip.path,
                onReceiveProgress: (rcv, total) {
                  if (total > 0) {
                    progress = rcv / total;
                  } else {
                    progress = 0;
                  }
                  // ignore setState here, dialog will rebuild via StatefulBuilder
                },
              );
            } catch (e) {
              if (Navigator.canPop(ctx)) Navigator.pop(ctx);
              rethrow;
            }

            status = 'Unzipping...';
            try {
              final bytes = await tmpZip.readAsBytes();
              final archive = ZipDecoder().decodeBytes(bytes, verify: false);
              final outDir = await _floorDir(b.id, f.id);
              // Clean existing content first
              if (await outDir.exists()) {
                await outDir.delete(recursive: true);
                await outDir.create(recursive: true);
              }
              int extracted = 0;
              for (final file in archive) {
                final filename = file.name.replaceAll('\\', '/');
                final outPath = p.join(outDir.path, filename);
                if (file.isFile) {
                  final outFile = File(outPath);
                  await outFile.parent.create(recursive: true);
                  await outFile.writeAsBytes(file.content as List<int>, flush: true);
                } else {
                  await Directory(outPath).create(recursive: true);
                }
                extracted++;
                progress = archive.length > 0 ? extracted / archive.length : 1.0;
              }
              // Seed hotspots.json if not present
              await _ensureHotspotsJson(outDir);
            } catch (e) {
              if (Navigator.canPop(ctx)) Navigator.pop(ctx);
              rethrow;
            } finally {
              // Clean temp
              runZonedGuarded(() async { if (await tmpZip.exists()) await tmpZip.delete(); }, (Object _, StackTrace __) {});
            }
            if (Navigator.canPop(ctx)) Navigator.pop(ctx);
          }();

          return StatefulBuilder(
            builder: (ctx2, setStateDialog) {
              // Poll progress periodically (simple)
              Timer(const Duration(milliseconds: 150), () {
                if (ctx2.mounted) setStateDialog(() {});
              });
              return AlertDialog(
                title: const Text('Installing...'),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(status),
                    const SizedBox(height: 12),
                    LinearProgressIndicator(value: progress > 0 && progress <= 1 ? progress : null),
                  ],
                ),
              );
            },
          );
        },
      );

      await _refreshAllStatuses();
      _showSnack('Installed ${b.title} - ${f.title}');
    } catch (e) {
      _showSnack('Install failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _ensureHotspotsJson(Directory outDir) async {
    final file = File(p.join(outDir.path, 'hotspots.json'));
    if (await file.exists()) return;
    const minimal = '{"hotspots":[]}';
    await file.writeAsString(minimal, flush: true);
  }

  Future<void> _deleteFloor(_BuildingDef b, _FloorDef f) async {
    final dir = await _floorDir(b.id, f.id);
    if (await dir.exists()) await dir.delete(recursive: true);
    await _refreshAllStatuses();
    _showSnack('Deleted ${b.title} - ${f.title}');
  }

  Future<void> _openFloor(_BuildingDef b, _FloorDef f) async {
    try {
      final args = {'building': b.id, 'floor': f.id, 'image': ''};
      await _channel.invokeMethod('openRoom', args);
    } catch (e) {
      _showSnack('Open failed: $e');
    }
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final infoTextColor = colorScheme.onSurfaceVariant.withOpacity(0.8);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Street View'),
        actions: [
          if (_freeBytes != null)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Center(
                child: Text(
                  _formatBytes(_freeBytes!),
                  style: TextStyle(fontSize: 12, color: infoTextColor),
                ),
              ),
            ),
          IconButton(
            tooltip: 'Refresh',
            onPressed: _busy ? null : () async { await _queryFreeBytes(); await _refreshAllStatuses(); },
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: GridView.builder(
        padding: const EdgeInsets.all(12),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 1.05,
        ),
        itemCount: _buildings.length,
        itemBuilder: (ctx, i) {
          final b = _buildings[i];
          return InkWell(
            onTap: _busy ? null : () => _showBuildingFloors(ctx, b),
            child: Card(
              clipBehavior: Clip.antiAlias,
              elevation: 2,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Image.asset(
                      b.bannerAsset,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const ColoredBox(color: Colors.black12),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(10),
                    child: Text(b.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _showBuildingFloors(BuildContext context, _BuildingDef b) async {
    await showModalBottomSheet(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.6,
          minChildSize: 0.4,
          maxChildSize: 0.9,
          expand: false,
          builder: (ctx2, scrollController) {
            return Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.apartment),
                  title: Text(b.title, style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text(b.id),
                ),
                const Divider(height: 1),
                Expanded(
                  child: ListView.builder(
                    controller: scrollController,
                    itemCount: b.floors.length,
                    itemBuilder: (c, i) {
                      final f = b.floors[i];
                      final key = '${b.id}/${f.id}';
                      final st = _statusCache[key];
                      final installed = st?.installed == true;
                      final count = st?.imageCount ?? 0;
                      return ListTile(
                        title: Text(f.title),
                        subtitle: Text(f.id),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (installed)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: Colors.green.withOpacity(0.15),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text('Installed ($count)', style: const TextStyle(color: Colors.green, fontSize: 12)),
                              )
                            else
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: Colors.orange.withOpacity(0.15),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: const Text('Not installed', style: TextStyle(color: Colors.orange, fontSize: 12)),
                              ),
                            const SizedBox(width: 8),
                            IconButton(
                              tooltip: installed ? 'Redownload/Update' : 'Download',
                              onPressed: _busy ? null : () => _downloadFloor(context, b, f),
                              icon: const Icon(Icons.download),
                            ),
                            IconButton(
                              tooltip: 'Open',
                              onPressed: _busy ? null : (installed ? () => _openFloor(b, f) : null),
                              icon: const Icon(Icons.open_in_new),
                            ),
                            IconButton(
                              tooltip: 'Delete',
                              onPressed: _busy || !installed ? null : () => _deleteFloor(b, f),
                              icon: const Icon(Icons.delete_outline),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 8),
              ],
            );
          },
        );
      },
    );
  }

  String _formatBytes(int bytes) {
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    double v = bytes.toDouble();
    int i = 0;
    while (v >= 1024 && i < units.length - 1) { v /= 1024; i++; }
    return '${v.toStringAsFixed(1)} ${units[i]} free';
  }
}

class _BuildingDef {
  final String id;
  final String title;
  final String bannerAsset;
  final List<_FloorDef> floors;
  const _BuildingDef({required this.id, required this.title, required this.bannerAsset, required this.floors});
}

class _FloorDef {
  final String id;
  final String title;
  final String url; // remote ZIP
  const _FloorDef({required this.id, required this.title, required this.url});
}

class _FloorStatus {
  final bool installed;
  final int imageCount;
  final Directory dir;
  const _FloorStatus({required this.installed, required this.imageCount, required this.dir});
}
*/
