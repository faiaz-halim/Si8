package com.si8.si8

import android.util.Log
import java.io.File

object LlamaService {
    private const val TAG = "LlamaService"
    private const val MODEL_VL = "/data/user/0/com.si8.si8/files/lfm-vl.gguf"
    private const val MMPROJ_VL = "/data/user/0/com.si8.si8/files/lfm-mmproj.gguf"
    private const val MAX_TOKENS = 60
    private const val THREADS = 4
    
    private var nativeLibDir: String = ""
    private var binaryPath: String = ""
    private var currentProcess: Process? = null

    fun init(libDir: String) {
        nativeLibDir = libDir
        binaryPath = "$nativeLibDir/libllama-mtmd-cli.so"
    }

    fun isAvailable(): Boolean {
        val binExists = File(binaryPath).exists()
        val modelExists = File(MODEL_VL).exists()
        val mmprojExists = File(MMPROJ_VL).exists()
        Log.i(TAG, "isAvailable check -> Binary($binaryPath): $binExists, Model($MODEL_VL): $modelExists, Mmproj($MMPROJ_VL): $mmprojExists")
        return binExists && modelExists && mmprojExists
    }

    fun cancel() {
        try {
            currentProcess?.destroy()
        } catch (e: Exception) {
            Log.e(TAG, "Error destroying process", e)
        }
    }

    fun inferVlm(prompt: String, imagePath: String): String? {
        if (!isAvailable()) {
            Log.w(TAG, "VLM Binary or models not found. Binary: $binaryPath, Model: $MODEL_VL")
            return null
        }

        val fullPrompt = buildChatPrompt(prompt)

        return try {
            val processBuilder = ProcessBuilder(
                binaryPath,
                "-m", MODEL_VL,
                "--mmproj", MMPROJ_VL,
                "--image", imagePath,
                "-p", fullPrompt,
                "-t", THREADS.toString(),
                "-c", "2048",
                "-n", MAX_TOKENS.toString()
            ).apply {
                environment()["LD_LIBRARY_PATH"] = nativeLibDir
                redirectErrorStream(false)
            }

            currentProcess = processBuilder.start()

            val output = currentProcess?.inputStream?.bufferedReader()?.readText()?.trim() ?: ""
            currentProcess?.waitFor()
            currentProcess = null

            return output
        } catch (e: Exception) {
            Log.e(TAG, "VLM Inference failed: ${e.message}", e)
            null
        } finally {
            currentProcess = null
        }
    }

    private fun buildChatPrompt(userContent: String): String {
        return "You are a concise assistant for a blind user. Describe the image in one short sentence. $userContent"
    }
}
