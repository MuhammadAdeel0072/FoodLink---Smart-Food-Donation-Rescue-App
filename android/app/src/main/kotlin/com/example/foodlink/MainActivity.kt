package com.example.foodlink

import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        // FCM default notification channel (Phase 9). The ID must
        // match the manifest meta-data and the channelId trusted
        // delivery sets in the Android payload.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                "foodlink_default",
                "FoodLink updates",
                NotificationManager.IMPORTANCE_DEFAULT
            ).apply {
                description = "Pickup requests, approvals and account updates"
            }
            val manager =
                getSystemService(NotificationManager::class.java)
            manager?.createNotificationChannel(channel)
        }
    }
}
