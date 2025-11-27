package com.example.testthree.renderer

data class ArRoute(
    val qr_id: String,
    val route_name: String,
    val points: List<RoutePoint>,
    // Optional base mode metadata: "canonical_v1" implies 1m canonical base; null/absent => legacy raw QR
    val base: String? = null,
    val fixedScanDistanceM: Float? = null,
    // Optional: from authoring, GPS location of the QR marker
    val qr_lat: Double? = null,
    val qr_lng: Double? = null,
    val qr_alt: Double? = null
)

data class RoutePoint(
    val model: String,
    val x: Float,
    val y: Float,
    val z: Float,
    val rotX: Float,
    val rotY: Float,
    val rotZ: Float,
    // Optional quaternion W component. If present (with X,Y,Z interpreted as quaternion components),
    // rotation is treated as a quaternion (x,y,z,w). If absent, rotX/Y/Z are Euler degrees.
    val rotW: Float? = null,
    // Reference frame: "qr" (relative to QR anchor) or "prev" (relative to previous point)
    val ref: String = "qr",
    // Optional GPS metadata for this point (authoring time)
    val gps_lat: Double? = null,
    val gps_lon: Double? = null,
    val gps_alt: Double? = null,
    val gps_accuracy: Float? = null,
    val gps_timestamp: Long? = null,
    val gps_reliable: Boolean = false
)

object ModelFileMapper {
    private val map = mapOf(
        // Requested canonical schema
        // arrow_forward -> arrow_forward.glb
        // arrow_left -> arrow_left.glb
        // arrow_right -> arrow_right.glb
        // start_marker -> anchor.glb (asset uses anchor.glb, no separate start_marker.glb)
        // destination_marker -> target.glb
        "arrow_forward" to "arrow_forward.glb",
        "arrow_left" to "arrow_left.glb",
        "arrow_right" to "arrow_right.glb",
        // Checkpoint variants (new assets)
        "arrow_checkpoint" to "arrow_checkpoint.glb",
        "arrow_left_checkpoint" to "arrow_left_checkpoint.glb",
        "arrow_right_checkpoint" to "arrow_right_checkpoint.glb",
        "start_marker" to "anchor.glb",
        "destination_marker" to "target.glb",
        // Backwards compatibility / existing JSON that used forward_arrow, left_arrow, right_arrow, target, anchor
        "forward_arrow" to "arrow_forward.glb",
        "left_arrow" to "arrow_left.glb",
        "right_arrow" to "arrow_right.glb",
        "target" to "target.glb",
        "anchor" to "anchor.glb",
        // Preview/demo entries retained
        "preview_small_blue" to "small_preview_arrow_blue.glb",
        "preview_down" to "preview_arrow_facing_down.glb",
        "preview_anchor" to "anchor_preview.glb"
    )
    fun fileName(key: String): String? {
        val direct = map[key]
        if (direct != null) return direct
        // case-insensitive fallback
        val lowerKey = key.lowercase()
        return map.entries.firstOrNull { it.key.equals(lowerKey, ignoreCase = true) }?.value
    }
}

object ArRouteParser {
    fun parse(jsonString: String): ArRoute {
        val obj = org.json.JSONObject(jsonString)
        val qr = obj.getString("qr_id")
        val name = obj.getString("route_name")
        val base = if (obj.has("base")) obj.getString("base") else null
        val fixedScan = if (obj.has("fixed_scan_distance_m")) obj.getDouble("fixed_scan_distance_m").toFloat() else null
        val qrLat = if (obj.has("qr_lat")) obj.getDouble("qr_lat") else null
        val qrLng = if (obj.has("qr_lng")) obj.getDouble("qr_lng") else null
        val qrAlt = if (obj.has("qr_alt")) obj.getDouble("qr_alt") else null
        val pointsArray = obj.getJSONArray("points")
        val pts = mutableListOf<RoutePoint>()
        for (i in 0 until pointsArray.length()) {
            val p = pointsArray.getJSONObject(i)
            // Support two formats:
            // 1) Euler: rotX, rotY, rotZ (optional rotW for quaternion override)
            // 2) Quaternion components: qx, qy, qz, qw
            val hasQuaternionSet = p.has("qw") && p.has("qx") && p.has("qy") && p.has("qz")
            val rotX: Float
            val rotY: Float
            val rotZ: Float
            val rotW: Float?
            if (hasQuaternionSet) {
                rotX = p.getDouble("qx").toFloat()
                rotY = p.getDouble("qy").toFloat()
                rotZ = p.getDouble("qz").toFloat()
                rotW = p.getDouble("qw").toFloat()
            } else {
                rotX = p.optDouble("rotX", 0.0).toFloat()
                rotY = p.optDouble("rotY", 0.0).toFloat()
                rotZ = p.optDouble("rotZ", 0.0).toFloat()
                rotW = if (p.has("rotW")) p.getDouble("rotW").toFloat() else null
            }
            val modelKey = p.getString("model")
            val ref = p.optString("ref", "qr")
            // Optional GPS fields
            val gpsLat = if (p.has("gps_lat")) p.getDouble("gps_lat") else null
            val gpsLon = if (p.has("gps_lon")) p.getDouble("gps_lon") else null
            val gpsAlt = if (p.has("gps_alt")) p.getDouble("gps_alt") else null
            val gpsAcc = if (p.has("gps_accuracy")) p.getDouble("gps_accuracy").toFloat() else null
            val gpsTs = if (p.has("gps_timestamp")) p.getLong("gps_timestamp") else null
            val gpsRel = p.optBoolean("gps_reliable", false)
            pts += RoutePoint(
                model = modelKey,
                x = p.getDouble("x").toFloat(),
                y = p.getDouble("y").toFloat(),
                z = p.getDouble("z").toFloat(),
                rotX = rotX,
                rotY = rotY,
                rotZ = rotZ,
                rotW = rotW,
                ref = ref,
                gps_lat = gpsLat,
                gps_lon = gpsLon,
                gps_alt = gpsAlt,
                gps_accuracy = gpsAcc,
                gps_timestamp = gpsTs,
                gps_reliable = gpsRel
            )
        }
        return ArRoute(qr, name, pts, base, fixedScan, qrLat, qrLng, qrAlt)
    }
}
