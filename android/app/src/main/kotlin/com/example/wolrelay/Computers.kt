package com.example.wolrelay

import android.content.Context
import org.json.JSONArray

/** 中繼服務讀取的電腦清單（由 Dart 端儲存時同步成 JSON 字串）。 */
object Computers {
    data class Entry(
        val name: String,
        val mac: String,
        val ip: String,
        val rdp: String,
    )

    fun load(c: Context): List<Entry> {
        val out = ArrayList<Entry>()
        try {
            val arr = JSONArray(Prefs.computersJson(c))
            for (i in 0 until arr.length()) {
                val o = arr.optJSONObject(i) ?: continue
                val name = o.optString("name", "").trim()
                if (name.isEmpty()) continue
                out.add(
                    Entry(
                        name = name,
                        mac = o.optString("mac", "").trim(),
                        ip = o.optString("ip", "").trim(),
                        rdp = o.optString("rdp", "").trim(),
                    ),
                )
            }
        } catch (_: Exception) {
        }
        return out
    }

    fun find(c: Context, name: String): Entry? {
        val key = name.trim().lowercase()
        return load(c).firstOrNull { it.name.lowercase() == key }
    }
}
