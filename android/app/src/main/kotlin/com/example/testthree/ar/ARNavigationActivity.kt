package com.example.testthree.ar

import android.content.res.ColorStateList
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.RippleDrawable
import android.hardware.GeomagneticField
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Bundle
import android.util.Log
import android.view.Gravity
import android.view.Surface
import android.view.View
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.ProgressBar
import androidx.appcompat.app.AppCompatActivity
import androidx.appcompat.widget.AppCompatButton
import com.google.ar.core.Config
import com.google.ar.core.Pose
import com.google.ar.core.TrackingState
import io.github.sceneview.ar.ARSceneView
import io.github.sceneview.ar.node.AnchorNode
import io.github.sceneview.math.Position
import io.github.sceneview.math.Rotation
import io.github.sceneview.model.Model
import io.github.sceneview.node.ModelNode
import org.json.JSONArray
import org.json.JSONObject
import kotlin.collections.ArrayDeque
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.ln
import kotlin.math.sin
import kotlin.math.sqrt

class ARNavigationActivity : AppCompatActivity() {
    private lateinit var arView: ARSceneView
    private var glbScale: Float = 0.2f
    private var anchorsPlaced = false
    private val logTag = "ARNavigation"

    private var calibrated = false
    private var yawOffsetRad: Float = 0f
    private var calibrationPose: Pose? = null
    private var groundY: Float? = null
    private var settleFrames = 0
    private var planeWaitFrames = 0
    private var headingWaitFrames = 0
    private var stableHeadingFrames = 0
    private var userLat: Double? = null
    private var userLon: Double? = null
    private var refIndex: Int = 0
    private var loadingOverlay: View? = null
    private var loadingMessageView: TextView? = null
    private val routeAnchorNodes = mutableListOf<AnchorNode>()
    private val routeArrowPlacements = mutableListOf<RouteArrowPlacement>()
    private var groundPlane: com.google.ar.core.Plane? = null
    private var lostAnchorFrames = 0

    private var arrowModel: Model? = null
    private var hasGroundPlane: Boolean = false
    private lateinit var sensorManager: SensorManager
    private var geomagneticRotationSensor: Sensor? = null
    private var rotationVectorSensor: Sensor? = null
    private var accelerometerSensor: Sensor? = null
    private var magneticFieldSensor: Sensor? = null
    private var latestTrueHeadingRad: Float? = null
    private var smoothedHeadingRad: Float? = null
    private var declinationFallback: Pair<Double, Double>? = null
    private val headingWindow: ArrayDeque<Float> = ArrayDeque()
    private val maxHeadingSamples = 30
    private val stableHeadingStdDeg = 5.0
    private val requiredStableConsecutive = 15
    private val camYawWindow: ArrayDeque<Float> = ArrayDeque()
    private val maxCamYawSamples = 30

    private enum class ArrowOffsetMode { NORMAL, RIGHT, LEFT }

    private var arrowOffsetMode = ArrowOffsetMode.NORMAL
    private val lateralOffsetMeters = 2.2f
    private val minDistanceFromUserM = 10.0f
    private val minArrowSpacingMeters = 10.0f

    private enum class ArrowElevationMode { VERTICAL, FLAT }

    private var arrowElevationMode = ArrowElevationMode.VERTICAL

    private enum class ArrowVisibilityMode { ALL, GUIDED }

    private var arrowVisibilityMode = ArrowVisibilityMode.ALL
    private var progressiveArrowIndex = 0
    private val progressiveAheadTolerance = 0.75f
    private var lastCameraPose: Pose? = null

    private enum class HeadingSource { GEOMAGNETIC_VECTOR, ROTATION_VECTOR, ACC_MAG }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val containerId = View.generateViewId()
        val container = FrameLayout(this).apply { id = containerId }
        setContentView(container)

        sensorManager = getSystemService(SENSOR_SERVICE) as SensorManager
        geomagneticRotationSensor = sensorManager.getDefaultSensor(Sensor.TYPE_GEOMAGNETIC_ROTATION_VECTOR)
        rotationVectorSensor = sensorManager.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)
        accelerometerSensor = sensorManager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
        magneticFieldSensor = sensorManager.getDefaultSensor(Sensor.TYPE_MAGNETIC_FIELD)
        if (geomagneticRotationSensor == null) {
            Log.w(logTag, "Geomagnetic rotation sensor missing; falling back to rotation vector")
        }

        arView = ARSceneView(this).apply {
            sessionConfiguration = { _: com.google.ar.core.Session, config: Config ->
                config.lightEstimationMode = Config.LightEstimationMode.ENVIRONMENTAL_HDR
            }
        }
        container.addView(
            arView,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
        )

        val safetyBanner = TextView(this).apply {
            text = "Stay aware of your surroundings while using AR navigation."
            setTextColor(0xFFFFFFFF.toInt())
            textSize = 14f
            typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
            gravity = Gravity.CENTER
            setPadding(dp(20), dp(14), dp(20), dp(14))
            background = GradientDrawable(
                GradientDrawable.Orientation.LEFT_RIGHT,
                intArrayOf(0xCC1F2A36.toInt(), 0xCC121A23.toInt())
            ).apply {
                cornerRadius = dp(18).toFloat()
            }
            elevation = dp(4).toFloat()
            isClickable = false
            isFocusable = false
        }

        container.addView(
            safetyBanner,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.WRAP_CONTENT,
                Gravity.BOTTOM
            ).apply {
                setMargins(dp(24), 0, dp(24), dp(24))
            }
        )

        initLoadingOverlay(container)

        fun buildControlButton(label: String, startColor: Int, endColor: Int): AppCompatButton {
            val base = GradientDrawable(GradientDrawable.Orientation.LEFT_RIGHT, intArrayOf(startColor, endColor)).apply {
                cornerRadius = dp(18).toFloat()
            }
            val mask = GradientDrawable().apply {
                cornerRadius = dp(18).toFloat()
                setColor(0xFFFFFFFF.toInt())
            }
            val ripple = RippleDrawable(ColorStateList.valueOf(0x33FFFFFF), base, mask)
            return AppCompatButton(this).apply {
                text = label
                textSize = 15f
                typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
                setTextColor(0xFFFFFFFF.toInt())
                isAllCaps = false
                setPadding(dp(18), dp(14), dp(18), dp(14))
                stateListAnimator = null
                background = ripple
            }
        }

        fun buildIconToggle(label: String): AppCompatButton {
            val base = GradientDrawable(GradientDrawable.Orientation.LEFT_RIGHT, intArrayOf(0xFF1F2937.toInt(), 0xFF111827.toInt())).apply {
                cornerRadius = dp(16).toFloat()
            }
            val mask = GradientDrawable().apply {
                cornerRadius = dp(16).toFloat()
                setColor(0xFFFFFFFF.toInt())
            }
            val ripple = RippleDrawable(ColorStateList.valueOf(0x33FFFFFF), base, mask)
            return AppCompatButton(this).apply {
                text = label
                textSize = 16f
                typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
                setTextColor(0xE6FFFFFF.toInt())
                isAllCaps = false
                minWidth = dp(44)
                minHeight = dp(44)
                setPadding(dp(12), dp(10), dp(12), dp(10))
                stateListAnimator = null
                background = ripple
                elevation = dp(6).toFloat()
            }
        }

        val controlsCard = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(16), dp(20), dp(16), dp(16))
            background = GradientDrawable(GradientDrawable.Orientation.TOP_BOTTOM, intArrayOf(0xF0172028.toInt(), 0xF00D1319.toInt())).apply {
                cornerRadius = dp(28).toFloat()
            }
            elevation = dp(10).toFloat()
            clipToPadding = false
        }

        var controlsMinimized = false
        var collapsedToggle: AppCompatButton? = null

        fun setControlsMinimized(minimized: Boolean) {
            if (controlsMinimized == minimized) return
            controlsMinimized = minimized
            controlsCard.visibility = if (minimized) View.GONE else View.VISIBLE
            collapsedToggle?.visibility = if (minimized) View.VISIBLE else View.GONE
        }

        val controlsTitle = TextView(this).apply {
            text = "AR Controls"
            textSize = 13f
            typeface = Typeface.create("sans-serif", Typeface.BOLD)
            setTextColor(0xCCFFFFFF.toInt())
            letterSpacing = 0.08f
        }

        val minimizeButton = buildIconToggle("-").apply {
            contentDescription = "Minimize AR controls"
            setOnClickListener { setControlsMinimized(true) }
        }

        val headerLayout = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        headerLayout.addView(
            controlsTitle,
            LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        )
        headerLayout.addView(
            minimizeButton,
            LinearLayout.LayoutParams(dp(44), dp(44)).apply { leftMargin = dp(12) }
        )

        controlsCard.addView(
            headerLayout,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { bottomMargin = dp(12) }
        )

        val buttonLayoutParams = LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            LinearLayout.LayoutParams.WRAP_CONTENT
        ).apply {
            topMargin = dp(12)
        }

        val offsetButton = buildControlButton(arrowOffsetLabel(), 0xFF4C6EF5.toInt(), 0xFF364FC7.toInt()).apply {
            setOnClickListener {
                arrowOffsetMode = when (arrowOffsetMode) {
                    ArrowOffsetMode.NORMAL -> ArrowOffsetMode.RIGHT
                    ArrowOffsetMode.RIGHT -> ArrowOffsetMode.LEFT
                    ArrowOffsetMode.LEFT -> ArrowOffsetMode.NORMAL
                }
                text = arrowOffsetLabel()
                applyCurrentArrowTransforms()
            }
        }
        controlsCard.addView(offsetButton, buttonLayoutParams)

        val orientationButton = buildControlButton(arrowElevationLabel(), 0xFF22B8CF.toInt(), 0xFF1098AD.toInt()).apply {
            setOnClickListener {
                arrowElevationMode = when (arrowElevationMode) {
                    ArrowElevationMode.VERTICAL -> ArrowElevationMode.FLAT
                    ArrowElevationMode.FLAT -> ArrowElevationMode.VERTICAL
                }
                text = arrowElevationLabel()
                applyCurrentArrowTransforms()
            }
        }
        controlsCard.addView(orientationButton, buttonLayoutParams)

        val visibilityButton = buildControlButton(arrowVisibilityLabel(), 0xFF38BDF8.toInt(), 0xFF0284C7.toInt()).apply {
            setOnClickListener {
                arrowVisibilityMode = when (arrowVisibilityMode) {
                    ArrowVisibilityMode.ALL -> ArrowVisibilityMode.GUIDED
                    ArrowVisibilityMode.GUIDED -> ArrowVisibilityMode.ALL
                }
                if (arrowVisibilityMode == ArrowVisibilityMode.GUIDED) {
                    alignProgressiveIndexToCamera(lastCameraPose)
                }
                text = arrowVisibilityLabel()
                applyArrowVisibility()
            }
        }
        controlsCard.addView(visibilityButton, buttonLayoutParams)

        val recalibrateButton = buildControlButton("Recalibrate", 0xFFFF6B6B.toInt(), 0xFFC92A2A.toInt()).apply {
            setOnClickListener {
                triggerManualRecalibration()
            }
        }
        controlsCard.addView(recalibrateButton, buttonLayoutParams)

        container.addView(
            controlsCard,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.WRAP_CONTENT,
                FrameLayout.LayoutParams.WRAP_CONTENT,
                Gravity.BOTTOM or Gravity.END
            ).apply {
                setMargins(dp(16), dp(16), dp(20), dp(96))
            }
        )

        val minimizedButton = buildIconToggle("AR").apply {
            contentDescription = "Expand AR controls"
            visibility = View.GONE
            setOnClickListener { setControlsMinimized(false) }
        }
        collapsedToggle = minimizedButton

        container.addView(
            minimizedButton,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.WRAP_CONTENT,
                FrameLayout.LayoutParams.WRAP_CONTENT,
                Gravity.BOTTOM or Gravity.END
            ).apply {
                setMargins(dp(16), dp(16), dp(20), dp(96))
            }
        )

        val latExtra = intent.getDoubleExtra(EXTRA_USER_LAT, Double.NaN)
        val lonExtra = intent.getDoubleExtra(EXTRA_USER_LON, Double.NaN)
        if (!latExtra.isNaN() && !lonExtra.isNaN()) {
            userLat = latExtra
            userLon = lonExtra
        }

        loadArrowModel()

        arView.onSessionUpdated = { _, frame ->
            val camera = frame.camera
            if (camera.trackingState == TrackingState.TRACKING) {
                if (!calibrated) {
                    try {
                        val zAxis = camera.pose.zAxis
                        val forwardX = -zAxis[0]
                        val forwardZ = -zAxis[2]
                        val camYaw = atan2(forwardX.toDouble(), (-forwardZ).toDouble()).toFloat()
                        if (camYawWindow.size >= maxCamYawSamples) camYawWindow.removeFirst()
                        camYawWindow.addLast(camYaw)
                    } catch (_: Throwable) {
                    }

                    if (settleFrames++ >= 15) {
                        if (headingWaitFrames == 0) {
                            updateLoadingMessage("Calibrating compass…")
                        }
                        val stdevDeg = headingStdDevDeg()
                        val hasEnoughSamples = headingWindow.size >= (maxHeadingSamples * 2 / 3)
                        val isStableNow = hasEnoughSamples && stdevDeg != null && stdevDeg <= stableHeadingStdDeg
                        if (isStableNow) stableHeadingFrames++ else stableHeadingFrames = 0
                        headingWaitFrames++
                        val timedOut = headingWaitFrames > 240
                        if (stableHeadingFrames >= requiredStableConsecutive || timedOut) {
                            try {
                                calibrateOnce(frame)
                            } catch (t: Throwable) {
                                Log.e(logTag, "Calibration failed", t)
                                hideLoadingOverlay()
                            }
                        }
                    }
                }

                if (calibrated && !anchorsPlaced) {
                    val planes = frame.getUpdatedTrackables(com.google.ar.core.Plane::class.java)
                        .filter { it.trackingState == TrackingState.TRACKING && it.type == com.google.ar.core.Plane.Type.HORIZONTAL_UPWARD_FACING }
                    if (planes.isNotEmpty()) {
                        val activePlane = planes.first()
                        if (groundPlane == null || groundPlane?.trackingState != TrackingState.TRACKING) {
                            groundPlane = activePlane
                        }
                        if (!hasGroundPlane) {
                            updateLoadingMessage("Surface detected. Placing arrows…")
                        }
                        hasGroundPlane = true
                        groundY = activePlane.centerPose.ty().toFloat()
                    } else {
                        planeWaitFrames++
                        if (planeWaitFrames == 1 || planeWaitFrames % 45 == 0) {
                            updateLoadingMessage("Searching for surface…")
                        }
                    }
                }

                if (!anchorsPlaced && calibrated && arrowModel != null && (hasGroundPlane || planeWaitFrames > 90)) {
                    anchorsPlaced = true
                    updateLoadingMessage("Placing arrows…")
                    try {
                        placeRouteAnchors()
                    } catch (t: Throwable) {
                        Log.e(logTag, "placeRouteAnchors error", t)
                        hideLoadingOverlay()
                        anchorsPlaced = false
                    }
                }

                if (anchorsPlaced) {
                    val trackedCount = routeAnchorNodes.count { it.anchor?.trackingState == TrackingState.TRACKING }
                    if (trackedCount == 0) {
                        lostAnchorFrames++
                        if (lostAnchorFrames > 45) {
                            showLoadingOverlay("Reacquiring surface…")
                            clearRouteAnchors()
                            anchorsPlaced = false
                            hasGroundPlane = false
                            groundPlane = null
                            planeWaitFrames = 0
                            lostAnchorFrames = 0
                        }
                    } else {
                        lostAnchorFrames = 0
                    }
                }

                lastCameraPose = camera.pose
                updateProgressiveArrow(camera.pose)
            }
        }
    }

    override fun onResume() {
        super.onResume()
        registerHeadingSensors()
    }

    override fun onPause() {
        super.onPause()
        unregisterHeadingSensors()
    }

    private fun registerHeadingSensors() {
        val delay = SensorManager.SENSOR_DELAY_GAME
        geomagneticRotationSensor?.let { sensorManager.registerListener(rotationListener, it, delay) }
        rotationVectorSensor?.let { sensorManager.registerListener(rotationListener, it, delay) }
        accelerometerSensor?.let { sensorManager.registerListener(rotationListener, it, delay) }
        magneticFieldSensor?.let { sensorManager.registerListener(rotationListener, it, delay) }
    }

    private fun unregisterHeadingSensors() {
        sensorManager.unregisterListener(rotationListener)
    }

    private fun loadArrowModel() {
        val assetPath = "flutter_assets/assets/maps/arrow_forward.glb"
        var glbPresent = false
        try {
            assets.open(assetPath).use { stream ->
                glbPresent = stream.available() > 0
            }
        } catch (_: Exception) {
            Log.w(logTag, "Arrow model not found at $assetPath")
        }
        if (!glbPresent) {
            hideLoadingOverlay()
            return
        }

        updateLoadingMessage("Loading route model…")

        arView.modelLoader.loadModelAsync(assetPath) { model ->
            if (model != null) {
                arrowModel = model
                updateLoadingMessage("Aligning route…")
            } else {
                Log.e(logTag, "Failed to load arrow model at $assetPath")
                hideLoadingOverlay()
            }
        }
    }

    private fun placeRouteAnchors() {
        val routeJson = intent.getStringExtra(EXTRA_ROUTE_JSON)
        if (routeJson.isNullOrEmpty()) {
            hideLoadingOverlay()
            return
        }
        val points = parsePoints(routeJson)
        if (points.isEmpty()) {
            hideLoadingOverlay()
            return
        }

        val session = arView.session ?: run {
            hideLoadingOverlay()
            return
        }
        clearRouteAnchors()
        refIndex = selectRefIndex(points)
        val ref = points[refIndex]

        val calibPose = calibrationPose ?: run {
            hideLoadingOverlay()
            return
        }
        val gy = groundY ?: calibPose.ty()
        val yaw = yawOffsetRad
        val cosYaw = cos(yaw)
        val sinYaw = sin(yaw)

        val originLat = userLat ?: ref.lat
        val originLon = userLon ?: ref.lon
        val enuList = points.map { p -> enuDelta(originLat, originLon, p.lat, p.lon) }
        val worldPositions = enuList.map { enu ->
            val xw = enu.x * cosYaw - enu.z * sinYaw
            val zw = enu.x * sinYaw + enu.z * cosYaw
            floatArrayOf(calibPose.tx() + xw, gy, calibPose.tz() + zw)
        }
        val model = arrowModel ?: run {
            hideLoadingOverlay()
            return
        }

        val userX = calibPose.tx()
        val userZ = calibPose.tz()

        fun nextDirectionalIndex(from: Int): Int {
            var j = from + 1
            while (j < worldPositions.size) {
                val dx = worldPositions[j][0] - worldPositions[from][0]
                val dz = worldPositions[j][2] - worldPositions[from][2]
                if ((dx * dx + dz * dz) > (2.0f * 2.0f)) return j
                j++
            }
            return -1
        }

        var placedCount = 0
        val verticalOffsetM = -0.6f

        worldPositions.forEachIndexed { i, pos ->
            val dxUser = pos[0] - userX
            val dzUser = pos[2] - userZ
            val d2User = dxUser * dxUser + dzUser * dzUser
            if (d2User < (minDistanceFromUserM * minDistanceFromUserM)) return@forEachIndexed

            val isDuplicate = routeArrowPlacements.any { placement ->
                val dx = pos[0] - placement.basePosition[0]
                val dz = pos[2] - placement.basePosition[2]
                val spacingSq = dx * dx + dz * dz
                spacingSq < (minArrowSpacingMeters * minArrowSpacingMeters)
            }
            if (isDuplicate) return@forEachIndexed

            val pose = Pose.makeTranslation(pos[0], pos[1] + verticalOffsetM, pos[2])
            val anchor = groundPlane?.createAnchor(pose) ?: session.createAnchor(pose)
            val anchorNode = AnchorNode(arView.engine, anchor)

            val instance = arView.modelLoader.createInstance(model) ?: return@forEachIndexed
            val modelNode = ModelNode(instance, autoAnimate = false)
            modelNode.setScale(glbScale)

            val forwardIdx = nextDirectionalIndex(i)
            val dir = if (forwardIdx != -1) {
                floatArrayOf(
                    worldPositions[forwardIdx][0] - pos[0],
                    0f,
                    worldPositions[forwardIdx][2] - pos[2]
                )
            } else if (i > 0) {
                floatArrayOf(
                    pos[0] - worldPositions[i - 1][0],
                    0f,
                    pos[2] - worldPositions[i - 1][2]
                )
            } else floatArrayOf(0f, 0f, -1f)

            val dirLenSq = dir[0] * dir[0] + dir[2] * dir[2]
            var yawDeg = 0f
            val forwardUnit = if (dirLenSq > 1e-6f) {
                val dirLen = sqrt(dirLenSq.toDouble()).toFloat()
                val nx = dir[0] / dirLen
                val nz = dir[2] / dirLen
                val yawRad = atan2(nz.toDouble(), (-nx).toDouble())
                yawDeg = Math.toDegrees(yawRad).toFloat()
                modelNode.rotation = Rotation(x = 0f, y = yawDeg, z = 0f)
                floatArrayOf(nx, 0f, nz)
            } else {
                yawDeg = 0f
                null
            }

            anchorNode.addChildNode(modelNode)
            arView.addChildNode(anchorNode)
            routeAnchorNodes.add(anchorNode)
            routeArrowPlacements.add(
                RouteArrowPlacement(
                    anchorNode = anchorNode,
                    forward = forwardUnit,
                    yawDeg = yawDeg,
                    modelNode = modelNode,
                    basePosition = floatArrayOf(pos[0], pos[1], pos[2])
                )
            )
            placedCount++
        }

        applyCurrentArrowTransforms()
        progressiveArrowIndex = 0
        if (arrowVisibilityMode == ArrowVisibilityMode.GUIDED) {
            alignProgressiveIndexToCamera(lastCameraPose)
        }
        applyArrowVisibility()

        if (placedCount == 0) {
            val skippedNear = worldPositions.size - placedCount
            Log.w(logTag, "No AR anchors placed; skipped near user count=$skippedNear")
        }

        lostAnchorFrames = 0
        hideLoadingOverlay()
    }

    private fun parsePoints(json: String): List<GeoPoint> {
        val arr = JSONArray(json.trim())
        val list = mutableListOf<GeoPoint>()
        for (i in 0 until arr.length()) {
            when (val item = arr.get(i)) {
                is JSONArray -> {
                    val lat = item.getDouble(0)
                    val lon = item.getDouble(1)
                    list.add(GeoPoint(lat, lon))
                }
                is JSONObject -> {
                    val lat = item.optDouble("lat", Double.NaN)
                    val lon = item.optDouble("lon", Double.NaN)
                    if (!lat.isNaN() && !lon.isNaN()) list.add(GeoPoint(lat, lon))
                }
            }
        }
        return list
    }

    private fun enuDelta(lat0: Double, lon0: Double, lat: Double, lon: Double): LocalXZ {
        val meterPerDegLat = 111_320.0
        val meterPerDegLon = 111_320.0 * cos(lat0.toRadians())
        val dx = (lon - lon0) * meterPerDegLon
        val dz = (lat - lat0) * meterPerDegLat
        return LocalXZ(dx.toFloat(), (-dz).toFloat())
    }

    private fun projectUserOntoPolyline(enuPoints: List<LocalXZ>): ProjectionResult? {
        if (enuPoints.size < 2) return null
        var bestDist2 = Float.MAX_VALUE
        var bestX = 0f
        var bestZ = 0f
        var bestSeg = 0
        var bestT = 0f
        for (i in 0 until enuPoints.size - 1) {
            val a = enuPoints[i]
            val b = enuPoints[i + 1]
            val vx = b.x - a.x
            val vz = b.z - a.z
            val segLen2 = vx * vx + vz * vz
            if (segLen2 < 1e-6f) continue
            val wx = -a.x
            val wz = -a.z
            var t = (wx * vx + wz * vz) / segLen2
            if (t < 0f) t = 0f else if (t > 1f) t = 1f
            val px = a.x + vx * t
            val pz = a.z + vz * t
            val d2 = px * px + pz * pz
            if (d2 < bestDist2) {
                bestDist2 = d2
                bestX = px
                bestZ = pz
                bestSeg = i
                bestT = t
            }
        }
        val dist = sqrt(bestDist2)
        return ProjectionResult(bestX, bestZ, dist, bestSeg, bestT)
    }

    data class ProjectionResult(val x: Float, val z: Float, val distance: Float, val segmentIndex: Int, val t: Float)

    data class GeoPoint(val lat: Double, val lon: Double)
    data class LocalXZ(val x: Float, val z: Float)
    private data class RouteArrowPlacement(
        val anchorNode: AnchorNode,
        val forward: FloatArray?,
        val yawDeg: Float,
        val modelNode: ModelNode,
        val basePosition: FloatArray
    )

    private fun Double.toRadians() = this * Math.PI / 180.0

    private fun arrowOffsetLabel(): String = when (arrowOffsetMode) {
        ArrowOffsetMode.NORMAL -> "Shift • Center"
        ArrowOffsetMode.RIGHT -> "Shift • Right"
        ArrowOffsetMode.LEFT -> "Shift • Left"
    }

    private fun currentLateralOffset(): Float = when (arrowOffsetMode) {
        ArrowOffsetMode.RIGHT -> lateralOffsetMeters
        ArrowOffsetMode.LEFT -> -lateralOffsetMeters
        ArrowOffsetMode.NORMAL -> 0f
    }

    private fun arrowElevationLabel(): String = when (arrowElevationMode) {
        ArrowElevationMode.VERTICAL -> "Tilt • Upright"
        ArrowElevationMode.FLAT -> "Tilt • Flat"
    }

    private fun arrowVisibilityLabel(): String = when (arrowVisibilityMode) {
        ArrowVisibilityMode.ALL -> "Mode • All"
        ArrowVisibilityMode.GUIDED -> "Mode • Guided"
    }

    private fun currentArrowPitch(): Float = when (arrowElevationMode) {
        ArrowElevationMode.VERTICAL -> 0f
        ArrowElevationMode.FLAT -> -90f
    }

    private fun alignProgressiveIndexToCamera(pose: Pose?) {
        if (routeArrowPlacements.isEmpty()) {
            progressiveArrowIndex = 0
            return
        }
        val candidate = bestGuidedArrowIndex(pose)
        progressiveArrowIndex = (candidate ?: 0).coerceIn(0, routeArrowPlacements.lastIndex)
    }

    private fun applyCurrentArrowTransforms() {
        val lateral = currentLateralOffset()
        val pitch = currentArrowPitch()
        routeArrowPlacements.forEach { placement ->
            placement.modelNode.rotation = Rotation(x = pitch, y = placement.yawDeg, z = 0f)
            val shiftX: Float
            val shiftZ: Float
            if (placement.forward != null && lateral != 0f) {
                val rx = placement.forward[2]
                val rz = -placement.forward[0]
                shiftX = rx * lateral
                shiftZ = rz * lateral
            } else {
                shiftX = 0f
                shiftZ = 0f
            }
            placement.modelNode.position = Position(shiftX, 0f, shiftZ)
        }
    }

    private fun applyArrowVisibility() {
        if (routeArrowPlacements.isEmpty()) {
            progressiveArrowIndex = 0
            return
        }
        progressiveArrowIndex = progressiveArrowIndex.coerceIn(0, routeArrowPlacements.lastIndex)
        when (arrowVisibilityMode) {
            ArrowVisibilityMode.ALL -> {
                routeArrowPlacements.forEach { placement ->
                    if (!placement.modelNode.isVisible) placement.modelNode.isVisible = true
                    if (!placement.anchorNode.isVisible) placement.anchorNode.isVisible = true
                }
            }
            ArrowVisibilityMode.GUIDED -> {
                routeArrowPlacements.forEachIndexed { index, placement ->
                    val visible = index == progressiveArrowIndex
                    if (placement.modelNode.isVisible != visible) placement.modelNode.isVisible = visible
                    if (placement.anchorNode.isVisible != visible) placement.anchorNode.isVisible = visible
                }
            }
        }
    }

    private fun updateProgressiveArrow(cameraPose: Pose) {
        if (arrowVisibilityMode != ArrowVisibilityMode.GUIDED) return
        if (routeArrowPlacements.isEmpty()) {
            progressiveArrowIndex = 0
            return
        }
        val candidate = bestGuidedArrowIndex(cameraPose)
        if (candidate == null) return
        val nextIndex = candidate.coerceAtLeast(progressiveArrowIndex).coerceAtMost(routeArrowPlacements.lastIndex)
        if (nextIndex != progressiveArrowIndex) {
            progressiveArrowIndex = nextIndex
            applyArrowVisibility()
        }
    }

    private fun bestGuidedArrowIndex(pose: Pose?): Int? {
        if (pose == null) return null
        var bestIndex = -1
        var bestDistSq = Float.MAX_VALUE
        val cx = pose.tx()
        val cz = pose.tz()
        routeArrowPlacements.forEachIndexed { index, placement ->
            val dx = placement.basePosition[0] - cx
            val dz = placement.basePosition[2] - cz
            val distSq = dx * dx + dz * dz
            val forward = placement.forward
            if (forward != null) {
                val dot = dx * forward[0] + dz * forward[2]
                if (dot < -progressiveAheadTolerance) {
                    return@forEachIndexed
                }
            }
            if (distSq < bestDistSq) {
                bestDistSq = distSq
                bestIndex = index
            }
        }
        if (bestIndex == -1) return null
        return bestIndex
    }

    private fun triggerManualRecalibration() {
        showLoadingOverlay("Recalibrating…")
        clearRouteAnchors()
        anchorsPlaced = false
        calibrated = false
        calibrationPose = null
        groundPlane = null
        groundY = null
        hasGroundPlane = false
        settleFrames = 0
        planeWaitFrames = 0
        headingWaitFrames = 0
        stableHeadingFrames = 0
        lostAnchorFrames = 0
        camYawWindow.clear()
        headingWindow.clear()
        latestTrueHeadingRad = null
        smoothedHeadingRad = null
        lastCameraPose = null
    }

    companion object {
        const val EXTRA_ROUTE_JSON = "route_json"
        const val EXTRA_USER_LAT = "user_lat"
        const val EXTRA_USER_LON = "user_lon"
        const val EXTRA_ROUTE_META_JSON = "route_meta_json"
        const val EXTRA_DEST_LAT = "dest_lat"
        const val EXTRA_DEST_LON = "dest_lon"
        const val EXTRA_DEST_NAME = "dest_name"
        const val EXTRA_DEST_ID = "dest_id"
        const val EXTRA_LOCK_ORIGIN = "lock_origin"
    }

    private fun calibrateOnce(frame: com.google.ar.core.Frame) {
        val camera = frame.camera
        if (camera.trackingState != TrackingState.TRACKING) throw IllegalStateException("Camera not tracking")

        val routeJson = intent.getStringExtra(EXTRA_ROUTE_JSON) ?: throw IllegalStateException("No route")
        val pts = parsePoints(routeJson)
        if (pts.size < 2) throw IllegalStateException("Need at least two points for calibration")

        refIndex = selectRefIndex(pts)
        val ref = pts[refIndex]
        val next = when {
            refIndex < pts.lastIndex -> pts[refIndex + 1]
            refIndex > 0 -> pts[refIndex - 1]
            else -> pts[1]
        }
        val zAxis = camera.pose.zAxis
        val forwardX = -zAxis[0]
        val forwardZ = -zAxis[2]
        val camYawInstant = atan2(forwardX.toDouble(), (-forwardZ).toDouble()).toFloat()
        val camYaw = circularMean(camYawWindow) ?: camYawInstant

        val heading = circularMean(headingWindow)
        if (heading != null) {
            yawOffsetRad = camYaw - heading
        } else {
            val enu = enuDelta(ref.lat, ref.lon, next.lat, next.lon)
            val routeYaw = atan2(enu.x.toDouble(), enu.z.toDouble()).toFloat()
            yawOffsetRad = routeYaw - camYaw
        }
        calibrationPose = camera.pose

        val planes = frame.getUpdatedTrackables(com.google.ar.core.Plane::class.java)
            .filter { it.trackingState == TrackingState.TRACKING && it.type == com.google.ar.core.Plane.Type.HORIZONTAL_UPWARD_FACING }
        val plane = planes.firstOrNull()
        if (plane != null) {
            groundY = plane.centerPose.ty().toFloat()
            groundPlane = plane
            hasGroundPlane = true
        } else {
            groundY = camera.pose.ty() - 1.8f
            hasGroundPlane = false
        }

        calibrated = true
        updateLoadingMessage("Searching for surface…")
    }

    private val rotationListener = object : SensorEventListener {
        private val rot = FloatArray(9)
        private val remap = FloatArray(9)
        private val orient = FloatArray(3)
        private val accel = FloatArray(3)
        private val magnet = FloatArray(3)
        private var hasAccel = false
        private var hasMag = false
        private var accelTimestamp = 0L
        private var magnetTimestamp = 0L

        override fun onSensorChanged(event: SensorEvent) {
            try {
                when (event.sensor.type) {
                    Sensor.TYPE_GEOMAGNETIC_ROTATION_VECTOR -> {
                        SensorManager.getRotationMatrixFromVector(rot, event.values)
                        processHeading(rot, HeadingSource.GEOMAGNETIC_VECTOR)
                    }
                    Sensor.TYPE_ROTATION_VECTOR -> {
                        SensorManager.getRotationMatrixFromVector(rot, event.values)
                        processHeading(rot, HeadingSource.ROTATION_VECTOR)
                    }
                    Sensor.TYPE_ACCELEROMETER -> {
                        System.arraycopy(event.values, 0, accel, 0, accel.size)
                        hasAccel = true
                        accelTimestamp = event.timestamp
                        if (readyForFusion()) computeAccelMagHeading()
                    }
                    Sensor.TYPE_MAGNETIC_FIELD -> {
                        System.arraycopy(event.values, 0, magnet, 0, magnet.size)
                        hasMag = true
                        magnetTimestamp = event.timestamp
                        if (readyForFusion()) computeAccelMagHeading()
                    }
                }
            } catch (_: Throwable) {
            }
        }

        private fun computeAccelMagHeading() {
            if (!readyForFusion()) return
            if (!SensorManager.getRotationMatrix(rot, null, accel, magnet)) return
            processHeading(rot, HeadingSource.ACC_MAG)
        }

        private fun readyForFusion(): Boolean {
            if (!hasAccel || !hasMag) return false
            val delta = kotlin.math.abs(accelTimestamp - magnetTimestamp)
            return delta <= 50_000_000L
        }

        private fun processHeading(matrix: FloatArray, source: HeadingSource) {
            val rotation = windowManager.defaultDisplay.rotation
            when (rotation) {
                Surface.ROTATION_0 -> {
                    SensorManager.remapCoordinateSystem(matrix, SensorManager.AXIS_X, SensorManager.AXIS_Z, remap)
                }
                Surface.ROTATION_90 -> {
                    SensorManager.remapCoordinateSystem(matrix, SensorManager.AXIS_Z, SensorManager.AXIS_MINUS_X, remap)
                }
                Surface.ROTATION_180 -> {
                    SensorManager.remapCoordinateSystem(matrix, SensorManager.AXIS_MINUS_X, SensorManager.AXIS_MINUS_Z, remap)
                }
                Surface.ROTATION_270 -> {
                    SensorManager.remapCoordinateSystem(matrix, SensorManager.AXIS_MINUS_Z, SensorManager.AXIS_X, remap)
                }
                else -> {
                    SensorManager.remapCoordinateSystem(matrix, SensorManager.AXIS_X, SensorManager.AXIS_Z, remap)
                }
            }
            SensorManager.getOrientation(remap, orient)
            val azimuth = orient[0]
            val decl = currentDeclinationRad()
            val trueHeading = wrapToPi(azimuth + decl)
            val filtered = blendHeading(trueHeading)
            latestTrueHeadingRad = filtered

            if (headingWindow.size >= maxHeadingSamples) headingWindow.removeFirst()
            headingWindow.addLast(filtered)

        }

        override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
    }

    private fun currentDeclinationRad(): Float {
        val latLon = when {
            userLat != null && userLon != null -> Pair(userLat!!, userLon!!)
            declinationFallback != null -> declinationFallback
            else -> {
                val approx = inferRouteAnchorLatLon()
                declinationFallback = approx
                approx
            }
        } ?: Pair(0.0, 0.0)
        return try {
            val geo = GeomagneticField(latLon.first.toFloat(), latLon.second.toFloat(), 0f, System.currentTimeMillis())
            Math.toRadians(geo.declination.toDouble()).toFloat()
        } catch (_: Exception) {
            0f
        }
    }

    private fun inferRouteAnchorLatLon(): Pair<Double, Double>? {
        val raw = intent.getStringExtra(EXTRA_ROUTE_JSON) ?: return null
        return try {
            val arr = JSONArray(raw.trim())
            if (arr.length() == 0) return null
            val first = arr.get(0)
            when (first) {
                is JSONArray -> Pair(first.getDouble(0), first.getDouble(1))
                is JSONObject -> {
                    val lat = first.optDouble("lat", Double.NaN)
                    val lon = first.optDouble("lon", Double.NaN)
                    if (lat.isNaN() || lon.isNaN()) null else Pair(lat, lon)
                }
                else -> null
            }
        } catch (_: Throwable) {
            null
        }
    }

    private fun blendHeading(newHeading: Float): Float {
        val current = smoothedHeadingRad
        val alpha = 0.2f
        val blended = if (current == null) {
            newHeading
        } else {
            val x = (1f - alpha) * cos(current.toDouble()) + alpha * cos(newHeading.toDouble())
            val y = (1f - alpha) * sin(current.toDouble()) + alpha * sin(newHeading.toDouble())
            atan2(y, x).toFloat()
        }
        smoothedHeadingRad = blended
        return blended
    }

    private fun wrapToPi(value: Float): Float {
        var v = value
        val twoPi = (2 * Math.PI).toFloat()
        while (v <= -Math.PI) v += twoPi
        while (v > Math.PI) v -= twoPi
        return v
    }

    private fun headingStdDevDeg(): Double? {
        if (headingWindow.isEmpty()) return null
        var sumSin = 0.0
        var sumCos = 0.0
        headingWindow.forEach {
            sumCos += cos(it.toDouble())
            sumSin += sin(it.toDouble())
        }
        val n = headingWindow.size.toDouble()
        val meanCos = sumCos / n
        val meanSin = sumSin / n
        val r = sqrt((meanCos * meanCos + meanSin * meanSin).coerceIn(0.0, 1.0))
        if (r <= 1e-6) return 180.0
        val stdRad = sqrt(-2.0 * ln(r))
        return Math.toDegrees(stdRad)
    }

    private fun circularMean(values: Collection<Float>): Float? {
        if (values.isEmpty()) return null
        var sumSin = 0.0
        var sumCos = 0.0
        values.forEach {
            sumCos += cos(it.toDouble())
            sumSin += sin(it.toDouble())
        }
        return atan2(sumSin, sumCos).toFloat()
    }

    private fun selectRefIndex(points: List<GeoPoint>): Int {
        val ulat = userLat
        val ulon = userLon
        if (ulat == null || ulon == null) return 0
        val mLon = 111_320.0 * cos(ulat.toRadians())
        val mLat = 111_320.0
        var minIdx = 0
        var minD2 = Double.MAX_VALUE
        points.forEachIndexed { idx, p ->
            val dx = (p.lon - ulon) * mLon
            val dz = (p.lat - ulat) * mLat
            val d2 = dx * dx + dz * dz
            if (d2 < minD2) {
                minD2 = d2
                minIdx = idx
            }
        }
        return minIdx
    }

    private fun clearRouteAnchors() {
        routeAnchorNodes.forEach { node ->
            arView.removeChildNode(node)
            node.anchor?.detach()
        }
        routeAnchorNodes.clear()
        routeArrowPlacements.clear()
        progressiveArrowIndex = 0
    }

    private fun initLoadingOverlay(parent: FrameLayout) {
        val overlay = FrameLayout(this).apply {
            setBackgroundColor(0x88000000.toInt())
            isClickable = true
            isFocusable = true
        }

        val content = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(dp(32), dp(32), dp(32), dp(32))
        }

        val progressBar = ProgressBar(this).apply {
            isIndeterminate = true
        }

        val messageView = TextView(this).apply {
            textSize = 16f
            setTextColor(0xFFFFFFFF.toInt())
            setPadding(0, dp(16), 0, 0)
            text = "Loading AR arrows…"
            gravity = Gravity.CENTER
        }

        val childParams = LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.WRAP_CONTENT,
            LinearLayout.LayoutParams.WRAP_CONTENT
        )
        content.addView(progressBar, childParams)
        content.addView(messageView, childParams)

        overlay.addView(
            content,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
        )

        parent.addView(
            overlay,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
        )

        loadingOverlay = overlay
        loadingMessageView = messageView
        showLoadingOverlay("Loading AR arrows…")
    }

    private fun showLoadingOverlay(message: String) {
        loadingOverlay?.post {
            loadingOverlay?.visibility = View.VISIBLE
            loadingMessageView?.text = message
        }
    }

    private fun updateLoadingMessage(message: String) {
        loadingMessageView?.post {
            loadingMessageView?.text = message
        }
    }

    private fun hideLoadingOverlay() {
        loadingOverlay?.post {
            loadingOverlay?.visibility = View.GONE
        }
    }

    private fun dp(value: Int): Int = (value * resources.displayMetrics.density).toInt()
}
