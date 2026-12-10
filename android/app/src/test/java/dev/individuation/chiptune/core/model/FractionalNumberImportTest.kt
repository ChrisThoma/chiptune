package dev.individuation.chiptune.core.model

import org.junit.Assert.assertEquals
import org.junit.Assert.fail
import org.junit.Test

/** Port of `FractionalNumberImportTests.swift`: a whole-number field written
 * as a fraction is rounded half away from zero, then held to its range like
 * an out-of-range whole number, rather than failing the import. Anything
 * that isn't a number still fails. */
class FractionalNumberImportTest {

    private fun song(
        length: String = "16",
        repeats: String = "1",
        kind: String = "0",
        duty: String = "2",
        arpeggio: String = "",
        firstCells: String = "60, -1",
        effects: String = "",
        key: String = "",
    ): String {
        val rest = (0 until Chip.MAX_STEPS - 2).joinToString(", ") { "-1" }
        return """
        {
          "id" : "5A1C8E0B-7F7E-4C35-9C1D-2C0E2E3F4A5B",
          "name" : "Fractions",
          "tempo" : 120,$key
          "tracks" : [
            {
              "id" : "0B8D3F55-1C4F-4E8A-9E8E-6B7C1D2E3F40",
              "kind" : $kind,
              "instrument" : { "duty" : $duty, "volume" : 0.8, "decay" : 0.35, "sustain" : false, "arpeggio" : [$arpeggio] },
              "muted" : false
            }
          ],
          "patterns" : [
            {
              "id" : "9F7E6D5C-4B3A-4291-8F7E-6D5C4B3A2910",
              "name" : "A",
              "length" : $length,
              "rows" : [ [$firstCells, $rest] ]$effects
            }
          ],
          "arrangement" : [
            { "id" : "1F7E6D5C-4B3A-4291-8F7E-6D5C4B3A2911", "patternID" : "9F7E6D5C-4B3A-4291-8F7E-6D5C4B3A2910", "repeats" : $repeats }
          ],
          "modified" : 781000000
        }
        """.trimIndent()
    }

    @Test fun aFractionalPatternLengthIsRoundedThenClamped() {
        for ((raw, expected) in listOf("64.5" to 64, "16.5" to 17, "15.4" to 15, "3.5" to 4, "2.2" to 4)) {
            assertEquals("length $raw", expected, SongCodec.decode(song(length = raw)).patterns[0].length)
        }
    }

    @Test fun fractionalRepeatsAreRoundedThenClamped() {
        for ((raw, expected) in listOf("1.5" to 2, "2.4" to 2, "0.4" to 1, "16.5" to 16)) {
            assertEquals("repeats $raw", expected, SongCodec.decode(song(repeats = raw)).arrangement[0].repeats)
        }
    }

    @Test fun fractionalInstrumentNumbersAreRounded() {
        val instrument = SongCodec.decode(song(duty = "0.5", arpeggio = "2.5, -2.5, 60.2")).tracks[0].instrument
        assertEquals(1, instrument.duty)
        assertEquals(listOf(3, -3, Instrument.MAX_ARPEGGIO_SEMITONES), instrument.arpeggio)
    }

    @Test fun aFractionalTrackKindIsRounded() =
        assertEquals(ChannelKind.NOISE, SongCodec.decode(song(kind = "2.5")).tracks[0].kind)

    @Test fun fractionalNotesAndEffectsAreRounded() {
        val effects = ",\n \"effects\" : [[0.6" + ", 0".repeat(Chip.MAX_STEPS - 1) + "]]"
        val pattern = SongCodec.decode(song(firstCells = "60.5, 200.5", effects = effects)).patterns[0]
        assertEquals(61, pattern.rows[0][0])
        assertEquals("out of range after rounding, like 200", Chip.EMPTY_NOTE, pattern.rows[0][1])
        assertEquals(1, pattern.effect(0, 0).code)
    }

    @Test fun aFractionalLegacyLengthIsRounded() {
        val legacy = """
        { "name" : "Legacy", "length" : 8.5,
          "tracks" : [ { "kind" : 0, "notes" : [60.5, -1] } ] }
        """.trimIndent()
        val decoded = SongCodec.decode(legacy)
        assertEquals(9, decoded.patterns[0].length)
        assertEquals(61, decoded.patterns[0].rows[0][0])
    }

    @Test fun aFractionalKeyRootIsRounded() =
        assertEquals(2, SongCodec.decode(song(key = "\n  \"key\" : { \"root\" : 1.5, \"scale\" : \"major\" },")).key?.root)

    @Test fun aNonNumberStillFailsTheImport() {
        try {
            SongCodec.decode(song(length = "\"64.5\""))
            fail("a string length decoded")
        } catch (_: SongDecodeException) {
        }
    }

    @Test fun aWholeNumberPastInt64StillFailsTheImport() {
        try {
            SongCodec.decode(song(repeats = "1e20"))
            fail("1e20 repeats decoded")
        } catch (_: SongDecodeException) {
        }
    }
}
