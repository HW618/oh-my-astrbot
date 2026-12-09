package app.ohmyastrbot.oh_my_astrbot

data class ChatChromeColors(
    val bg: Int,
    val surface: Int,
    val surfaceSoft: Int,
    val ink: Int,
    val ink2: Int,
    val muted: Int,
    val subtle: Int,
    val line: Int,
    val lineStrong: Int,
    val accent: Int,
    val onAccent: Int,
    val danger: Int,
    val success: Int,
    val isDark: Boolean,
) {
    companion object {
        val LIGHT_DEFAULT = ChatChromeColors(
            bg = 0xFFFAF9F5.toInt(),
            surface = 0xFFFFFFFF.toInt(),
            surfaceSoft = 0xFFF3F1EA.toInt(),
            ink = 0xFF141413.toInt(),
            ink2 = 0xFF3D3D3A.toInt(),
            muted = 0xFF6E6C66.toInt(),
            subtle = 0xFF8B8981.toInt(),
            line = 0xFFE8E6DC.toInt(),
            lineStrong = 0xFFD6D3C8.toInt(),
            accent = 0xFFC96442.toInt(),
            onAccent = 0xFFFFFAF5.toInt(),
            danger = 0xFFB53333.toInt(),
            success = 0xFF3F7A5A.toInt(),
            isDark = false,
        )

        fun fromMap(map: Map<*, *>): ChatChromeColors {
            fun intColor(key: String, fallback: Int): Int {
                val raw = map[key]
                return when (raw) {
                    is Int -> raw
                    is Long -> raw.toInt()
                    is Number -> raw.toInt()
                    else -> fallback
                }
            }

            return ChatChromeColors(
                bg = intColor("bg", LIGHT_DEFAULT.bg),
                surface = intColor("surface", LIGHT_DEFAULT.surface),
                surfaceSoft = intColor("surfaceSoft", LIGHT_DEFAULT.surfaceSoft),
                ink = intColor("ink", LIGHT_DEFAULT.ink),
                ink2 = intColor("ink2", LIGHT_DEFAULT.ink2),
                muted = intColor("muted", LIGHT_DEFAULT.muted),
                subtle = intColor("subtle", LIGHT_DEFAULT.subtle),
                line = intColor("line", LIGHT_DEFAULT.line),
                lineStrong = intColor("lineStrong", LIGHT_DEFAULT.lineStrong),
                accent = intColor("accent", LIGHT_DEFAULT.accent),
                onAccent = intColor("onAccent", LIGHT_DEFAULT.onAccent),
                danger = intColor("danger", LIGHT_DEFAULT.danger),
                success = intColor("success", LIGHT_DEFAULT.success),
                isDark = (map["isDark"] as? Boolean) ?: false,
            )
        }
    }
}
