package com.example.testthree.renderer

import android.app.Activity
import android.os.Bundle
import android.text.Editable
import android.text.TextWatcher
import android.view.View
import android.widget.*
import androidx.activity.ComponentActivity

// Top-level normalization helper visible to nested classes
private fun normalizeText(s: String): String {
    val lower = s.lowercase()
    val replaced = lower.replace(Regex("[^a-z0-9]+"), " ")
    val syn = replaced
        .replace(Regex("\\bcomlab\\b"), "computer laboratory")
        .replace(Regex("\\bcl\\b"), "computer laboratory")
        .replace(Regex("\\bdept\\b"), "department")
    return syn.trim().replace(Regex("\\s+"), " ")
}

/**
 * Simple native search page shown AFTER a QR is scanned.
 * - Loads campus_nav.json from assets
 * - Filters destinations by scanned QR prefix (e.g., "nab1_" -> "nab1")
 * - Provides search-as-you-type and returns selected destination id
 */
class DestinationSearchActivity : ComponentActivity() {

    private lateinit var input: EditText
    private lateinit var list: ListView
    private lateinit var empty: TextView
    private var all: List<Dest> = emptyList()
    private var filtered: List<Dest> = emptyList()
    private var scannedQr: String = ""

    data class Dest(
        val id: String,
        val display: String,
        val steps: List<Step>
    ) {
        val searchable: String by lazy { normalizeText("$id $display ${steps.joinToString(" ") { it.scan_qr }}") }
    }
    data class Step(val scan_qr: String, val route_file: String, val arrival_message: String?)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(16), dp(16) + getStatusBarHeight(), dp(16), dp(16))
        }
        setContentView(root)

    scannedQr = intent.getStringExtra(EXTRA_SCANNED_QR) ?: ""

        val title = TextView(this).apply {
            text = "Search Destination"
            textSize = 20f
        }
        root.addView(title)

        input = EditText(this).apply {
            hint = "Search (e.g., registrar, comlab 11)"
        }
        root.addView(input, LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT
        ).apply { topMargin = dp(12) })

        list = ListView(this)
        empty = TextView(this).apply { text = "No results"; visibility = View.GONE }
        root.addView(list, LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f))
        root.addView(empty)

        val cancel = Button(this).apply {
            text = "Cancel"
            setOnClickListener { setResult(Activity.RESULT_CANCELED); finish() }
        }
        root.addView(cancel, LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT
        ).apply { topMargin = dp(8) })

        // Load destinations
        runCatching { loadCampusDestinations("plans/campus_nav.json") }
            .onSuccess { dests ->
                // Show ALL destinations (no fragile first-token prefix filtering)
                all = dests
                filtered = all
                render()
            }
            .onFailure {
                Toast.makeText(this, "Failed to load destinations: ${it.message}", Toast.LENGTH_LONG).show()
                setResult(Activity.RESULT_CANCELED)
                finish()
            }

        input.addTextChangedListener(object : TextWatcher {
            override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}
            override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) {}
            override fun afterTextChanged(s: Editable?) {
                val q = normalizeText(s?.toString() ?: "")
                filtered = if (q.isBlank()) all else all.filter { rank(it, q) > 0 }.sortedByDescending { rank(it, q) }
                render()
            }
        })
    }

    private fun render() {
        empty.visibility = if (filtered.isEmpty()) View.VISIBLE else View.GONE
    val labels = filtered.map { it.display }
        list.adapter = ArrayAdapter(this, android.R.layout.simple_list_item_1, labels)
        list.setOnItemClickListener { _, _, position, _ ->
            val id = filtered[position].id
            val data = android.content.Intent().putExtra(EXTRA_SELECTED_DEST_ID, id)
            setResult(Activity.RESULT_OK, data)
            finish()
        }
    }

    private fun loadCampusDestinations(assetPath: String): List<Dest> {
        val txt = assets.open(assetPath).bufferedReader().use { it.readText() }
        val obj = org.json.JSONObject(txt)
        val arr = obj.getJSONArray("destinations")
        val list = mutableListOf<Dest>()
        for (i in 0 until arr.length()) {
            val d = arr.getJSONObject(i)
            val id = d.getString("id")
            val display = d.optString("display_name", id)
            // Optional aliases array for richer search matches
            val aliases = d.optJSONArray("aliases")?.let { ja ->
                (0 until ja.length()).mapNotNull { k -> ja.optString(k).takeIf { it.isNotBlank() } }
            } ?: emptyList()
            val stepsJson = d.getJSONArray("steps")
            val steps = mutableListOf<Step>()
            for (j in 0 until stepsJson.length()) {
                val s = stepsJson.getJSONObject(j)
                val msg: String? = when {
                    s.has("arrival_message") -> s.optString("arrival_message")
                    else -> s.optString("arrival_prompt")
                }.takeIf { it.isNotBlank() }
                steps += Step(
                    scan_qr = s.getString("scan_qr"),
                    route_file = s.optString("route_file", ""),
                    arrival_message = msg
                )
            }
            // Append aliases into display for search weight only (searchable field assembly)
            val combinedDisplay = if (aliases.isEmpty()) display else "$display ${aliases.joinToString(" ")}".trim()
            list += Dest(id = id, display = combinedDisplay, steps = steps)
        }
        return list
    }

    private fun dp(v: Int): Int = (v * resources.displayMetrics.density).toInt()
    private fun getStatusBarHeight(): Int {
        val resId = resources.getIdentifier("status_bar_height", "dimen", "android")
        return if (resId > 0) resources.getDimensionPixelSize(resId) else 0
    }

    private fun rank(d: Dest, q: String): Int {
        if (q.isBlank()) return 1
        val tokens = q.split(' ')
        var s = 0
        val hay = d.searchable
        val joined = tokens.joinToString(" ")
        if (hay.startsWith(joined)) s += 50
        if (hay.contains(joined)) s += 30
        tokens.forEach {
            if (hay.startsWith(it)) s += 10
            if (hay.contains(it)) s += 5
        }
        return s
    }

    companion object {
        const val EXTRA_SCANNED_QR = "extra_scanned_qr"
        const val EXTRA_SELECTED_DEST_ID = "extra_selected_dest_id"
    }
}
