package com.example.cross_sign_translator

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Matrix
import com.google.mediapipe.framework.image.BitmapImageBuilder
import com.google.mediapipe.tasks.components.containers.Category
import com.google.mediapipe.tasks.components.containers.NormalizedLandmark
import com.google.mediapipe.tasks.core.BaseOptions
import com.google.mediapipe.tasks.vision.core.RunningMode
import com.google.mediapipe.tasks.vision.handlandmarker.HandLandmarker
import com.google.mediapipe.tasks.vision.poselandmarker.PoseLandmarker
import java.io.File
import java.io.FileOutputStream

class KeypointExtractorHelper(private val context: Context) {

    companion object {
        private const val TAG = "KPExtractor"
        // Process in small chunks so bitmap heap pressure can be reclaimed between batches.
        private const val CHUNK_SIZE = 10
        // How many frames per batch to log per-frame hand detail before going quiet.
        private const val DETAIL_LOG_FRAMES = 0
    }

    private var poseLandmarker: PoseLandmarker? = null
    private var handLandmarker: HandLandmarker? = null

    // Per-batch counter used to (a) limit verbose logging and (b) save one debug frame.
    private var batchFrameCounter = 0

    init {
        try {
            poseLandmarker = PoseLandmarker.createFromOptions(
                context,
                PoseLandmarker.PoseLandmarkerOptions.builder()
                    .setBaseOptions(
                        BaseOptions.builder()
                            .setModelAssetPath("flutter_assets/assets/models/pose_landmarker_lite.task")
                            .build()
                    )
                    .setNumPoses(1)
                    .setMinPoseDetectionConfidence(0.5f)
                    .setMinPosePresenceConfidence(0.5f)
                    .setMinTrackingConfidence(0.5f)
                    .setRunningMode(RunningMode.IMAGE)
                    .build()
            )
        } catch (e: Exception) {
            android.util.Log.e(TAG, "PoseLandmarker FAILED to load: ${e.message}", e)
            poseLandmarker = null
        }

        try {
            // IMAGE mode: re-runs palm detection per frame. Flickery but doesn't get
            // stuck the way VIDEO mode does when palm detection fails on early frames
            // and tracking never initializes.
            handLandmarker = HandLandmarker.createFromOptions(
                context,
                HandLandmarker.HandLandmarkerOptions.builder()
                    .setBaseOptions(
                        BaseOptions.builder()
                            .setModelAssetPath("flutter_assets/assets/models/hand_landmarker.task")
                            .build()
                    )
                    .setNumHands(2)
                    .setMinHandDetectionConfidence(0.3f)
                    .setMinHandPresenceConfidence(0.3f)
                    .setMinTrackingConfidence(0.3f)
                    .setRunningMode(RunningMode.IMAGE)
                    .build()
            )
        } catch (e: Exception) {
            android.util.Log.e(TAG, "HandLandmarker FAILED to load: ${e.message}", e)
            handLandmarker = null
        }
    }

    // Saves the first rotated bitmap of each batch to the app's external cache so
    // the user can pull it via adb and verify what MediaPipe is actually seeing.
    private fun saveDebugBitmap(bitmap: Bitmap) {
        try {
            val cacheDir = context.externalCacheDir ?: context.cacheDir
            val outFile = File(cacheDir, "debug_frame.png")
            FileOutputStream(outFile).use { out ->
                bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)
            }
            android.util.Log.d(TAG, "Debug frame saved: ${outFile.absolutePath} (${bitmap.width}x${bitmap.height})")
        } catch (e: Exception) {
            android.util.Log.e(TAG, "Failed to save debug frame: ${e.message}")
        }
    }

    // BT.601 full-range NV21 → ARGB. Direct conversion replaces the previous
    // NV21→JPEG→Bitmap roundtrip whose compression smeared finger detail and
    // starved the hand landmarker of high-frequency edge information.
    private fun nv21ToBitmap(nv21: ByteArray, width: Int, height: Int): Bitmap {
        val frameSize = width * height
        val argb = IntArray(frameSize)

        var yIdx = 0
        for (j in 0 until height) {
            val uvRowOffset = frameSize + (j shr 1) * width
            for (i in 0 until width) {
                val y = nv21[yIdx].toInt() and 0xff
                val uvCol = i and -2
                val v = (nv21[uvRowOffset + uvCol].toInt() and 0xff) - 128
                val u = (nv21[uvRowOffset + uvCol + 1].toInt() and 0xff) - 128

                val y1024 = y shl 10
                var r = (y1024 + 1436 * v) shr 10
                var g = (y1024 - 352 * u - 731 * v) shr 10
                var b = (y1024 + 1815 * u) shr 10

                if (r < 0) r = 0 else if (r > 255) r = 255
                if (g < 0) g = 0 else if (g > 255) g = 255
                if (b < 0) b = 0 else if (b > 255) b = 255

                argb[yIdx] = 0xff000000.toInt() or (r shl 16) or (g shl 8) or b
                yIdx++
            }
        }

        return Bitmap.createBitmap(argb, width, height, Bitmap.Config.ARGB_8888)
    }

    // Returns {pose: DoubleArray(132)?, left: DoubleArray(63)?, right: DoubleArray(63)?}
    fun extract(nv21: ByteArray, width: Int, height: Int, rotation: Int): Map<String, DoubleArray?> {
        var raw: Bitmap? = null
        var rotated: Bitmap? = null
        return try {
            batchFrameCounter += 1
            val rawBmp = nv21ToBitmap(nv21, width, height)
            raw = rawBmp

            val rotBmp = if (rotation != 0) {
                val matrix = Matrix().apply { postRotate(rotation.toFloat()) }
                Bitmap.createBitmap(rawBmp, 0, 0, rawBmp.width, rawBmp.height, matrix, true).also {
                    rawBmp.recycle()
                    raw = null
                }
            } else {
                raw = null
                rawBmp
            }
            rotated = rotBmp

            val mpImage = BitmapImageBuilder(rotBmp).build()
            if (batchFrameCounter <= DETAIL_LOG_FRAMES) {
                android.util.Log.d(
                    TAG,
                    "Frame#$batchFrameCounter input=${width}x$height rot=$rotation rotated=${rotBmp.width}x${rotBmp.height}"
                )
            }

            val poseArray: DoubleArray? = poseLandmarker?.let { pl ->
                try {
                    val poses: List<List<NormalizedLandmark>> = pl.detect(mpImage).landmarks()
                    if (poses.isEmpty()) null
                    else {
                        val lms = poses[0]
                        DoubleArray(33 * 4).also { coords ->
                            for (i in 0 until minOf(33, lms.size)) {
                                val lm = lms[i]
                                coords[i * 4]     = lm.x().toDouble()
                                coords[i * 4 + 1] = lm.y().toDouble()
                                coords[i * 4 + 2] = lm.z().toDouble()
                                coords[i * 4 + 3] = lm.visibility().orElse(0f).toDouble()
                            }
                        }
                    }
                } catch (e: Exception) {
                    android.util.Log.e(TAG, "Pose detection failed: ${e.message}", e)
                    null
                }
            }

            var leftHand: DoubleArray? = null
            var rightHand: DoubleArray? = null
            handLandmarker?.let { hl ->
                try {
                    val result = hl.detect(mpImage)
                    val handednessList: List<List<Category>> = result.handednesses()
                    val landmarksList: List<List<NormalizedLandmark>> = result.landmarks()
                    if (batchFrameCounter <= DETAIL_LOG_FRAMES) {
                        val labels = handednessList.map { it.firstOrNull()?.categoryName() ?: "?" }
                        android.util.Log.d(
                            TAG,
                            "Frame#$batchFrameCounter hands=${landmarksList.size} labels=$labels"
                        )
                    }
                    for (i in handednessList.indices) {
                        val lms = landmarksList[i]
                        val coords = DoubleArray(21 * 3).also { c ->
                            for (j in 0 until minOf(21, lms.size)) {
                                val lm = lms[j]
                                c[j * 3]     = lm.x().toDouble()
                                c[j * 3 + 1] = lm.y().toDouble()
                                c[j * 3 + 2] = lm.z().toDouble()
                            }
                        }
                        val label = handednessList[i].firstOrNull()?.categoryName() ?: ""
                        if (label == "Left") leftHand = coords else rightHand = coords
                    }
                } catch (e: Exception) {
                    android.util.Log.e(TAG, "Hand detection failed: ${e.message}", e)
                }
            }

            mapOf("pose" to poseArray, "left" to leftHand, "right" to rightHand)
        } catch (e: Exception) {
            android.util.Log.e(TAG, "extract() failed: ${e.message}", e)
            mapOf("pose" to null, "left" to null, "right" to null)
        } finally {
            raw?.recycle()
            rotated?.recycle()
        }
    }

    // Returns {frames: List<frameMap>, stats: {total, pose, left, right}}
    fun extractBatch(frames: List<ByteArray>, width: Int, height: Int, rotation: Int): Map<String, Any> {
        val results = ArrayList<Map<String, DoubleArray?>>(frames.size)
        var poseCount = 0
        var leftCount = 0
        var rightCount = 0
        batchFrameCounter = 0

        frames.chunked(CHUNK_SIZE).forEach { chunk ->
            for (nv21 in chunk) {
                val r = extract(nv21, width, height, rotation)
                if (r["pose"] != null) poseCount++
                if (r["left"] != null) leftCount++
                if (r["right"] != null) rightCount++
                results.add(r)
            }
            System.gc()
        }

        val total = frames.size
        android.util.Log.d(
            TAG,
            "Batch: $total frames, pose=$poseCount/$total, left=$leftCount/$total, right=$rightCount/$total"
        )

        return mapOf(
            "frames" to results,
            "stats" to mapOf(
                "total" to total,
                "pose" to poseCount,
                "left" to leftCount,
                "right" to rightCount
            )
        )
    }

    fun close() {
        poseLandmarker?.close()
        handLandmarker?.close()
    }
}
