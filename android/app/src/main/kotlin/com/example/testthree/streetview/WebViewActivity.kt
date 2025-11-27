package com.example.testthree.streetview

import android.net.Uri
import android.os.Bundle
import android.util.Log
import android.view.ViewGroup
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.appcompat.app.AppCompatActivity
import androidx.webkit.WebViewAssetLoader
import java.io.ByteArrayInputStream
import java.io.File
import java.io.FileInputStream
import java.nio.charset.StandardCharsets

// Serves files from <app>/app_flutter/StreetView via https://appassets.androidplatform.net/appdata/<relPath>
class InternalStoragePathHandler(private val baseDir: File) : WebViewAssetLoader.PathHandler {
    override fun handle(path: String): WebResourceResponse? {
        val rel = path.removePrefix("/")
        val target = File(baseDir, rel).normalize()
        if (!target.path.startsWith(baseDir.path) || !target.isFile) return null
        val mime = when (target.extension.lowercase()) {
            "jpg", "jpeg" -> "image/jpeg"
            "png" -> "image/png"
            "webp" -> "image/webp"
            "avif" -> "image/avif"
            else -> "application/octet-stream"
        }
        return WebResourceResponse(mime, null, FileInputStream(target))
    }
}

// Serves JSON list of all image URLs for a given floor via
//   https://appassets.androidplatform.net/api/floorlist/<building>/<floor>
class FloorListPathHandler(private val baseDir: File) : WebViewAssetLoader.PathHandler {
    override fun handle(path: String): WebResourceResponse? {
        val rel = path.removePrefix("/") // e.g., "floorlist/collegeBuilding/thirdFloor"
        val parts = rel.split('/')
        if (parts.size < 3 || parts[0] != "floorlist") return null
        val building = parts[1]
        val floor = parts[2]

        val floorDir = File(File(baseDir, building), floor).normalize()
        if (!floorDir.path.startsWith(baseDir.path) || !floorDir.isDirectory) return notFound()

        val images = collectImages(floorDir)
        val baseUrl = "https://appassets.androidplatform.net/appdata/$building/$floor/"
        val urls = images.map { relPath -> baseUrl + relPath }

        Log.d("FloorList", "base=${baseDir.path} building=$building floor=$floor dir=${floorDir.path} images=${images.size}")

        val json = ("[" + urls.joinToString(",") { '"' + it.replace("\\", "\\\\").replace("\"", "\\\"") + '"' } + "]")
        val stream = ByteArrayInputStream(json.toByteArray(StandardCharsets.UTF_8))
        return WebResourceResponse("application/json", "utf-8", stream)
    }

    private fun collectImages(root: File, maxCount: Int = 5000): List<String> {
        val out = ArrayList<String>()
        val exts = setOf("jpg", "jpeg", "png", "webp", "avif")
        fun walk(dir: File) {
            if (out.size >= maxCount) return
            val children = dir.listFiles() ?: return
            for (f in children) {
                if (f.isDirectory) {
                    walk(f)
                } else {
                    val ext = f.extension.lowercase()
                    if (ext in exts) {
                        val rel = f.relativeTo(root).invariantSeparatorsPath
                        out.add(rel)
                    }
                }
            }
        }
        walk(root)
        out.sortBy { it.lowercase() }
        return out
    }

    private fun notFound(): WebResourceResponse {
        val msg = "{\"error\":\"not found\"}"
        val stream = ByteArrayInputStream(msg.toByteArray(StandardCharsets.UTF_8))
        return WebResourceResponse(
            "application/json",
            "utf-8",
            404,
            "Not Found",
            mapOf("Cache-Control" to "no-store"),
            stream
        )
    }
}

class WebViewActivity : AppCompatActivity() {
    private lateinit var webView: WebView
    private lateinit var assetLoader: WebViewAssetLoader

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        webView = WebView(this).apply {
            layoutParams = ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
        }
        setContentView(webView)

        // Map to Flutter's applicationDocumentsDirectory, which lives at:
        //   <app data dir>/app_flutter
        // Using getDir("app_flutter") would create <app data dir>/app_app_flutter (wrong).
        val dataDir = applicationContext.filesDir.parentFile
        val appFlutter = if (dataDir != null) File(dataDir, "app_flutter") else File(applicationContext.filesDir, "../app_flutter")
        val svBase = File(appFlutter, "StreetView")

        assetLoader = WebViewAssetLoader.Builder()
            .addPathHandler("/assets/", WebViewAssetLoader.AssetsPathHandler(this))
            .addPathHandler("/appdata/", InternalStoragePathHandler(svBase))
            .addPathHandler("/api/", FloorListPathHandler(svBase))
            .build()

        webView.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            // Always bypass cache to avoid stale HTML/JS/CSS during development
            cacheMode = WebSettings.LOAD_NO_CACHE
            allowFileAccess = true
            allowContentAccess = true
            // Deprecated APIs; not required for our usage
        }

        webView.webViewClient = object : WebViewClient() {
            override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse? {
                return assetLoader.shouldInterceptRequest(request.url)
            }
        }

        val building = intent.getStringExtra("building") ?: "collegeBuilding"
        val floor = intent.getStringExtra("floor") ?: "firstFloor"
        val image: String? = intent.getStringExtra("image")?.takeIf { it.isNotBlank() }

        // Multi-image floor mode: pass building/floor and optional start image; the page will fetch the list
        var viewerUrl = "https://appassets.androidplatform.net/assets/panolens/index.html" +
            "?building=" + Uri.encode(building) +
            "&floor=" + Uri.encode(floor)
        if (image != null) {
            // For single-mode, index.html expects the query key to be 'image'.
            // For multi-floor mode, we also keep supporting 'start' as initial filename.
            if (building == "single") {
                viewerUrl += "&image=" + Uri.encode(image)
            } else {
                viewerUrl += "&start=" + Uri.encode(image)
            }
        }
        // Append cache-busting version parameter on every launch
        viewerUrl += "&v=" + System.currentTimeMillis()

        // Clear any existing cache/history before loading
        webView.clearCache(true)
        webView.clearHistory()

        // Send no-cache headers for extra safety
        val headers = mapOf(
            "Cache-Control" to "no-cache, no-store, must-revalidate",
            "Pragma" to "no-cache",
            "Expires" to "0"
        )
        webView.loadUrl(viewerUrl, headers)
    }
}
