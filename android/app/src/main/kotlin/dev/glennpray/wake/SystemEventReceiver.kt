package dev.glennpray.wake

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.plugin.common.MethodChannel

/**
 * Forwards time, zone, app-update and exact-alarm-permission changes to Dart,
 * which reconciles the schedule. A message dropped because Dart is not up yet
 * is fine: a cold start always reconciles.
 */
class SystemEventReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val engine = FlutterEngineCache.getInstance().get(WakeApplication.ENGINE_ID) ?: return
        MethodChannel(engine.dartExecutor.binaryMessenger, WakeApplication.CHANNEL)
            .invokeMethod("changed", intent.action)
    }
}
