package com.cinemacore.app.data.direct

import android.content.Context
import java.util.UUID

/**
 * The gateway identity's device id: one 32-hex value per install.
 *
 * The provider filters on this field, so a shared constant made every copy of
 * the app the same device — and a filtered identity is answered 406 on some
 * clusters. Not a secret, so plain preferences are enough.
 */
object DeviceId {
    private const val PREFS = "cinemacore.device"
    private const val KEY = "moviebox.device_id"

    fun of(context: Context): String {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val stored = prefs.getString(KEY, null)
        if (stored != null && isValid(stored)) return stored
        val id = generate()
        prefs.edit().putString(KEY, id).apply()
        return id
    }

    /** 32 lowercase hex, which is what a UUID with its dashes removed is. */
    fun generate(): String = UUID.randomUUID().toString().replace("-", "")

    fun isValid(value: String): Boolean =
        value.length == 32 && value.all { it in "0123456789abcdef" }
}
