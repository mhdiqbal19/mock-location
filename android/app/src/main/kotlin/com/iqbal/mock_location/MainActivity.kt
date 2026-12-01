package com.iqbal.mock_location

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channel = "com.iqbal.mock_location/native"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channel).setMethodCallHandler { call, result ->
            when (call.method) {
                "status" -> result.success(
                    mapOf(
                        "running" to MockLocationService.isRunning,
                        "lat" to MockLocationService.currentLat,
                        "lng" to MockLocationService.currentLng,
                        "mockSelected" to MockLocationService.isMockAppSelected(this),
                        "permission" to hasLocationPermission(),
                    )
                )
                "requestPermission" -> {
                    requestPerms()
                    result.success(null)
                }
                "start" -> {
                    if (!hasLocationPermission()) {
                        requestPerms()
                        result.error("NO_PERMISSION", "Izin lokasi belum diberikan", null)
                        return@setMethodCallHandler
                    }
                    if (!MockLocationService.isMockAppSelected(this)) {
                        result.error("NOT_MOCK_APP", "App belum dipilih sebagai mock location app", null)
                        return@setMethodCallHandler
                    }
                    val lat = call.argument<Double>("lat")!!
                    val lng = call.argument<Double>("lng")!!
                    val i = Intent(this, MockLocationService::class.java)
                        .putExtra(MockLocationService.EXTRA_LAT, lat)
                        .putExtra(MockLocationService.EXTRA_LNG, lng)
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) startForegroundService(i) else startService(i)
                    result.success(true)
                }
                "stop" -> {
                    stopService(Intent(this, MockLocationService::class.java))
                    result.success(true)
                }
                "openDevSettings" -> {
                    try {
                        startActivity(Intent(Settings.ACTION_APPLICATION_DEVELOPMENT_SETTINGS))
                    } catch (e: ActivityNotFoundException) {
                        startActivity(Intent(Settings.ACTION_DEVICE_INFO_SETTINGS))
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun hasLocationPermission() =
        checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED

    private fun requestPerms() {
        val perms = mutableListOf(
            Manifest.permission.ACCESS_FINE_LOCATION,
            Manifest.permission.ACCESS_COARSE_LOCATION,
        )
        if (Build.VERSION.SDK_INT >= 33) perms.add(Manifest.permission.POST_NOTIFICATIONS)
        requestPermissions(perms.toTypedArray(), 42)
    }
}
