package PACKAGE_PLACEHOLDER

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.BatteryManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.style.ForegroundColorSpan
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.ViewConfiguration
import android.view.WindowManager
import android.widget.TextView
import java.net.InetSocketAddress
import java.net.Socket
import kotlin.math.abs

class OverlayService : Service() {
    companion object {
        const val CH = "booster_overlay"
        const val ACTION_STOP = "stop_overlay"
        private const val GREEN = 0xFF69F0AE.toInt()
        private const val AMBER = 0xFFFFD740.toInt()
        private const val RED = 0xFFFF5252.toInt()
    }

    private lateinit var wm: WindowManager
    private lateinit var lp: WindowManager.LayoutParams
    private var bubble: TextView? = null
    private val main = Handler(Looper.getMainLooper())
    private var worker: Thread? = null
    @Volatile private var alive = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopSelf()
            return START_NOT_STICKY
        }
        val host = intent?.getStringExtra("host") ?: "1.1.1.1"
        val port = intent?.getIntExtra("port", 443) ?: 443
        wm = getSystemService(WINDOW_SERVICE) as WindowManager
        startAsForeground()
        if (bubble == null && Settings.canDrawOverlays(this)) createBubble()
        startWorker(host, port)
        return START_NOT_STICKY
    }

    private fun dp(v: Int) = (v * resources.displayMetrics.density).toInt()

    private fun startAsForeground() {
        val nm = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(
                NotificationChannel(CH, "Game Booster overlay", NotificationManager.IMPORTANCE_LOW)
            )
        }
        val stopPi = PendingIntent.getService(
            this, 1,
            Intent(this, OverlayService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, CH) else Notification.Builder(this)
        val n = b.setContentTitle("Game Booster is watching ping and temp")
            .setContentText("Tap Stop when you are done")
            .setSmallIcon(android.R.drawable.ic_menu_info_details)
            .setOngoing(true)
            .addAction(android.R.drawable.ic_media_pause, "Stop", stopPi)
            .build()
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(1, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(1, n)
        }
    }

    private fun createBubble() {
        val prefs = getSharedPreferences("overlay", MODE_PRIVATE)
        val tv = TextView(this).apply {
            textSize = 12f
            setTextColor(Color.WHITE)
            typeface = Typeface.DEFAULT_BOLD
            setPadding(dp(10), dp(5), dp(10), dp(5))
            text = "..."
            alpha = 0.8f
            background = GradientDrawable().apply {
                setColor(0xB3000000.toInt())
                cornerRadius = dp(14).toFloat()
            }
        }
        val type = if (Build.VERSION.SDK_INT >= 26)
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        else
            @Suppress("DEPRECATION") WindowManager.LayoutParams.TYPE_PHONE
        lp = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            type,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            x = prefs.getInt("x", dp(16))
            y = prefs.getInt("y", dp(120))
        }

        // Long-press to pick it up, then drag. A normal tap or swipe does nothing,
        // so it never gets in the way of gameplay.
        val slop = ViewConfiguration.get(this).scaledTouchSlop
        var downX = 0f
        var downY = 0f
        var startX = 0
        var startY = 0
        var dragging = false
        val pickUp = Runnable {
            dragging = true
            tv.alpha = 1f
            tv.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
        }
        tv.setOnTouchListener { _, e ->
            when (e.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    downX = e.rawX
                    downY = e.rawY
                    startX = lp.x
                    startY = lp.y
                    dragging = false
                    main.postDelayed(pickUp, 400)
                }
                MotionEvent.ACTION_MOVE -> {
                    if (dragging) {
                        lp.x = (startX + (e.rawX - downX)).toInt().coerceAtLeast(0)
                        lp.y = (startY + (e.rawY - downY)).toInt().coerceAtLeast(0)
                        wm.updateViewLayout(tv, lp)
                    } else if (abs(e.rawX - downX) > slop || abs(e.rawY - downY) > slop) {
                        main.removeCallbacks(pickUp)
                    }
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    main.removeCallbacks(pickUp)
                    if (dragging) prefs.edit().putInt("x", lp.x).putInt("y", lp.y).apply()
                    dragging = false
                    tv.alpha = 0.8f
                }
            }
            true
        }
        wm.addView(tv, lp)
        bubble = tv
    }

    private fun startWorker(host: String, port: Int) {
        alive = false
        worker?.interrupt()
        alive = true
        worker = Thread {
            while (alive) {
                val t0 = SystemClock.elapsedRealtime()
                var ms = -1
                try {
                    Socket().use { it.connect(InetSocketAddress(host, port), 2000) }
                    ms = (SystemClock.elapsedRealtime() - t0).toInt()
                } catch (_: Exception) {
                }
                val bi = registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
                val temp = (bi?.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, 0) ?: 0) / 10.0
                main.post { render(ms, temp) }
                val wait = 1000 - (SystemClock.elapsedRealtime() - t0)
                if (wait > 0) {
                    try {
                        Thread.sleep(wait)
                    } catch (_: InterruptedException) {
                        break
                    }
                }
            }
        }.apply {
            isDaemon = true
            start()
        }
    }

    private fun render(ms: Int, temp: Double) {
        val b = bubble ?: return
        val pc = when {
            ms < 0 -> RED
            ms < 60 -> GREEN
            ms < 120 -> AMBER
            else -> RED
        }
        val tc = when {
            temp >= 43 -> RED
            temp >= 40 -> AMBER
            else -> GREEN
        }
        val p = if (ms < 0) "lost" else "${ms}ms"
        val t = String.format("%.0f\u00B0", temp)
        val sb = SpannableStringBuilder(p).append("  ").append(t)
        sb.setSpan(ForegroundColorSpan(pc), 0, p.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
        sb.setSpan(ForegroundColorSpan(tc), p.length + 2, sb.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
        b.text = sb
    }

    override fun onDestroy() {
        alive = false
        worker?.interrupt()
        bubble?.let {
            try {
                wm.removeView(it)
            } catch (_: Exception) {
            }
        }
        bubble = null
        super.onDestroy()
    }
}
