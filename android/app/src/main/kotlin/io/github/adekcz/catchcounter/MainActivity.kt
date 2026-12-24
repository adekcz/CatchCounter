package io.github.adekcz.catchcounter

import android.Manifest
import android.content.Intent
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var listening = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "catch_counter/background")
            .setMethodCallHandler { call, result ->
                val service = Intent(this, ListeningService::class.java)
                when (call.method) {
                    "start" -> {
                        try {
                            if (Build.VERSION.SDK_INT >= 26) startForegroundService(service)
                            else startService(service)
                            listening = true
                            // Listening works without this permission; only the notification is hidden.
                            if (Build.VERSION.SDK_INT >= 33) {
                                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1)
                            }
                            result.success(null)
                        } catch (e: RuntimeException) {
                            result.error("service", e.message, null)
                        }
                    }
                    "stop" -> {
                        listening = false
                        stopService(service)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    // Going back would destroy the activity, and the detector with it.
    override fun popSystemNavigator(): Boolean = listening && moveTaskToBack(true)

    override fun onDestroy() {
        if (isFinishing) stopService(Intent(this, ListeningService::class.java))
        super.onDestroy()
    }
}
