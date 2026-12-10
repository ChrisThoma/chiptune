package dev.individuation.chiptune.core.video

import org.junit.Assert.assertEquals
import org.junit.Test

/** Port of `VideoHeaderReadoutTests.swift`: the Grid video's header line
 * spaces every dot, the tempo's too (d6d69a7 drew "·120 BPM"). */
class VideoHeaderReadoutTest {

    @Test fun theReadoutSpacesEveryDot() {
        assertEquals("A  ·  STEP 01  ·  120 BPM", VideoLayout.gridReadout("A", 0, 120.0))
    }

    @Test fun theTempoIsDrawnWholeAndTheStepCountsFromOne() {
        assertEquals("VERSE  ·  STEP 16  ·  87 BPM", VideoLayout.gridReadout("VERSE", 15, 87.9))
    }
}
