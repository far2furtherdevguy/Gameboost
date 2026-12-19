package PACKAGE_PLACEHOLDER

import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.net.Uri
import android.Manifest
import android.content.pm.PackageManager
import android.os.BatteryManager
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "game_booster")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "batteryInfo" -> {
                            val i = registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
                            val temp = (i?.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, 0) ?: 0) / 10.0
                            val level = i?.getIntExtra(BatteryManager.EXTRA_LEVEL, 0) ?: 0
                            val scale = i?.getIntExtra(BatteryManager.EXTRA_SCALE, 100) ?: 100
                            val status = i?.getIntExtra(BatteryManager.EXTRA_STATUS, -1) ?: -1
                            val charging = status == BatteryManager.BATTERY_STATUS_CHARGING ||
                                status == BatteryManager.BATTERY_STATUS_FULL
                            result.success(
                                mapOf("temp" to temp, "level" to (level * 100 / scale), "charging" to charging)
                            )
                        }
                        "hasDndAccess" -> result.success(nm.isNotificationPolicyAccessGranted)
                        "hasWriteAccess" -> result.success(Settings.System.canWrite(this))
                        "openDndSettings" -> {
                            startActivity(Intent(Settings.ACTION_NOTIFICATION_POLICY_ACCESS_SETTINGS))
                            result.success(null)
                        }
                        "openWriteSettings" -> {
                            startActivity(
                                Intent(Settings.ACTION_MANAGE_WRITE_SETTINGS)
                                    .setData(Uri.parse("package:$packageName"))
                            )
                            result.success(null)
                        }
                        "hasOverlayAccess" -> result.success(Settings.canDrawOverlays(this))
                        "openOverlaySettings" -> {
                            startActivity(
                                Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION)
                                    .setData(Uri.parse("package:$packageName"))
                            )
                            result.success(null)
                        }
                        "startOverlay" -> {
                            val i = Intent(this, OverlayService::class.java)
                                .putExtra("host", call.argument<String>("host") ?: "1.1.1.1")
                                .putExtra("port", call.argument<Int>("port") ?: 443)
                            if (Build.VERSION.SDK_INT >= 26) startForegroundService(i) else startService(i)
                            result.success(null)
                        }
                        "stopOverlay" -> {
                            stopService(Intent(this, OverlayService::class.java))
                            result.success(null)
                        }
                        "requestNotif" -> {
                            if (Build.VERSION.SDK_INT >= 33 &&
                                checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
                            ) {
                                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 7)
                            }
                            result.success(null)
                        }
                        "getFilter" -> result.success(nm.currentInterruptionFilter)
                        "setFilter" -> {
                            if (nm.isNotificationPolicyAccessGranted) {
                                nm.setInterruptionFilter(call.argument<Int>("filter") ?: 1)
                            }
                            result.success(null)
                        }
                        "getBrightness" -> result.success(
                            Settings.System.getInt(contentResolver, Settings.System.SCREEN_BRIGHTNESS, 128)
                        )
                        "setBrightness" -> {
                            if (Settings.System.canWrite(this)) {
                                val v = (call.argument<Int>("value") ?: 128).coerceIn(1, 255)
                                Settings.System.putInt(
                                    contentResolver, Settings.System.SCREEN_BRIGHTNESS_MODE,
                                    Settings.System.SCREEN_BRIGHTNESS_MODE_MANUAL
                                )
                                Settings.System.putInt(contentResolver, Settings.System.SCREEN_BRIGHTNESS, v)
                            }
                            result.success(null)
                        }
                        "listApps" -> {
                            val intent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
                            val list = packageManager.queryIntentActivities(intent, 0)
                                .filter { it.activityInfo.packageName != packageName }
                                .map {
                                    mapOf(
                                        "pkg" to it.activityInfo.packageName,
                                        "label" to it.loadLabel(packageManager).toString()
                                    )
                                }
                                .sortedBy { it["label"]!!.lowercase() }
                            result.success(list)
                        }
                        "launchApp" -> {
                            val li = packageManager.getLaunchIntentForPackage(call.argument<String>("pkg") ?: "")
                            if (li != null) {
                                li.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                startActivity(li)
                                result.success(true)
                            } else result.success(false)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("ERR", e.message, null)
                }
            }
    }
}
