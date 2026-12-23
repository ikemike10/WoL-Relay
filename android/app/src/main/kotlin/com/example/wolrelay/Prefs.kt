package com.example.wolrelay

import android.content.Context

/** 原生設定存取（與 Dart 端的 config.json / SharedPreferences 分開，供 Service / Receiver / Overlay 使用）。 */
object Prefs {
    private const val FILE = "wolrelay"
    private const val KEY_AUTOSTART = "auto_start_boot"
    private const val KEY_RUNNING = "service_running"
    private const val KEY_BUBBLE = "bubble_enabled"
    private const val KEY_COMPUTERS = "computers_json"

    private fun sp(c: Context) = c.getSharedPreferences(FILE, Context.MODE_PRIVATE)

    fun autoStart(c: Context): Boolean = sp(c).getBoolean(KEY_AUTOSTART, false)

    fun setAutoStart(c: Context, value: Boolean) {
        sp(c).edit().putBoolean(KEY_AUTOSTART, value).apply()
    }

    fun serviceRunning(c: Context): Boolean = sp(c).getBoolean(KEY_RUNNING, false)

    fun setServiceRunning(c: Context, value: Boolean) {
        sp(c).edit().putBoolean(KEY_RUNNING, value).apply()
    }

    fun bubbleEnabled(c: Context): Boolean = sp(c).getBoolean(KEY_BUBBLE, true)

    fun setBubbleEnabled(c: Context, value: Boolean) {
        sp(c).edit().putBoolean(KEY_BUBBLE, value).apply()
    }

    fun computersJson(c: Context): String = sp(c).getString(KEY_COMPUTERS, "[]") ?: "[]"

    fun setComputersJson(c: Context, json: String) {
        sp(c).edit().putString(KEY_COMPUTERS, json).apply()
    }
}
