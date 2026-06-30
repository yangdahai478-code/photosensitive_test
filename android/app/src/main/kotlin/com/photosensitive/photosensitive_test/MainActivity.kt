package com.photosensitive.photosensitive_test

import android.content.ActivityNotFoundException
import android.content.Intent
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.content.Context
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private lateinit var sensorManager: SensorManager
    private var lightSensor: Sensor? = null
    private var accelerometerSensor: Sensor? = null
    private var lightEventSink: EventChannel.EventSink? = null
    private var accelerometerEventSink: EventChannel.EventSink? = null

    private val lightListener = object : SensorEventListener {
        override fun onSensorChanged(event: SensorEvent?) {
            if (event?.sensor?.type == Sensor.TYPE_LIGHT) {
                lightEventSink?.success(event.values[0].toDouble())
            }
        }
        override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
    }

    private val accelerometerListener = object : SensorEventListener {
        override fun onSensorChanged(event: SensorEvent?) {
            if (event?.sensor?.type == Sensor.TYPE_ACCELEROMETER) {
                accelerometerEventSink?.success(
                    mapOf(
                        "x" to event.values[0].toDouble(),
                        "y" to event.values[1].toDouble(),
                        "z" to event.values[2].toDouble(),
                    )
                )
            }
        }
        override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
    }

    private fun getCurrentBrightness(): Float {
        val windowBrightness = window.attributes.screenBrightness
        if (windowBrightness >= 0f) {
            return windowBrightness
        }
        return try {
            Settings.System.getInt(contentResolver, Settings.System.SCREEN_BRIGHTNESS) / 255f
        } catch (_: Settings.SettingNotFoundException) {
            0.5f
        }
    }

    private fun setWindowBrightness(brightness: Float) {
        val params = window.attributes
        params.screenBrightness = brightness.coerceIn(0.01f, 1f)
        window.attributes = params
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        sensorManager = getSystemService(Context.SENSOR_SERVICE) as SensorManager
        lightSensor = sensorManager.getDefaultSensor(Sensor.TYPE_LIGHT)
        accelerometerSensor = sensorManager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "com.photosensitive/light_sensor")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    lightEventSink = events
                    if (lightSensor != null) {
                        sensorManager.registerListener(
                            lightListener,
                            lightSensor,
                            SensorManager.SENSOR_DELAY_UI
                        )
                    } else {
                        events?.error("NO_SENSOR", "设备没有光敏传感器", null)
                    }
                }

                override fun onCancel(arguments: Any?) {
                    sensorManager.unregisterListener(lightListener)
                    lightEventSink = null
                }
            })

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "com.photosensitive/accelerometer_sensor")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    accelerometerEventSink = events
                    if (accelerometerSensor != null) {
                        sensorManager.registerListener(
                            accelerometerListener,
                            accelerometerSensor,
                            SensorManager.SENSOR_DELAY_UI
                        )
                    } else {
                        events?.error("NO_SENSOR", "设备没有加速度传感器", null)
                    }
                }

                override fun onCancel(arguments: Any?) {
                    sensorManager.unregisterListener(accelerometerListener)
                    accelerometerEventSink = null
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.photosensitive/brightness")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "reduceByHalf" -> {
                        runOnUiThread {
                            try {
                                val previous = getCurrentBrightness()
                                val current = (previous * 0.5f).coerceIn(0.01f, 1f)
                                setWindowBrightness(current)
                                result.success(
                                    mapOf(
                                        "previous" to previous.toDouble(),
                                        "current" to current.toDouble(),
                                    )
                                )
                            } catch (e: Exception) {
                                result.error("BRIGHTNESS_ERROR", e.message, null)
                            }
                        }
                    }
                    "restore" -> {
                        runOnUiThread {
                            try {
                                val brightness = call.argument<Double>("brightness")?.toFloat()
                                    ?: getCurrentBrightness()
                                setWindowBrightness(brightness)
                                result.success(mapOf("current" to brightness.toDouble()))
                            } catch (e: Exception) {
                                result.error("BRIGHTNESS_ERROR", e.message, null)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.photosensitive/share")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "shareToQQ" -> {
                        runOnUiThread {
                            try {
                                val fileName = call.argument<String>("fileName") ?: "export.xlsx"
                                val bytes = call.argument<ByteArray>("bytes")
                                if (bytes == null) {
                                    result.error("INVALID_ARGS", "文件内容为空", null)
                                    return@runOnUiThread
                                }

                                val file = File(cacheDir, fileName)
                                file.writeBytes(bytes)
                                val uri = FileProvider.getUriForFile(
                                    this,
                                    "${applicationContext.packageName}.fileprovider",
                                    file,
                                )

                                val intent = Intent(Intent.ACTION_SEND).apply {
                                    type = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
                                    putExtra(Intent.EXTRA_STREAM, uri)
                                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                    setPackage("com.tencent.mobileqq")
                                }

                                startActivity(intent)
                                result.success(true)
                            } catch (_: ActivityNotFoundException) {
                                result.error("QQ_NOT_FOUND", "未安装QQ或当前版本不支持转发", null)
                            } catch (e: Exception) {
                                result.error("SHARE_ERROR", e.message, null)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
