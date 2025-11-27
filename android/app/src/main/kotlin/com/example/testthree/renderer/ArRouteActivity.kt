package com.example.testthree.renderer

import android.Manifest
import android.app.AlertDialog
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.os.Bundle
import android.util.Log
import android.view.Gravity
import android.widget.*
import androidx.activity.ComponentActivity
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.view.setPadding
import com.google.ar.core.*
import io.github.sceneview.ar.ARSceneView
import com.google.ar.core.exceptions.NotTrackingException
import io.github.sceneview.ar.node.AnchorNode
import io.github.sceneview.node.ModelNode
import io.github.sceneview.math.Scale
import kotlin.math.sqrt
import kotlin.math.cos
// ML Kit for robust QR cross-validation
import com.google.mlkit.vision.barcode.BarcodeScannerOptions
import com.google.mlkit.vision.barcode.BarcodeScanning
import com.google.mlkit.vision.barcode.common.Barcode
import com.google.mlkit.vision.common.InputImage
import android.media.Image
import android.os.SystemClock
// GPS imports removed: QR-only renderer

/**
 * AR Route Activity:
 * 1. Loads route JSON from assets
 * 2. Detects reference image using ARCore Augmented Images (image name == route.qr_id)
 * 3. Composes each saved relative pose with detected image pose -> world pose
 * 4. Creates an Anchor per point and attaches a ModelNode (no manual translation override)
 * 5. Provides optional scale hack + debug overlay
 */
class ArRouteActivity : ComponentActivity() {

    private lateinit var sceneView: ARSceneView
    private lateinit var statusText: TextView
    private lateinit var btnRender: Button
    private lateinit var btnReset: Button
    private lateinit var btnToggleDebug: Button
    private lateinit var btnRescan: Button
    private lateinit var chkScaleHack: CheckBox
    private lateinit var debugText: TextView
    private lateinit var routeSpinner: Spinner
    private lateinit var routeSpinnerLabel: TextView

    private var loadedRoute: ArRoute? = null
    private var qrAnchor: Anchor? = null
    private var qrImage: AugmentedImage? = null
    private var qrImageName: String? = null
    private var routeRendered = false
    private var scaleHackEnabled = false // currently disabled feature
    private var firstWorldPoseLogged = false
    private var augmentedImagesConfigured = false
    private var augmentedImagesAttempted = false
    private var imageMismatchLoggedOnce = false
    private var trackingStableFrames = 0
    private var lastTrackingState: TrackingState? = null
    private var qrAnchorPoseFrameCount = 0
    private var deferredRouteRender = false
    private var shuttingDown = false
    private var buildingImageDb = false
    private var preparedImageDb: AugmentedImageDatabase? = null
    // Target QR ids we want the current session's Augmented Image DB to track
    private val desiredDbQrIds = mutableSetOf<String>()
    private var initialFastConfigApplied = false
    // Candidate voting to avoid misclassification flicker
    private var candidateQrId: String? = null
    private var candidateCount: Int = 0
    private val requiredConsecutiveDetections = 2
    // Once we detect/choose a QR, lock database and logic to this id to avoid cross-detections
    private var lockedQrId: String? = null
    // ML Kit barcode scan state
    private val barcodeScanner by lazy {
        val opts = BarcodeScannerOptions.Builder()
            .setBarcodeFormats(Barcode.FORMAT_QR_CODE)
            .build()
        BarcodeScanning.getClient(opts)
    }
    private var barcodeCandidate: String? = null
    private var barcodeCount: Int = 0
    private var barcodeProcessing = false
    private var lastBarcodeAttemptAtMs: Long = 0L
    private val barcodeAttemptIntervalMs = 220L
    private var barcodeDisabled: Boolean = false
    private var lastWrongQrToastAtMs: Long = 0L
    
    // Tunables
    private val requiredStableFramesForAnchor = 4   // camera frames in TRACKING before creating first anchor (tuned)
    private val requiredStableFramesForRender = 6   // frames after anchor creation before placing full route (tuned)
    // No clamping tracking now; we want exact authored coordinates

    // Track model nodes and their anchor parents for cleanup
    private val modelNodes = mutableListOf<ModelNode>()
    private val anchorNodes = mutableListOf<AnchorNode>()
    // Removed original scale tracking; scaling hack disabled
    
    // Batched placement state to handle large routes smoothly
    private data class PendingPlacement(
        val index: Int,
        val modelKey: String,
        val modelFile: String,
        val worldPose: Pose
    )
    private val pendingPlacements = ArrayDeque<PendingPlacement>()
    private var placingInBatches = false
    private val maxPlacementsPerFrame = 8

    // GPS correction state removed; keep yaw/scale/bias for non-GPS refinements
    private var correctionYawDeg: Float = 0f
    private var correctionScale: Float = 1f
    private var correctionBias: FloatArray = floatArrayOf(0f, 0f, 0f)
    private var lastCorrectionAppliedAtMs: Long = 0L
    private val correctionIntervalMs = 2000L // hysteresis: recompose at most every 2s
    private val maxRenderDistanceM = 30.0f
    private val maxRenderAngleDeg = 80f
    private var showDebugOverlay = true
    private var lastOverlayUpdateMs = 0L
    // Auto yaw alignment state
    private var routeForwardYawDeg: Float? = null
    private var lastRelCamPos: FloatArray? = null // camera position in QR frame
    private var lastAutoAlignAtMs: Long = 0L
    private var autoAlignEnabled: Boolean = false
    private var autoAlignActive: Boolean = false
    private val autoAlignIntervalMs = 700L
    private val autoAlignMaxStepDeg = 0.40f
    private val autoAlignMinMoveM = 0.25f
    private val autoAlignMinDot = 0.6f

    // Rendering/UX toggles
    // - arrowScaleMultiplier: scales only arrow models (left/right/forward) without affecting markers
    // - autoPlaceEnabled: when false, user must tap Render; QR locks will not auto-render
    private var arrowScaleMultiplier: Float = 2.0f
    private var autoPlaceEnabled: Boolean = false

    // Tilt compensation to prevent far arrows from pitching up without altering initial placement
    private var tiltCompEnabled: Boolean = false
    private var tiltAngleDeg: Float = 0f
    private val tiltMaxDeg: Float = 2.0f          // safety clamp
    private val tiltMinBaselineM: Float = 10.0f   // require enough forward span before applying
    private val tiltMinChangeDeg: Float = 0.05f   // ignore tiny noise

    // Near-arrow soft refinement
    private var nearRefineEnabled: Boolean = false
    private val nearRefineRadiusM = 1.25f
    private val nearRefineMaxStepDeg = 0.40f
    private val nearRefineCooldownMs = 900L
    private val nearRefineMinMoveM = 0.10f
    private var lastNearRefineAtMs: Long = 0L
    private var lastRefinedNearIdx: Int = -1

    // Per-route yaw persistence and UX hint
    private var firstRenderHintShown: Boolean = false

    // Checkpoint refinement removed in favor of chained-relative authored poses

    private val routeNameExtra: String? get() = intent.getStringExtra(EXTRA_ROUTE_FILE_NAME)
    // Planned navigation extras
    private val planFileExtra: String? get() = intent.getStringExtra(Companion.EXTRA_PLAN_FILE)
    private val planJsonExtra: String? get() = intent.getStringExtra(Companion.EXTRA_PLAN_JSON)
    private val destinationIdExtra: String? get() = intent.getStringExtra(Companion.EXTRA_DESTINATION_ID)

    // Planned navigation model/state
    enum class NavPhase { OUTDOOR, INDOOR }
    data class NavStep(
        val scan_qr: String,
        val route_file: String,
        // Use arrival_message if present; fallback to legacy arrival_prompt key
        val arrival_message: String? = null,
        // Optional per-step arrival tuning
        val arrival_radius_m: Float? = null,
        val arrival_dwell_ms: Long? = null,
        val require_facing_target: Boolean? = null,
        val min_heading_dot: Float? = null,
        val max_speed_mps: Float? = null
    )
    data class DestinationPlan(
        val id: String,
        val display_name: String,
        val steps: List<NavStep>,
        val building_id: String? = null,
        // Optional top-level final message for last step if step message omitted
        val final_arrival_message: String? = null
    )
    // Outdoor schema
    data class OutdoorPath(
        val id: String,
        val steps: List<NavStep>,
        val indoor_entry_qr: String? = null
    )
    data class OutdoorBuilding(
        val id: String,
        val display_name: String? = null,
        val paths: List<OutdoorPath>
    )
    data class OutdoorPlan(
        val buildings: List<OutdoorBuilding>
    )
    private var activeDestinationPlan: DestinationPlan? = null
    private var indoorPlan: DestinationPlan? = null
    private var outdoorPlan: OutdoorPlan? = null
    private var navPhase: NavPhase? = null
    private var currentStepIdx: Int = -1
    private var arrivalNotifiedForStep: Boolean = false
    // While a step-arrival dialog is shown, we must not auto-advance on next QR locks
    private var waitingForArrivalAck: Boolean = false
    private var singleArrivalNotified: Boolean = false
    private var currentRouteFile: String? = null
    // Arrival gating to prevent instant auto-advance right after render
    private var arrivalArmed: Boolean = false
    private var routeRenderedAtMs: Long = 0L
    private val arrivalArmDelayMs: Long = 2000L
    // Arrival hysteresis and motion state
    private var arrivalWithinSinceMs: Long? = null
    private var lastCamPoseWorld: Pose? = null
    private var lastCamPoseAtMs: Long = 0L
    private var lastCamSpeedMps: Float = 0f

    // Campus plan: allow QR-first then destination search flow
    private var campusPlanDestinations: List<DestinationPlan> = emptyList()
    private var campusPlanLoaded: Boolean = false
    private var destinationChosen: Boolean = false
    // When launched directly with a specific route file (EXTRA_ROUTE_FILE_NAME) we suppress
    // any campus plan destination prompts and route discovery spinner popups.
    private var singleRouteMode: Boolean = false

    /** Returns the expected QR id for the given step index (first step is the starting QR). */
    private fun expectedQrForStep(plan: DestinationPlan, idx: Int): String? {
        if (idx !in plan.steps.indices) return null
        return plan.steps[idx].scan_qr
    }

    // Canonical scan and floor snapping configuration
    private val FIXED_SCAN_DISTANCE_M = 1.0f
    private val ANCHOR_SPACING_M = 1.5f
    private val DEFAULT_ARRIVAL_RADIUS_M = 2.0f
    private val DEFAULT_ARRIVAL_DWELL_MS = 700L
    private val DEFAULT_REQUIRE_FACING = true
    private val DEFAULT_MIN_HEADING_DOT = 0.5f // ~60° cone
    private val DEFAULT_MAX_SPEED_MPS = 0.8f

    // (Reverted) No ground snap or lateral refine; rely on authored poses and QR tracking only

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val root = FrameLayout(this)
        setContentView(root)

        sceneView = ARSceneView(this).apply {
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
        }
        root.addView(sceneView)

        val overlay = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.WRAP_CONTENT
            )
            // Add safe top padding so status/logs are readable under cutouts and to push camera view down a bit
            val topPad = dp(64) + getStatusBarHeight()
            setPadding(dp(16), topPad, dp(16), dp(16))
        }
        // Intentionally do NOT add overlay to the root to keep the screen clean

        statusText = TextView(this).apply { text = "Initializing..." }
        overlay.addView(statusText)

    val controlsRow = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        overlay.addView(controlsRow)

        btnRender = Button(this).apply {
            text = "Render"
            isEnabled = false
            setOnClickListener { renderRouteIfPossible() }
        }
        controlsRow.addView(btnRender)

        btnReset = Button(this).apply {
            text = "Reset"
            setOnClickListener { resetScene() }
        }
        controlsRow.addView(btnReset)

        btnToggleDebug = Button(this).apply {
            text = "Dbg"
            setOnClickListener {
                showDebugOverlay = !showDebugOverlay
                debugText.visibility = if (showDebugOverlay) android.view.View.VISIBLE else android.view.View.GONE
            }
        }
        controlsRow.addView(btnToggleDebug)

        btnRescan = Button(this).apply {
            text = "Rescan"
            setOnClickListener { onRescanRequested() }
        }
        controlsRow.addView(btnRescan)

        // Manual yaw nudge buttons to fine-tune long-range alignment
        val btnYawLeft = Button(this).apply {
            text = "Yaw-"
            setOnClickListener { nudgeYaw(-0.5f) }
        }
        controlsRow.addView(btnYawLeft)
        val btnYawRight = Button(this).apply {
            text = "Yaw+"
            setOnClickListener { nudgeYaw(0.5f) }
        }
        controlsRow.addView(btnYawRight)

        // Scale hack temporarily removed; checkbox hidden
        chkScaleHack = CheckBox(this).apply { isEnabled = false; text = "Scale"; isChecked = false; visibility = android.view.View.GONE }
        controlsRow.addView(chkScaleHack)

        // Route selection UI (hidden until QR detected in discovery mode)
        routeSpinnerLabel = TextView(this).apply {
            text = "Select Route:"; setTextColor(Color.WHITE); visibility = android.view.View.GONE
        }
        overlay.addView(routeSpinnerLabel)

        routeSpinner = Spinner(this).apply { visibility = android.view.View.GONE }
        overlay.addView(routeSpinner)

        debugText = TextView(this).apply {
            setTextColor(Color.YELLOW)
            textSize = 12f
            gravity = Gravity.START
            setPadding(8)
        }

        // Minimal UI: add a single back button in the top-left corner
        val backButton = ImageButton(this).apply {
            contentDescription = "Back"
            setImageResource(android.R.drawable.ic_media_previous)
            background = android.graphics.drawable.ColorDrawable(Color.parseColor("#66000000"))
            setOnClickListener { onBackPressedDispatcher.onBackPressed() }
        }
        root.addView(backButton, FrameLayout.LayoutParams(dp(40), dp(40)).apply {
            gravity = Gravity.START or Gravity.TOP
            leftMargin = dp(12)
            topMargin = getStatusBarHeight() + dp(12)
        })

    // Read intent flags
    barcodeDisabled = intent.getBooleanExtra(EXTRA_DISABLE_BARCODE, false)
    autoPlaceEnabled = intent.getBooleanExtra(EXTRA_AUTO_PLACE, false)

    logDebug("Activity created. Requesting/validating camera permission. disabledBarcode=$barcodeDisabled autoPlace=$autoPlaceEnabled")
        requestCameraPermissionThenStart()
    }
    private val cameraPermissionLauncher =
        registerForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
            if (granted) {
                startAfterPermission()
            } else {
                showPermissionDeniedDialog()
            }
        }

    private fun requestCameraPermissionThenStart() {
        val granted = checkSelfPermission(Manifest.permission.CAMERA) == android.content.pm.PackageManager.PERMISSION_GRANTED
        if (granted) {
            logDebug("Camera permission already granted.")
            startAfterPermission()
            return
        }
        // Show an in-app rationale dialog with Allow / Not now
        AlertDialog.Builder(this)
            .setTitle("Camera permission required")
            .setMessage("We need the camera to scan the QR marker and render the AR route.")
            .setPositiveButton("Allow") { _, _ ->
                cameraPermissionLauncher.launch(Manifest.permission.CAMERA)
            }
            .setNegativeButton("Not now") { _, _ ->
                Toast.makeText(this, "Camera permission is required to continue", Toast.LENGTH_LONG).show()
                finish()
            }
            .setCancelable(false)
            .show()
    }
    private fun showPermissionDeniedDialog() {
        AlertDialog.Builder(this)
            .setTitle("Permission denied")
            .setMessage("Without camera access the AR renderer cannot function. You can enable it later from system settings.")
            .setPositiveButton("OK") { _, _ -> finish() }
            .setCancelable(false)
            .show()
    }

    private fun startAfterPermission() {
        logDebug("Starting AR initialization after permission.")
        // If we are in single route mode, skip loading campus plan entirely to avoid extra prompts.
        if (routeNameExtra == null) {
            runCatching { loadCampusDestinations("plans/campus_nav.json") }
                .onSuccess { dests ->
                    campusPlanDestinations = dests
                    campusPlanLoaded = dests.isNotEmpty()
                    if (campusPlanLoaded) {
                        logDebug("Campus plan loaded with ${dests.size} destinations. Flow: scan first, then pick destination.")
                    }
                }
                .onFailure { logDebug("Campus plan not available: ${it.message}") }
        } else {
            // Hard disable campus plan prompting when a specific route file is provided.
            campusPlanLoaded = false
            destinationChosen = true
            singleRouteMode = true
            logDebug("Single route mode: suppressing campus plan and destination selection UI.")
        }
        // Prefer planned navigation if provided
        if (!destinationIdExtra.isNullOrBlank() && (!planJsonExtra.isNullOrBlank() || !planFileExtra.isNullOrBlank())) {
            runCatching {
                val plan = loadDestinationPlan()
                indoorPlan = plan
                // Load outdoor plan (optional). Default asset path.
                outdoorPlan = runCatching { loadOutdoorPlan("plans/outdoor_nav.json") }.getOrNull()
                navPhase = null
                activeDestinationPlan = null
                currentStepIdx = -1
                desiredDbQrIds.clear()
                statusText.text = "Navigation to ${plan.display_name}: scan any relevant QR (outdoor or indoor) to begin."
                logDebug("Two-phase nav armed for building='${plan.building_id}'. Waiting for first QR to choose OUTDOOR/INDOOR phase.")
            }.onFailure {
                logDebug("Planned navigation init failed: ${it.message}. Falling back to legacy.")
            }
        } else {
            // If a route file name was passed we operate in legacy single-route mode.
            // Otherwise we enter discovery mode (scan QR first then present matching routes).
            if (routeNameExtra != null) {
                logDebug("Legacy single-route mode requested. routeNameExtra='${routeNameExtra}'")
                loadSpecificRoute(routeNameExtra!!)
                // Prefer building a single-image DB for this known id
                desiredDbQrIds.clear()
                if (loadedRoute == null) {
                    logDebug("Route load failed for '${routeNameExtra}'. desiredDbQrIds remains empty; staying in discovery mode.")
                } else {
                    loadedRoute?.qr_id?.let { id ->
                        desiredDbQrIds += id
                        logDebug("Prepared single-image DB targets: ${desiredDbQrIds.joinToString()}")
                    }
                }
            }
        }
        // We will configure the Augmented Image DB on the next session update using the current Session.
        setupSessionUpdateListener()
        // GPS removed: no fused location initialization
    }

    /** Load all destinations from campus plan JSON for search UI. */
    private fun loadCampusDestinations(assetPath: String): List<DestinationPlan> {
        val txt = assets.open(assetPath).bufferedReader().use { it.readText() }
        val obj = org.json.JSONObject(txt)
        val arr = obj.getJSONArray("destinations")
        val list = mutableListOf<DestinationPlan>()
        for (i in 0 until arr.length()) {
            val d = arr.getJSONObject(i)
            val id = d.getString("id")
            val display = d.optString("display_name", id)
            val buildingId = d.optString("building_id", "").ifBlank { null }
            val stepsJson = d.getJSONArray("steps")
            val steps = mutableListOf<NavStep>()
            for (j in 0 until stepsJson.length()) {
                val s = stepsJson.getJSONObject(j)
                val stepMsgRaw: String = when {
                    s.has("arrival_message") -> s.optString("arrival_message")
                    else -> s.optString("arrival_prompt")
                }
                steps += NavStep(
                    scan_qr = s.getString("scan_qr"),
                    route_file = s.optString("route_file", ""),
                    arrival_message = stepMsgRaw.takeIf { it.isNotBlank() },
                    arrival_radius_m = if (s.has("arrival_radius_m")) s.optDouble("arrival_radius_m", Double.NaN).toFloat().takeIf { it.isFinite() } else null,
                    arrival_dwell_ms = if (s.has("arrival_dwell_ms")) s.optLong("arrival_dwell_ms", -1L).takeIf { it > 0L } else null,
                    require_facing_target = if (s.has("require_facing_target")) s.optBoolean("require_facing_target", false) else null,
                    min_heading_dot = if (s.has("min_heading_dot")) s.optDouble("min_heading_dot", Double.NaN).toFloat().takeIf { it.isFinite() } else null,
                    max_speed_mps = if (s.has("max_speed_mps")) s.optDouble("max_speed_mps", Double.NaN).toFloat().takeIf { it.isFinite() } else null
                )
            }
            list += DestinationPlan(
                id = id,
                display_name = display,
                steps = steps,
                building_id = buildingId,
                final_arrival_message = d.optString("final_arrival_message").takeIf { it.isNotBlank() }
            )
        }
        return list
    }

    /** Extract building id from a QR id like "nab1_first_floor_middle" -> "nab1" */
    private fun buildingFromQr(qrId: String): String? {
        val idx = qrId.indexOf('_')
        return if (idx > 0) qrId.substring(0, idx) else null
    }

    /** Prompt the user to pick a destination after scanning a QR, filtered by building. */
    private fun promptDestinationSelectionForQr(qrId: String) {
        if (!campusPlanLoaded) return
        if (destinationChosen) return
        val b = buildingFromQr(qrId)
        // Filter destinations by building if we can infer it from the scanned QR; fall back to all
        val options = campusPlanDestinations.filter { d ->
            b?.let { bb -> d.building_id?.equals(bb, ignoreCase = true) == true } ?: true
        }.ifEmpty { campusPlanDestinations }
        if (options.isEmpty()) {
            statusText.text = "QR '$qrId' detected. No destinations found."; return
        }
        try {
            val names = options.map { it.display_name }
            AlertDialog.Builder(this)
                .setTitle("Select destination")
                .setItems(names.toTypedArray()) { _, which ->
                    val chosen = options[which]
                    indoorPlan = chosen
                    // Reset any previous active planned navigation state; phase will be chosen on first relevant QR
                    activeDestinationPlan = null
                    navPhase = null
                    currentStepIdx = -1
                    destinationChosen = true
                    // Widen detection to all QRs for this destination's steps; phase selection narrows later
                    desiredDbQrIds.clear()
                    chosen.steps.forEach { desiredDbQrIds += it.scan_qr }
                    augmentedImagesConfigured = false
                    statusText.text = "Selected ${chosen.display_name}. Scan any relevant QR to begin navigation."
                    logDebug("Destination '${chosen.display_name}' selected (steps=${chosen.steps.size}). Awaiting first QR to choose phase.")
                }
                .setNegativeButton("Cancel", null)
                .setCancelable(true)
                .show()
        } catch (t: Throwable) {
            logDebug("Destination selection prompt error: ${t.message}")
        }
    }

    // --- Canonical base: assume scanner is ~1m in front; zero pitch/roll, keep yaw (+ corrections) ---
    private fun canonicalBaseFromQr(qrPose: Pose): Pose {
        val yaw = getYawRadians(qrPose)
        val qYawOnly = buildYawQuat(Math.toDegrees(yaw.toDouble()).toFloat())
        // Offset 1m forward (camera-facing) along -Z of QR
        val offset = Pose.makeTranslation(0f, 0f, -FIXED_SCAN_DISTANCE_M)
        val off = qrPose.compose(offset)
        return Pose(floatArrayOf(off.tx(), off.ty(), off.tz()), qYawOnly)
    }

    private fun getYawRadians(p: Pose): Float {
        val q = p.rotationQuaternion
        val x=q[0]; val y=q[1]; val z=q[2]; val w=q[3]
        return kotlin.math.atan2(2f*(w*y + x*z), 1f - 2f*(y*y + z*z))
    }

    private fun correctedCanonicalBase(qrPose: Pose): Pose {
        val base = canonicalBaseFromQr(qrPose)
        return composeBaseWithCorrections(base)
    }

    // Snap pose Y to nearest horizontal upward-facing plane; preserve yaw
    private fun snapPoseToFloor(pose: Pose): Pose {
        val session = sceneView.session ?: return pose
        val planes = session.getAllTrackables(Plane::class.java)
        var best: Plane? = null
        var bestD2 = Float.MAX_VALUE
        for (pl in planes) {
            if (pl.trackingState != TrackingState.TRACKING) continue
            if (pl.type != Plane.Type.HORIZONTAL_UPWARD_FACING) continue
            val c = pl.centerPose
            val dx = c.tx() - pose.tx()
            val dz = c.tz() - pose.tz()
            val d2 = dx*dx + dz*dz
            if (d2 < bestD2) { bestD2 = d2; best = pl }
        }
        val y = best?.centerPose?.ty() ?: pose.ty()
        return Pose(floatArrayOf(pose.tx(), y, pose.tz()), pose.rotationQuaternion)
    }

    private fun distanceXZ(a: Pose, b: Pose): Float {
        val dx = a.tx() - b.tx()
        val dz = a.tz() - b.tz()
        return kotlin.math.sqrt(dx*dx + dz*dz)
    }

    private fun loadDestinationPlan(): DestinationPlan {
        val destId = requireNotNull(destinationIdExtra) { "Missing destinationId" }
        val jsonText = when {
            !planJsonExtra.isNullOrBlank() -> planJsonExtra!!
            !planFileExtra.isNullOrBlank() -> assets.open(planFileExtra!!).bufferedReader().use { it.readText() }
            else -> throw IllegalArgumentException("No plan provided")
        }
        val obj = org.json.JSONObject(jsonText)
        val arr = obj.getJSONArray("destinations")
        var matched: DestinationPlan? = null
        for (i in 0 until arr.length()) {
            val d = arr.getJSONObject(i)
            if (d.getString("id") == destId) {
                val display = d.optString("display_name", destId)
                val buildingId: String? = d.optString("building_id", "").ifBlank { null }
                val stepsJson = d.getJSONArray("steps")
                val steps = mutableListOf<NavStep>()
                for (j in 0 until stepsJson.length()) {
                    val s = stepsJson.getJSONObject(j)
                    // Prefer arrival_message, but support legacy arrival_prompt for backward compatibility
                    val stepMsgRaw: String = when {
                        s.has("arrival_message") -> s.optString("arrival_message")
                        else -> s.optString("arrival_prompt")
                    }
                    steps += NavStep(
                        scan_qr = s.getString("scan_qr"),
                        route_file = s.getString("route_file"),
                        arrival_message = stepMsgRaw.takeIf { it.isNotBlank() },
                        arrival_radius_m = if (s.has("arrival_radius_m")) s.optDouble("arrival_radius_m", Double.NaN).toFloat().takeIf { it.isFinite() } else null,
                        arrival_dwell_ms = if (s.has("arrival_dwell_ms")) s.optLong("arrival_dwell_ms", -1L).takeIf { it > 0L } else null,
                        require_facing_target = if (s.has("require_facing_target")) s.optBoolean("require_facing_target", false) else null,
                        min_heading_dot = if (s.has("min_heading_dot")) s.optDouble("min_heading_dot", Double.NaN).toFloat().takeIf { it.isFinite() } else null,
                        max_speed_mps = if (s.has("max_speed_mps")) s.optDouble("max_speed_mps", Double.NaN).toFloat().takeIf { it.isFinite() } else null
                    )
                }
                val finalMsgRaw: String = d.optString("final_arrival_message")
                matched = DestinationPlan(
                    id = destId,
                    display_name = display,
                    steps = steps,
                    building_id = buildingId,
                    final_arrival_message = finalMsgRaw.takeIf { it.isNotBlank() }
                )
                break
            }
        }
        requireNotNull(matched) { "Destination '$destId' not found in plan" }
        return matched
    }

    private fun loadOutdoorPlan(assetPath: String): OutdoorPlan {
        val txt = assets.open(assetPath).bufferedReader().use { it.readText() }
        val obj = org.json.JSONObject(txt)
        val buildingsArr = obj.getJSONArray("buildings")
        val buildings = mutableListOf<OutdoorBuilding>()
        for (i in 0 until buildingsArr.length()) {
            val b = buildingsArr.getJSONObject(i)
            val bid = b.getString("id")
            val bname: String? = b.optString("display_name", "").ifBlank { null }
            val pathsArr = b.getJSONArray("paths")
            val paths = mutableListOf<OutdoorPath>()
            for (j in 0 until pathsArr.length()) {
                val p = pathsArr.getJSONObject(j)
                val pid = p.getString("id")
                val entryQr: String? = p.optString("indoor_entry_qr", "").ifBlank { null }
                val stepsArr = p.getJSONArray("steps")
                val steps = mutableListOf<NavStep>()
                for (k in 0 until stepsArr.length()) {
                    val s = stepsArr.getJSONObject(k)
                    val stepMsgRaw: String = when {
                        s.has("arrival_message") -> s.optString("arrival_message")
                        else -> s.optString("arrival_prompt")
                    }
                    steps += NavStep(
                        scan_qr = s.getString("scan_qr"),
                        route_file = s.getString("route_file"),
                        arrival_message = stepMsgRaw.takeIf { it.isNotBlank() },
                        arrival_radius_m = if (s.has("arrival_radius_m")) s.optDouble("arrival_radius_m", Double.NaN).toFloat().takeIf { it.isFinite() } else null,
                        arrival_dwell_ms = if (s.has("arrival_dwell_ms")) s.optLong("arrival_dwell_ms", -1L).takeIf { it > 0L } else null,
                        require_facing_target = if (s.has("require_facing_target")) s.optBoolean("require_facing_target", false) else null,
                        min_heading_dot = if (s.has("min_heading_dot")) s.optDouble("min_heading_dot", Double.NaN).toFloat().takeIf { it.isFinite() } else null,
                        max_speed_mps = if (s.has("max_speed_mps")) s.optDouble("max_speed_mps", Double.NaN).toFloat().takeIf { it.isFinite() } else null
                    )
                }
                paths += OutdoorPath(id = pid, steps = steps, indoor_entry_qr = entryQr)
            }
            buildings += OutdoorBuilding(id = bid, display_name = bname, paths = paths)
        }
        return OutdoorPlan(buildings)
    }

    private fun choosePhaseForQr(qrId: String): Boolean {
        val indoor = indoorPlan
        val out = outdoorPlan
        // Try indoor first (user might be already indoors)
        if (indoor != null) {
            val idx = indoor.steps.indexOfFirst { it.scan_qr.equals(qrId, ignoreCase = true) }
            if (idx >= 0) {
                activeDestinationPlan = indoor
                navPhase = NavPhase.INDOOR
                currentStepIdx = idx
                desiredDbQrIds.clear(); desiredDbQrIds += indoor.steps[idx].scan_qr
                augmentedImagesConfigured = false
                statusText.text = "Indoor navigation to ${indoor.display_name}. Scan QR: ${indoor.steps[idx].scan_qr}"
                logDebug("Phase chosen: INDOOR at step $idx for QR '$qrId'")
                return true
            }
        }
        // Then try outdoor by building
        val bId = indoor?.building_id
        if (out != null && !bId.isNullOrBlank()) {
            val b = out.buildings.firstOrNull { it.id.equals(bId, ignoreCase = true) }
            if (b != null) {
                b.paths.forEach { path ->
                    val idx = path.steps.indexOfFirst { it.scan_qr.equals(qrId, ignoreCase = true) }
                    if (idx >= 0) {
                        activeDestinationPlan = DestinationPlan(
                            id = "outdoor:${b.id}:${path.id}",
                            display_name = b.display_name ?: "Outdoor path to ${b.id}",
                            steps = path.steps,
                            building_id = b.id,
                            final_arrival_message = null
                        )
                        navPhase = NavPhase.OUTDOOR
                        currentStepIdx = idx
                        desiredDbQrIds.clear(); desiredDbQrIds += path.steps[idx].scan_qr
                        augmentedImagesConfigured = false
                        statusText.text = "Outdoor navigation to ${b.display_name ?: b.id}. Scan QR: ${path.steps[idx].scan_qr}"
                        logDebug("Phase chosen: OUTDOOR (${path.id}) at step $idx for QR '$qrId'")
                        return true
                    }
                }
            }
        }
        return false
    }

    private fun onRescanRequested() {
        // Clear current lock/anchor, widen detection based on phase
        runCatching { qrAnchor?.detach() }
        qrAnchor = null
        qrImage = null
        qrImageName = null
        lockedQrId = null
        candidateQrId = null
        candidateCount = 0
        imageMismatchLoggedOnce = false
        augmentedImagesConfigured = false
        // Keep current step by default; include indoor entry / first indoor QR to help transition
        val plan = activeDestinationPlan
        if (plan != null && currentStepIdx in plan.steps.indices) {
            val currentQr = plan.steps[currentStepIdx].scan_qr
            desiredDbQrIds.clear()
            desiredDbQrIds += currentQr
            if (navPhase == NavPhase.OUTDOOR) {
                val bId = plan.building_id ?: indoorPlan?.building_id
                val b = outdoorPlan?.buildings?.firstOrNull { bId?.let { bid -> it.id.equals(bid, ignoreCase = true) } == true }
                val firstIndoorQr = indoorPlan?.steps?.firstOrNull()?.scan_qr
                // Add indoor entry QR if declared, else the first indoor QR as a hint
                val entry = b?.paths?.firstOrNull { it.steps.contains(plan.steps.getOrNull(currentStepIdx)) }?.indoor_entry_qr
                entry?.let { desiredDbQrIds += it }
                firstIndoorQr?.let { desiredDbQrIds += it }
            }
            statusText.text = "Rescan armed. Accepted QRs: ${desiredDbQrIds.joinToString()}"
        } else {
            // No active plan yet: allow any QR to choose phase
            desiredDbQrIds.clear()
            statusText.text = "Rescan: point to any QR to begin."
        }
    }

    private fun dp(v: Int): Int = (v * resources.displayMetrics.density).toInt()
    private fun getStatusBarHeight(): Int {
        val resId = resources.getIdentifier("status_bar_height", "dimen", "android")
        return if (resId > 0) resources.getDimensionPixelSize(resId) else 0
    }

    /**
     * Load route JSON with this priority:
     * 1. Internal app storage mirror: filesDir/AR_Routes/<name>.json (freshly authored routes)
     * 2. Packaged assets (legacy, pre-bundled routes)
     */
    private fun loadSpecificRoute(fileName: String) {
        val internalFile = java.io.File(filesDir, "AR_Routes/$fileName")
        var jsonString: String? = null
        var sourceDesc: String = ""
        if (internalFile.exists()) {
            jsonString = internalFile.readText()
            sourceDesc = "internal"
        } else {
            // Try direct packaged asset open first
            jsonString = try {
                assets.open(fileName).bufferedReader().use { it.readText() }.also { sourceDesc = "assets($fileName)" }
            } catch (directErr: Exception) {
                // Fallback: search all asset paths for a case-insensitive / normalized filename match (support subfolders / path changes / underscore vs space)
                val targetLower = fileName.lowercase()
                val normalizedTarget = targetLower.replace("_", "").replace(" ", "")
                val superNormalizedTarget = normalizedTarget.replace(Regex("[^a-z0-9]"), "")
                val allAssets = listAssetFilesRecursively("")
                val candidates = allAssets.filter { raw ->
                    val lower = raw.lowercase()
                    val base = raw.substringAfterLast('/').lowercase()
                    val normalizedBase = base.replace("_", "").replace(" ", "")
                    val superNormalizedBase = normalizedBase.replace(Regex("[^a-z0-9]"), "")
                    lower.endsWith(targetLower) || base == targetLower || normalizedBase == normalizedTarget || superNormalizedBase == superNormalizedTarget
                }
                val chosenPath: String? = if (candidates.isNotEmpty()) {
                    val c = candidates.minByOrNull { it.length } ?: candidates.first()
                    logDebug("Fallback (normalized) matched route file '$fileName' -> asset path '$c'")
                    c
                } else {
                    // Deep fuzzy: attempt token + Levenshtein scoring to rescue legacy names like 'nab Comlab 8.json' now renamed to 'nab303 computer laboratory 8.json'
                    val requestedBase = fileName.substringAfterLast('/')
                    val baseReqTokens = requestedBase.lowercase().split(Regex("[^a-z0-9]+")).filter { it.isNotBlank() }
                    // Expand common synonyms to help match historical names
                    fun expandSynonyms(tokens: List<String>): List<String> {
                        val out = mutableListOf<String>()
                        for (t in tokens) {
                            out += t
                            when (t) {
                                "comlab", "comlab8", "comlab9", "comlab10", "comlab11" -> { out += listOf("computer","laboratory") }
                                "cl" -> { out += listOf("computer","laboratory") }
                                "elem" -> { out += listOf("elementary") }
                                "jhs" -> { out += listOf("junior","highschool") }
                                "shs" -> { out += listOf("senior","highschool") }
                            }
                        }
                        return out
                    }
                    val reqTokens = expandSynonyms(baseReqTokens)
                    val reqTokenSet = reqTokens.toSet()
                    val reqNumeric = reqTokens.filter { it.any(Char::isDigit) }.toSet()
                    val requiresComputerLab = ("computer" in reqTokenSet || "laboratory" in reqTokenSet || reqTokens.contains("comlab"))
                    // Infer building context from active plans if any (e.g., nab, cb, elem, jhs, shs)
                    val contextBuilding: String? = run {
                        val fromPlan = indoorPlan?.building_id ?: activeDestinationPlan?.building_id
                        fromPlan?.lowercase()?.let { b ->
                            when {
                                b.startsWith("nab") -> "nab"
                                b.startsWith("cb") -> "cb"
                                b.startsWith("elem") || b.startsWith("elementary") -> "elem"
                                b.startsWith("jhs") || b.contains("junior") -> "jhs"
                                b.startsWith("shs") || b.contains("senior") -> "shs"
                                else -> null
                            }
                        }
                    }
                    fun tokenize(base: String): List<String> = base.lowercase().split(Regex("[^a-z0-9]+")).filter { it.isNotBlank() }
                    fun lev(a: String, b: String): Int {
                        if (a == b) return 0; if (a.isEmpty()) return b.length; if (b.isEmpty()) return a.length
                        val dp = IntArray(b.length + 1) { it }
                        for (i in a.indices) {
                            var prev = dp[0]; dp[0] = i + 1
                            for (j in b.indices) {
                                val cur = dp[j + 1]
                                dp[j + 1] = if (a[i] == b[j]) prev else minOf(prev + 1, dp[j + 1] + 1, dp[j] + 1)
                                prev = cur
                            }
                        }
                        return dp[b.length]
                    }
                    data class Scored(val path: String, val score: Double, val reason: String)
                    val scored = mutableListOf<Scored>()
                    // Pre-filter the universe: only JSONs, optionally same building, and enforce numeric/keyword constraints when present
                    val universe = allAssets.asSequence()
                        .filter { it.endsWith(".json") }
                        .filter { raw ->
                            if (contextBuilding == null) return@filter true
                            val base = raw.substringAfterLast('/').lowercase()
                            base.startsWith(contextBuilding)
                        }
                        .toList()
                    for (raw in universe) {
                        val base = raw.substringAfterLast('/')
                        val candTokens = tokenize(base)
                        val candTokenSet = candTokens.toSet()
                        val candNumeric = candTokens.filter { it.any(Char::isDigit) }.toSet()
                        // Hard constraints:
                        if (requiresComputerLab) {
                            val hasComLab = ("computer" in candTokenSet && "laboratory" in candTokenSet) || candTokenSet.contains("comlab")
                            if (!hasComLab) continue
                        }
                        if (reqNumeric.isNotEmpty() && reqNumeric.intersect(candNumeric).isEmpty()) {
                            // If the request mentions numbers, demand at least one shared numeric token
                            continue
                        }

                        val shared = reqTokenSet.intersect(candTokenSet).size
                        val importantTokens = listOf("computer","laboratory")
                        val importantShared = importantTokens.count { it in reqTokenSet && it in candTokenSet }
                        val tokenScore = if (reqTokens.isNotEmpty()) shared.toDouble() / reqTokens.size else 0.0
                        val importantBoost = importantShared * 0.2 // up to +0.4 if both match
                        val levDist = lev(superNormalizedTarget, base.lowercase().replace("_", "").replace(" ", "").replace(Regex("[^a-z0-9]"), ""))
                        val lengthPenalty = kotlin.math.abs(base.length - requestedBase.length) * 0.02
                        val firstTokenBoost = if (reqTokens.isNotEmpty() && candTokens.isNotEmpty() && reqTokens.first() == candTokens.first()) 0.1 else 0.0
                        val numericBoost = if (reqNumeric.isNotEmpty() && reqNumeric.intersect(candNumeric).isNotEmpty()) 0.2 else 0.0
                        val levPenalty = levDist * 0.03
                        val finalScore = tokenScore + importantBoost + firstTokenBoost + numericBoost - levPenalty - lengthPenalty
                        if (finalScore > 0.05) { // only keep plausible candidates
                            scored += Scored(raw, finalScore, "shared=$shared imp=$importantShared lev=$levDist")
                        }
                    }
                    val best = scored.maxByOrNull { it.score }
                    if (best == null || best.score < 0.25) { // require a stronger match now
                        statusText.text = "Failed to load route $fileName (no strong match)."; logDebug("Route load failure (weak match) '$fileName'. candidates=${scored.size}. Tried normalized & fuzzy; directErr=${directErr.message}")
                        null
                    } else {
                        logDebug("Fuzzy matched '$fileName' -> '${best.path}' score=${"%.3f".format(best.score)} (${best.reason})")
                        best.path
                    }
                }
                if (chosenPath == null) return
                assets.open(chosenPath).bufferedReader().use { it.readText() }.also { sourceDesc = "assets($chosenPath)" }
            }
        }
        loadedRoute = jsonString?.let { ArRouteParser.parse(it) }
        currentRouteFile = fileName
        loadedRoute?.let { rt ->
            statusText.text = "Loaded ($sourceDesc) route: ${rt.route_name}. Scan QR '${rt.qr_id}'."
            logDebug("Route loaded from $sourceDesc. qr_id='${rt.qr_id}', points=${rt.points.size}")
            validateRouteAssets(rt)
            routeForwardYawDeg = estimateRouteForwardYaw(rt)
            logDebug("Estimated route forward yaw=${"%.2f".format(routeForwardYawDeg ?: 0f)}°")
            // Load persisted yaw if available
            correctionYawDeg = loadPersistedYaw(rt.qr_id, rt.route_name)
            logDebug("Loaded persisted yaw=${"%.2f".format(correctionYawDeg)}° for ${rt.qr_id}/${rt.route_name}")
            // Ensure desiredDbQrIds reflects the loaded route even if loaded later (not only in startAfterPermission)
            desiredDbQrIds.clear(); desiredDbQrIds += rt.qr_id; augmentedImagesConfigured = false
        } ?: run { statusText.text = "Parsed route null"; logDebug("Parsed route null") }
    }

    /** After detecting a QR in discovery mode, find all available routes referencing that qr_id. */
    private fun discoverRoutesForQr(qrId: String) {
        if (singleRouteMode) {
            // In single route mode we already loaded a route; ignore discovery to avoid popup.
            logDebug("Ignoring route discovery for QR '$qrId' (singleRouteMode).")
            return
        }
        val candidates = mutableListOf<Pair<String, ArRoute>>()
        // Internal mirror
        val internalDir = java.io.File(filesDir, "AR_Routes")
        internalDir.listFiles { f -> f.isFile && f.name.endsWith(".json") }?.forEach { f ->
            runCatching { ArRouteParser.parse(f.readText()) }.getOrNull()?.let { r -> if (r.qr_id == qrId) candidates += f.name to r }
        }
        // Assets (search recursively so you can place routes under assets/routes/ or similar)
        runCatching {
            listAssetFilesRecursively("")
                .filter { it.endsWith(".json") }
                .forEach { path ->
                    // Skip if internal provided the same base name; otherwise keep full asset path
                    val base = path.substringAfterLast('/')
                    if (candidates.any { it.first == base || it.first == path }) return@forEach
                    val txt = runCatching { assets.open(path).bufferedReader().use { it.readText() } }.getOrNull() ?: return@forEach
                    val route = runCatching { ArRouteParser.parse(txt) }.getOrNull() ?: return@forEach
                    if (route.qr_id == qrId) candidates += path to route
                }
        }.onFailure { logDebug("Asset route scan failure: ${it.message}") }

        if (candidates.isEmpty()) {
            statusText.text = "QR '$qrId' detected. No routes found."; return
        }
        // Populate spinner
    val displayNames = candidates.map { (file, route) -> "${route.route_name}  (${file.substringAfterLast('/')})" }
    routeSpinner.adapter = ArrayAdapter(this, android.R.layout.simple_spinner_dropdown_item, displayNames)
        routeSpinner.visibility = android.view.View.VISIBLE
        routeSpinnerLabel.visibility = android.view.View.VISIBLE
    statusText.text = "QR '$qrId' detected. Select a route, then tap Render. We'll lock to the QR and place the route."
    btnRender.isEnabled = true
        // On selection load chosen route into memory (do not render until user presses Render)
        routeSpinner.onItemSelectedListener = object : AdapterView.OnItemSelectedListener {
            override fun onItemSelected(parent: AdapterView<*>?, view: android.view.View?, position: Int, id: Long) {
                val (fileName, route) = candidates[position]
                loadedRoute = route
                qrImageName = route.qr_id
                logDebug("Prepared route '${route.route_name}' from file $fileName (points=${route.points.size}) awaiting Render press.")
                validateRouteAssets(route)
                routeForwardYawDeg = estimateRouteForwardYaw(route)
                logDebug("Estimated route forward yaw=${"%.2f".format(routeForwardYawDeg ?: 0f)}°")
                // Load persisted yaw for this route selection
                correctionYawDeg = loadPersistedYaw(route.qr_id, route.route_name)
                logDebug("Loaded persisted yaw=${"%.2f".format(correctionYawDeg)}° for ${route.qr_id}/${route.route_name}")
                // If a previous route was already rendered in this session, clear it so a new Render works
                if (routeRendered) {
                    clearRenderedNodes()
                    routeRendered = false
                    firstWorldPoseLogged = false
                }
                // Hard-lock to this QR id to prevent other images from triggering logs or votes
                if (lockedQrId != route.qr_id) {
                    lockedQrId = route.qr_id
                    imageMismatchLoggedOnce = false
                    reconfigureAugmentedImagesForSingleId(route.qr_id)
                }
                // Allow immediate render; we'll defer until anchor exists if necessary
                btnRender.isEnabled = true
                statusText.text = "Selected '${route.route_name}'. Tap Render and hold steady on the QR."
            }
            override fun onNothingSelected(parent: AdapterView<*>?) {}
        }
    }
    private fun setupSessionUpdateListener() {
        sceneView.onSessionUpdated = { session: Session, frame: Frame ->
            val camState = frame.camera.trackingState
            if (camState == TrackingState.TRACKING) {
                trackingStableFrames++
            } else {
                trackingStableFrames = 0
            }
            lastTrackingState = camState

            // Apply a minimal fast config immediately on first frame to ensure no startup stall.
            if (!initialFastConfigApplied) {
                runCatching {
                    val cfg = Config(session).apply {
                        planeFindingMode = Config.PlaneFindingMode.DISABLED
                        updateMode = Config.UpdateMode.LATEST_CAMERA_IMAGE
                        focusMode = Config.FocusMode.AUTO
                    }
                    session.configure(cfg)
                }
                initialFastConfigApplied = true
            }

            // Apply Augmented Images DB for the CURRENT session; build fresh DB to avoid cross-session reuse.
            if (!augmentedImagesConfigured) configureAugmentedImagesIfReady(session)
            // Start scanning immediately even if not yet TRACKING, so user perceives zero delay
            maybeScanBarcodeFromFrame(frame)
            if (!routeRendered) {
                if (loadedRoute != null) processAugmentedImages(frame) else processAugmentedImagesDiscovery(frame)
            }
            // GPS corrections removed; rely purely on QR-relative poses
            // Auto-align yaw from observed camera motion along the route
            maybeAutoAlignYaw(frame)
            // Near any arrow refinement is handled later in the frame together with lateral drift
            // Checkpoint refinement removed
            // Update on-screen debug overlay at ~10 Hz
            updateDebugOverlay()
            
            // If we're in the middle of batch placement, place a few per frame to keep UI responsive
            if (placingInBatches && pendingPlacements.isNotEmpty()) {
                val sessionNow = sceneView.session
                if (sessionNow != null && lastTrackingState == TrackingState.TRACKING) {
                    var placedThisFrame = 0
                    while (pendingPlacements.isNotEmpty() && placedThisFrame < maxPlacementsPerFrame) {
                        val next = pendingPlacements.removeFirst()
                        placeSingleModel(next)
                        placedThisFrame++
                    }
                    if (pendingPlacements.isEmpty()) {
                        placingInBatches = false
                        routeRendered = true
                        statusText.text = "Route rendered: ${loadedRoute?.route_name} (image=$qrImageName)"
                        logDebug("Finished batched placement for route '${loadedRoute?.route_name}'.")
                        // Arm arrival after a short delay to avoid instant step-advance
                        routeRenderedAtMs = SystemClock.elapsedRealtime()
                        arrivalArmed = false
                        // Planned mode: track ONLY the current step QR. Next steps remain locked until arrival + advance.
                        activeDestinationPlan?.let { plan ->
                            val currQr = expectedQrForStep(plan, currentStepIdx)
                            desiredDbQrIds.clear()
                            if (currQr != null) desiredDbQrIds += currQr
                            augmentedImagesConfigured = false
                            logDebug("Tracking current step QR: ${desiredDbQrIds.joinToString()}")
                        }
                        if (!firstRenderHintShown) {
                            Toast.makeText(this, "Tip: Walk straight 2–3 m for auto-align. Use Yaw± if far arrows drift.", Toast.LENGTH_LONG).show()
                            firstRenderHintShown = true
                        }
                    } else {
                        statusText.text = "Placing ${pendingPlacements.size} more..."
                    }
                }
            }

            // Deferred full route render until anchor has remained stable enough (only if auto-place is enabled)
            if (autoPlaceEnabled && !routeRendered && deferredRouteRender && qrAnchor != null && trackingStableFrames >= requiredStableFramesForRender) {
                logDebug("Stable tracking achieved (frames=$trackingStableFrames). Proceeding with deferred route render.")
                renderRouteIfPossible()
                deferredRouteRender = false
            }

            // Distance-based visibility culling to reduce load outdoors
            updateModelVisibility(frame)

            // Planned flow: auto-load route when expected QR locks (but don't override an arrival dialog)
            maybeAdvancePlannedFlowOnQrLock()
            // Arm arrival after a short delay post-render
            if (activeDestinationPlan != null && routeRendered && !arrivalArmed) {
                val now = SystemClock.elapsedRealtime()
                if (now - routeRenderedAtMs >= arrivalArmDelayMs) arrivalArmed = true
            }
            // Arrival detection for current route
            checkArrival(frame)

            // Near-arrow refine
            maybeRefineNearArrow(frame)
        }
    }

    // If planned navigation is active, auto-load the step's route when the expected QR is locked
    private fun maybeAdvancePlannedFlowOnQrLock() {
        val plan = activeDestinationPlan ?: return
        if (currentStepIdx !in plan.steps.indices) return
        if (waitingForArrivalAck) return // Wait for user to acknowledge arrival before advancing
        val expectedQr = expectedQrForStep(plan, currentStepIdx)
        // Strict gating: ignore any QR except the EXPECTED one for this step.
        if (expectedQr != null && lockedQrId == expectedQr) {
            val step = plan.steps[currentStepIdx]
            val targetFile = step.route_file
            // Instruction-only step support: if route_file is null/blank, show the message and advance.
            if (targetFile.isBlank()) {
                if (!arrivalNotifiedForStep && !waitingForArrivalAck) {
                    val msg = step.arrival_message ?: "Proceed to the next step and scan the next QR to continue."
                    arrivalNotifiedForStep = true
                    waitingForArrivalAck = true
                    try {
                        AlertDialog.Builder(this)
                            .setTitle(plan.display_name)
                            .setMessage(msg)
                            .setCancelable(false)
                            .setPositiveButton("OK") { _, _ ->
                                waitingForArrivalAck = false
                                // Advance and preserve existing lock so if the next QR is already locked we can load immediately
                                advancePlannedStep(preserveExistingLock = true)
                                // Attempt immediate load if next step is already locked and has a route
                                val next = activeDestinationPlan
                                val idx = currentStepIdx
                                if (next != null && idx in next.steps.indices) {
                                    val nextQr = expectedQrForStep(next, idx)
                                    val nextRoute = next.steps[idx].route_file
                                    if (!nextRoute.isBlank() && nextQr != null && nextQr == lockedQrId) {
                                        logDebug("Instruction-only step acknowledged. Next QR '$nextQr' already locked. Loading '$nextRoute'.")
                                        loadSpecificRoute(nextRoute)
                                        if (autoPlaceEnabled) {
                                            deferredRouteRender = true
                                        } else {
                                            statusText.text = "Route loaded. Press Render to place."
                                        }
                                        arrivalNotifiedForStep = false
                                        routeRendered = false
                                    }
                                }
                            }
                            .show()
                    } catch (_: Throwable) {
                        waitingForArrivalAck = false
                    }
                }
                return
            }
            // Normal step with a route file
            if (currentRouteFile != targetFile) {
                logDebug("Expected QR '$expectedQr' locked. Loading route file '$targetFile'")
                loadSpecificRoute(targetFile)
                // Ensure rendering kicks in when anchor is stable if auto-place is enabled; otherwise wait for manual render
                if (autoPlaceEnabled) {
                    deferredRouteRender = true
                } else {
                    statusText.text = "Route loaded. Press Render to place."
                }
                arrivalNotifiedForStep = false
                routeRendered = false
            }
        }
    }

    // Arrival detection against destination marker
    private fun checkArrival(frame: Frame) {
        val route = loadedRoute ?: return
        if (!routeRendered) return
        val qrPose = qrAnchor?.pose ?: return
        // Avoid repeated notifications
        if (activeDestinationPlan == null && singleArrivalNotified) return
        if (activeDestinationPlan != null && arrivalNotifiedForStep) return
        // In planned flow, don't trigger arrival immediately after render
        if (activeDestinationPlan != null && !arrivalArmed) return
        if (waitingForArrivalAck) return

    // Use the same base as placement: raw QR pose (exact JSON-relative placement)
    val base = qrPose
        val dest = route.points.lastOrNull {
            it.model.equals("destination_marker", true) || it.model.equals("target", true)
        } ?: return
        val destWorld = base.compose(buildSavedPose(route, dest))
        val cam = try { frame.camera.displayOrientedPose } catch (_: Throwable) { frame.camera.pose }

        // Compute horizontal distance on XZ to ignore height jitter
        val distXZ = distanceXZ(destWorld, cam)

        // Per-step arrival configuration (if any)
        val plan = activeDestinationPlan
        val stepCfg = if (plan != null && currentStepIdx in plan.steps.indices) plan.steps[currentStepIdx] else null
        val radiusM = stepCfg?.arrival_radius_m ?: DEFAULT_ARRIVAL_RADIUS_M
        val dwellMs = stepCfg?.arrival_dwell_ms ?: DEFAULT_ARRIVAL_DWELL_MS
        val requireFacing = stepCfg?.require_facing_target ?: DEFAULT_REQUIRE_FACING
        val minDot = stepCfg?.min_heading_dot ?: DEFAULT_MIN_HEADING_DOT
        val maxSpeed = stepCfg?.max_speed_mps ?: DEFAULT_MAX_SPEED_MPS

        // Estimate camera speed (simple finite difference)
        val now = SystemClock.elapsedRealtime()
        if (lastCamPoseAtMs > 0L && lastCamPoseWorld != null) {
            val dt = (now - lastCamPoseAtMs).coerceAtLeast(1L).toFloat() / 1000f
            val lp = lastCamPoseWorld!!
            val dxs = cam.tx() - lp.tx()
            val dys = cam.ty() - lp.ty()
            val dzs = cam.tz() - lp.tz()
            val d = kotlin.math.sqrt(dxs*dxs + dys*dys + dzs*dzs)
            lastCamSpeedMps = d / dt
        }
        lastCamPoseWorld = cam
        lastCamPoseAtMs = now

        // Check heading if required: dot(camForward, toDest) >= minDot
        var headingOk = true
        if (requireFacing) {
            val camFwd = cameraForward(cam)
            val toDest = floatArrayOf(destWorld.tx() - cam.tx(), destWorld.ty() - cam.ty(), destWorld.tz() - cam.tz())
            val n1 = normalize(camFwd)
            val n2 = normalize(toDest)
            val dot = n1[0]*n2[0] + n1[1]*n2[1] + n1[2]*n2[2]
            headingOk = dot >= minDot
        }

        val inside = distXZ <= radiusM && lastCamSpeedMps <= maxSpeed && headingOk
        if (!inside) {
            arrivalWithinSinceMs = null
            return
        }
        if (arrivalWithinSinceMs == null) arrivalWithinSinceMs = now
        val dwellOk = now - (arrivalWithinSinceMs ?: now) >= dwellMs
        if (!dwellOk) return

        if (inside && dwellOk) {
            if (activeDestinationPlan == null) {
                singleArrivalNotified = true
                // Legacy single-route mode: show a single arrival message
                try {
                    AlertDialog.Builder(this)
                        .setTitle("Arrived")
                        .setMessage("You have arrived at your destination.")
                        .setPositiveButton("OK", null)
                        .show()
                } catch (_: Throwable) { }
            } else {
                val planNonNull = activeDestinationPlan!!
                val isLast = currentStepIdx == planNonNull.steps.lastIndex
                val step = planNonNull.steps[currentStepIdx]
                val message = step.arrival_message
                    ?: if (isLast) planNonNull.final_arrival_message else null
                    ?: if (isLast) "You have arrived at your destination." else "Scan the next QR to continue."
                arrivalNotifiedForStep = true
                waitingForArrivalAck = true
                try {
                    AlertDialog.Builder(this)
                        .setTitle(if (isLast) "Arrived" else planNonNull.display_name)
                        .setMessage(message)
                        .setCancelable(false)
                        .setPositiveButton("OK") { _, _ ->
                            waitingForArrivalAck = false
                            arrivalWithinSinceMs = null
                            if (isLast) {
                                statusText.text = "Navigation complete: ${planNonNull.display_name}"
                                Toast.makeText(this, "Navigation complete.", Toast.LENGTH_LONG).show()
                            } else {
                                // Advance to the next step; if it's already locked, load immediately
                                val nextQr = expectedQrForStep(planNonNull, currentStepIdx + 1)
                                val nextStep = planNonNull.steps.getOrNull(currentStepIdx + 1)
                                val nextRoute = nextStep?.route_file
                                advancePlannedStep(preserveExistingLock = true)
                                if (nextQr != null && nextQr == lockedQrId) {
                                    if (!nextRoute.isNullOrBlank()) {
                                        logDebug("Next QR '$nextQr' already locked after ACK. Loading '$nextRoute' now.")
                                        loadSpecificRoute(nextRoute)
                                        if (autoPlaceEnabled) {
                                            deferredRouteRender = true
                                        } else {
                                            statusText.text = "Route loaded. Press Render to place."
                                        }
                                        arrivalNotifiedForStep = false
                                        routeRendered = false
                                    } else {
                                        // Instruction-only next step: show its arrival message immediately and keep scanning
                                        val msg2 = nextStep?.arrival_message ?: "Proceed to the next step and scan the next QR to continue."
                                        Toast.makeText(this, msg2, Toast.LENGTH_LONG).show()
                                        arrivalNotifiedForStep = false
                                        routeRendered = false
                                    }
                                }
                            }
                        }
                        .show()
                } catch (_: Throwable) { waitingForArrivalAck = false }
            }
        }
    }

    private fun advancePlannedStep(preserveExistingLock: Boolean = false) {
        val plan = activeDestinationPlan ?: return
        if (currentStepIdx !in plan.steps.indices) return
        if (currentStepIdx == plan.steps.lastIndex) {
            statusText.text = "Navigation complete: ${plan.display_name}"
            Toast.makeText(this, "Navigation complete.", Toast.LENGTH_LONG).show()
            return
        }
        currentStepIdx += 1
        arrivalNotifiedForStep = false
        routeRendered = false
        arrivalArmed = false
        waitingForArrivalAck = false
        arrivalWithinSinceMs = null
        lastCamSpeedMps = 0f
        // Clear current rendered nodes and release the old QR anchor to unlock scanning for the next step
        clearRenderedNodes()
        runCatching { qrAnchor?.detach() }
        qrAnchor = null
        qrImage = null
        qrImageName = null
        qrAnchorPoseFrameCount = 0
        imageMismatchLoggedOnce = false
        // Clear the previously loaded route so we switch to lock-and-load behavior for the next step
        loadedRoute = null
        currentRouteFile = null
        // Unlock and expect next QR id
        val nextQr = expectedQrForStep(plan, currentStepIdx)
        desiredDbQrIds.clear()
        if (nextQr != null) desiredDbQrIds += nextQr
        // Preserve the lock if we already have the next QR to allow immediate load
        lockedQrId = if (preserveExistingLock && nextQr != null && lockedQrId == nextQr) nextQr else null
        candidateQrId = null
        candidateCount = 0
        statusText.text = "Proceed and scan QR: ${nextQr ?: "unknown"}"
        logDebug("Advanced to step ${currentStepIdx + 1}/${plan.steps.size}; expecting '$nextQr'")
        augmentedImagesConfigured = false
    }

    private fun maybeRefineNearArrow(frame: Frame) {
        if (!nearRefineEnabled) return
        if (!routeRendered) return
        if (anchorNodes.isEmpty()) return
    val basePose = qrAnchor?.pose ?: return
        val route = loadedRoute ?: return
        if (lastTrackingState != TrackingState.TRACKING) return
        val now = SystemClock.elapsedRealtime()
        if (now - lastNearRefineAtMs < nearRefineCooldownMs) return
        // Camera pose in world, then relative to QR
        val camPose = try { frame.camera.displayOrientedPose } catch (_: Throwable) { frame.camera.pose }
        val rel = basePose.inverse().compose(camPose)
        val camX = rel.tx(); val camZ = rel.tz()
        // Find nearest anchor within radius in world space
        var nearestIdx = -1
        var nearestDist = Float.MAX_VALUE
        anchorNodes.forEachIndexed { idx, an ->
            val p = an.anchor.pose
            // Transform anchor world pose to QR frame to measure distance in route-local XZ
            val local = basePose.inverse().compose(p)
            val dx = local.tx() - camX
            val dz = local.tz() - camZ
            val d = kotlin.math.sqrt(dx*dx + dz*dz)
            if (d < nearestDist) { nearestDist = d; nearestIdx = idx }
        }
        if (nearestIdx < 0 || nearestDist > nearRefineRadiusM) return
        // Basic motion gating to avoid jitter: require small forward movement since last refine
        val last = lastRelCamPos
        if (last != null) {
            val dx = camX - last[0]
            val dz = camZ - last[2]
            val moved = kotlin.math.sqrt(dx*dx + dz*dz)
            if (moved < nearRefineMinMoveM) return
        }
        // Compute motion yaw and route forward yaw; apply a tiny step towards alignment
        val routeYaw = routeForwardYawDeg ?: return
        val prev = lastRelCamPos ?: return
        val dxm = camX - prev[0]
        val dzm = camZ - prev[2]
        val moveYawDeg = (kotlin.math.atan2(dxm.toDouble(), dzm.toDouble()) * 180.0 / Math.PI).toFloat()
        // If movement is roughly along route, adjust yaw a bit
        val moveVec = floatArrayOf(kotlin.math.sin(Math.toRadians(moveYawDeg.toDouble())).toFloat(), kotlin.math.cos(Math.toRadians(moveYawDeg.toDouble())).toFloat())
        val routeVec = floatArrayOf(kotlin.math.sin(Math.toRadians(routeYaw.toDouble())).toFloat(), kotlin.math.cos(Math.toRadians(routeYaw.toDouble())).toFloat())
        val dot = moveVec[0]*routeVec[0] + moveVec[1]*routeVec[1]
        if (dot < autoAlignMinDot) return
        // Target yaw correction so arrows face along motion
        var target = moveYawDeg - routeYaw
        while (target > 180f) target -= 360f
        while (target < -180f) target += 360f
        val step = clamp(target - correctionYawDeg, -nearRefineMaxStepDeg, nearRefineMaxStepDeg)
        if (kotlin.math.abs(step) < 1e-3f) return
        correctionYawDeg += step
        lastNearRefineAtMs = now
        lastRefinedNearIdx = nearestIdx
        logDebug("Near-refine yaw idx=$nearestIdx d=${"%.2f".format(nearestDist)}m step=${"%+.2f".format(step)}° -> ${"%.2f".format(correctionYawDeg)}°")
        // Persist and re-render
        savePersistedYaw(route.qr_id, route.route_name, correctionYawDeg)
        // Re-render relative to raw QR base to preserve exact JSON placement
        startBatchedPlacement(route, basePose)
    }

    /** Build the augmented image database in background using Bitmaps to avoid UI thread stalls. */
    private fun prepareImageDbInBackground() {
        if (buildingImageDb || preparedImageDb != null) return
        buildingImageDb = true
    // No UI loading text to avoid perceived delay
        // Ensure we have a Session before building the DB. Poll via post until available, then build off-thread.
        fun awaitSessionAndBuild() {
            val session = sceneView.session
            if (session == null) {
                sceneView.postDelayed({ awaitSessionAndBuild() }, 200)
                return
            }
            Thread {
                try {
                    val db = AugmentedImageDatabase(session)
                    var added = 0
                    val targets = if (desiredDbQrIds.isNotEmpty()) desiredDbQrIds.toList() else emptyList()
                    if (targets.isNotEmpty()) {
                        targets.forEach { id ->
                            val name = "$id.png"
                            val bmp = runCatching { assets.open(name).use { BitmapFactory.decodeStream(it) } }.getOrNull()
                            bmp?.let {
                                runCatching { try { db.addImage(id, it, QR_PHYSICAL_WIDTH_METERS) } catch (_: Exception) { db.addImage(id, it) } }
                                added++
                                it.recycle()
                            }
                        }
                    } else {
                        // Discovery mode placeholder: do not add all images to avoid startup stalls
                        // We will reconfigure once ML Kit locks a QR id
                    }
                    preparedImageDb = db
                    runOnUiThread {
                        // Keep UI clean; optional subtle status
                        statusText.text = if (loadedRoute != null) "Scan '${loadedRoute?.qr_id}'." else "Scan a QR."
                    }
                } catch (e: Exception) {
                    logDebug("Image DB build error: ${e.message}")
                } finally {
                    buildingImageDb = false
                }
            }.start()
        }
        sceneView.post { awaitSessionAndBuild() }
    }

    private fun processAugmentedImages(frame: Frame) {
        if (frame.camera.trackingState != TrackingState.TRACKING) return
        // Planned-mode strict gating: only the EXPECTED QR for current step can proceed
        var expectedForStep: String? = null
        if (activeDestinationPlan != null) {
            val plan = activeDestinationPlan
            if (plan != null && currentStepIdx in plan.steps.indices) {
                expectedForStep = expectedQrForStep(plan, currentStepIdx)
            }
        }
        // If we've already anchored to a QR (from discovery) and it matches the selected/locked id, skip further voting/logging
        val expectedId = loadedRoute?.qr_id
        val hasExpectedLock = qrAnchor != null && expectedId != null && (qrImageName == expectedId || lockedQrId == expectedId)
        // In planned mode, also require that loaded route matches the expected step id
        if (hasExpectedLock && (activeDestinationPlan == null || (expectedForStep != null && expectedId == expectedForStep))) {
            // Ensure render can proceed when user presses the button
            btnRender.isEnabled = true
            statusText.text = "QR '$expectedId' locked. Ready to render."
            return
        }
        val images = frame.getUpdatedTrackables(AugmentedImage::class.java)
        for (img in images) {
            val isFull = try { img.trackingMethod == AugmentedImage.TrackingMethod.FULL_TRACKING } catch (_: Throwable) { true }
            if (img.trackingState == TrackingState.TRACKING && isFull) {
                val route = loadedRoute ?: continue
                // In planned mode, STRICT: only expected/current step QR is allowed
                if (activeDestinationPlan != null) {
                    val expected = expectedForStep
                    if (expected != null && img.name != expected) {
                        // Throttled feedback is handled by MLKit path; here we silently ignore
                        continue
                    }
                    if (desiredDbQrIds.isNotEmpty() && !desiredDbQrIds.contains(img.name)) continue
                } else {
                    // If ML Kit has already locked to a specific id, ignore any image that doesn't match
                    if (lockedQrId != null && img.name != lockedQrId) continue
                }
                // Additional planned-mode guard: ensure loadedRoute is for the expected step
                if (img.name == route.qr_id && (activeDestinationPlan == null || (expectedForStep != null && route.qr_id == expectedForStep))) {
                    // Vote for correct id before committing
                    if (candidateQrId == img.name) candidateCount++ else { candidateQrId = img.name; candidateCount = 1 }
                    if (qrAnchor == null && candidateCount >= requiredConsecutiveDetections) {
                        if (trackingStableFrames < requiredStableFramesForAnchor) {
                            // Wait for a few stable frames before anchoring to reduce NotTrackingException risk
                            if (trackingStableFrames == 0) logDebug("Image '${img.name}' detected but waiting for $requiredStableFramesForAnchor stable tracking frames before anchoring.")
                            continue
                        }
                        val qrPose = img.centerPose
                        qrAnchor = safeCreateImageAnchor(img, qrPose)
                        qrImage = img
                        if (qrAnchor == null) {
                            logDebug("Anchor creation deferred (session not ready).")
                            continue
                        }
                        qrImageName = img.name
                        // If ML Kit agreed on a locked id, prefer that; otherwise lock to this image's id
                        lockedQrId = if (activeDestinationPlan != null && desiredDbQrIds.contains(lockedQrId)) lockedQrId else img.name
                        // Once we have the correct image, prevent any other images from being considered
                        if (activeDestinationPlan == null) reconfigureAugmentedImagesForSingleId(lockedQrId!!)
                        // Log detected physical extent to catch scale mismatch early
                        runCatching {
                            val extX = img.extentX     // meters (image width)
                            val extZ = img.extentZ     // meters (image height)
                            logDebug("AugImg extents: width=${"%.4f".format(extX)} m, height=${"%.4f".format(extZ)} m, expected width=${"%.4f".format(QR_PHYSICAL_WIDTH_METERS)} m")
                            if (kotlin.math.abs(extX - QR_PHYSICAL_WIDTH_METERS) > 0.01f) {
                                logDebug("WARNING: Detected width differs by >1 cm. Verify QR_PHYSICAL_WIDTH_METERS in authoring & renderer.")
                            }
                        }
                        debugText.text = "QR detected t=${qrPose.tx()},${qrPose.ty()},${qrPose.tz()}"
                        if (autoPlaceEnabled) {
                            statusText.text = "QR '${lockedQrId}' matched. Rendering route..."
                            logDebug("QR matched expected id '${route.qr_id}' (locked='${lockedQrId}'). Beginning render.")
                            // Defer full render a couple more stable frames to avoid early world pose drift
                            deferredRouteRender = true
                            qrAnchorPoseFrameCount = 0
                        } else {
                            statusText.text = "QR '${lockedQrId}' matched. Press Render to place."
                            logDebug("QR matched expected id '${route.qr_id}' (locked='${lockedQrId}'). Waiting for manual render.")
                        }
                        btnRender.isEnabled = true
                    }
                } else {
                    // If we've locked/anchored already or have a locked expected id, ignore other images silently
                    if (qrAnchor == null && lockedQrId == null) {
                        // Mismatch before lock -> reset vote and optionally log once
                        if (!imageMismatchLoggedOnce) {
                            logDebug("Detected image '${img.name}' but waiting for '${route.qr_id}'.")
                            imageMismatchLoggedOnce = true
                        }
                    }
                    candidateQrId = null
                    candidateCount = 0
                }
            }
        }
    }

    /** Discovery mode: called when we have no pre-selected route and want to detect ANY QR, then list matching routes. */
    private fun processAugmentedImagesDiscovery(frame: Frame) {
        // In discovery mode, allow proceeding as soon as we have a locked id, even if TRACKING is not yet stable
        if (lockedQrId == null && frame.camera.trackingState != TrackingState.TRACKING) {
            // Keep scanning; we'll anchor once tracking stabilizes
        }
        val images = frame.getUpdatedTrackables(AugmentedImage::class.java)
        for (img in images) {
            val isFull = try { img.trackingMethod == AugmentedImage.TrackingMethod.FULL_TRACKING } catch (_: Throwable) { true }
            if (img.trackingState == TrackingState.TRACKING && isFull && qrAnchor == null) {
                // In planned mode, allow tracking any of the desired target ids (current + next); otherwise respect locked
                if (activeDestinationPlan != null) {
                    // Strict gating: only the expected/current step QR is allowed
                    val plan = activeDestinationPlan
                    val expected = if (plan != null && currentStepIdx in plan.steps.indices) expectedQrForStep(plan, currentStepIdx) else null
                    if (expected != null && img.name != expected) continue
                    if (desiredDbQrIds.isNotEmpty() && !desiredDbQrIds.contains(img.name)) continue
                } else if (lockedQrId != null && img.name != lockedQrId) continue
                // Vote for a stable candidate id first
                if (candidateQrId == img.name) candidateCount++ else { candidateQrId = img.name; candidateCount = 1 }
                statusText.text = "Observing ${candidateQrId} ($candidateCount/$requiredConsecutiveDetections)..."
                if (candidateCount < requiredConsecutiveDetections) continue
                if (trackingStableFrames < requiredStableFramesForAnchor) {
                    if (trackingStableFrames == 0) logDebug("Discovery: image '${img.name}' detected; waiting for stable tracking frames=$requiredStableFramesForAnchor before anchoring.")
                    continue
                }
                val pose = img.centerPose
                qrAnchor = safeCreateImageAnchor(img, pose)
                qrImage = img
                if (qrAnchor == null) {
                    logDebug("Discovery: anchor creation failed/deferred; will retry.")
                    candidateQrId = null; candidateCount = 0
                    continue
                }
                qrImageName = img.name
                // If ML Kit had a prior lock, respect it; otherwise lock to this detected image
                lockedQrId = if (activeDestinationPlan != null && desiredDbQrIds.contains(lockedQrId)) lockedQrId else (lockedQrId ?: img.name)
                if (activeDestinationPlan != null) {
                    // Planned mode: don't list routes; auto-load when lock matches expected
                    statusText.text = "QR '${lockedQrId}' detected. Preparing route..."
                    logDebug("QR '${img.name}' detected in PLANNED mode (locked='${lockedQrId}').")
                    // Keep DB multi-target; don't narrow to single id in planned flow
                } else {
                    // New flow: if campus plan is available and destination not chosen, prompt for destination instead of route discovery
                    if (!singleRouteMode && campusPlanLoaded && !destinationChosen) {
                        logDebug("QR '${img.name}' detected. Prompting destination selection (campus plan).")
                        reconfigureAugmentedImagesForSingleId(lockedQrId!!)
                        promptDestinationSelectionForQr(lockedQrId!!)
                    } else {
                        if (singleRouteMode) {
                            statusText.text = "QR '${lockedQrId}' detected. Route loaded."
                            logDebug("QR '${img.name}' detected; singleRouteMode active. Skipping discovery UI.")
                            reconfigureAugmentedImagesForSingleId(lockedQrId!!)
                        } else {
                            statusText.text = "QR '${lockedQrId}' detected. Searching routes..."
                            logDebug("QR '${img.name}' detected in discovery mode (locked='${lockedQrId}').")
                            // Immediately lock the DB to just this image to avoid other images firing
                            reconfigureAugmentedImagesForSingleId(lockedQrId!!)
                            discoverRoutesForQr(lockedQrId!!)
                        }
                    }
                }
            }
        }
    }

    // Attempt ML Kit barcode scan from ARCore frame occasionally; stabilize and lock expected QR id.
    private fun maybeScanBarcodeFromFrame(frame: Frame) {
        if (barcodeDisabled) return
        if (barcodeProcessing) return
    // Allow MLKit scanning even if we already locked one QR in planned mode, so we can detect the next QR while walking
    if (lockedQrId != null && activeDestinationPlan == null) return
        val now = SystemClock.elapsedRealtime()
        if (now - lastBarcodeAttemptAtMs < barcodeAttemptIntervalMs) return
        lastBarcodeAttemptAtMs = now
        val mediaImage = try { frame.acquireCameraImage() } catch (_: Exception) { null }
        if (mediaImage == null) return
        val rotationDegrees = 0 // ARCore CPU image comes in sensor space; ML Kit is fairly robust for QR
        val input = InputImage.fromMediaImage(mediaImage, rotationDegrees)
        barcodeProcessing = true
        barcodeScanner.process(input)
            .addOnSuccessListener { barcodes ->
                val values = barcodes.mapNotNull { it.rawValue?.trim() }.filter { it.isNotEmpty() }
                if (values.isNotEmpty()) {
                    val best = values.first().lowercase()
                    if (barcodeCandidate == best) barcodeCount++ else { barcodeCandidate = best; barcodeCount = 1 }
                    if (barcodeCount >= 1) {
                        // Normalize and map to actual asset ids if payload is a full URL or path
                        val normalized = normalizeQrPayload(best)
                        val plannedRequested = !destinationIdExtra.isNullOrBlank() && (planJsonExtra != null || planFileExtra != null)
                        if (plannedRequested && activeDestinationPlan == null) {
                            // Choose phase based on first seen QR
                            val chosen = choosePhaseForQr(normalized)
                            if (chosen) {
                                lockedQrId = normalized
                                candidateQrId = null; candidateCount = 0
                                imageMismatchLoggedOnce = false
                                val cur = activeDestinationPlan
                                if (cur != null && currentStepIdx in cur.steps.indices) {
                                    desiredDbQrIds.clear(); desiredDbQrIds.add(cur.steps[currentStepIdx].scan_qr)
                                }
                                augmentedImagesConfigured = false
                                logDebug("MLKit chose phase ${navPhase} for '$normalized'. Tracking current step only.")
                            } else {
                                // Not part of outdoor/indoor plan for this destination; ignore
                                logDebug("MLKit saw '$normalized' but it's not part of the selected destination's plans.")
                            }
                        } else if (activeDestinationPlan != null) {
                            // Strict planned mode: accept ONLY the expected QR for the current step
                            val plan = activeDestinationPlan
                            val expected = if (plan != null && currentStepIdx in plan.steps.indices) expectedQrForStep(plan, currentStepIdx) else null
                            val idxInPlan = plan?.steps?.indexOfFirst { it.scan_qr.equals(normalized, ignoreCase = true) } ?: -1
                            val accept = (idxInPlan >= 0)
                            if (!accept) {
                                logDebug("MLKit saw '$normalized' but it's not in the current plan — ignoring.")
                                if (expected != null && now - lastWrongQrToastAtMs > 2000L) {
                                    Toast.makeText(this, "Please scan: $expected", Toast.LENGTH_SHORT).show()
                                    lastWrongQrToastAtMs = now
                                }
                            }
                            if (accept) {
                                if (idxInPlan != currentStepIdx) {
                                    currentStepIdx = idxInPlan
                                    arrivalNotifiedForStep = false
                                    routeRendered = false
                                    arrivalArmed = false
                                    logDebug("Jumping to step $currentStepIdx via QR '$normalized'")
                                }
                                if (lockedQrId != normalized) {
                                    lockedQrId = normalized
                                }
                                candidateQrId = null; candidateCount = 0
                                imageMismatchLoggedOnce = false
                                statusText.text = "QR '$normalized' detected. Preparing route..."
                                // Track ONLY the current step QR
                                desiredDbQrIds.clear(); desiredDbQrIds.add(plan!!.steps[currentStepIdx].scan_qr)
                                augmentedImagesConfigured = false
                            }
                        } else {
                            // Discovery/legacy: accept any
                            val accept = true
                            if (accept && lockedQrId != normalized) {
                                lockedQrId = normalized
                            candidateQrId = null; candidateCount = 0
                            imageMismatchLoggedOnce = false
                                // If campus plan available and destination not chosen, prompt selection now
                                if (!singleRouteMode && campusPlanLoaded && !destinationChosen) {
                                    reconfigureAugmentedImagesForSingleId(normalized)
                                    promptDestinationSelectionForQr(normalized)
                                } else {
                                    if (singleRouteMode) {
                                        statusText.text = "QR '$normalized' detected. Route loaded."
                                        logDebug("MLKit locked QR id='$normalized' (singleRouteMode). Skipping discovery UI.")
                                        reconfigureAugmentedImagesForSingleId(normalized)
                                    } else {
                                        // Legacy discovery
                                        statusText.text = "QR '$normalized' detected. Searching routes..."
                                        logDebug("MLKit locked QR id='$normalized'. Building single-image DB and listing routes.")
                                        reconfigureAugmentedImagesForSingleId(normalized)
                                        discoverRoutesForQr(normalized)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .addOnFailureListener { e ->
                logDebug("Barcode scan failed: ${e.message}")
            }
            .addOnCompleteListener {
                barcodeProcessing = false
                runCatching { mediaImage.close() }
            }
    }

    private fun normalizeQrPayload(payload: String): String {
        // Examples supported:
        // - qr_shs
        // - qr_college4
        // - file/URL endings like .../qr_college4.png
        val cleaned = payload.trim()
        val end = cleaned.substringAfterLast('/')
        val noExt = end.substringBeforeLast('.')
        return noExt.lowercase()
    }
    /** Recursively list asset files (paths relative to the assets/ root). */
    private fun listAssetFilesRecursively(path: String): List<String> {
        val out = mutableListOf<String>()
        val items = runCatching { assets.list(path) }.getOrNull() ?: return out
        for (name in items) {
            val full = if (path.isEmpty()) name else "$path/$name"
            // Try open as file; if fails, assume directory and recurse
            val isFile = runCatching { assets.open(full).close(); true }.getOrDefault(false)
            if (isFile) out += full else out += listAssetFilesRecursively(full)
        }
        return out
    }

    private fun renderRouteIfPossible(qrPose: Pose? = qrAnchor?.pose) {
        // Don't clear existing nodes yet. We'll only clear once tracking is good and placements are queued.
        val route = loadedRoute ?: run { logDebug("No route loaded yet."); return }
        val basePose = qrPose ?: run {
            deferredRouteRender = true
            statusText.text = "Locking to QR... hold steady"
            logDebug("No qrPose yet. Deferring render until anchor exists.")
            return
        }
        // Render relative to the raw QR pose to preserve authoring orientation exactly
        // Use batched placement for smoother UX with many points
        startBatchedPlacement(route, basePose)
    }

    private fun placeRoute(route: ArRoute, qrPose: Pose) {
        clearRenderedNodes()
        if (lastTrackingState != TrackingState.TRACKING) {
            logDebug("Camera not tracking during placeRoute; aborting render attempt.")
            deferredRouteRender = true
            return
        }
        var placed = 0
        var prevWorld: Pose? = null
        route.points.forEachIndexed { idx, point ->
            val savedPose = buildSavedPose(route, point)
            val worldPose = if (point.ref.lowercase() == "prev" && prevWorld != null) { prevWorld!!.compose(savedPose) } else { qrPose.compose(savedPose) }
            val anchor = createAnchorTethered(worldPose) ?: return@forEachIndexed
            val modelFile = ModelFileMapper.fileName(point.model)
            if (modelFile == null) {
                logDebug("No model mapping for '${point.model}'. Skipping index $idx.")
                anchor.detach(); return@forEachIndexed
            }
            val exists = runCatching { assets.open(modelFile).close() }.isSuccess
            if (!exists) {
                logDebug("Model asset missing: $modelFile (expected for '${point.model}'). Check assets path.")
                anchor.detach(); return@forEachIndexed
            }
            val modelInstance = runCatching { sceneView.modelLoader.createModelInstance(modelFile) }
                .onFailure { e -> logDebug("Model load exception '$modelFile': ${e.message}") }
                .getOrNull() ?: run { anchor.detach(); return@forEachIndexed }
            val modelNode = ModelNode(modelInstance = modelInstance, autoAnimate = false)
            val s = desiredModelScale(point.model) * correctionScale
            modelNode.scale = Scale(s, s, s)
            desiredTintColor(point.model)?.let { tint -> safeTintModel(modelInstance, tint) }
            val anchorNode = AnchorNode(engine = sceneView.engine, anchor = anchor)
            anchorNode.addChildNode(modelNode)
            sceneView.addChildNode(anchorNode)
            modelNodes.add(modelNode)
            anchorNodes.add(anchorNode)
            placed++
            prevWorld = worldPose
            if (idx < 3) {
                logDebug("Local(${point.model}) t=${savedPose.tx()},${savedPose.ty()},${savedPose.tz()} -> World t=${worldPose.tx()},${worldPose.ty()},${worldPose.tz()}")
            }
            if (!firstWorldPoseLogged) {
                logDebug("QR Pose t=${qrPose.tx()},${qrPose.ty()},${qrPose.tz()}")
                logDebug("First worldPose(${point.model}) t=${worldPose.tx()},${worldPose.ty()},${worldPose.tz()}")
                debugText.append("\nFirst world t=${worldPose.tx()},${worldPose.ty()},${worldPose.tz()}")
                firstWorldPoseLogged = true
            } else if (idx < 6) {
                logDebug("Placed '${point.model}' idx=$idx @ t=${worldPose.tx()},${worldPose.ty()},${worldPose.tz()}")
            }
        }
        logDebug("Finished placing route. Placed=$placed / ${route.points.size}")
    }

    /** Prepare and start batched placement to avoid large one-frame stalls. */
    private fun startBatchedPlacement(route: ArRoute, qrPose: Pose) {
    if (sceneView.session == null) { logDebug("Session null, cannot start batched placement."); return }
        if (lastTrackingState != TrackingState.TRACKING) {
            logDebug("Camera not tracking; skipping re-render to preserve current nodes.")
            statusText.text = "Waiting for tracking to stabilize..."
            return
        }
        // Checkpoint refinement removed
        pendingPlacements.clear()
        firstWorldPoseLogged = false
    var prevWorld: Pose? = null
    // Place exactly as authored in JSON: use raw QR pose as base (no canonical offset)
    val basePose = qrPose
        route.points.forEachIndexed { idx, point ->
            val modelFile = ModelFileMapper.fileName(point.model)
            if (modelFile == null) {
                logDebug("No model mapping for '${point.model}'. Skipping index $idx.")
                return@forEachIndexed
            }
            val exists = runCatching { assets.open(modelFile).close() }.isSuccess
            if (!exists) {
                logDebug("Model asset missing: $modelFile (expected for '${point.model}'). Skipping index $idx.")
                return@forEachIndexed
            }
            val savedPose = buildSavedPose(route, point)
            val worldPose = if (point.ref.lowercase() == "prev" && prevWorld != null) {
                prevWorld!!.compose(savedPose)
            } else {
                basePose.compose(savedPose)
            }
            pendingPlacements.addLast(PendingPlacement(idx, point.model, modelFile, worldPose))
            prevWorld = worldPose
            if (!firstWorldPoseLogged && idx == 0) {
                logDebug("QR Pose t=${qrPose.tx()},${qrPose.ty()},${qrPose.tz()}")
                logDebug("First worldPose(${point.model}) t=${worldPose.tx()},${worldPose.ty()},${worldPose.tz()}")
                firstWorldPoseLogged = true
            }
        }
        placingInBatches = pendingPlacements.isNotEmpty()
        if (!placingInBatches) {
            logDebug("Nothing to place.")
            return
        }
        // Now that we're sure we can place, clear current nodes to swap in the new render
        if (routeRendered || anchorNodes.isNotEmpty()) {
            clearRenderedNodes()
            routeRendered = false
        }
        statusText.text = "Placing ${pendingPlacements.size} objects..."
        logDebug("Starting batched placement with ${pendingPlacements.size} items; batch size=$maxPlacementsPerFrame")
        // Kick the first few placements immediately this frame if possible
        var placedNow = 0
        while (pendingPlacements.isNotEmpty() && placedNow < maxPlacementsPerFrame) {
            val next = pendingPlacements.removeFirst()
            placeSingleModel(next)
            placedNow++
        }
        if (pendingPlacements.isEmpty()) {
            placingInBatches = false
            routeRendered = true
            statusText.text = "Route rendered: ${route.route_name} (image=$qrImageName)"
            if (!firstRenderHintShown) {
                Toast.makeText(this, "Tip: Walk straight 2–3 m for auto-align. Use Yaw± if far arrows drift.", Toast.LENGTH_LONG).show()
                firstRenderHintShown = true
            }
        }
    }

    /** Place a single model+anchor from a pending batch item. */
    private fun placeSingleModel(item: PendingPlacement) {
        // Snap to floor and create a world anchor so content is stable over distance
        val snapped = snapPoseToFloor(item.worldPose)
        val anchor = (sceneView.session?.createAnchor(snapped)) ?: return
        logDebug("Anchor created idx=${item.index} at t=${"%.3f".format(item.worldPose.tx())},${"%.3f".format(item.worldPose.ty())},${"%.3f".format(item.worldPose.tz())}")
        val modelInstance = runCatching { sceneView.modelLoader.createModelInstance(item.modelFile) }
            .onFailure { e -> logDebug("Model load exception '${item.modelFile}': ${e.message}") }
            .getOrNull() ?: run { anchor.detach(); return }
        val modelNode = ModelNode(modelInstance = modelInstance, autoAnimate = false)
        val s = desiredModelScale(item.modelKey) * correctionScale
        modelNode.scale = Scale(s, s, s)
        modelNode.isVisible = true
        desiredTintColor(item.modelKey)?.let { tint -> safeTintModel(modelInstance, tint) }
        val anchorNode = AnchorNode(engine = sceneView.engine, anchor = anchor)
        anchorNode.isVisible = true
        anchorNode.addChildNode(modelNode)
        sceneView.addChildNode(anchorNode)
        modelNodes.add(modelNode)
        anchorNodes.add(anchorNode)
    }
    @Suppress("UNUSED_PARAMETER")
    private fun buildSavedPose(route: ArRoute, p: RoutePoint): Pose {
        // QR-only: always use authored relative pose translation
        val translation = floatArrayOf(p.x, p.y, p.z)
        val quat = buildQuaternion(p)
        return Pose(translation, quat)
    }

    // GPS helpers removed

    private fun buildQuaternion(p: RoutePoint): FloatArray =
        if (p.rotW != null) {
            val qx = p.rotX; val qy = p.rotY; val qz = p.rotZ; val qw = p.rotW
            val mag = sqrt(qx*qx + qy*qy + qz*qz + qw*qw)
            if (mag < 1e-6f) floatArrayOf(0f,0f,0f,1f) else floatArrayOf(qx/mag, qy/mag, qz/mag, qw/mag)
        } else eulerToQuaternionDegrees(p.rotX, p.rotY, p.rotZ)

    private fun eulerToQuaternionDegrees(xDeg: Float, yDeg: Float, zDeg: Float): FloatArray {
        val xRad = Math.toRadians(xDeg.toDouble())
        val yRad = Math.toRadians(yDeg.toDouble())
        val zRad = Math.toRadians(zDeg.toDouble())
        val cy = kotlin.math.cos(zRad * 0.5)
        val sy = kotlin.math.sin(zRad * 0.5)
        val cp = kotlin.math.cos(yRad * 0.5)
        val sp = kotlin.math.sin(yRad * 0.5)
        val cr = kotlin.math.cos(xRad * 0.5)
        val sr = kotlin.math.sin(xRad * 0.5)
        val qw = (cr * cp * cy + sr * sp * sy)
        val qx = (sr * cp * cy - cr * sp * sy)
        val qy = (cr * sp * cy + sr * cp * sy)
        val qz = (cr * cp * sy - sr * sp * cy)
        return floatArrayOf(qx.toFloat(), qy.toFloat(), qz.toFloat(), qw.toFloat())
    }

    private fun resetScene() {
        clearRenderedNodes()
    // Avoid detaching the QR anchor explicitly; let ARCore manage during session lifecycle
    qrAnchor = null
    qrImage = null
        qrImageName = null
        firstWorldPoseLogged = false
        debugText.text = ""
        routeRendered = false
        statusText.text = "Reset. Point at reference image."
        btnRender.isEnabled = false
        imageMismatchLoggedOnce = false
        augmentedImagesConfigured = false
        augmentedImagesAttempted = false
        deferredRouteRender = false
        trackingStableFrames = 0
        lockedQrId = null
        candidateQrId = null
        candidateCount = 0
        routeForwardYawDeg = null
        lastRelCamPos = null
        autoAlignActive = false
        tiltAngleDeg = 0f
        // Reset arrival/motion state
        arrivalWithinSinceMs = null
        lastCamPoseWorld = null
        lastCamPoseAtMs = 0L
        lastCamSpeedMps = 0f
        logDebug("Scene reset; awaiting QR '${loadedRoute?.qr_id}'.")
    }

    private fun clearRenderedNodes() {
        if (shuttingDown) {
            // During shutdown, avoid touching SceneView/Engine. Just drop references.
            anchorNodes.clear()
            modelNodes.clear()
            return
        }
        if (anchorNodes.isNotEmpty()) logDebug("Clearing ${anchorNodes.size} nodes")
        // Remove nodes from the SceneView only. Do NOT call anchor.detach() here.
        anchorNodes.forEach { an ->
            runCatching { sceneView.removeChildNode(an) }
        }
        anchorNodes.clear()
        modelNodes.clear()
    }

    override fun onDestroy() {
        shuttingDown = true
        // Detach session callback and avoid touching SceneView nodes here to prevent race
        // with internal engine/session destruction.
        runCatching { sceneView.onSessionUpdated = null }
        // Just drop references; SceneView will clean up its own nodes on destroy.
        anchorNodes.clear()
        modelNodes.clear()
        super.onDestroy()
    }

    /** Configure augmented images for the CURRENT session. Build a fresh DB tied to this session to avoid NULL session errors. */
    private fun configureAugmentedImagesIfReady(session: Session) {
        if (augmentedImagesConfigured) return
        try {
            val db = AugmentedImageDatabase(session)
            val targets = desiredDbQrIds.toList()
            if (targets.isEmpty()) {
                // Discovery mode: skip heavy all-image DB to avoid startup stall. We'll configure
                // a single-image DB as soon as ML Kit locks onto a QR id.
                logDebug("Skipping augmented image DB build in discovery mode until ML Kit locks a QR id.")
                return
            } else {
                targets.forEach { id ->
                    val name = "$id.png"
                    val bmp = runCatching { assets.open(name).use { BitmapFactory.decodeStream(it) } }.getOrNull()
                    if (bmp == null) {
                        logDebug("configureAugmentedImagesIfReady: missing asset $name")
                    } else {
                        runCatching { try { db.addImage(id, bmp, QR_PHYSICAL_WIDTH_METERS) } catch (_: Exception) { db.addImage(id, bmp) } }
                        bmp.recycle()
                    }
                }
            }

            val config = Config(session).apply {
                planeFindingMode = Config.PlaneFindingMode.HORIZONTAL_AND_VERTICAL
                updateMode = Config.UpdateMode.LATEST_CAMERA_IMAGE
                focusMode = Config.FocusMode.AUTO
                depthMode = Config.DepthMode.AUTOMATIC
                augmentedImageDatabase = db
            }
            session.configure(config)
            augmentedImagesConfigured = true
            // Do not keep a reference to db; it's session-bound.
        } catch (e: Exception) {
            logDebug("Augmented Images config error: ${e.message}")
        }
    }

    /** Request a reconfigure to a single-image DB for this qr id on the next frame. */
    private fun reconfigureAugmentedImagesForSingleId(qrId: String) {
        if (shuttingDown) return
        desiredDbQrIds.clear(); desiredDbQrIds += qrId
        augmentedImagesConfigured = false
    }

    /**
     * Validate that all model files referenced by the route exist. Logs a summary once after load.
     */
    private fun validateRouteAssets(route: ArRoute) {
        val uniqueModels = route.points.map { it.model }.toSet()
        val missing = mutableListOf<String>()
        val present = mutableListOf<String>()
        uniqueModels.forEach { key ->
            val file = ModelFileMapper.fileName(key)
            if (file == null) {
                missing += "$key (no mapping)"
            } else {
                val exists = runCatching { assets.open(file).close() }.isSuccess
                if (!exists) missing += "$key -> $file (missing file)" else present += "$key -> $file"
            }
        }
        if (missing.isNotEmpty()) {
            logDebug("Route asset validation: MISSING ${missing.size}: ${missing.joinToString()}")
            statusText.text = "Missing model assets: ${missing.joinToString()}".take(120)
        } else {
            logDebug("Route asset validation: all ${present.size} model types present.")
        }
    }

    private fun applyScaleHackToRendered() { /* disabled */ }
    /** Choose a larger default scale for visibility outdoors. Keep consistent with authoring.
     *  Arrows are multiplied by arrowScaleMultiplier; markers remain unchanged. */
    private fun desiredModelScale(modelKey: String): Float = when (modelKey) {
        // Keep markers as-is
        "start_marker" -> 2.0f
        "destination_marker" -> 2.4f
        // Enlarge arrows only
        "arrow_left", "arrow_right", "arrow_forward" -> 2.2f * arrowScaleMultiplier
        // Other models keep the base scale
        else -> 2.2f
    }

    /** Optional color tint per model key. */
    private fun desiredTintColor(modelKey: String): Int? = when (modelKey) {
        "start_marker" -> 0xFF00C853.toInt()   // green
        "destination_marker" -> 0xFFFF5252.toInt() // red
        "arrow_left", "arrow_right", "arrow_forward" -> 0xFF2196F3.toInt() // blue
        else -> null
    }

    /** Try to set common glTF PBR factors; ignore if material doesn't expose these parameters. */
    private fun safeTintModel(modelInstance: io.github.sceneview.model.ModelInstance, color: Int) {
        val r = Color.red(color) / 255f
        val g = Color.green(color) / 255f
        val b = Color.blue(color) / 255f
        modelInstance.materialInstances.forEach { mi ->
            runCatching { mi.setParameter("baseColorFactor", r, g, b, 1.0f) }
            runCatching { mi.setParameter("emissiveFactor", r * 0.25f, g * 0.25f, b * 0.25f) }
        }
    }

    // Toggle visibility of models based on camera distance to reduce render load on long routes
    private fun updateModelVisibility(frame: Frame) {
        if (!routeRendered) return
        if (modelNodes.isEmpty()) return
        val camPose = try { frame.camera.displayOrientedPose } catch (_: Throwable) { frame.camera.pose }
        val cx = camPose.tx(); val cy = camPose.ty(); val cz = camPose.tz()
        val count = kotlin.math.min(anchorNodes.size, modelNodes.size)
        for (i in 0 until count) {
            val an = anchorNodes[i]
            val mn = modelNodes[i]
            val p = an.anchor.pose
            val dx = p.tx() - cx
            val dy = p.ty() - cy
            val dz = p.tz() - cz
            val visible = kotlin.math.sqrt(dx*dx + dy*dy + dz*dz) <= maxRenderDistanceM
            if (mn.isVisible != visible) mn.isVisible = visible
            // Optionally hide entire anchor node as well
            if (an.isVisible != visible) an.isVisible = visible
        }
    }

    /** Safely create an anchor for an AugmentedImage, handling NotTracking exceptions. */
    private fun safeCreateImageAnchor(image: AugmentedImage, pose: Pose): Anchor? {
        if (sceneView.session == null) return null
        if (lastTrackingState != TrackingState.TRACKING) return null
        return try {
            image.createAnchor(pose)
        } catch (e: NotTrackingException) {
            logDebug("safeCreateImageAnchor: NotTrackingException: ${e.message}")
            null
        } catch (e: Exception) {
            logDebug("safeCreateImageAnchor: exception: ${e.message}")
            null
        }
    }

    // Removed child-anchor creation to ensure anchors are created exactly at the computed worldPose

    /** Safe wrapper for session.createAnchor with logging to avoid crashes. */
    private fun tryCreateAnchor(session: Session, pose: Pose): Anchor? = try {
        session.createAnchor(pose)
    } catch (e: NotTrackingException) {
        logDebug("tryCreateAnchor: NotTrackingException: ${e.message}")
        deferredRouteRender = true
        null
    } catch (e: Exception) {
        logDebug("tryCreateAnchor: exception: ${e.message}")
        null
    }

    /** Prefer creating anchors tethered to the AugmentedImage so all points stay rigid to the QR. */
    private fun createAnchorTethered(worldPose: Pose): Anchor? {
        val image = qrImage
        if (image != null && image.trackingState == TrackingState.TRACKING) {
            return try {
                image.createAnchor(worldPose)
            } catch (e: NotTrackingException) {
                logDebug("createAnchorTethered: NotTrackingException: ${e.message}")
                null
            } catch (e: Exception) {
                logDebug("createAnchorTethered: exception: ${e.message}")
                null
            }
        }
        val session = sceneView.session ?: return null
        return tryCreateAnchor(session, worldPose)
    }

    companion object {
        const val EXTRA_ROUTE_FILE_NAME = "extra_route_file_name"
        const val EXTRA_PLAN_FILE = "extra_plan_file"
        const val EXTRA_PLAN_JSON = "extra_plan_json"
        const val EXTRA_DESTINATION_ID = "extra_destination_id"
        const val EXTRA_DISABLE_BARCODE = "extra_disable_barcode"
        const val EXTRA_AUTO_PLACE = "extra_auto_place"
        const val QR_PHYSICAL_WIDTH_METERS = 0.1397f // Exact printed QR width (5.5 in). Must match authoring.
        private const val TAG = "ArRouteActivity"
    }

    private fun logDebug(msg: String) {
        // Suppressed debug logging for production/clean UI
        // no-op
    }

    private fun updateDebugOverlay() {
        // Suppressed debug overlay updates for clean UI
        return
    }

    private fun nudgeYaw(deltaDeg: Float) {
        correctionYawDeg += deltaDeg
        logDebug("Manual yaw nudge ${"%+.2f".format(deltaDeg)}° -> ${"%.2f".format(correctionYawDeg)}°")
        val basePose = qrAnchor?.pose ?: return
        val route = loadedRoute ?: return
        if (tiltCompEnabled) {
            computeAndSetRouteTilt(basePose, route)
        }
        // Persist yaw after manual adjustment
        savePersistedYaw(route.qr_id, route.route_name, correctionYawDeg)
        // Re-render relative to raw QR base to preserve exact JSON placement
        startBatchedPlacement(route, basePose)
    }

    private fun maybeAutoAlignYaw(frame: Frame) {
        if (!autoAlignEnabled) return
        val routeYaw = routeForwardYawDeg ?: return
        val basePose = qrAnchor?.pose ?: return
        if (lastTrackingState != TrackingState.TRACKING) return
        // Camera world/display pose -> QR frame transform
        val camPose = try { frame.camera.displayOrientedPose } catch (_: Throwable) { frame.camera.pose }
        val rel = basePose.inverse().compose(camPose)
        val t = floatArrayOf(rel.tx(), rel.ty(), rel.tz())
        val last = lastRelCamPos
        lastRelCamPos = t
        if (last == null) return
        val dx = t[0] - last[0]
        val dz = t[2] - last[2]
        val moved = kotlin.math.sqrt(dx*dx + dz*dz)
        if (moved < autoAlignMinMoveM) { autoAlignActive = false; return }
        // Movement azimuth in QR XZ plane
        val moveYawDeg = (kotlin.math.atan2(dx.toDouble(), dz.toDouble()) * 180.0 / Math.PI).toFloat()
        // Check that motion roughly aligns with route forward
        val moveVec = floatArrayOf(kotlin.math.sin(Math.toRadians(moveYawDeg.toDouble())).toFloat(), kotlin.math.cos(Math.toRadians(moveYawDeg.toDouble())).toFloat())
        val routeVec = floatArrayOf(kotlin.math.sin(Math.toRadians(routeYaw.toDouble())).toFloat(), kotlin.math.cos(Math.toRadians(routeYaw.toDouble())).toFloat())
        val dot = moveVec[0]*routeVec[0] + moveVec[1]*routeVec[1]
        if (dot < autoAlignMinDot) { autoAlignActive = false; return }
        val now = SystemClock.elapsedRealtime()
        if (now - lastAutoAlignAtMs < autoAlignIntervalMs) return
        lastAutoAlignAtMs = now
        autoAlignActive = true
        // Desired correction so that route yaw + correction ≈ movement yaw
        var target = moveYawDeg - routeYaw
        while (target > 180f) target -= 360f
        while (target < -180f) target += 360f
        val step = clamp(target - correctionYawDeg, -autoAlignMaxStepDeg, autoAlignMaxStepDeg)
        if (kotlin.math.abs(step) < 1e-3f) return
        correctionYawDeg += step
        logDebug("Auto-align yaw step=${"%+.2f".format(step)}° -> ${"%.2f".format(correctionYawDeg)}° (move=${"%.2f".format(moveYawDeg)}°, route=${"%.2f".format(routeYaw)}°)")
        val route = loadedRoute ?: return
        // Persist yaw after auto-align step
        savePersistedYaw(route.qr_id, route.route_name, correctionYawDeg)
        if (tiltCompEnabled) {
            val base = qrAnchor?.pose ?: return
            computeAndSetRouteTilt(base, route)
        }
        val corrected = composeBaseWithCorrections(basePose)
        startBatchedPlacement(route, corrected)
    }

    private fun estimateRouteForwardYaw(route: ArRoute): Float? {
        val pts = route.points
        if (pts.size < 2) return null
        // Treat regular arrows as direction hints; exclude checkpoint variants
        fun isArrow(m: String) = m.startsWith("arrow_") && !m.contains("checkpoint")
        var i0 = -1; var i1 = -1
        for (i in 0 until pts.size-1) {
            val a = pts[i]
            if (!isArrow(a.model)) continue
            val jMax = kotlin.math.min(pts.size-1, i+8)
            for (j in i+1..jMax) {
                val b = pts[j]
                if (!isArrow(b.model)) continue
                i0 = i; i1 = j; break
            }
            if (i0 >= 0) break
        }
        if (i0 < 0) { i0 = 0; i1 = 1 }
        val a = pts[i0]; val b = pts[i1]
        val dx = b.x - a.x
        val dz = b.z - a.z
        if (kotlin.math.abs(dx) + kotlin.math.abs(dz) < 1e-3f) return 0f
        val yaw = (kotlin.math.atan2(dx.toDouble(), dz.toDouble()) * 180.0 / Math.PI).toFloat()
        return yaw
    }

    // Checkpoint helpers removed

    // GPS correction helpers removed

    // Compute a small tilt angle to cancel vertical slope along the route over distance
    private fun computeAndSetRouteTilt(basePose: Pose, route: ArRoute) {
        val yawDeg = (routeForwardYawDeg ?: 0f) + correctionYawDeg
        val yawRad = Math.toRadians(yawDeg.toDouble())
        val dirX = kotlin.math.sin(yawRad).toFloat()
        val dirZ = kotlin.math.cos(yawRad).toFloat()
        // Find the near-most and far-most points along the route forward axis
        var minS = Float.POSITIVE_INFINITY
        var maxS = Float.NEGATIVE_INFINITY
        var minIdx = -1
        var maxIdx = -1
        route.points.forEachIndexed { i, p ->
            val s = p.x * dirX + p.z * dirZ
            if (s < minS) { minS = s; minIdx = i }
            if (s > maxS) { maxS = s; maxIdx = i }
        }
        if (minIdx < 0 || maxIdx < 0 || maxS - minS < tiltMinBaselineM) {
            tiltAngleDeg = 0f
            return
        }
        // Compose both points with base + current yaw only (no previous tilt) and measure world Y slope
        val yawQ = buildYawQuat(correctionYawDeg)
        val baseYawOnly = basePose.compose(Pose(floatArrayOf(0f, 0f, 0f), yawQ))
    val pNear = buildSavedPose(route, route.points[minIdx])
    val pFar = buildSavedPose(route, route.points[maxIdx])
        val wNear = baseYawOnly.compose(pNear)
        val wFar = baseYawOnly.compose(pFar)
        val dy = wFar.ty() - wNear.ty()
        val d = (maxS - minS)
        val slope = (dy / d).toDouble() // meters up per meter forward
        val desiredTiltDeg = (-Math.toDegrees(kotlin.math.atan(slope))).toFloat()
        val clamped = clamp(desiredTiltDeg, -tiltMaxDeg, tiltMaxDeg)
        tiltAngleDeg = if (kotlin.math.abs(clamped) >= tiltMinChangeDeg) clamped else 0f
        logDebug("TiltComp: baseline=${"%.1f".format(d)}m dy=${"%.2f".format(dy)}m slope=${"%.3f".format(slope)} -> tilt=${"%.2f".format(tiltAngleDeg)}°")
    }

    // Quaternion helpers
    private fun buildYawQuat(yawDeg: Float): FloatArray {
        val r = Math.toRadians(yawDeg.toDouble()).toFloat()
        val h = r * 0.5f
        return floatArrayOf(0f, kotlin.math.sin(h), 0f, kotlin.math.cos(h))
    }
    private fun axisAngleToQuat(ax: Float, ay: Float, az: Float, angleRad: Float): FloatArray {
        val len = kotlin.math.sqrt(ax*ax + ay*ay + az*az)
        if (len < 1e-6f) return floatArrayOf(0f, 0f, 0f, 1f)
        val x = ax/len; val y = ay/len; val z = az/len
        val h = angleRad * 0.5f
        val s = kotlin.math.sin(h)
        return floatArrayOf(x*s, y*s, z*s, kotlin.math.cos(h))
    }
    private fun quatMultiply(a: FloatArray, b: FloatArray): FloatArray {
        // Hamilton product: q = a ⊗ b
        val ax=a[0]; val ay=a[1]; val az=a[2]; val aw=a[3]
        val bx=b[0]; val by=b[1]; val bz=b[2]; val bw=b[3]
        return floatArrayOf(
            aw*bx + ax*bw + ay*bz - az*by,
            aw*by - ax*bz + ay*bw + az*bx,
            aw*bz + ax*by - ay*bx + az*bw,
            aw*bw - ax*bx - ay*by - az*bz
        )
    }
    private fun quatConjugate(q: FloatArray): FloatArray = floatArrayOf(-q[0], -q[1], -q[2], q[3])
    private fun rotateVectorByQuat(q: FloatArray, v: FloatArray): FloatArray {
        val vq = floatArrayOf(v[0], v[1], v[2], 0f)
        val t = quatMultiply(quatMultiply(q, vq), quatConjugate(q))
        return floatArrayOf(t[0], t[1], t[2])
    }
    private fun cameraForward(pose: Pose): FloatArray {
        // Camera forward in world space is -Z rotated by camera orientation
        val q = pose.rotationQuaternion
        return rotateVectorByQuat(q, floatArrayOf(0f, 0f, -1f))
    }
    private fun normalize(v: FloatArray): FloatArray {
        val len = kotlin.math.sqrt(v[0]*v[0] + v[1]*v[1] + v[2]*v[2])
        if (len < 1e-6f) return floatArrayOf(0f, 0f, 0f)
        return floatArrayOf(v[0]/len, v[1]/len, v[2]/len)
    }
    private fun composeBaseWithCorrections(base: Pose): Pose {
        // Original behavior plus tiny tilt correction about the route's left axis
        val yawQ = buildYawQuat(correctionYawDeg)
        val qCorr = if (tiltCompEnabled && kotlin.math.abs(tiltAngleDeg) >= tiltMinChangeDeg) {
            val routeYaw = routeForwardYawDeg ?: 0f
            val yawRad = Math.toRadians(routeYaw.toDouble()).toFloat()
            // Left axis in QR frame (perpendicular to forward): (-cos(yaw), 0, sin(yaw))
            val ax = -kotlin.math.cos(yawRad)
            val az = kotlin.math.sin(yawRad)
            val tiltQ = axisAngleToQuat(ax.toFloat(), 0f, az.toFloat(), Math.toRadians(tiltAngleDeg.toDouble()).toFloat())
            quatMultiply(yawQ, tiltQ)
        } else yawQ
        val t = floatArrayOf(correctionBias[0], correctionBias[1], correctionBias[2])
        val corr = Pose(t, qCorr)
        return base.compose(corr)
    }


    private fun clamp(v: Float, minV: Float, maxV: Float): Float = kotlin.math.max(minV, kotlin.math.min(maxV, v))

    // updateModelVisibility: implemented above

    // --- Persistence helpers ---
    private fun yawPrefs() = getSharedPreferences("ar_route_prefs", MODE_PRIVATE)
    private fun yawKey(qrId: String, routeName: String) = "yaw:${qrId}:${routeName}"
    private fun savePersistedYaw(qrId: String, routeName: String, yawDeg: Float) {
        runCatching {
            yawPrefs().edit().putFloat(yawKey(qrId, routeName), yawDeg).apply()
        }
    }
    private fun loadPersistedYaw(qrId: String, routeName: String): Float {
        return runCatching { yawPrefs().getFloat(yawKey(qrId, routeName), 0f) }.getOrDefault(0f)
    }
}
