package com.example.testthree.marker

import android.os.Bundle
import androidx.activity.ComponentActivity

class RouteAuthoringActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Stub activity to satisfy imports; implement full authoring later.
        finish()
    }

    companion object {
        const val EXTRA_QR_ID = "extra_qr_id"
    }
}
