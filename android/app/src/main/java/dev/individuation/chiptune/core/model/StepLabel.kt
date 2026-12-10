package dev.individuation.chiptune.core.model

/** The number a step shows down the grid's side and in the Grid video
 * (iOS `StepLabel`): counted from 01, two digits, so it matches TalkBack's
 * "step 1" for the first row. Steps stay 0-based everywhere else. */
object StepLabel {
    fun text(step: Int): String = (step + 1).toString().padStart(2, '0')
}
