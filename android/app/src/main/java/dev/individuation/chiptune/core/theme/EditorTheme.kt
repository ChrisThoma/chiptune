package dev.individuation.chiptune.core.theme

import dev.individuation.chiptune.core.model.ChannelKind
import dev.individuation.chiptune.core.store.KeyValueStore
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow

/**
 * One of the editor's colour themes: the four channel colours and the
 * chrome (background, panel, panelHigh, grid). Colours are opaque ARGB, the
 * form Compose's `Color(Long)` takes. Everything else (Play green, Stop red,
 * text, dim, the key caps) is the same in every theme.
 */
class EditorTheme(
    val id: String,
    val name: String,
    val pulse1: Long,
    val pulse2: Long,
    val triangle: Long,
    val noise: Long,
    val background: Long,
    val panel: Long,
    val panelHigh: Long,
    val grid: Long,
) {
    fun channel(kind: ChannelKind): Long = when (kind) {
        ChannelKind.PULSE1 -> pulse1
        ChannelKind.PULSE2 -> pulse2
        ChannelKind.TRIANGLE -> triangle
        ChannelKind.NOISE -> noise
    }

    override fun toString(): String = "EditorTheme($id)"
}

/** The eleven themes, in the picker's order. Free for everyone. */
object EditorThemes {
    private fun theme(id: String, name: String, p1: Long, p2: Long, tri: Long, noi: Long, bg: Long, panel: Long, high: Long, grid: Long) =
        EditorTheme(id, name, p1, p2, tri, noi, bg, panel, high, grid)

    /** The colours the app had before themes, unchanged. */
    val classic = theme("classic", "Classic", 0xFFFF5973, 0xFFFFC740, 0xFF4DD9FF, 0xFFB38CFF, 0xFF0D0D17, 0xFF1A1A29, 0xFF26263B, 0xFF33334D)

    val all: List<EditorTheme> = listOf(
        classic,
        theme("daybreak", "Daybreak", 0xFFD9D9D9, 0xFFEF8A6C, 0xFF1E92FF, 0xFFB8DCFE, 0xFF090E13, 0xFF11181F, 0xFF1B242C, 0xFF28333E),
        theme("candy", "Candy", 0xFF7FDCC0, 0xFFF6B86F, 0xFFEA587F, 0xFF957EF3, 0xFF0C0F11, 0xFF15191C, 0xFF1F2528, 0xFF2D3539),
        theme("fairy", "Fairy", 0xFFEB84F8, 0xFF9B76DE, 0xFF59D07F, 0xFFA5FAD6, 0xFF0B120D, 0xFF131D17, 0xFF1D2A23, 0xFF2B3B32),
        theme("peach", "Peach", 0xFFFF9B9A, 0xFFFFDECC, 0xFFFEF597, 0xFFD898CA, 0xFF110D0B, 0xFF1C1714, 0xFF29221E, 0xFF3A302C),
        theme("prism", "Prism", 0xFFFF9B9A, 0xFFF6C46B, 0xFFB88DEB, 0xFF8CB2F8, 0xFF0D0E0F, 0xFF171819, 0xFF222325, 0xFF313235),
        theme("arcade", "Arcade", 0xFF9A9AFF, 0xFFDF0FFF, 0xFFFF3EA8, 0xFFEBF88C, 0xFF0E0E0E, 0xFF181818, 0xFF242424, 0xFF333333),
        theme("lava", "Lava", 0xFF8682CE, 0xFFEE5A3C, 0xFFFFA040, 0xFFFFE38F, 0xFF110D0C, 0xFF1C1715, 0xFF28231F, 0xFF39322D),
        theme("cosmos", "Cosmos", 0xFFFFCA7C, 0xFF8381FF, 0xFFFA3953, 0xFF4583FF, 0xFF080C14, 0xFF101520, 0xFF1A202E, 0xFF272E3F),
        theme("lagoon", "Lagoon", 0xFFFFF2DF, 0xFFFBFF81, 0xFF3EFFF9, 0xFF757AFF, 0xFF081413, 0xFF10201F, 0xFF1A2E2D, 0xFF273F3E),
        theme("dusk", "Dusk", 0xFFE26C29, 0xFFF2A97E, 0xFF7289C6, 0xFFB8C8F0, 0xFF0A0E12, 0xFF13181E, 0xFF1D232B, 0xFF2A323C),
    )

    val default: EditorTheme get() = classic

    /** The theme with [id]; Classic for null or an id no theme has. */
    fun byId(id: String?): EditorTheme = all.firstOrNull { it.id == id } ?: classic

    /** WCAG 2 contrast ratio between two opaque ARGB colours, 1 to 21. */
    fun contrastRatio(a: Long, b: Long): Double {
        val la = luminance(a)
        val lb = luminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    private fun luminance(argb: Long): Double {
        fun lin(shift: Int): Double {
            val c = ((argb shr shift) and 0xFF) / 255.0
            return if (c <= 0.03928) c / 12.92 else ((c + 0.055) / 1.055).pow(2.4)
        }
        return 0.2126 * lin(16) + 0.7152 * lin(8) + 0.0722 * lin(0)
    }
}

/** The chosen theme, kept between launches by its id (iOS keeps it in
 * UserDefaults). */
class EditorThemeSetting(private val store: KeyValueStore) {
    fun load(): EditorTheme = EditorThemes.byId(store.getString(KEY))

    fun save(theme: EditorTheme) {
        store.putString(KEY, theme.id)
    }

    companion object {
        const val KEY = "editorTheme"
    }
}
