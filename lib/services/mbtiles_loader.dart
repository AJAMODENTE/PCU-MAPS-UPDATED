import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';

/// Copies bundled MBTiles/style JSON files/geojson/fonts from assets to a writable
/// app directory so native code and MapLibre can load them via file:// URLs.
class MBTilesLoader {
  static Future<Directory> ensureMapsDir() async {
    final appDir = await getApplicationDocumentsDirectory();
    final maps = Directory('${appDir.path}/maps');
    if (!await maps.exists()) {
      await maps.create(recursive: true);
    }
    return maps;
  }

  static Future<File> copyAssetToFile(String assetPath, String targetPath) async {
    final data = await rootBundle.load(assetPath);
    final file = File(targetPath);
    if (!await file.exists()) {
      await file.create(recursive: true);
    }
    await file.writeAsBytes(data.buffer.asUint8List());
    return file;
  }

  static Future<File> copyTextAsset(String assetPath, String targetPath) async {
    final text = await rootBundle.loadString(assetPath);
    final file = File(targetPath);
    if (!await file.exists()) {
      await file.create(recursive: true);
    }
    await file.writeAsString(text);
    return file;
  }

  static Future<void> copyCoreAssets() async {
    final maps = await ensureMapsDir();
    // Core map artifacts copied to writable storage for MapLibre/native AR access
    await copyAssetToFile('assets/maps/pcu.mbtiles', '${maps.path}/pcu.mbtiles');
    await copyTextAsset('assets/maps/light_style.json', '${maps.path}/light_style.json');
    await copyTextAsset('assets/maps/dark_style.json', '${maps.path}/dark_style.json');
    // GeoJSON used by routing/POIs
    try {
      await copyTextAsset('assets/maps/pcu.geojson', '${maps.path}/pcu.geojson');
    } catch (_) {
      // If not present in assets list, routing will fall back to asset bundle load
    }

    // Copy glyph PBFs if present in AssetManifest
    final manifestContent = await rootBundle.loadString('AssetManifest.json');
    final Map<String, dynamic> manifestMap = json.decode(manifestContent);

    const fontAssetDir = 'assets/maps/Open Sans Regular';
    const fontstackName = 'Open Sans Regular';
    final glyphTargetDir = Directory(
      '${maps.path}/Open Sans Regular/$fontstackName',
    );
    if (!await glyphTargetDir.exists()) {
      await glyphTargetDir.create(recursive: true);
    }

    final fontFiles = manifestMap.keys
        .where((k) => k.startsWith(fontAssetDir) && k.endsWith('.pbf'))
        .toList();
    for (final assetPath in fontFiles) {
      final fileName = assetPath.split('/').last;
      final file = File('${glyphTargetDir.path}/$fileName');
      if (!await file.exists()) {
        final data = await rootBundle.load(assetPath);
        await file.writeAsBytes(data.buffer.asUint8List());
      }
    }
  }

  static String _styleFilenameForBrightness(Brightness brightness) {
    return brightness == Brightness.dark ? 'dark_style.json' : 'light_style.json';
  }

  /// Reads selected style.json, patches URLs to file paths suitable for MapLibre
  static Future<String> patchedStyleString({Brightness brightness = Brightness.light}) async {
    final maps = await ensureMapsDir();
    final styleFile = File('${maps.path}/${_styleFilenameForBrightness(brightness)}');
    if (!await styleFile.exists()) {
      throw Exception('${styleFile.path} not found in maps dir');
    }
    var style = await styleFile.readAsString();

    final mbtilesPath = '${maps.path}/pcu.mbtiles';
    final geojsonPath = '${maps.path}/pcu.geojson';
    final glyphsPath = '${maps.path}/Open Sans Regular/Open Sans Regular/{range}.pbf';

    // Patch vector tile source URL to point at local mbtiles file
    style = style.replaceAll('"url": "mbtiles://pcu.mbtiles"', '"url": "mbtiles://$mbtilesPath"');
    // If the style references the geojson by name, patch it as well
    style = style.replaceAll('"url": "altatierra.geojson"', '"url": "$geojsonPath"');
    style = style.replaceAll('"url": "pcu.geojson"', '"url": "$geojsonPath"');

    final glyphsRegex = RegExp(r'"glyphs"\s*:\s*"[^"]*"');
    style = style.replaceAll(glyphsRegex, '"glyphs": "file://$glyphsPath"');

    return style;
  }
}
