# Chiptune

A step sequencer for iOS and Android that writes NES-style chiptune music. Every sound is
synthesized as you play it: four channels modeled on the NES, no samples, no
audio files anywhere in the app.

Get it on the [App Store](https://apps.apple.com/app/apple-store/id6794059658?pt=129044888&ct=github&mt=8)
for iPhone and iPad, or on [Google Play](https://play.google.com/store/apps/details?id=dev.individuation.chiptune&referrer=utm_source%3Dgithub)
for Android. More on the [project page](https://individuation.dev/projects/chiptune/).

<p>
  <img src="docs/screenshots/1-grid.png" width="24%" alt="Pattern grid">
  <img src="docs/screenshots/2-arrangement.png" width="24%" alt="Arrangement">
  <img src="docs/screenshots/3-editor.png" width="24%" alt="Instrument editor">
  <img src="docs/screenshots/4-library.png" width="24%" alt="Song library">
</p>

## Writing a song

You work at two levels. A **pattern** is a grid of steps and notes: pick a note
on the keyboard, tap a cell to place it, tap a filled cell to clear it. A
pattern is 4 to 64 steps long, and patterns can differ in length.

Hold a note to give it an effect: slide up, slide down, vibrato, glide or bend in. The cell shows a small mark for it. Effects move the pitch in steps sixty times a second, the way NES trackers do, so a slide down on the triangle makes a kick drum.

The KEY button above the piano picks the key your song is in. The piano numbers the notes in that key from 1 to 7, and 1 is the root note. Notes outside the key still play.

An **arrangement** chains patterns into a full song. Each section names a
pattern and a repeat count, and the sections play in order, so a piece can have
an intro, a verse and a chorus rather than a single loop. `PATT` auditions the
pattern you're editing; `SONG` plays the whole arrangement.

Songs save as you work and the app reopens the last one you edited, with undo
and redo throughout. The library holds everything you've written, and three
sample songs to play and take apart. A song can also be shared as a song file
and imported on another device.

The keys stay on screen when the editor scrolls. A How it works guide in the
menu explains the controls, with a (?) on the Arrangement and Sound sheets.
Rate Chiptune, in the same menu, opens the App Store's review page on iOS and
the Play listing on Android.

Theme, also in that menu, picks one of eleven color themes for the editor.
Video exports draw the song in the theme that was on when you started the
export.

Oscilloscopes, in the same menu, adds a moving line above each track that draws
the shape of its sound. Tap the lines to fill the screen with them, and tap
again to go back.

## Exporting

Any song exports to a WAV of the entire arrangement, played 1 to 16 times over,
or to a MIDI file for a DAW: the arrangement once, one track per chip track. A
MIDI file holds the notes, not the chip sounds; the app that opens it plays
them with its own instruments. Notes with effects come out as plain notes. Noise becomes General MIDI drums: a noise track
that plays one pitch gets its preset's drum, and one that plays several is
spread over kick, snare and closed hat from its lowest notes to its highest.

Every export starts at WAV, once, Seamless loop. A WAV can end two ways:

- **Seamless loop:** the file is exactly that many passes long, and the last
  notes ring on into the start, so it loops with no gap. Best for dropping into
  a sampler, a DAW or a video.
- **Ring out:** the file plays on after the last pass until the final notes
  fade, so it ends like a finished track.

On iPhone, iPad and Mac, **Separate tracks** writes one WAV for each track
instead, to mix in another app. Muted tracks get no file. On the Mac the files
go into a folder; on iPhone and iPad they go to the share sheet.

A song can also export as a video of it playing: a 1080×1920, 30 fps mp4 for
Instagram, TikTok or YouTube, with the song's audio, which always rings out at
the end. **Grid** scrolls the pattern grid past the playhead at a steady speed, the
way it looks in the editor. **Cartridge** draws a game cartridge with a bar for each track that
lights up in blocks with its notes. **Scopes** draws an oscilloscope for each track, and
an Oscilloscopes switch adds them to Grid or Cartridge. On iOS, Save Video puts it in Photos; the
app asks only to add to the library, never to read it. On Android, Save to
device puts it in Movies/Chiptune.

## The four channels

The layout follows the NES sound hardware:

- **Pulse 1 and 2:** square waves with selectable duty (12/25/50/75%)
- **Triangle:** quantized to 16 steps per half cycle, like the real channel
- **Noise:** a 15-bit shift register clocked at a multiple of the note
  frequency, so it comes out pitched rather than as flat hiss

Each track has its own volume, decay, pulse width and arpeggio, edited from the
column header. Presets such as Lead, Pluck and Echo give each channel a starting
sound, and every control stays adjustable after you pick one. **Hold** makes
a note sustain instead of decaying. A rest (note-off) cuts a sustaining note,
which matters most on the triangle, since it holds by default. Tracks can be renamed
and muted. When four channels aren't enough you can add tracks, up to eight in
all. To put them in a different order, long-press a column header and drag it
sideways; each track's notes move with it.

## iPad, iPhone Duo and hardware keyboards

The app runs on iPhone and iPad. On a landscape iPad the keyboard moves beside
the grid and the instrument editor docks under it, so the sound controls stay
open while you write.

On iPhone Duo's inside screen, held sideways, the editor splits at the fold:
the grid sits on one side, and the sound controls and keys on the other, with
the keys at the bottom of that column.

With a hardware keyboard attached, the grid works like a tracker:

- Arrow keys move the cursor and Space plays or stops.
- The `A W S E D F T G Y H U J K` row enters notes, and `Z`/`X` change the octave.
- Delete clears a step. `\` arms a rest, like the REST key on screen, and
  Return writes whatever the on-screen keyboard has selected.
- Shift and the arrows select steps. `⌘X`, `⌘C` and `⌘V` cut, copy and paste
  them, and Option with Up or Down moves the selected notes a semitone (add
  Shift for an octave).

## Mac

`ChiptuneMac` is a native Mac app (macOS 14+) built from the same model,
synth and SwiftUI views, with AppKit in place of the UIKit pieces
(`Sources/Platform/`). The grid sits top left with the selected track's
sound controls beside it, and a full-width piano runs along the bottom, two
octaves when the window is wide enough. Your songs sit in a sidebar on the
left (View > Show Songs, ⌃⌘S). The menu bar carries every
command, the keyboard works as it does on an iPad, a right-click does what a
long press does on iOS, and exports go through a save panel or the share
menu. `.chipsong` files open from Finder or by dropping them on the window.

```sh
xcodegen generate
xcodebuild -project Chiptune.xcodeproj -scheme ChiptuneMac \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath build/mac build
open build/mac/Build/Products/Debug/Chiptune.app
```

Its tests are the shared suite less the few that exercise UIKit or
AVAudioSession (the list is in `project.yml`), plus the Mac's own:

```sh
xcodebuild test -project Chiptune.xcodeproj -scheme ChiptuneMac \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath build/mac
```

The app is sandboxed, so its songs live in
`~/Library/Containers/dev.individuation.chiptune`, not in `~/Documents`.

## Android

The Android app is on [Google Play](https://play.google.com/store/apps/details?id=dev.individuation.chiptune&referrer=utm_source%3Dgithub),
and its source lives in [`android/`](android/README.md). It opens the same
`.chipsong` files as the iPhone and iPad app, and its WAV export is
bit-identical: the Kotlin synth is checked against the same golden file. It
runs on phones and tablets, with the instrument editor in a sheet on a phone
and docked beside the grid on a wide tablet.

With a hardware keyboard the grid works like the iPad's: the same note row,
arrow keys, `Z`/`X` octaves, Space and `\`. The app-wide commands use Ctrl
(Undo `Ctrl+Z`, Redo `Ctrl+Shift+Z`, New Song `Ctrl+N`, Songs `Ctrl+O`,
Duplicate Song `Ctrl+D`, Export… `Ctrl+E`, Share Song File `Ctrl+Shift+S`,
New Pattern `Ctrl+Shift+N`, Arrangement `Ctrl+Shift+A`, Clear Pattern
`Ctrl+Backspace`), and `Meta+/` shows the list.

What's different on Android:

- A finished export (WAV or MIDI) offers Share and **Save to device**, which writes it
  wherever you choose with the system file picker.
- A `.chipsong` opens in Chiptune from Files, Gmail or Drive, or arrives
  through Share. On tablets and ChromeOS you can also drag a song file onto
  the editor.
- Songs are included in Android's backup and device transfer.

To build and test it, see [`android/README.md`](android/README.md).

## How the synth works

`Sources/Audio/ChipCore.swift` is the whole engine: oscillators, amplitude
envelopes and the step sequencer, running inside an `AVAudioSourceNode` render
callback.

The design rule is that the audio thread never allocates, locks, or triggers a
copy-on-write. Every pattern in the song, the flattened play order, and the
per-channel parameters live in manually allocated buffers. The main thread
writes into them field by field; each field is word-sized and independently
meaningful, so a torn read is impossible and a stale read is harmless (it lasts
one buffer at most). Following an arrangement then costs the audio thread one
index lookup at each pattern boundary and never a hop back to the main thread.

Two details that make it sound right:

- **Retriggering.** Playing a voice that is still ringing doesn't restart it on
  the spot. The envelope ramps down over ~2.5 ms, then the new note ramps up
  over ~1.2 ms. Snapping the level and phase back to zero mid-ring is a step
  discontinuity, which is what a run of the same note used to sound like.
- **Master chain.** A gentle lowpass, a ~10 Hz DC blocker (narrow pulse duties
  are strongly asymmetric and would otherwise eat headroom and click), and a
  `tanh` soft clip.

`Sources/Audio/WavExport.swift` drives the same core offline, so an exported
file is sample-identical to what you hear in the app.

## Building

Needs iOS 17+, Xcode 16, and [XcodeGen](https://github.com/yonaskolb/XcodeGen).
The Xcode project is generated from `project.yml`, so it isn't checked in.

```sh
brew install xcodegen
xcodegen generate
open Chiptune.xcodeproj
```

The simulator needs no signing team. To build to a device, set
`CHIPTUNE_TEAM_ID` before generating and it's baked into the project.

## License

MIT. See [LICENSE](LICENSE).
