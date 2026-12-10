package dev.individuation.chiptune.core.model

import org.junit.Assert.assertEquals
import org.junit.Test

/** Port of `StepLabelTests.swift`: the grid's and the Grid video's step
 * numbers count from 01, as TalkBack's "step 1" does. */
class StepLabelTest {

    @Test fun theFirstStepIs01() {
        assertEquals("01", StepLabel.text(0))
    }

    @Test fun twoDigitsAllTheWayToTheLongestPattern() {
        assertEquals("09", StepLabel.text(8))
        assertEquals("10", StepLabel.text(9))
        assertEquals("64", StepLabel.text(Chip.MAX_STEPS - 1))
    }
}
