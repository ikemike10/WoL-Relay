package com.example.wolrelay

import android.content.Context
import android.content.Intent
import android.graphics.PixelFormat
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.view.Gravity
import android.view.MotionEvent
import android.view.WindowManager
import android.widget.ImageView
import kotlin.math.abs

/**
 * 懸浮小視窗：在畫面上常駐一個電源圖示的 Window。
 * 有懸浮 Window 的行程被系統回收的機率大幅降低；點一下可開啟 App，拖曳可移動。
 * 需要「顯示在其他應用程式上層」權限。
 */
object Overlay {
    private var view: ImageView? = null
    private var wm: WindowManager? = null

    @JvmStatic
    fun canDraw(c: Context): Boolean {
        return Build.VERSION.SDK_INT < Build.VERSION_CODES.M || Settings.canDrawOverlays(c)
    }

    @JvmStatic
    @Synchronized
    fun show(c: Context) {
        val app = c.applicationContext
        if (view != null || !canDraw(app)) return
        val manager = app.getSystemService(Context.WINDOW_SERVICE) as? WindowManager ?: return
        wm = manager

        val iv = ImageView(app)
        iv.setImageResource(R.drawable.ic_fg_power)
        iv.setBackgroundResource(R.drawable.bg_bubble)
        iv.scaleType = ImageView.ScaleType.FIT_CENTER
        val pad = dp(app, 11)
        iv.setPadding(pad, pad, pad, pad)

        val size = dp(app, 54)
        val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            @Suppress("DEPRECATION")
            WindowManager.LayoutParams.TYPE_PHONE
        }
        val lp = WindowManager.LayoutParams(
            size,
            size,
            type,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE,
            PixelFormat.TRANSLUCENT,
        )
        lp.gravity = Gravity.TOP or Gravity.START
        lp.x = dp(app, 8)
        lp.y = dp(app, 320)

        val downX = FloatArray(1)
        val downY = FloatArray(1)
        val startX = IntArray(1)
        val startY = IntArray(1)
        val moved = BooleanArray(1)

        iv.setOnTouchListener { v, e ->
            when (e.action) {
                MotionEvent.ACTION_DOWN -> {
                    downX[0] = e.rawX
                    downY[0] = e.rawY
                    startX[0] = lp.x
                    startY[0] = lp.y
                    moved[0] = false
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    lp.x = startX[0] + (e.rawX - downX[0]).toInt()
                    lp.y = startY[0] + (e.rawY - downY[0]).toInt()
                    if (abs(e.rawX - downX[0]) > 12 || abs(e.rawY - downY[0]) > 12) {
                        moved[0] = true
                    }
                    try {
                        manager.updateViewLayout(v, lp)
                    } catch (_: Exception) {
                    }
                    true
                }
                MotionEvent.ACTION_UP -> {
                    if (!moved[0]) {
                        val i = Intent(app, MainActivity::class.java)
                        i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                        try {
                            app.startActivity(i)
                        } catch (_: Exception) {
                        }
                    }
                    true
                }
                else -> false
            }
        }

        try {
            manager.addView(iv, lp)
            view = iv
        } catch (_: Exception) {
        }
    }

    @JvmStatic
    @Synchronized
    fun hide(c: Context) {
        val v = view ?: return
        try {
            val manager = wm ?: (c.applicationContext
                .getSystemService(Context.WINDOW_SERVICE) as? WindowManager)
            manager?.removeView(v)
        } catch (_: Exception) {
        }
        view = null
    }

    @JvmStatic
    fun isShowing(): Boolean = view != null

    private fun dp(c: Context, v: Int): Int =
        (v * c.resources.displayMetrics.density + 0.5f).toInt()
}
