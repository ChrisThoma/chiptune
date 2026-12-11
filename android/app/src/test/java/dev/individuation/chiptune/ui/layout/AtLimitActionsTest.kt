package dev.individuation.chiptune.ui.layout

import dev.individuation.chiptune.core.model.Chip
import dev.individuation.chiptune.core.model.SongSection
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** Refused actions are off in semantics and say why in plain words. */
class AtLimitActionsTest {
    @Test fun fullSongSaysItHoldsSixteenPatterns() =
        assertEquals("A song can hold up to ${Chip.MAX_PATTERNS} patterns.", PatternChipActions.reason(canAddPattern = false, patternCount = Chip.MAX_PATTERNS))

    @Test fun lastPatternSaysASongNeedsOne() =
        assertEquals("A song needs at least one pattern.", PatternChipActions.reason(canAddPattern = true, patternCount = 1))

    @Test fun roomyMenuSaysNothing() = assertNull(PatternChipActions.reason(canAddPattern = true, patternCount = 3))

    @Test fun stepperAtMaxOffersOnlyDecrement() =
        assertEquals(listOf("Decrement"), PlainStepperRules.actions(16, 1..16, true))

    @Test fun stepperAtMinOffersOnlyIncrement() =
        assertEquals(listOf("Increment"), PlainStepperRules.actions(1, 1..16, true))

    @Test fun lockedStepperOffersNothing() = assertEquals(emptyList<String>(), PlainStepperRules.actions(5, 1..16, false))

    @Test fun midStepperOffersBoth() = assertEquals(listOf("Increment", "Decrement"), PlainStepperRules.actions(5, 1..16, true))

    @Test fun repeatCapNoteAppearsOnlyAtTheCap() {
        assertEquals("A section can repeat up to ${SongSection.MAX_REPEATS} times.", ArrangementCopy.repeatsLimitNote(listOf(2, SongSection.MAX_REPEATS)))
        assertNull(ArrangementCopy.repeatsLimitNote(listOf(2, 15)))
    }
}
