package com.example.cross_sign_translator

import android.content.Context
import org.tensorflow.lite.Interpreter
import java.nio.ByteBuffer
import java.nio.ByteOrder

class SignRecognizerHelper(private val context: Context) {

    private var interpreter: Interpreter? = null
    private var numClasses: Int = 0

    fun load(assetPath: String): Map<String, Any> {
        return try {
            interpreter?.close()
            val bytes = context.assets.open("flutter_assets/$assetPath").use { it.readBytes() }
            val buf = ByteBuffer.allocateDirect(bytes.size).order(ByteOrder.nativeOrder())
            buf.put(bytes)
            buf.rewind()
            interpreter = Interpreter(buf, Interpreter.Options())
            numClasses = interpreter!!.getOutputTensor(0).shape()[1]
            mapOf("success" to true, "numClasses" to numClasses)
        } catch (e: Exception) {
            mapOf("success" to false, "error" to (e.message ?: "load failed"))
        }
    }

    // inputBytes: float32 little-endian, shape [seqLen × numFeatures]
    fun runInference(inputBytes: ByteArray, seqLen: Int, numFeatures: Int): FloatArray? {
        val interp = interpreter ?: return null
        return try {
            val bb = ByteBuffer.wrap(inputBytes).order(ByteOrder.LITTLE_ENDIAN)
            val input = Array(1) { Array(seqLen) { FloatArray(numFeatures) { bb.float } } }
            val output = Array(1) { FloatArray(numClasses) }
            interp.run(input, output)
            output[0]
        } catch (e: Exception) {
            android.util.Log.e("SignRecognizerHelper", "Inference failed", e)
            null
        }
    }

    fun close() {
        interpreter?.close()
        interpreter = null
    }
}
