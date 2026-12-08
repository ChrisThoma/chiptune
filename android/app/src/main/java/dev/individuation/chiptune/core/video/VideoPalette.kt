package dev.individuation.chiptune.core.video

import dev.individuation.chiptune.core.model.ChannelKind
import dev.individuation.chiptune.core.theme.EditorTheme

/**
 * The themeable colours of an exported video's frame, as opaque ARGB. The
 * drawer takes one when the export starts, so a video is drawn in the theme
 * that was current then. Text, dim and the cartridge's plastic never change.
 */
class VideoPalette private constructor(private val theme: EditorTheme) {
    val background: Long get() = theme.background
    val panel: Long get() = theme.panel
    val panelHigh: Long get() = theme.panelHigh
    val grid: Long get() = theme.grid

    fun channel(kind: ChannelKind): Long = theme.channel(kind)

    companion object {
        fun of(theme: EditorTheme): VideoPalette = VideoPalette(theme)
    }
}
