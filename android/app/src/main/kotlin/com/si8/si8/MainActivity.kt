package com.si8.si8

import android.hardware.input.InputManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.VibrationEffect
import android.view.InputDevice
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.flame_engine.gamepads_android.GamepadsCompatibleActivity
import java.util.concurrent.Executors

class MainActivity: FlutterActivity(), GamepadsCompatibleActivity {
    var keyListener: ((KeyEvent) -> Boolean)? = null
    var motionListener: ((MotionEvent) -> Boolean)? = null

    private val executor = Executors.newSingleThreadExecutor()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        
        val nativeLibDir = context.applicationInfo.nativeLibraryDir
        LlamaService.init(nativeLibDir)
        
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.si8/llama")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isAvailable" -> result.success(LlamaService.isAvailable())
                    "cancel" -> {
                        LlamaService.cancel()
                        result.success(null)
                    }
                    "rumbleGamepad" -> {
                        val duration = call.argument<Int>("duration")?.toLong() ?: 100L
                        val amplitude = call.argument<Int>("amplitude") ?: 255
                        rumbleGamepad(duration, amplitude)
                        result.success(null)
                    }
                    "infer" -> {
                        val prompt = call.argument<String>("prompt") ?: ""
                        val imagePath = call.argument<String>("imagePath") ?: ""
                        executor.execute {
                            val text = LlamaService.inferVlm(prompt, imagePath)
                            runOnUiThread {
                                if (text != null) result.success(text)
                                else result.error("INFER_FAILED", "llama VLM inference failed", null)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun rumbleGamepad(durationMs: Long, amplitude: Int) {
        val deviceIds = InputDevice.getDeviceIds()
        for (id in deviceIds) {
            val device = InputDevice.getDevice(id)
            if (device != null && (device.sources and InputDevice.SOURCE_GAMEPAD) == InputDevice.SOURCE_GAMEPAD) {
                val vibrator = device.vibrator
                if (vibrator.hasVibrator()) {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        vibrator.vibrate(VibrationEffect.createOneShot(durationMs, amplitude))
                    } else {
                        @Suppress("DEPRECATION")
                        vibrator.vibrate(durationMs)
                    }
                }
            }
        }
    }

    override fun dispatchGenericMotionEvent(motionEvent: MotionEvent): Boolean {
        return motionListener?.invoke(motionEvent) ?: false
    }
    
    override fun dispatchKeyEvent(keyEvent: KeyEvent): Boolean {
        if (keyListener?.invoke(keyEvent) == true) {
            return true
        }
        return super.dispatchKeyEvent(keyEvent)
    }

    override fun registerInputDeviceListener(
      listener: InputManager.InputDeviceListener, handler: Handler?) {
        val inputManager = getSystemService(INPUT_SERVICE) as InputManager
        inputManager.registerInputDeviceListener(listener, null)
    }

    override fun registerKeyEventHandler(handler: (KeyEvent) -> Boolean) {
        keyListener = handler
    }

    override fun registerMotionEventHandler(handler: (MotionEvent) -> Boolean) {
        motionListener = handler
    }
}
