package com.iqbal.mock_location

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.location.Location
import android.location.LocationManager
import android.location.provider.ProviderProperties
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.SystemClock
import android.util.Log

class MockLocationService : Service() {

    companion object {
        const val EXTRA_LAT = "lat"
        const val EXTRA_LNG = "lng"
        const val ACTION_STOP = "com.iqbal.mock_location.STOP"
        private const val CHANNEL_ID = "mock_location"
        private const val NOTIF_ID = 1001
        private const val TAG = "MockLocationService"

        @Volatile var isRunning = false
        @Volatile var currentLat = 0.0
        @Volatile var currentLng = 0.0

        private val PROVIDERS = listOf(
            LocationManager.GPS_PROVIDER,
            LocationManager.NETWORK_PROVIDER,
            "fused",
        )

        /** Returns true if this app is selected as the mock location app in Developer Options. */
        fun isMockAppSelected(context: Context): Boolean {
            val lm = context.getSystemService(Context.LOCATION_SERVICE) as LocationManager
            return try {
                addProvider(lm, "mock_check_provider")
                lm.removeTestProvider("mock_check_provider")
                true
            } catch (e: SecurityException) {
                false
            } catch (e: Exception) {
                true
            }
        }

        private fun addProvider(lm: LocationManager, name: String) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                lm.addTestProvider(
                    name, false, false, false, false, true, true, true,
                    ProviderProperties.POWER_USAGE_LOW, ProviderProperties.ACCURACY_FINE
                )
            } else {
                @Suppress("DEPRECATION")
                lm.addTestProvider(name, false, false, false, false, true, true, true, 1, 1)
            }
        }
    }

    private lateinit var lm: LocationManager
    private val handler = Handler(Looper.getMainLooper())
    private val activeProviders = mutableListOf<String>()

    private val ticker = object : Runnable {
        override fun run() {
            pushLocation()
            handler.postDelayed(this, 1000)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        lm = getSystemService(Context.LOCATION_SERVICE) as LocationManager
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopSelf()
            return START_NOT_STICKY
        }
        currentLat = intent?.getDoubleExtra(EXTRA_LAT, currentLat) ?: currentLat
        currentLng = intent?.getDoubleExtra(EXTRA_LNG, currentLng) ?: currentLng

        startAsForeground()

        if (!isRunning) {
            setupProviders()
            isRunning = true
            handler.post(ticker)
        } else {
            pushLocation()
        }
        updateNotification()
        return START_STICKY
    }

    private fun setupProviders() {
        activeProviders.clear()
        for (p in PROVIDERS) {
            try {
                try { lm.removeTestProvider(p) } catch (_: Exception) {}
                addProvider(lm, p)
                lm.setTestProviderEnabled(p, true)
                activeProviders.add(p)
            } catch (e: SecurityException) {
                Log.e(TAG, "Not selected as mock location app", e)
                throw e
            } catch (e: Exception) {
                Log.w(TAG, "Provider $p not available: ${e.message}")
            }
        }
    }

    private fun pushLocation() {
        for (p in activeProviders) {
            try {
                val loc = Location(p).apply {
                    latitude = currentLat
                    longitude = currentLng
                    altitude = 10.0
                    accuracy = 3f
                    speed = 0f
                    bearing = 0f
                    time = System.currentTimeMillis()
                    elapsedRealtimeNanos = SystemClock.elapsedRealtimeNanos()
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        verticalAccuracyMeters = 3f
                        speedAccuracyMetersPerSecond = 0.1f
                        bearingAccuracyDegrees = 0.1f
                    }
                }
                lm.setTestProviderLocation(p, loc)
            } catch (e: Exception) {
                Log.w(TAG, "push $p failed: ${e.message}")
            }
        }
    }

    override fun onDestroy() {
        handler.removeCallbacks(ticker)
        for (p in activeProviders) {
            try {
                lm.setTestProviderEnabled(p, false)
                lm.removeTestProvider(p)
            } catch (_: Exception) {}
        }
        activeProviders.clear()
        isRunning = false
        super.onDestroy()
    }

    private fun startAsForeground() {
        val nm = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "Mock Location", NotificationManager.IMPORTANCE_LOW)
            )
        }
        val notif = buildNotification()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(NOTIF_ID, notif, ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION)
        } else {
            startForeground(NOTIF_ID, notif)
        }
    }

    private fun updateNotification() {
        getSystemService(NotificationManager::class.java).notify(NOTIF_ID, buildNotification())
    }

    private fun buildNotification(): Notification {
        val openApp = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val stop = PendingIntent.getService(
            this, 1, Intent(this, MockLocationService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O)
            Notification.Builder(this, CHANNEL_ID) else @Suppress("DEPRECATION") Notification.Builder(this)
        return builder
            .setContentTitle("Mock location aktif")
            .setContentText("%.6f, %.6f".format(currentLat, currentLng))
            .setSmallIcon(android.R.drawable.ic_menu_mylocation)
            .setOngoing(true)
            .setContentIntent(openApp)
            .addAction(Notification.Action.Builder(null, "Stop", stop).build())
            .build()
    }
}
