package com.example.testthree

import android.content.Intent
import android.os.StatFs
import com.example.testthree.ar.ARNavigationActivity
import com.example.testthree.marker.RouteAuthoringActivity
import com.example.testthree.renderer.ArRouteActivity
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject

class MainActivity : FlutterActivity() {

    // Unified channel per recent request
    private val UNIFIED_CHANNEL = "com.example.allinone/ar_channel"
    // Legacy/feature-specific channels still used by current Dart code
    private val AUTHORING_CHANNEL = "ar_authoring_channel"
    private val ROUTE_CHANNEL = "ar_route_channel"
    private val STREETVIEW_CHANNEL = "streetview_channel"
    private val OFFLINE_AR_CHANNEL = "com.example.argps2/ar"
    // New method name: listRouteJsons – returns metadata for every route JSON asset.
    // We will scan all asset paths recursively and parse minimal fields (route_name, qr_id, filename).

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // 1. Unified channel supporting generic method names
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, UNIFIED_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "openMarkerAR" -> {
                    startActivity(Intent(this, RouteAuthoringActivity::class.java))
                    result.success(null)
                }
                "openRendererAR" -> {
                    startActivity(Intent(this, ArRouteActivity::class.java))
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        // 2. Authoring specific channel expected by ar_marker_app.dart
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, AUTHORING_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "startAuthoring" -> {
                    val qrId = call.argument<String>("qrId")
                    val intent = Intent(this, RouteAuthoringActivity::class.java).apply {
                        if (!qrId.isNullOrBlank()) {
                            putExtra(RouteAuthoringActivity.EXTRA_QR_ID, qrId)
                        }
                    }
                    startActivity(intent)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        // 3. Route rendering channel expected by ar_renderer_app.dart
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, ROUTE_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "launchArRoute" -> {
                    val fileName = call.argument<String>("fileName")
                    val planFile = call.argument<String>("planFile")
                    val planJson = call.argument<String>("planJson")
                    val destinationId = call.argument<String>("destinationId")
                    val disableBarcode = call.argument<Boolean>("disableBarcode") ?: false
                    val autoPlace = call.argument<Boolean>("autoPlace") ?: false
                    val intent = Intent(this, ArRouteActivity::class.java).apply {
                        if (!fileName.isNullOrBlank()) {
                            putExtra(ArRouteActivity.EXTRA_ROUTE_FILE_NAME, fileName)
                        }
                        if (!planFile.isNullOrBlank()) {
                            putExtra(ArRouteActivity.EXTRA_PLAN_FILE, planFile)
                        }
                        if (!planJson.isNullOrBlank()) {
                            putExtra(ArRouteActivity.EXTRA_PLAN_JSON, planJson)
                        }
                        if (!destinationId.isNullOrBlank()) {
                            putExtra(ArRouteActivity.EXTRA_DESTINATION_ID, destinationId)
                        }
                        if (disableBarcode) {
                            putExtra(ArRouteActivity.EXTRA_DISABLE_BARCODE, true)
                        }
                        if (autoPlace) {
                            putExtra(ArRouteActivity.EXTRA_AUTO_PLACE, true)
                        }
                    }
                    startActivity(intent)
                    result.success(null)
                }
                "getPlanJson" -> {
                    val path = call.argument<String>("path") ?: "plans/campus_nav.json"
                    try {
                        val json = assets.open(path).bufferedReader().use { it.readText() }
                        result.success(json)
                    } catch (e: Exception) {
                        result.error("ASSET_READ_FAILED", "Failed to read asset '$path': ${e.message}", null)
                    }
                }
                "listRouteJsons" -> {
                    // Only list route JSON assets inside assets/routes/ (ignore any other JSONs or plans).
                    try {
                        val all = listAssetFilesRecursively("routes")
                            .filter { it.endsWith(".json") }
                            .map { if (it.startsWith("routes/")) it else "routes/$it" } // normalize to include prefix
                        val meta = ArrayList<Map<String, Any?>>()
                        for (p in all) {
                            try {
                                val txt = assets.open(p).bufferedReader().use { it.readText() }
                                // Minimal lightweight parse without depending on full ArRouteParser (keep channel generic)
                                val obj = JSONObject(txt)
                                val filename = p.substringAfterLast('/')
                                val rawRouteName = obj.optString("route_name").trim()
                                val routeName = if (rawRouteName.isNotEmpty()) rawRouteName else filename.removeSuffix(".json")
                                val qrId = obj.optString("qr_id").trim().ifEmpty { null }
                                val pointsCount = if (obj.has("points")) obj.optJSONArray("points")?.length() else null
                                meta += mapOf(
                                    "file" to p,                // full asset path e.g. routes/xxx.json
                                    "filename" to filename,     // filename only
                                    "route_name" to routeName,  // human display name (fallback to filename)
                                    "qr_id" to qrId,            // starting anchor QR id (nullable)
                                    "points_count" to pointsCount
                                )
                            } catch (_: Exception) { /* skip malformed or non-route */ }
                        }
                        result.success(meta)
                    } catch (e: Exception) {
                        result.error("ROUTE_SCAN_FAILED", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }

        // 4. Street View channel for launching WebView-based viewer and simple queries
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, STREETVIEW_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "getFreeBytes" -> {
                    try {
                        val dir = applicationContext.filesDir
                        val stat = StatFs(dir.absolutePath)
                        val available: Long = stat.availableBytes
                        result.success(available)
                    } catch (e: Exception) {
                        result.error("ERR", e.message, null)
                    }
                }
                "getSingleManifest" -> {
                    // Returns the raw JSON manifest declaring single-panorama POI id -> filename mappings.
                    // File lives in android/app/src/main/assets/panolens/single_manifest.json
                    try {
                        val json = assets.open("panolens/single_manifest.json").bufferedReader().use { it.readText() }
                        result.success(json)
                    } catch (e: Exception) {
                        result.error("ASSET_READ_FAILED", "single_manifest.json not found: ${e.message}", null)
                    }
                }
                "openRoom" -> {
                    try {
                        val building = call.argument<String>("building") ?: ""
                        val floor = call.argument<String>("floor") ?: ""
                        val image = call.argument<String>("image") ?: ""
                        val intent = Intent(this, Class.forName("com.example.testthree.streetview.WebViewActivity")).apply {
                            putExtra("building", building)
                            putExtra("floor", floor)
                            putExtra("image", image)
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("ERR", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, OFFLINE_AR_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "startAR" -> {
                    val routeJson = resolveRouteJson(call)
                    if (routeJson.isNullOrEmpty()) {
                        result.error("ARGUMENT_ERROR", "Route is required: provide routeJson (list of [lat,lon]) or routePairs", null)
                        return@setMethodCallHandler
                    }

                    val userLat = call.argument<Double>("userLat")
                    val userLon = call.argument<Double>("userLon")
                    val destLat = call.argument<Double>("destLat")
                    val destLon = call.argument<Double>("destLon")
                    val destName = call.argument<String>("destName")
                    val destId = call.argument<String>("destId")
                    val lockOrigin = call.argument<Boolean>("lockOrigin") ?: true
                    val routeMetaJson = call.argument<String>("routeMetaJson")

                    val intent = Intent(this, ARNavigationActivity::class.java).apply {
                        putExtra(ARNavigationActivity.EXTRA_ROUTE_JSON, routeJson)
                        putExtra(ARNavigationActivity.EXTRA_LOCK_ORIGIN, lockOrigin)
                        routeMetaJson?.let { putExtra(ARNavigationActivity.EXTRA_ROUTE_META_JSON, it) }
                        if (userLat != null && userLon != null) {
                            putExtra(ARNavigationActivity.EXTRA_USER_LAT, userLat)
                            putExtra(ARNavigationActivity.EXTRA_USER_LON, userLon)
                        }
                        if (destLat != null && destLon != null) {
                            putExtra(ARNavigationActivity.EXTRA_DEST_LAT, destLat)
                            putExtra(ARNavigationActivity.EXTRA_DEST_LON, destLon)
                        }
                        destName?.let { putExtra(ARNavigationActivity.EXTRA_DEST_NAME, it) }
                        destId?.let { putExtra(ARNavigationActivity.EXTRA_DEST_ID, it) }
                    }
                    startActivity(intent)
                    result.success(true)
                }
                "startARDebug" -> {
                    val userLat = call.argument<Double>("userLat") ?: 14.3200951888
                    val userLon = call.argument<Double>("userLon") ?: 121.0120097818
                    val arr = JSONArray().apply {
                        put(JSONArray().put(userLat).put(userLon))
                        put(JSONArray().put(userLat + 0.00002).put(userLon))
                        put(JSONArray().put(userLat + 0.00004).put(userLon))
                    }
                    val intent = Intent(this, ARNavigationActivity::class.java).apply {
                        putExtra(ARNavigationActivity.EXTRA_ROUTE_JSON, arr.toString())
                        putExtra(ARNavigationActivity.EXTRA_USER_LAT, userLat)
                        putExtra(ARNavigationActivity.EXTRA_USER_LON, userLon)
                        putExtra(ARNavigationActivity.EXTRA_LOCK_ORIGIN, true)
                    }
                    startActivity(intent)
                    result.success(true)
                }
                "updateGps", "updateHeading" -> {
                    // Placeholder: native AR currently handles its own sensors; ignore soft updates.
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    // Recursively list files in Android assets. Kotlin helper, mirrored from renderer logic.
    private fun listAssetFilesRecursively(path: String): List<String> {
        val results = mutableListOf<String>()
        fun recurse(p: String) {
            val children = try { assets.list(p) } catch (_: Exception) { null } ?: return
            for (c in children) {
                val full = if (p.isBlank()) c else "$p/$c"
                // If it's a directory, assets.open will throw; list() returns both files and dirs.
                val maybeMore = try { assets.list(full) } catch (_: Exception) { null }
                if (maybeMore != null && maybeMore.isNotEmpty()) {
                    recurse(full)
                } else {
                    results += full
                }
            }
        }
        recurse(path)
        return results
    }

    private fun resolveRouteJson(call: MethodCall): String? {
        var routeJson = call.argument<String>("routeJson")
        if (!routeJson.isNullOrBlank()) {
            return routeJson
        }

        @Suppress("UNCHECKED_CAST")
        val pairsAny = call.argument<List<Any>>("routePairs") as List<Any>?
        if (pairsAny != null) {
            try {
                val arr = JSONArray()
                for (item in pairsAny) {
                    when (item) {
                        is List<*> -> if (item.size >= 2) {
                            val lat = (item[0] as? Number)?.toDouble()
                            val lon = (item[1] as? Number)?.toDouble()
                            if (lat != null && lon != null) {
                                arr.put(JSONArray().put(lat).put(lon))
                            }
                        }
                        is Map<*, *> -> {
                            val lat = (item["lat"] as? Number)?.toDouble()
                            val lon = (item["lon"] as? Number)?.toDouble()
                            if (lat != null && lon != null) {
                                arr.put(JSONArray().put(lat).put(lon))
                            }
                        }
                    }
                }
                if (arr.length() > 0) {
                    routeJson = arr.toString()
                }
            } catch (_: Throwable) {
                // ignore coercion errors; fall back to null
            }
        }

        return routeJson
    }
}
