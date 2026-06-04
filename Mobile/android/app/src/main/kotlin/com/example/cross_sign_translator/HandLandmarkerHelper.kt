package com.example.cross_sign_translator

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageFormat
import android.graphics.Rect
import android.graphics.YuvImage
import com.google.mediapipe.framework.image.BitmapImageBuilder
import com.google.mediapipe.tasks.components.containers.Category
import com.google.mediapipe.tasks.components.containers.NormalizedLandmark
import com.google.mediapipe.tasks.core.BaseOptions
import com.google.mediapipe.tasks.vision.core.RunningMode
import com.google.mediapipe.tasks.vision.handlandmarker.HandLandmarker
import java.io.ByteArrayOutputStream

// HandLandmarkerOptions is a nested class inside HandLandmarker — no separate import.
class HandLandmarkerHelper(private val context: Context) {

    private var handLandmarker: HandLandmarker? = null

    init {
        try {
            val baseOptions: BaseOptions = BaseOptions.builder()
                .setModelAssetPath("flutter_assets/assets/models/hand_landmarker.task")
                .build()

            val options: HandLandmarker.HandLandmarkerOptions =
                HandLandmarker.HandLandmarkerOptions.builder()
                    .setBaseOptions(baseOptions)
                    .setNumHands(2)
                    .setMinHandDetectionConfidence(0.5f)
                    .setMinTrackingConfidence(0.5f)
                    .setRunningMode(RunningMode.IMAGE)
                    .build()

            handLandmarker = HandLandmarker.createFromOptions(context, options)
        } catch (e: Exception) {
            handLandmarker = null
        }
    }

    fun detect(nv21: ByteArray, width: Int, height: Int, rotation: Int): Map<String, DoubleArray?> {
        val lm: HandLandmarker = handLandmarker
            ?: return mapOf("left" to null, "right" to null)

        return try {
            val yuv = YuvImage(nv21, ImageFormat.NV21, width, height, null)
            val stream = ByteArrayOutputStream()
            yuv.compressToJpeg(Rect(0, 0, width, height), 90, stream)
            val jpegBytes: ByteArray = stream.toByteArray()
            val bitmap: Bitmap = BitmapFactory.decodeByteArray(jpegBytes, 0, jpegBytes.size)
                ?: return mapOf("left" to null, "right" to null)

            val matrix = android.graphics.Matrix()
            matrix.postRotate(rotation.toFloat())
            val rotatedBitmap = Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, matrix, true)

            val mpImage = BitmapImageBuilder(rotatedBitmap).build()
            val detection = lm.detect(mpImage)

            bitmap.recycle()
            rotatedBitmap.recycle()

            val handednessList: List<List<Category>> = detection.handednesses()
            val landmarksList: List<List<NormalizedLandmark>> = detection.landmarks()

            var leftHand: DoubleArray? = null
            var rightHand: DoubleArray? = null

            for (i in handednessList.indices) {
                val categories: List<Category> = handednessList[i]
                val landmarks: List<NormalizedLandmark> = landmarksList[i]

                val coords = DoubleArray(63)
                val count: Int = minOf(21, landmarks.size)
                for (j in 0 until count) {
                    val lmk: NormalizedLandmark = landmarks[j]
                    coords[j * 3]     = lmk.x().toDouble()
                    coords[j * 3 + 1] = lmk.y().toDouble()
                    coords[j * 3 + 2] = lmk.z().toDouble()
                }

                // Training assigns MediaPipe "Left" → left slot, "Right" → right slot.
                // No swap — must match extract_keypoints.py convention exactly.
                val label: String = if (categories.isNotEmpty()) categories[0].categoryName() else ""
                if (label == "Left") {
                    leftHand = coords
                } else {
                    rightHand = coords
                }
            }

            mapOf("left" to leftHand, "right" to rightHand)
        } catch (e: Exception) {
            mapOf("left" to null, "right" to null)
        }
    }

    fun close() {
        handLandmarker?.close()
        handLandmarker = null
    }
}
