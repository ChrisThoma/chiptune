package dev.individuation.chiptune.ui.export

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.IosShare
import androidx.compose.material.icons.filled.UnfoldMore
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Icon
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.disabled
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.individuation.chiptune.core.audio.ExportOptions
import dev.individuation.chiptune.core.studio.ExportFlow
import dev.individuation.chiptune.ui.editor.BarPill
import dev.individuation.chiptune.ui.editor.ChipSheet
import dev.individuation.chiptune.ui.editor.Editor
import dev.individuation.chiptune.ui.editor.findActivity
import dev.individuation.chiptune.ui.editor.Presented
import dev.individuation.chiptune.ui.editor.ErrorDialog
import dev.individuation.chiptune.ui.editor.FormButtonRow
import dev.individuation.chiptune.ui.editor.FormColors
import dev.individuation.chiptune.ui.editor.FormRow
import dev.individuation.chiptune.ui.editor.FormSection
import dev.individuation.chiptune.ui.editor.FormSeparator
import dev.individuation.chiptune.ui.editor.FormSwitch
import dev.individuation.chiptune.ui.editor.PlainStepper
import dev.individuation.chiptune.ui.editor.SheetBar
import dev.individuation.chiptune.ui.editor.adjustable
import dev.individuation.chiptune.ui.editor.plainClickable
import dev.individuation.chiptune.ui.layout.ExportAnnouncement
import dev.individuation.chiptune.ui.layout.ExportControls
import dev.individuation.chiptune.ui.layout.ExportCopy
import dev.individuation.chiptune.ui.layout.ExportFormatFooter
import dev.individuation.chiptune.ui.layout.ExportLength
import dev.individuation.chiptune.ui.layout.ExportNotesFooter
import dev.individuation.chiptune.ui.layout.Format
import dev.individuation.chiptune.ui.layout.adjusted
import dev.individuation.chiptune.ui.layout.text
import dev.individuation.chiptune.ui.theme.ChipColors
import dev.individuation.chiptune.ui.theme.chipFont
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.foundation.shape.RoundedCornerShape
import dev.individuation.chiptune.ui.theme.ChipRadii

/**
 * WAV, MIDI or video export (iOS `ExportSheet`), opened by "Export\u2026" in the song menu.
 *
 * Closing it while a render runs cancels the render, however it closes:
 * Close, a swipe down, or `closeAll()` (`ExportFlow.afterPanelDisappeared`).
 * A finished file is picked up by [ExportResultHost], which takes this sheet
 * down and offers Share / Save to device once it has gone.
 */
@Composable
fun ExportSheet(editor: Editor, regularWidth: Boolean, onDismiss: () -> Unit) {
    ChipSheet(onDismiss = onDismiss, skipPartiallyExpanded = true, containerColor = FormColors.sheet) {
        ExportPanel(editor, onDismiss)
    }
}

/** The export form with its bar; a regular-width popover can host this as is. */
@Composable
fun ExportPanel(editor: Editor, onDismiss: () -> Unit) {
    val studio = editor.studio
    val ui = editor.ui
    // Held by the Studio, not the sheet, so the choice outlasts the sheet closing.
    val options by remember { derivedStateOf { ui.value.exportOptions } }
    // Separate from isExporting: a render that starts and finishes between
    // frames would be missed, and the attempt token can't be.
    var startedAttempt by remember { mutableStateOf<Int?>(null) }
    val isExporting by remember { derivedStateOf { ui.value.isExporting } }
    val progress by remember { derivedStateOf { ui.value.exportProgress } }
    val song by remember { derivedStateOf { ui.value.song } }
    val completed by remember { derivedStateOf { ui.value.completedExportAttempt } }
    val exportError by remember { derivedStateOf { ui.value.exportError } }
    val locked = ExportControls.settingsLocked(isExporting)
    // Segments clip at the largest text sizes; menu rows grow with it.
    val menus = ExportControls.pickersAsMenus(LocalDensity.current.fontScale)

    // A failed or canceled attempt frees the button; a successful one
    // closes the sheet (ExportResultHost).
    LaunchedEffect(completed) {
        if (ExportControls.freesExportButton(startedAttempt, completed, producedFile = studio.exportFile != null)) {
            startedAttempt = null
        }
    }
    // TalkBack hears the render start and each quarter of it; otherwise it
    // only learns how far along it is by finding the bar.
    val view = LocalView.current
    LaunchedEffect(view) {
        var wasExporting = ui.value.isExporting
        var previous = ui.value.exportProgress
        snapshotFlow { ui.value.let { Triple(it.isExporting, it.exportProgress, it.exportOptions.format) } }
            .collect { (exporting, now, format) ->
                val text = when {
                    exporting && !wasExporting -> ExportAnnouncement.started(format)
                    exporting -> ExportAnnouncement.milestone(previous, now)
                    else -> null
                }
                @Suppress("DEPRECATION")
                text?.let { view.announceForAccessibility(it) }
                wasExporting = exporting
                previous = if (exporting) now else 0.0
            }
    }
    val activity = LocalContext.current.findActivity()
    DisposableEffect(Unit) {
        onDispose {
            val stillPresented = editor.presentation.current == Presented.Export
            val activityGoing = activity != null && (activity.isFinishing || activity.isChangingConfigurations)
            if (ExportFlow.afterPanelDisappeared(studio.isExporting, stillPresented, activityGoing)) studio.cancelExport()
        }
    }

    // Full height, as iOS's sheet opens at its large detent.
    Column(Modifier.fillMaxSize()) {
        SheetBar(
            title = "Export",
            leading = {
                BarPill("Close", {
                    studio.cancelExport()
                    onDismiss()
                })
            },
        )
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp).padding(top = 8.dp)
                .navigationBarsPadding(),
        ) {
            FormSection(footer = ExportFormatFooter.text(options.format)) {
                val pick = { format: ExportOptions.Format -> studio.exportOptions = ExportCopy.withFormat(song, options, format) }
                if (menus) {
                    MenuChoice("Format", ExportOptions.Format.entries, options.format, enabled = !locked, label = { it.label }, onSelect = pick)
                } else {
                    SegmentedChoice(
                        ExportOptions.Format.entries, options.format, enabled = !locked,
                        label = { it.label }, description = ExportCopy::formatSegment, onSelect = pick,
                    )
                }
            }

            if (ExportCopy.hasRepeats(options.format)) {
                FormSection(footer = ExportCopy.repeatsFooter(song, options)) {
                    // The stepper speaks for the row, as one "Repeats" element.
                    FormRow(Modifier.alpha(if (locked) 0.4f else 1f)) {
                        Text("Repeats", color = ChipColors.text, fontSize = 17.sp, modifier = Modifier.weight(1f).clearAndSetSemantics { })
                        Text(
                            ExportCopy.loopCount(options.loopCount),
                            style = chipFont(15f, FontWeight.Bold),
                            color = ChipColors.dim,
                            modifier = Modifier.clearAndSetSemantics { },
                        )
                        PlainStepper(
                            value = options.loopCount,
                            onValueChange = { studio.exportOptions = options.withLoopCount(it) },
                            range = 1..ExportOptions.MAX_LOOP_COUNT,
                            accessibilityLabel = "Repeats",
                            accessibilityValue = Format.times(options.loopCount),
                            isEnabled = !locked,
                        )
                    }
                }
            }

            if (ExportCopy.hasEnding(options.format)) {
                FormSection(header = "Ending", footer = ExportCopy.endingFooter(options.tailMode)) {
                    // One adjustable "Ending" element for TalkBack, as iOS has.
                    Column(
                        Modifier.clearAndSetSemantics {
                            val modes = ExportOptions.TailMode.entries
                            adjustable(
                                "Ending", ExportCopy.endingLabel(options.tailMode), options.tailMode.ordinal.toFloat(),
                                0f..(modes.size - 1).toFloat(), 0, !locked,
                                set = null,
                                adjust = { studio.exportOptions = options.copy(tailMode = options.tailMode.adjusted(it)) },
                            )
                        },
                    ) {
                        ExportOptions.TailMode.entries.forEachIndexed { i, mode ->
                            if (i > 0) FormSeparator()
                            EndingRow(ExportCopy.endingLabel(mode), options.tailMode == mode, enabled = !locked) {
                                studio.exportOptions = options.copy(tailMode = mode)
                            }
                        }
                    }
                }
            }

            if (ExportCopy.hasStyle(options.format)) {
                // Frozen and dimmed during a render, like Repeats.
                FormSection(header = ExportControls.styleHeader(menus), footer = ExportCopy.styleFooter(options.videoStyle, options.showsScopes)) {
                    val pick = { style: ExportOptions.VideoStyle -> studio.exportOptions = options.copy(videoStyle = style) }
                    if (menus) {
                        MenuChoice("Style", ExportOptions.VideoStyle.entries, options.videoStyle, enabled = !locked, label = { it.label }, onSelect = pick)
                    } else {
                        SegmentedChoice(
                            ExportOptions.VideoStyle.entries, options.videoStyle, enabled = !locked,
                            label = { it.label }, description = ExportCopy::styleSegment, onSelect = pick,
                        )
                    }
                }
            }

            if (ExportCopy.hasScopesSwitch(options)) {
                FormSection(footer = ExportCopy.scopesFooter(options.videoStyle)) {
                    FormSwitch(ExportCopy.SCOPES_SWITCH, options.showsScopes, ChipColors.accentGreen, enabled = !locked) {
                        studio.exportOptions = options.copy(showsScopes = it)
                    }
                }
            }

            FormSection(footer = ExportNotesFooter.text(song, options.format)) {
                if (isExporting) {
                    // One TalkBack stop: the line and the bar's value together.
                    Column(
                        Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}
                            .padding(horizontal = 20.dp, vertical = 14.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        LinearProgressIndicator(
                            progress = { progress.toFloat() },
                            color = ChipColors.accentGreen,
                            trackColor = ChipColors.grid,
                            drawStopIndicator = {},
                            modifier = Modifier.fillMaxWidth().height(4.dp),
                        )
                        Text(ExportCopy.exporting(options.format, progress), style = chipFont(11f), color = ChipColors.dim)
                    }
                    FormSeparator()
                    FormButtonRow("Cancel export", color = FormColors.destructive, onClick = {
                        studio.cancelExport()
                        @Suppress("DEPRECATION")
                        view.announceForAccessibility(ExportAnnouncement.CANCELED)
                    })
                } else {
                    val blockedReason = ExportCopy.blockedReason(options.format, ExportLength.seconds(song, options))
                    FormButtonRow(
                        ExportCopy.exportButton(options.format),
                        icon = Icons.Filled.IosShare,
                        color = ChipColors.text,
                        enabled = ExportCopy.canExport(song.hasNotes, startedAttempt != null) && blockedReason == null,
                        stateDescription = blockedReason,
                        onClick = {
                            if (startedAttempt == null) startedAttempt = studio.export()
                        },
                    )
                }
            }
            Spacer(Modifier.height(12.dp))
        }
    }

    exportError?.let { message ->
        ErrorDialog("Export failed", message) { studio.exportError = null }
    }
}

@Composable
private fun EndingRow(label: String, selected: Boolean, enabled: Boolean, onClick: () -> Unit) {
    FormRow(
        Modifier
            .plainClickable(enabled = enabled, role = Role.RadioButton, onClick = onClick)
            .alpha(if (enabled) 1f else 0.4f)
            .semantics {
                this.selected = selected
                if (!enabled) disabled()
            },
    ) {
        Text(label, color = ChipColors.text, fontSize = 17.sp, modifier = Modifier.weight(1f))
        if (selected) Icon(Icons.Filled.Check, contentDescription = null, tint = ChipColors.text, modifier = Modifier.size(22.dp))
    }
}

/** A segmented choice frozen like the other settings during a render, which
 * keeps what it started with. The segments are one selectable group. Any
 * label is on each segment, not on the row: a described row with no action
 * of its own is a TalkBack stop. Format, with no heading, names itself on
 * each segment; Style's heading names the group once. */
@Composable
private fun <T> SegmentedChoice(
    options: List<T>,
    selected: T,
    enabled: Boolean,
    label: (T) -> String,
    description: (T) -> String,
    onSelect: (T) -> Unit,
) {
    FormRow(Modifier.alpha(if (enabled) 1f else 0.4f)) {
        SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth().selectableGroup()) {
            options.forEachIndexed { i, option ->
                SegmentedButton(
                    selected = option == selected,
                    onClick = { onSelect(option) },
                    modifier = Modifier.semantics { contentDescription = description(option) },
                    shape = SegmentedButtonDefaults.itemShape(index = i, count = options.size),
                    enabled = enabled,
                    colors = SegmentedButtonDefaults.colors(
                        activeContainerColor = ChipColors.grid,
                        activeContentColor = ChipColors.text,
                        activeBorderColor = ChipColors.dim,
                        inactiveContainerColor = FormColors.group,
                        inactiveContentColor = ChipColors.dim,
                        inactiveBorderColor = ChipColors.grid,
                        disabledActiveContainerColor = ChipColors.grid,
                        disabledActiveContentColor = ChipColors.text,
                        disabledActiveBorderColor = ChipColors.dim,
                        disabledInactiveContainerColor = FormColors.group,
                        disabledInactiveContentColor = ChipColors.dim,
                        disabledInactiveBorderColor = ChipColors.grid,
                    ),
                    icon = {},
                ) {
                    Text(label(option), fontSize = 15.sp)
                }
            }
        }
    }
}

/** [SegmentedChoice] at the accessibility text sizes (iOS's `.menu` picker
 * style): a row with the picker's name and the current choice, which wrap
 * rather than clip, opening a menu of the choices. One TalkBack element, a
 * dropdown named [title] whose state is the choice. */
@Composable
private fun <T> MenuChoice(
    title: String,
    options: List<T>,
    selected: T,
    enabled: Boolean,
    label: (T) -> String,
    onSelect: (T) -> Unit,
) {
    var open by remember { mutableStateOf(false) }
    Box {
        FormRow(
            Modifier
                .plainClickable(enabled = enabled) { open = true }
                .alpha(if (enabled) 1f else 0.4f)
                .clearAndSetSemantics {
                    contentDescription = title
                    stateDescription = label(selected)
                    role = Role.DropdownList
                    if (enabled) onClick { open = true; true } else disabled()
                },
        ) {
            Text(title, color = ChipColors.text, fontSize = 17.sp, modifier = Modifier.weight(1f))
            Text(label(selected), color = ChipColors.dim, fontSize = 17.sp)
            Icon(Icons.Filled.UnfoldMore, contentDescription = null, tint = ChipColors.dim, modifier = Modifier.size(16.dp))
        }
        DropdownMenu(expanded = open, onDismissRequest = { open = false }, containerColor = ChipColors.panelHigh, shape = RoundedCornerShape(ChipRadii.panel)) {
            options.forEach { option ->
                DropdownMenuItem(
                    text = { Text(label(option), color = ChipColors.text, style = MaterialTheme.typography.bodyLarge) },
                    trailingIcon = if (option == selected) {
                        { Icon(Icons.Filled.Check, contentDescription = null, tint = ChipColors.text) }
                    } else {
                        null
                    },
                    modifier = Modifier.semantics { this.selected = option == selected },
                    onClick = {
                        open = false
                        onSelect(option)
                    },
                )
            }
        }
    }
}
