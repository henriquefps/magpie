package dev.hfps.magpie

import org.json.JSONObject
import java.util.UUID

/** Mirrors mac/Sources/magpie/Server/Protocol.swift — keep the two in sync. */
object MessageType {
    const val CLIPBOARD_TEXT = "clipboard-text"
    const val CLIPBOARD_IMAGE = "clipboard-image"
    const val FILE = "file"
    const val PAIR_REQUEST = "pair-request"
    const val PAIR_ACCEPTED = "pair-accepted"
    const val PAIR_REJECTED = "pair-rejected"
}

data class ControlFrame(
    val id: String = UUID.randomUUID().toString(),
    val type: String,
    val text: String? = null,
    val mime: String? = null,
    val bytes: Int? = null,
    val name: String? = null,
    val token: String? = null,
    val deviceName: String? = null,
    val reason: String? = null,
) {
    /** True if a binary WS frame is expected to follow this control frame. */
    val expectsBinaryPayload: Boolean
        get() = type == MessageType.CLIPBOARD_IMAGE || type == MessageType.FILE

    fun toJson(): String {
        val obj = JSONObject()
        obj.put("id", id)
        obj.put("type", type)
        text?.let { obj.put("text", it) }
        mime?.let { obj.put("mime", it) }
        bytes?.let { obj.put("bytes", it) }
        name?.let { obj.put("name", it) }
        token?.let { obj.put("token", it) }
        deviceName?.let { obj.put("deviceName", it) }
        reason?.let { obj.put("reason", it) }
        return obj.toString()
    }

    companion object {
        fun fromJson(json: String): ControlFrame? =
            try {
                val obj = JSONObject(json)
                ControlFrame(
                    id = obj.optString("id"),
                    type = obj.getString("type"),
                    text = obj.optNullableString("text"),
                    mime = obj.optNullableString("mime"),
                    bytes = if (obj.has("bytes") && !obj.isNull("bytes")) obj.getInt("bytes") else null,
                    name = obj.optNullableString("name"),
                    token = obj.optNullableString("token"),
                    deviceName = obj.optNullableString("deviceName"),
                    reason = obj.optNullableString("reason"),
                )
            } catch (e: Exception) {
                null
            }

        private fun JSONObject.optNullableString(key: String): String? =
            if (has(key) && !isNull(key)) getString(key) else null
    }
}
