package dev.glennpray.wake

import android.app.Application
import android.os.Build
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor

/**
 * Starts one Flutter engine per process, at process start.
 *
 * The `alarm` plugin reports a ring to Dart only while an engine runs. A ring,
 * boot or time change can start the process without an activity, so the engine
 * lives with the process (not the activity) and Dart is always there to show
 * the ringing screen and reconcile the schedule. One engine only: Hive is not
 * multi-isolate safe.
 */
class WakeApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        // Only the main process hosts the engine.
        if (Build.VERSION.SDK_INT >= 28 && getProcessName() != packageName) return
        val engine = FlutterEngine(this) // registers all plugins
        engine.dartExecutor.executeDartEntrypoint(
            DartExecutor.DartEntrypoint.createDefault(),
        )
        FlutterEngineCache.getInstance().put(ENGINE_ID, engine)
    }

    companion object {
        const val ENGINE_ID = "wake_main"
        const val CHANNEL = "dev.glennpray.wake/system_events"
    }
}
