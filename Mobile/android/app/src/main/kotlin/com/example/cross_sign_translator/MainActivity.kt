package com.example.cross_sign_translator

import android.os.Handler
import android.os.HandlerThread
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    companion object {
        private const val HAND_CHANNEL       = "com.example.cross_sign_translator/hand_landmarker"
        private const val RECOGNIZER_CHANNEL = "com.example.cross_sign_translator/recognizer"
        private const val KEYPOINT_CHANNEL   = "com.example.cross_sign_translator/keypoint_extractor"
    }

    private var handHelper: HandLandmarkerHelper? = null
    private var keypointHelper: KeypointExtractorHelper? = null
    private var recognizerHelper: SignRecognizerHelper? = null

    private val thread = HandlerThread("MediaPipeThread").also { it.start() }
    private val bgHandler = Handler(thread.looper)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        try { handHelper = HandLandmarkerHelper(this) } catch (_: Exception) {}
        try { keypointHelper = KeypointExtractorHelper(this) } catch (_: Exception) {}
        recognizerHelper = SignRecognizerHelper(this)

        // ── Hand landmark channel (kept for compatibility) ───────────────────
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, HAND_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method != "detectHands") { result.notImplemented(); return@setMethodCallHandler }
                val h = handHelper
                if (h == null) { result.success(mapOf("left" to null, "right" to null)); return@setMethodCallHandler }
                val nv21     = call.argument<ByteArray>("nv21")
                val width    = call.argument<Int>("width")
                val height   = call.argument<Int>("height")
                val rotation = call.argument<Int>("rotation") ?: 90
                if (nv21 == null || width == null || height == null) {
                    result.error("INVALID_ARG", "Missing nv21/width/height", null); return@setMethodCallHandler
                }
                bgHandler.post {
                    try {
                        val detected = h.detect(nv21, width, height, rotation)
                        runOnUiThread { result.success(mapOf("left" to detected["left"], "right" to detected["right"])) }
                    } catch (_: Exception) {
                        runOnUiThread { result.success(mapOf("left" to null, "right" to null)) }
                    }
                }
            }

        // ── Keypoint extractor channel (pose + hands, single source) ─────────
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, KEYPOINT_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method != "extractAll" && call.method != "extractBatch") { result.notImplemented(); return@setMethodCallHandler }
                if (call.method == "extractBatch") {
                    val kp = keypointHelper
                    if (kp == null) {
                        result.success(mapOf(
                            "frames" to emptyList<Any>(),
                            "stats" to mapOf("total" to 0, "pose" to 0, "left" to 0, "right" to 0)
                        ))
                        return@setMethodCallHandler
                    }
                    val rawFrames = call.argument<List<*>>("frames")
                    val width    = call.argument<Int>("width")
                    val height   = call.argument<Int>("height")
                    val rotation = call.argument<Int>("rotation") ?: 90
                    if (rawFrames == null || width == null || height == null) {
                        result.error("INVALID_ARG", "Missing args", null); return@setMethodCallHandler
                    }
                    val frames = rawFrames.mapNotNull { it as? ByteArray }
                    bgHandler.post {
                        val batchResult = kp.extractBatch(frames, width, height, rotation)
                        runOnUiThread { result.success(batchResult) }
                    }
                    return@setMethodCallHandler
                }
                val kp = keypointHelper
                if (kp == null) {
                    result.success(mapOf("pose" to null, "left" to null, "right" to null))
                    return@setMethodCallHandler
                }
                val nv21     = call.argument<ByteArray>("nv21")
                val width    = call.argument<Int>("width")
                val height   = call.argument<Int>("height")
                val rotation = call.argument<Int>("rotation") ?: 90
                if (nv21 == null || width == null || height == null) {
                    result.error("INVALID_ARG", "Missing nv21/width/height", null); return@setMethodCallHandler
                }
                bgHandler.post {
                    try {
                        val extracted = kp.extract(nv21, width, height, rotation)
                        runOnUiThread {
                            result.success(mapOf(
                                "pose"  to extracted["pose"],
                                "left"  to extracted["left"],
                                "right" to extracted["right"],
                            ))
                        }
                    } catch (_: Exception) {
                        runOnUiThread { result.success(mapOf("pose" to null, "left" to null, "right" to null)) }
                    }
                }
            }

        // ── Sign recognizer channel ──────────────────────────────────────────
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, RECOGNIZER_CHANNEL)
            .setMethodCallHandler { call, result ->
                val rec = recognizerHelper!!
                when (call.method) {
                    "loadModel" -> {
                        val asset = call.argument<String>("asset") ?: run {
                            result.error("INVALID_ARG", "asset required", null); return@setMethodCallHandler
                        }
                        bgHandler.post {
                            val res = rec.load(asset)
                            runOnUiThread { result.success(res) }
                        }
                    }
                    "runInference" -> {
                        val bytes       = call.argument<ByteArray>("input") ?: run {
                            result.error("INVALID_ARG", "input required", null); return@setMethodCallHandler
                        }
                        val seqLen      = call.argument<Int>("seqLen") ?: 48
                        val numFeatures = call.argument<Int>("numFeatures") ?: 258
                        bgHandler.post {
                            val probs = rec.runInference(bytes, seqLen, numFeatures)
                            runOnUiThread {
                                if (probs != null) result.success(probs.toList())
                                else result.error("INFERENCE_FAILED", "interpreter returned null", null)
                            }
                        }
                    }
                    "deviceInfo" -> {
                        result.success(
                            mapOf(
                                "device" to Build.MODEL,
                                "android" to Build.VERSION.RELEASE
                            )
                        )
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        handHelper?.close()
        keypointHelper?.close()
        recognizerHelper?.close()
        thread.quitSafely()
        super.onDestroy()
    }
}
