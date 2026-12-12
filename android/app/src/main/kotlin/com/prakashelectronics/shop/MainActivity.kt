package com.prakashelectronics.shop

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.media.MediaRecorder
import android.os.Build
import com.razorpay.Checkout
import com.razorpay.PaymentData
import com.razorpay.PaymentResultWithDataListener
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.File

class MainActivity : FlutterActivity(), PaymentResultWithDataListener {
    private var microphoneRequest: MethodChannel.Result? = null
    private var paymentRequest: MethodChannel.Result? = null
    private var recorder: MediaRecorder? = null
    private var recording: File? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "com.prakashelectronics.shop/payment")
            .setMethodCallHandler { call, result ->
                if (call.method == "checkout") checkout(call, result) else result.notImplemented()
            }
        MethodChannel(messenger, "com.prakashelectronics.shop/microphone")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "request" -> requestMicrophone(result)
                    "start" -> startRecording(result)
                    "stop" -> stopRecording(result)
                    "amplitude" -> result.success(runCatching { recorder?.maxAmplitude ?: 0 }.getOrDefault(0))
                    "cancel" -> {
                        releaseRecording()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun checkout(call: MethodCall, result: MethodChannel.Result) {
        val key = call.argument<String>("keyId")
        val order = call.argument<String>("razorpayOrderId")
        val amount = call.argument<Number>("amount")?.toLong()
        if (key.isNullOrBlank() || order.isNullOrBlank() || amount == null || amount < 100) {
            result.error("payment_session", "Invalid payment session.", null)
            return
        }
        if (paymentRequest != null) {
            result.error("payment_in_progress", "A payment is already open.", null)
            return
        }

        paymentRequest = result
        try {
            val options = JSONObject().apply {
                put("name", "Prakash Electronics")
                put("order_id", order)
                put("amount", amount)
                put("currency", call.argument<String>("currency") ?: "INR")
                put("theme", JSONObject().put("color", "#155BD7"))
                put("prefill", JSONObject().apply {
                    call.argument<String>("contact")?.takeIf { it.length == 10 }?.let { put("contact", "+91$it") }
                    call.argument<String>("name")?.takeIf { it.isNotBlank() }?.let { put("name", it) }
                })
            }
            Checkout().apply { setKeyID(key) }.open(this, options)
        } catch (_: Exception) {
            paymentRequest = null
            result.error("payment_unavailable", "Could not open Razorpay. Check your connection.", null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (paymentRequest != null) {
            Checkout.handleActivityResult(this, requestCode, resultCode, data, this, null)
        }
    }

    override fun onPaymentSuccess(paymentId: String?, paymentData: PaymentData?) {
        val pending = paymentRequest
        paymentRequest = null
        pending?.success(mapOf(
            "paymentId" to (paymentData?.paymentId ?: paymentId),
            "signature" to paymentData?.signature,
        ))
    }

    override fun onPaymentError(code: Int, description: String?, paymentData: PaymentData?) {
        val pending = paymentRequest
        paymentRequest = null
        pending?.success(mapOf("cancelled" to true))
    }

    private fun requestMicrophone(result: MethodChannel.Result) {
        when {
            checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED -> result.success(true)
            microphoneRequest != null -> result.success(false)
            else -> {
                microphoneRequest = result
                requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), MICROPHONE_PERMISSION)
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun startRecording(result: MethodChannel.Result) {
        if (recorder != null || checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            result.error("microphone_unavailable", "Microphone unavailable.", null)
            return
        }
        try {
            val file = File.createTempFile("pulse-", ".m4a", cacheDir)
            recording = file
            val input = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) MediaRecorder(this) else MediaRecorder()
            recorder = input
            input.setAudioSource(MediaRecorder.AudioSource.MIC)
            input.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
            input.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
            input.setAudioEncodingBitRate(64_000)
            input.setAudioSamplingRate(44_100)
            input.setOutputFile(file.absolutePath)
            input.prepare()
            input.start()
            result.success(null)
        } catch (_: Exception) {
            releaseRecording()
            result.error("recording_unavailable", "Could not record audio.", null)
        }
    }

    private fun stopRecording(result: MethodChannel.Result) {
        try {
            val input = recorder ?: error("No recording")
            input.stop()
            val file = recording ?: error("No recording")
            if (file.length() > 4 * 1024 * 1024) error("Recording too large")
            result.success(file.readBytes())
        } catch (_: Exception) {
            result.error("recording_empty", "No audio captured. Try again.", null)
        } finally {
            releaseRecording()
        }
    }

    private fun releaseRecording() {
        recorder?.release()
        recorder = null
        recording?.delete()
        recording = null
    }

    override fun onDestroy() {
        releaseRecording()
        super.onDestroy()
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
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
