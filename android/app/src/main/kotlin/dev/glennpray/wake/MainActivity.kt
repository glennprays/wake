package dev.glennpray.wake

import io.flutter.embedding.android.FlutterActivity

/** Attaches to the process-lifetime engine started by [WakeApplication]. */
class MainActivity : FlutterActivity() {
    override fun getCachedEngineId(): String = WakeApplication.ENGINE_ID
}
