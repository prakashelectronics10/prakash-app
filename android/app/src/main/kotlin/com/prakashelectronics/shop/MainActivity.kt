package com.prakashelectronics.shop

import android.Manifest
import android.content.pm.PackageManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var microphoneRequest: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.prakashelectronics.shop/microphone",
        ).setMethodCallHandler { call, result ->
            when {
                call.method != "request" -> result.notImplemented()
                checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
                    PackageManager.PERMISSION_GRANTED -> result.success(true)
                microphoneRequest != null -> result.success(false)
                else -> {
                    microphoneRequest = result
                    requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), MICROPHONE_PERMISSION)
                }
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == MICROPHONE_PERMISSION) {
            microphoneRequest?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            microphoneRequest = null
        }
    }

    private companion object {
        const val MICROPHONE_PERMISSION = 6201
    }
}
