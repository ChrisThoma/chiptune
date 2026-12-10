# Chiptune APPMAP

Bundle ID: `dev.individuation.chiptune`
Scheme: `Chiptune` | Project: `Chiptune.xcodeproj` | Deployment target: iOS 17.0
Target: iPhone (portrait-only, compact). iPhone SE-class 375pt and a large 440pt iPhone. iPad facts are kept only as intentional-behavior notes. Duo facts: APPMAP-duo.md

Chiptune is an offline NES-style step sequencer. Its model is Song -> Patterns -> Tracks -> Steps, with a separate arrangement controlling full-song playback.

## Simulators

Reuse these; never duplicate them. They are shared across apps; never drive other simulators.

| Slot | Name | UDID | Runtime/device |
|---|---|---|---|
| SIM-A | BugHunt-iPhone-A | `410BC9F2-2631-4BFD-8C56-32ED6FF5FA25` | iOS 26.5, iPhone SE (3rd generation), 375x667 pt |
| SIM-B | BugHunt-iPhone-B | `98447E7F-3B50-4D62-A559-682645357DB0` | iOS 27.0, iPhone 17 Pro Max |

Minimum-OS coverage: unsupported (deployment target iOS 17.0; no iOS 17 or 18 runtime is installed).

Driving on iPhone: idb (`idb ui tap/swipe/key/text --udid <UDID>`, full path from `which idb` inside scripts), the ios-simulator MCP `ui_*` tools, `xcrun simctl`, and `devicehubctl <UDID> tap/type` for on-screen-keyboard typing.

Layout facts for iPhone (source: `Layout.swift`, `ContentView.swift`):

- iPhone stays portrait-only; layout resolves from the horizontal size class plus window size, never device idiom: `.phone` metrics at compact width.
- `ContentView` has two editor trees, `editor(layout)` and `scrollingEditor(layout)`, picked by `layout.scrollsEditor` (fewer than 4 grid rows left after fixed chrome; phone fixed chrome is 430pt). The SE's 667pt height and accessibility Dynamic Type are the realistic ways to reach the scrolling tree. A swap rebuilds the chrome and drops view-local state (pattern rename sheet, pattern clear/delete dialogs, tempo alert, track-sound sheet); ContentView-owned flags (Export, Arrangement, Songs) survive. `editor()` is one tree on purpose so an export in progress survives a size change.
- The Export panel's `onDisappear` cancels an in-flight render (`ExportFlow.afterPanelDisappeared`). At compact width the panel is a sheet.
- `ScenePhasePolicy` saves on any non-active phase and stops audio only on `.background`; nothing handles scene disconnect.
- A scratch landscape variant is a tooling workaround only (see Tooling Caveats); the shipped iPhone app has no landscape.

Environment baseline per sim: locale en_US, appearance dark (app forces dark), content size large, no status-bar override. Assert before wave 1 and after every worker, reading the values from the simulator, never from the host:

```sh
xcrun simctl ui <UDID> appearance            # prints dark
xcrun simctl ui <UDID> content_size          # prints large
xcrun simctl spawn <UDID> defaults read -g AppleLocale   # en_US; a "does not exist" error means the default en_US was never overridden
```

Repository notes report an iOS 26 Simulator dimming artifact on 13-inch iPad sheets; if a sheet-dimming oddity appears on SIM-B, treat it as a tooling lead until reproduced on SIM-A.

## Build, Install, Launch, Reset

Run from the repository root. `project.yml` is authoritative; generate the project but never edit or commit generated project changes.

```sh
xcodegen generate
xcodebuild -project Chiptune.xcodeproj -scheme Chiptune -configuration Debug -destination "id=<UDID>" -derivedDataPath build/BugHunt CODE_SIGNING_ALLOWED=NO build
xcrun simctl install <UDID> build/BugHunt/Build/Products/Debug-iphonesimulator/Chiptune.app
xcrun simctl launch <UDID> dev.individuation.chiptune
```

There is no in-app reset. Songs and current-song state persist in the app container. For a clean state:

```sh
xcrun simctl terminate <UDID> dev.individuation.chiptune
xcrun simctl uninstall <UDID> dev.individuation.chiptune
xcrun simctl install <UDID> build/BugHunt/Build/Products/Debug-iphonesimulator/Chiptune.app
```

Screenshot/test entry arguments require the `YES` value and are alternatives:

- `-shotArrangement YES`
- `-shotEditor YES`
- `-shotLibrary YES`
- `-shotExport YES`

If several are supplied, enum order wins: arrangement, instrument, library, export. `-shotEditor YES` is inert in wide landscape on iPad, where the instrument editor is docked.

These combine with the above rather than replacing it:

- `-shotExport YES -shotExportStems YES` opens Export with Separate tracks (stems) on (`ExportSheet`).
- `-shotSelection YES` selects PU1-PU2 steps 4-7 about a second after launch, drawing the dashed selection outline (`GridView`).
- `-shotRecord YES` arms the Mac transport's record button in STEP (`TransportBar`; Mac only, the button isn't drawn elsewhere).

To seed a deterministic five-song library, install without launching, resolve the data container, then run:

```sh
CONTAINER="$(xcrun simctl get_app_container <UDID> dev.individuation.chiptune data)"
mkdir -p "$CONTAINER/Documents/Songs"
python3 AppStore/make_song.py "$CONTAINER/Documents/Songs"
```

To import a hand-made song, write a `.chipsong` JSON file (same shape as the files `AppStore/make_song.py` emits; give each copy a fresh song UUID) and deliver it by URL. This is also the way to reach large states such as 16 patterns, 8 tracks or a 129-play arrangement; do not tap them into existence.

```sh
xcrun simctl openurl <UDID> "file:///absolute/path/fixture.chipsong"
```

To force save, duplicate, rename, delete and export write failures, make the store read-only, and always restore it afterwards:

```sh
chmod 555 "$CONTAINER/Documents/Songs"   # probe
chmod 755 "$CONTAINER/Documents/Songs"   # restore
```

The seeded library includes Neon Ascent, Coin Rush, Slow Cartridge, Boss Door, and Overworld Sketch. An ordinary empty-store launch instead creates the populated starter song `First Loop` at 132 BPM.

## Navigation And Surfaces

- `ChiptuneApp` shows `SplashView`, builds `Studio`, restores the last song or, on first launch, seeds `First Loop` plus the bundled sample songs, then fades to `ContentView`.
- `ContentView` is the single editor root. It has no tab bar or root navigation stack.
- Title bar: Songs, editable song title, Undo, Redo, and the song menu (•••, label "Song menu").
- Transport: Play/Stop, PATT/SONG mode, Arrangement (ARR), and BPM controls (BPM opens the tempo alert).
- Pattern bar: select, add, rename (a sheet with a TextField, not an alert), duplicate, clear, delete, and change step count. A chip's menu opens with `idb ui tap --duration 1.0` and its actions are also accessibility custom actions.
- Grid: tracks as columns and steps as rows; cells place/replace/clear/preview notes; track headers select, mute, and open the sound settings; long-press (about 0.9 s) enters reorder mode (drag or arrows, Done/tap grid exits). Touch has no drag-select; a cell selection comes only from a hardware keyboard (below).
- Keyboard: octave, selected note/track, OFF, and one-octave piano controls.
- Track sound sheet (`InstrumentEditor`, presented from `GridView`): a sheet at compact width (the popover and docked forms are regular-width only). Its last section holds Duplicate track (disabled at 8 tracks, footer "A song can hold up to 8 tracks."), "Clear this track in pattern <name>" and Delete track (disabled at 1 track), each of the last two behind a confirmation alert; it owns the track name TextField (16-character cap) and the mute, channel kind, preset and manual controls. `TrackMenu` (Duplicate Track, Clear Track in Pattern <name>…, Delete Track…, Mute, Move Left/Right) is the Mac right-click menu only; iPhone reaches the same actions through this sheet and the header's accessibility actions.
- Songs (`SongListView`): a sheet at compact width, rows newest first with a green OPEN badge on the current song; a row's context menu (Rename, Duplicate, Share song file, Delete) opens with a long press (a 1.2 s idb press works); rename is a native UIKit alert text field; Add menu holds New song and Import song…; opening a song closes Songs. The Close button is not in the accessibility tree; touch it.
- ARR / `ArrangementView`: a sheet at compact width with an Edit / Arrangement / Done header; Add section and each row's pattern picker are Pattern A/B/C menus; footer "<n> patterns · <steps> steps · <m:ss> at <BPM> BPM"; a green speaker marks the sounding section.
- Export (`ExportSheet`): a sheet at compact width, opened from ••• > Export…. Format WAV / MIDI / Video. WAV shows Repeats, Ending and the Separate tracks switch (footer "One WAV file for each track."; with every track muted the footer and VoiceOver hint say there are no files to export, and Export is disabled; a failed stems export says WAV files). MIDI hides Repeats and Ending. Video adds a Style picker (Cartridge, Grid) and social-platform framing for IG, TikTok and YouTube. The finished file arrives in the export ShareSheet (Save Video to Photos needs Photos add permission).
- Keyboard help (`KeyboardHelpView`): a popover off the song menu that adapts to a sheet on a phone. It lists Shift+arrows, Option+Up/Down and Cut, Copy, Paste (1.4). The row "Keyboard shortcuts" is hidden until a hardware keyboard has said something (`KeyboardShortcutsMenuVisibility`).
- Rename sheets: pattern rename is a sheet with a TextField (`PatternBar`); song rename in Songs is a UIKit alert text field; track rename is the TextField in the sound sheet; song title and BPM are edited in place or via the tempo alert. Autocorrect can change typed text; use real-word sentinels.
- Song menu (•••) at 1.4, in order: New song, Import song…, Duplicate song; Export…, Share song file; Clear pattern <name> (destructive, asks first); Keyboard shortcuts (only after a hardware keyboard has been used); Theme (submenu with an inline picker: Classic, Daybreak, Candy, Fairy, Peach, Prism, Arcade, Lava, Cosmos, Lagoon, Dusk; the whole editor redraws; Play green, Stop red, text colours and key caps never change; the choice persists in UserDefaults); How it works; Rate Chiptune; Contact support; and the build stamp row (tap copies it). Import song… opens the Files picker. A re-imported file whose song ID already exists becomes a new song named "<name> (imported)", then "<name> (imported 2)" and up, so names never repeat.
- Selection and clipboard (iOS, hardware keyboard only): Shift+arrows grow or shrink a cell selection from the cursor and `GridView.selectionOutline` draws a 2pt white dashed outline on iOS (the same view code as the Mac's drag selection); Option+Up/Down transposes a semitone, with Shift an octave; Cut, Copy, Paste and Select All reach `CellEditCommand` through the responder chain (`HardwareKeys.swift`) and stand down while a text field is editing. Since 434dc67 they do nothing, and the Edit menu offers none, when there is no selection and no cursor on screen (no hardware key pressed yet). `-shotSelection YES` selects PU1-PU2 steps 4-7 about a second after launch. `CellClipboard` and `CellRange` hold the logic.
- Presenter bookkeeping: `anyPresented` covers Songs, Arrangement, Export, Share, keyboard help, song-bound presenters and a pending share URL; `SongBoundPresenters` surfaces are pattern rename/clear/delete, tempo alert and track sound.
- The app accepts `.chipsong` files through document activation and `onOpenURL`; it has no custom URL scheme or universal-link route.

## State, Data, And Limits

- `Studio` is the app-wide observable state owner for the song, selections, playback, autosave, undo/redo, import/share/export, and user-visible errors.
- Songs persist as `Documents/Songs/<UUID>.json`; current song and review counters use UserDefaults. There is no account, database, cloud sync, analytics, ad SDK, or first-party network transport.
- Autosave is the only save model: it runs 1.5 seconds after edits and immediately when the app becomes inactive or opens the library.
- Limits: 1-8 tracks, 1-16 patterns, 4-64 steps, 40-300 BPM, 1-16 section repeats, and 128 flattened arrangement play-throughs.
- Note values are MIDI 0-127; `-1` is empty and `-2` is note-off.
- Arrangement entries past 128 play-throughs remain editable but intentionally do not play or export; the UI must warn about this cap.
- Imported documents are normalized, copied into the local library, and edited there. The original is never edited in place.
- iPhone is portrait-only. iPad supports all orientations and resolves layout from actual window size; narrow Split View can receive phone metrics.
- Multi-window, background audio, MIDI input, sample/audio import, stereo/pan, collaboration, and cloud library are unsupported.
- The app forces dark appearance with `.preferredColorScheme(.dark)`.


## Mac

The native Mac app is a second target in the same project; iPhone is this map's target, so this section is only the facts that differ.

- Targets: app `ChiptuneMac` (product `Chiptune.app`, macOS 14.0, same bundle ID `dev.individuation.chiptune` for universal purchase), tests `ChiptuneMacTests`; scheme `ChiptuneMac`. Module name is `Chiptune` on both platforms, so `@testable import Chiptune` needs no `#if`. Mac-only code is in `Sources/Platform/` behind `#if os(macOS)`; `Sources/Mac/` holds the `@main`, entitlements and the Mac icon catalog (`scripts/make_mac_icon.py` makes it from the iOS art).
- Build and run: `xcodebuild -project Chiptune.xcodeproj -scheme ChiptuneMac -destination 'platform=macOS,arch=arm64' -derivedDataPath build/<dir> build`, then `open build/<dir>/Build/Products/Debug/Chiptune.app`. Tests: the same with `test`, through `sim-heavy` and `-collect-test-diagnostics never`. `ChiptuneMacTests` excludes the UIKit-presentation and AVAudioSession test files listed in `project.yml`.
- Data: sandboxed; songs are `~/Library/Containers/dev.individuation.chiptune/Data/Documents/Songs/<UUID>.json`. Delete a test song through Songs > right-click > Delete.
- Window: one `Window` scene, default 1280x950, minimum 960x904 content (`MacWindow`). Grid top left, docked sound controls in a 400pt column to its right, and the piano across the full width at the bottom (`ChipLayout.keysAlongBottom`, Mac only): control row above 170pt keys, 243pt in all. Two octaves from 1008pt wide (white keys at least 64pt); below that one octave, capped at 64pt white keys and centred under the full-width control row. Track columns are a fixed 104pt (the iPad's column floor) at every window size, the grid at the leading edge with background after the + column; more tracks than fit scroll sideways. 6+ grid rows at the minimum (counted under the 52pt arrangement strip plus its 8pt gap). Size and position persist through an AppKit frame autosave (SwiftUI's restore is off under the default "close windows when quitting" setting). Closing the window quits the app; quitting saves the song.
- Keys: `MacKeyCatcher` reads keys with a local `NSEvent` monitor rather than first responder, maps key codes through `MacKeys` to the iPad's `KeyUsage` model, and gives way while an `NSText` field editor is first responder. A click away from a text field ends editing. A bare Space, and ⌥↑/⌥↓ (with or without ⇧), in a field are typed, not sent to the menus. Escape clears a cell selection (claimed only while one exists; `Studio.claims`).
- Cell selection: drag across cells to select a rectangle (`GridSelectionGeometry` maps the pointer to cells and places the 2pt white dashed outline); Shift-click extends from the cursor or the selection's anchor; a plain click clears it and acts as before; right-click effect menus unchanged. iPad gets the outline from Shift+arrows only (a drag scrolls there).
- Record: a REC button beside Play (Mac only, `ChipLayout.recordButtonShown` set by `MacWindow.layout`) cycles `studio.recordMode` REC → STEP → LIVE, outlined in the stop red while armed; Playback > Cycle Record Mode ⇧⌘R does the same.
- Menus (`MacCommands`, chords in `MacMenuCommand`): File (New Song ⌘N, Open… ⌘O, Duplicate ⌘D, Close Window ⌘W, Export Song… ⌘⇧S, Export Audio or Video… ⌘E), Edit (Undo/Redo, Cut ⌘X, Copy ⌘C, Paste ⌘V, Select All ⌘A go to a text field being edited, else the song / the grid's cells via `CellEditCommand`), View (Show/Hide Songs ⌃⌘S), Pattern (Transpose › Up/Down a Semitone ⌥↑/⌥↓, Up/Down an Octave ⇧⌥↑/⇧⌥↓, off while typing), Playback (Space, PATT ⌘1, SONG ⌘2, Cycle Record Mode ⇧⌘R), Help. About shows the build stamp.
- Songs sidebar: the ≡♪ button and View > Show Songs toggle a 240pt song list (`SongListView` in `.sidebar` style) left of the grid, above the full-width piano; open/closed persists (`MacSongsSidebar`, key `songsSidebarVisible`, open by default). Clicking a song opens it and the sidebar stays; right-click renames, duplicates, shares or deletes; the open song's row keeps its place (`SongSidebarOrder`). Song changes from it obey `canChangeSong` (beep otherwise). With it open the window's minimum is 1201pt (`MacWindow.minimumSize(songsSidebar:)`), and a narrower window widens when it opens (`MacWindowWidth`).
- Arrangement strip (Mac only, `ArrangementStripView`, logic in `ArrangementStrip`): a 52pt row between the pattern row and the grid. One block per section (pattern name, ×repeats); the edited section is outlined white (sounding one first, then the last clicked, then the first using the pattern); in SONG playback the sounding section shows a green ▶. Click selects the pattern, drag reorders (drop on + moves to the end), right-click gives Pattern ▸, Repeats ▸, Move Left/Right, Remove Section. + adds a section; "N sections · m:ss" sits at the trailing edge. Blocks scroll sideways once they don't fit, with + pinned. The ARR popover stays for full editing. `-shotSongPlaying YES` starts SONG playback for shots.
- Surfaces: the help guide is a sheet; Arrangement and Export are popovers (Arrangement draws its own Edit / Done header); right-click gives the iOS long-press menus. A finished export offers Save… (NSSavePanel: Movies for video, Music for WAV/MIDI) and Share….
- Release: `scripts/release.sh archive-mac`, `export-mac`, `verify-mac`, `upload-mac` (altool `--type macos`), with its own ledger `AppStore/uploaded-builds-mac.txt`.

## Journeys

J1 | hear and restore the starter song | clean launch -> Splash -> editor -> Play | empty app container or existing saved song | starter audio plays; stop/mode state is truthful; relaunch restores the last song
states/branches: first launch; existing library; PATT/SONG; play/stop; audio-start failure; background while idle/playing; output loss/interruption

J2 | compose and revise notes by touch | editor keyboard + step grid | selected pattern/track/note | taps place, replace, clear, preview, and note-off correctly; audio model follows edits; undo/redo restores intent
states/branches: empty/occupied cell; same/different note; long-press preview; OFF; octave; muted track; sustained note; rapid painting; undo/redo

J3 | compose with a hardware keyboard | editor with hardware keyboard connected | Simulator I/O -> Keyboard -> Connect Hardware Keyboard | mapped keys move the cursor, enter/clear notes, control octave/OFF, and play/stop without stealing text-field input
states/branches: first key reveals cursor; arrow edge; step wrap; pattern shrink; track deletion; rename focus handoff; unsupported/modifier keys

J4 | create and manage pattern variations | Pattern bar | song below 16-pattern limit | add/duplicate/rename/clear/delete/resize produces the intended pattern and coherent arrangement references
states/branches: add; duplicate; unique/blank/long rename; 4/64-step bounds; clear cancel/confirm; delete cancel/confirm; final-pattern guard; undo
notes: a duplicate takes the next free letter name (not "X copy") and is appended at the end of the chip bar; each STEPS tap is its own undo step.

J5 | arrange and play a complete song | ARR -> ArrangementView -> SONG playback | at least two distinct patterns | sections, pattern choices, order, and repeat counts persist and playback follows the visible arrangement
states/branches: add/reorder/delete section; repeats 1/16; empty fallback; PATT vs SONG; edit while playing; exactly/over 128 plays

J6 | design and manage a track sound | select track header -> InstrumentEditor/docked editor | existing track | preset/manual parameters, mute, channel kind, rename, duplicate, clear, and delete affect the intended voice and notes
states/branches: preset/custom; pulse duty; hold/decay; arpeggio; mute/preview; kind switch; duplicate; clear current pattern; delete across patterns; reorder (header long-press, drag/arrows, 1-track no-op); 1/8-track bounds; undo

J7 | manage the song library | Songs -> SongListView | starter or seeded five-song library | create/open/rename/duplicate/share/delete updates the right project and current-song indicator without losing edits
states/branches: immediate save on open; newest-first sort; new; open; rename validation; duplicate; share; delete non-current/current/last; close/reopen
notes: Songs rows show the modified date ("Dec 8, 2026"); an import stamps modified with now; a cold `openurl` on a never-launched install seeds the library and then opens the imported song; deleting the open song closes Songs and opens the next song; deleting another song keeps Songs open; renaming an older song moves it to the top (newest first); deleting the last song leaves a fresh Untitled; a Songs-row rename is an undo entry in the editor.

J8 | share and import an editable song | song menu/library Share; Songs -> Add -> Import; open `.chipsong` URL | valid, malformed, legacy, hostile, and duplicate-ID files | valid input becomes a normalized local copy; invalid input explains failure; shared file is usable and named safely
states/branches: share success/failure/cancel; picker cancel; malformed JSON; ID collision; legacy migration; out-of-range normalization; launch-time URL

J9 | export and share a WAV or MIDI file | song menu -> Export… | song with audible arrangement | render progress is truthful; cancel/retry works; completed WAV has selected repeat/ending; MIDI hides Repeats/Ending and shares a `.mid` that matches the `midi-*.mid` golden rules; share appears once
states/branches: repeats 1/16; seamless/ring-out; progress; cancel; retry; double submit; write failure; oversized RIFF; share cancel/complete/failure; each opening starts at WAV/1x/Seamless loop, but a canceled share keeps the choices; at compact width the Export sheet reopens by itself, at regular-width iPad it stays closed until reopened

J10 | recover edits across undo, autosave, and lifecycle changes | mutate tempo/title/cells/patterns/tracks/arrangement -> undo/relaunch | sentinel edits in one song and at least two songs | unrelated operations undo separately; redo invalidates correctly; autosave preserves the active song without crossing song boundaries
states/branches: coalesced same-kind edits; unrelated rapid edits; title run; background before debounce; save failure; open/new/delete resets history; 50-entry limit

J11 | reorder tracks by drag | track header long-press (about 0.9 s) -> reorder mode -> drag a header, or per-header arrows -> Done or tap grid | song with at least 3 tracks, notes in more than one pattern, a muted track, a selected track | track order changes in header, grid columns, keyboard track label and every pattern together; notes, names, mute and sound stay with their track; selection follows the moved track; undo restores the old order
states/branches: enter by long-press; drag one slot left/right; drag to first/last position; drag and release in place; arrows at first/last (stopped control explains itself); drag a muted or selected track; reorder while playing; Done vs tap-grid exit; hardware Return/Escape intentionally do nothing; 1-track no-op; 8-track song; undo/redo after reorder; relaunch persistence
notes: iOS drag needs a slow `idb ui swipe` with a 0.5 s or longer duration, since `ui_swipe` may do nothing; enter reorder mode with a long-press of 0.9 s (`idb ui tap --duration`); a released drag outside the header strip must not lose the track; the held notes of a ringing track must not hang after a move (moveTrack releases voices)

J12 | export a song as a video for social posting | song menu -> Export… -> Format: Video -> Style (Cartridge or Grid) and other video options -> Export -> share sheet (Save Video, AirDrop, apps) | song with audible arrangement; long or line-broken song name for title layout; Photos add permission granted or denied | progress is truthful; cancel/retry works; the video shows the chosen style with the song's title, tracks and notes in time with the soundtrack; length follows the arrangement and repeat choice; the file is shareable and Save Video lands in Photos or explains a denied permission
states/branches: each Style; Repeats/Ending as offered for Video; progress; cancel mid-render; cancel while the file finishes; retry; double submit; background mid-render (no in-sheet text asks the user to stay; only the failure alert after leaving says "Keep Chiptune open while the video renders."); write failure (read-only store or disk full); too-long arrangement refused up front; share cancel/complete; Photos denied; muted tracks dimmed; pattern changes scroll the Grid style; long caption keeps content above it
notes: Video always rings out, so the Ending choice is hidden for Video; Style resets to Grid on each opening of the sheet; the video cap is 600 s and an over-cap song disables Export with the footer "Too long for a video — 10:00 max." (no alert); a Reels/Shorts note appears above 180 s; a song switch or import mid-render closes the sheet and cancels silently. Cartridge style draws tempo, a total length, an elapsed clock and a progress bar; Grid style draws the title on one line and "PAT · STEP nn · BPM". Exports write only to tmp, so an unwritable Songs store does not affect them; an unwritable tmp fails at once with "Export failed — Couldn't export "<song>". The app doesn't have permission to write the video." and the Export sheet stays open. After Save Video the app returns to the editor with no confirmation; the asset appears in the simulator's `data/Media/DCIM/100APPLE/`. Scratch lives in `tmp/video-scratch` (soundtrack WAV plus the mp4 being written, swept only by the next video export) and `tmp/wav-scratch`; the finished file is `tmp/<songUUID>/<safeName>.mp4`.
notes: the Video format shows "A tall video for Instagram, TikTok and YouTube." and Repeats defaults to 6x for Video (1x for WAV), a Repeats stepper 1x-16x with "The whole arrangement, N times, <length>" (video length includes the ring-out tail, so it exceeds the WAV seamless length), and Style Grid/Cartridge with a one-line description each; Export shows an in-sheet "Exporting… N%" bar with settings dimmed and a red Cancel export; output is 1080x1920 h264 30 fps plus AAC; after a share finishes the sheet resets to WAV. With Photos add permission unset or denied, iOS omits Save Video from the share sheet. `xcrun simctl privacy ... revoke photos-add` terminates the running app (iOS behavior).
notes: pull the finished file with `find "$(xcrun simctl get_app_container <UDID> dev.individuation.chiptune data)" -name '*.mp4' -o -name '*.mov'` and inspect it off-simulator with `ffprobe` (duration, size, streams) and `ffmpeg -ss <t> -frames:v 1` stills; Photos permission is `xcrun simctl privacy <UDID> grant|revoke photos-add dev.individuation.chiptune`

J13 | export separate-track WAV stems and share them | song menu -> Export… -> Format WAV -> Separate tracks on -> Export -> share sheet | song with audible notes on several tracks (`eight_tracks`, `stems_hostile`, `all_muted` fixtures); `-shotExport YES -shotExportStems YES` opens the panel with the switch on | one WAV per track is handed to the share sheet (iOS has no folder); file names are safe for hostile or blank track names and distinct for duplicates; muted tracks are handled as the footer says; the mixed-down single WAV path is unchanged with the switch off
states/branches: switch on/off; every track muted (footer and VoiceOver hint say there are no files, Export disabled); hostile names ("a/b:c", blank, 16 characters, ".."); 1, 4 and 8 tracks; Repeats and Ending apply; cancel mid-render; retry; write failure; share cancel/complete/failure; failed stems export wording says WAV files; the switch resets to off on each opening unless a canceled share keeps the choices
notes: Separate tracks is a WAV-only option (`ExportSheet.separateChannelsSection`); the WAV popover height reserves about 90pt for it; the stems panel is a sheet on iPhone. Stem files are written under `tmp/` like other exports, so an unwritable Songs store does not affect them. Pull the files with `find "$(xcrun simctl get_app_container <UDID> dev.individuation.chiptune data)" -name '*.wav'`.

J14 | select, copy, cut, paste and transpose cells with a hardware keyboard | editor with Simulator I/O -> Keyboard -> Connect Hardware Keyboard; first key press reveals the cursor; Shift+arrows select; Cmd-C/X/V; Option+Up/Down (Shift for an octave) | song with notes in at least two tracks and two patterns | the dashed outline covers exactly the selected rectangle; copy then paste lands at the cursor with effects; cut clears the source; transpose moves the selected notes on every track, noise included; undo restores each step; paste across patterns works
states/branches: no selection and no cursor (clipboard keys do nothing, no Edit menu items; 434dc67); cursor only; selection grown and shrunk; selection at the edge or past a shorter pattern; paste past the last step or track; cut then undo; transpose at the 0 and 127 limits; Select All; Escape clears the selection; a text field being edited keeps its own Cut/Copy/Paste; selection after track reorder, pattern switch, or song switch; muted track
notes: the selection is dropped on a pattern or song switch but the clipboard is kept (it pastes across songs, clipped); a pattern or song switch hides the cursor, and edit keys (Option+arrows, clipboard with no selection) do nothing until an arrow, note key, Delete or a tap shows it again (a6f44f0); transpose that would push any note past 0 or 127 is refused whole; reachable on iPhone only through a connected hardware keyboard (no touch route); `-shotSelection YES` draws the outline without a keyboard; Mac drag-select is Mac-only. Whether the iPhone sim's Edit menu or only the key commands carry Cut/Copy/Paste is unverified on this map.

J15 | choose an editor theme | song menu -> Theme -> pick from the inline list | any song; relaunch | the whole editor (grid channel colours, chrome, panels, sheets that read `Theme`) redraws in the picked theme; text stays legible against every theme; Play green, Stop red, text colours and key caps stay fixed; the choice survives relaunch and a song switch; Classic restores the original look
states/branches: each of the 11 themes (Classic, Daybreak, Candy, Fairy, Peach, Prism, Arcade, Lava, Cosmos, Lagoon, Dusk); pick while playing; pick with Export, Songs or Arrangement just closed; relaunch cold; muted tracks and selection outline contrast; note names on lighter fills (97ec6b5); stored unknown theme id falls back to Classic (`EditorTheme.named`)
notes: the iOS launch screen stays Classic by design (editor themes cannot recolour it); the SplashView that follows draws in the chosen theme's colours, and the Classic-to-theme switch with no fade is accepted; a theme pick is not a song edit (no undo entry, no autosave of the song).
J16 | add effects to notes (slide, vibrato, glide, bend) | hold a note cell about 0.5 s -> context menu, or VoiceOver actions "Effect: X" / "No effect" | pulse and noise tracks with notes, an empty cell and a REST cell | the menu is offered only on pitched cells; the cell shows a mark; Preview plays the effect; the effect is one undo step; REST, empty or retyping to rest drops it; clear, duplicate pattern or track, reorder, delete track and paste keep or drop effects with their notes; MIDI plays them plain (How it works says so)
states/branches: noise-track effect; glide with nothing ringing (plays plain); slide reaching the pitch limit; effect on a muted track; shrink then regrow STEPS; WAV vs MIDI vs video mark; relaunch persistence (`effects` in JSON)

J17 | set the song's key and read notes on the piano | piano row KEY menu | any song | picking root and scale numbers degrees 1-7 on the piano; no key removes them; each pick is one undo step; notes outside the key still play; the key survives relaunch, duplicate and share/import
states/branches: 12 roots x major/minor; none; undo/redo; black keys; octave shift; imported file with a bad root drops only the key; hardware-key note entry unaffected

J18 | learn the app from How it works, and rate or contact | song menu -> How it works / Rate Chiptune / Contact support | any song | the guide sheet lists every section and the labels it quotes exist on screen; Rate and Contact open their links; the in-app review prompt shows only after Stop, on every third New song that has been saved with at least one note (an empty New song never counts; ReviewPromptPolicy); `defaults read` of the app domain fails on the simulator, read the app's preferences plist with `plutil -p`
states/branches: guide scrolls on SE; close/reopen; prompt after Stop only; not on open/import/duplicate/background stop; counter persists in UserDefaults

J19 | drag a song out of the library, or drop a file in | Songs row long-press-drag; a drop on the Songs sheet or the editor | seeded library | drag-out writes a `.chipsong`; a drop imports and opens (ID collision gives "(imported)"); a non-song gives Import failed
states/branches: drag lift vs context-menu long-press vs swipe actions; drop on the same sheet; drop while Export or Arrangement is up; drop of non-song JSON

J20 | paste text from outside the app into the grid | hardware keyboard Cmd-V with plain text on the pasteboard in the grid format (`CellClipboard` plain text: tab-separated note names, `.` empty, `OFF`) | a cursor revealed by a key | valid note text pastes as a block; any other text pastes nothing and never crashes
states/branches: lower-case; negative or huge octave; more than 8 columns or 64 lines; CRLF; trailing blank lines; effect marks

## Condition Matrix

Conditions are recorded in each journey's `tested:` field after use. They are not JIDs and never substitute for core journey coverage.

| Condition | Stage |
|---|---|
| iPhone SE-class, 375pt wide, 667pt tall (SIM-A) | core: every core journey |
| large iPhone, 440pt wide (SIM-B) | core: every core journey |
| realistic long names and maximum app-valid data (33-character song, 16-character track, 8 tracks, 16 patterns, 64 steps, 300 BPM) | core journey depth |
| hardware keyboard connected (Simulator I/O -> Keyboard -> Connect Hardware Keyboard) | core for J3, J14; representative elsewhere |
| status-bar extremes | Track B escalation |
| pseudo-localization (`-NSDoubleLocalizedStrings YES`) | Track B escalation |
| accessibility Dynamic Type/contrast/motion settings | accessibility-specific escalation |
| VoiceOver semantics/focus | accessibility-specific escalation |
| RTL locale | unsupported for real users (no Arabic localization) |
| physical-device audio route, timing and interruptions | hardware-only |
| minimum-OS (iOS 17, 18) | unsupported: no runtime installed |

## Product Intent And Exclusions

- There is no onboarding. The populated starter song is the first-run teaching path.
- PATT loops the edited pattern. SONG follows the arrangement until the user intentionally pins another pattern.
- Song deletion is permanent. Pattern and track deletion are undoable.
- The arrangement capacity warning is mitigation for a fixed DSP limit, not a promise that all visible sections play.
- No background-audio mode is declared; continuing playback after suspension is not expected.
- Removing headphones or losing an output route intentionally stops playback rather than switching to speakers.
- Lock-free, word-sized `ChipCore` parameter races are intentional and known to TSan; races elsewhere are not covered by that exception.
- SongListView's normal empty state is effectively unreachable because launch and last-song deletion create a song. Do not force artificial reachability and call it a user defect.
- Use actual VoiceOver for semantic findings. A historical tree walker reported an empty SongList toolbar group despite visible labeled controls, so tree output alone is inconclusive there.

## Tests And Fixtures

- `Tests/Support/TestSongs.swift`: empty, single-note, two-pattern, golden, and deterministic seeded songs.
- `Tests/Support/TempStore.swift`: isolated Documents and UserDefaults storage.
- `Tests/Fixtures/golden-demo.wav`: deterministic DSP golden output.
- `AppStore/make_song.py`: five-song visual/library fixture.
- Generated fixtures (git-ignored; regenerate and decode-check with `python3 -I .qa/hunt-2026-12-08/fixtures/gen_fixtures.py`, each file gets a fresh song UUID): `bpm300_longname.chipsong` (300 BPM, 33-character name, 3 patterns), `ten_patterns.chipsong`, `plays129.chipsong` (S1-S8 at 16 repeats plus S9 once), `plays128.chipsong` (S1-S8 at 16 repeats; S9 defined but unused), `one_track.chipsong`, `eight_tracks.chipsong` (track 3 muted, notes in several patterns, varied names including a 16-character one), `stems_hostile.chipsong` (4 tracks named "a/b:c", "   ", a 16-character name, "..", notes on every track), `all_muted.chipsong` (notes on all tracks, every track muted). Deliver each with `xcrun simctl openurl <UDID> "file:///abs/path/<file>.chipsong"`.
- `long_render.chipsong` (copied into the same folder, git-ignored): "Long Render", the starter pattern at 40 BPM, one section x16, 96 s per pass, so a Video export takes tens of seconds and can be acted on mid-render. Deliver with `xcrun simctl openurl`, then relaunch with `-shotExport YES` (the last song reopens).
- File shape: plain JSON with `id, name, tempo, modified, tracks, patterns, arrangement` (optional `key`); `tempo` is the BPM key; `modified` is seconds since 2001-01-01; a track is `{id, kind 0-3, muted, name?, instrument{duty, volume, decay, sustain?, arpeggio}}` (`name` max 16); each pattern is `{id, name, length, rows, effects?}` and `rows` holds one 64-entry list per track regardless of `length`; arrangement entries are `{id, patternID, repeats}`. Malformed-file recipe: truncate a fixture mid-JSON, or drop `tracks`, then deliver it by URL.
- There is extensive hosted unit coverage but no XCUITest or snapshot-test target.

```sh
xcodebuild test -project Chiptune.xcodeproj -scheme Chiptune -destination "id=<UDID>" -resultBundlePath TestResults.xcresult -enableCodeCoverage YES CODE_SIGNING_ALLOWED=NO
```

The unit-test host intentionally suppresses creation of the real app `Studio`, so hosted tests do not exercise the normal launch UI or CoreAudio startup path.

## Tooling Caveats

- Hardware chords on iOS 27 (SIM-B): a backgrounded `idb ui key --duration 2 <modifier>` hold does not set the modifier. Use `idb ui key --udid <UDID> --shift|--option|--command <code>`. `xcrun simctl pbcopy` does not change SIM-B's pasteboard; text from outside the app can't be injected that way.
- On SIM-A, `devicehubctl tap "<cell label>"` on a grid row partly under the note keyboard lands on the wrong control; use `touch` with fractions. Simultaneous backgrounded `touch` calls can drop one; send them in sequence.
- On SIM-A, `devicehubctl tap "Arrangement"` and the sheet Close/Done labels can miss even though `tree` lists them; use `touch` fractions (ARR about 0.563,0.147; Songs about 0.095,0.067).
- `idb ui key --command 29` can deliver a plain z together with Cmd+Z, so one keypress may undo two steps; count undo steps from the saved JSON, not from keypresses.
- Songs row drag-out (J19) cannot be lifted on the simulator: every idb or devicehubctl hold, fast or slow, opens the row's context menu instead; mark J19 drag and drop probes blocked there. After a context menu or swipe state, an idb tap on blank space may not dismiss it; screenshot before the next gesture.
- Grid copy text format (J20): rows joined by newline, cells by tab, `.` empty, `OFF` note-off, an effect mark as a suffix (copy writes the arrow glyph shown in the cell, such as `C5↗`; paste also accepts `~`); only sharps are accepted. `idb ui text` cannot type tabs, newlines or non-ASCII, and the title field turns newlines into spaces, so multi-line or tab payloads need another pasteboard route. In shells here `sed -i` may be blocked; edit files with python.
- SIM-A swipe actions: `devicehubctl <UDID> drag 0.85 <y> 0.2 <y>` on a Songs row reveals Share and Delete, then `devicehubctl <UDID> tap "Delete"` by label (a touch on the red button can miss). `xcrun simctl pbcopy` does not reach SIM-A's pasteboard either; type text with `devicehubctl type` instead.
- A fresh install is not an empty library: on first launch the app seeds the bundled sample songs (`sample-*.chipsong` in Chiptune.app: Sky Arcade, Rainy Waltz, Tower Climb) next to the starter First Loop, with fixed UUIDs. Earlier notes calling them leftovers were wrong (2026-12-08). An import by `simctl openurl` lands about 6-8 s after the command on SIM-A; wait 8 s before judging the result.
- BugHunt-iPhone-A (iOS 26.5 SE): `idb ui tap` and the ios-simulator MCP `ui_tap` fail with "dtuhidd connection ... has been invalidated" (seen 2026-12-08, persists after a simctl shutdown/boot), and `idb ui describe-point` times out. `devicehubctl <UDID> tap <label>`, `touch <fx> <fy> [secs]` and `drag` work there; use them on SIM-A. Whether `idb ui key` works there is untested. BugHunt-iPhone-B (iOS 27.0) showed the same idb tap failure after a reboot on 2026-12-08; Cause: an idb_companion started before the simulator's reboot keeps a dead HID connection. Fix: kill that UDID's `idb_companion --udid <UDID>` process by PID (only if this session started it), then `idb connect <UDID>`; taps and keys work again (restored on SIM-B 2026-12-08 18:20). Otherwise fall back to devicehubctl.
- `devicehubctl <UDID> type "<text>"` types into a focused field through the on-screen keyboard, so rename, title and BPM entry are drivable without idb. `devicehubctl tap`/`longpress` fail with a `Label#n` list when several elements share a name. Edit, Done and Close nav-bar buttons are absent from its `tree`; touch them. Duo-only devicehubctl caveats: APPMAP-duo.md.
- `devicehubctl tap "Cancel export"` finds nothing (the tree lists "Exporting video"); touch the red button instead. A starter-song video renders in about 3 s, shorter than devicehubctl's press latency; use the long_render fixture for anything mid-render.
- The StoreKit rating prompt ("Enjoying Chiptune?") can appear after an export and hides the `devicehubctl tree` until dismissed with Not Now. Close in the Songs and Arrangement sheets is not in the tree; touch it.
- `devicehubctl tree` does not export accessibility traits (isSelected), custom actions (track header Move left/right, pattern chip actions, a List row's onDelete Delete) or UIKit edit-control chrome (red delete minus, reorder grip), and shows adjustable elements (PlainStepper repeats, sliders) with value nan or null. Absence from the tree is not absence for VoiceOver; check the source for the trait, action or value before filing an accessibility candidate.
- The tempo alert opens with `devicehubctl tap "BPM"`. The pattern chip menu's Rename item is not in the tree; touch it.
- The starter song has one pattern (A), so the last-pattern state needs no fixture. `New song` in the Songs Add menu may be missing from the tree; touch it.
- Never use SimulatorKit's legacy IndigoHID touch messages; one crashed backboardd in the simulator.

- First `simctl launch` on a freshly booted sim can hang indefinitely (seen on SIM-B); shutdown and reboot fixes it. macOS has no `timeout` binary, so background the call. Screenshot-verify the frontmost app after launch.
- Earlier workers leave imported test songs and edited starter songs behind. Start each finder from the clean-state reset above (starter song) or from the seeded five-song library, and say which in the prompt; never rely on a leftover song as a fixture.
- Act and look in one shell call: `idb ui tap --udid <UDID> <x> <y>; sleep 1; xcrun simctl io <UDID> screenshot <orig>.png; sips -Z 750 <orig>.png --out <view>.png`. The MCP screenshot tool only writes a file, so separate tap, screenshot, downscale and view calls cost four tool calls per interaction.
- `ui_swipe` may do nothing for drags; use a slow `idb ui swipe --duration 0.5` or longer. Wait about 2 s after a sheet dismissal before the next tap. Closing the export share sheet with its X re-raises the Export panel at compact width; at regular width it stays closed. On a build where the Export popover comes back, a tap outside it only dismisses it: look for the popover in the screenshot before calling a tap swallowed, and take the screenshot after a 1-2 s wait (idb tap calls can take several seconds to return).
- Tap coordinates are per device. Never reuse coordinates from another simulator (iPad mini, 13-inch iPad Pro, or any iPhone); locate the control on the assigned sim.
- Pass `ui_find_element` search terms as a JSON array of quoted strings; a bare word fails validation.
- Landscape on this machine: no rotate command exists, so build a scratch landscape-only variant from `git archive <commit>` (in its Info.plist set `UISupportedInterfaceOrientations~ipad` to the two landscape values and `UIRequiresFullScreen` YES) into its own `build/` folder; screenshots of it come out sideways and must be rotated back with `sips -r`. In that landscape-only build on the iPad mini, idb taps are not in accessibility-frame space: convert a frame point (x, y) to an input point (x/1.523, (y+484)/1.523) and check with describe-point.
- Under heavy host load (two fixers building plus other sessions' simulators; load average near 1000) `simctl openurl`, `launch` and `io screenshot` can hang past 120 s and idb returns "No translation object returned for simulator". Do not run simulator finders while fixers do cold builds; check `uptime` first.
- `xcrun simctl terminate` exits 1 when the app is not running and breaks a `&&` chain; follow it with `;`.
- The harness blocks a leading `sleep N; cmd` longer than a couple of seconds; keep waits short and inside the act-and-look call.
- Typing into the song title field can trigger autocorrect ("Zq" became "Zach"); use sentinel names that are real words or check the committed text.
- Undo and Redo are absent from the accessibility tree while a sheet is open; close the sheet before looking them up.
- zsh treats a bare `==` in `echo` as a command; avoid it in scripts.
- The in-app song-menu footer build stamp shows the HEAD at build time, which is the previous commit when a build is made before committing, and CFBundleVersion is the same for every local build. Neither proves build identity; use the app path and its mtime.
- `-NSDoubleLocalizedStrings YES` doubles whole format strings, so one-argument formats show leaked fragments (lld, @) in the BPM and STEPS readouts, Export summary and ARR rows. This is a property of the pseudo-locale, not an app defect (round-3 #6); only clipping, wrapping and lost tap targets under that condition are findings.
- `idb` is not on PATH inside scripts: use the full path from `which idb` or the pyenv shim path, or the first run of every script silently no-ops.
- A real RTL layout needs `-NSForceRightToLeftWritingDirection YES`; `-AppleLanguages "(ar)" -AppleLocale ar_SA` alone leaves the app LTR (no Arabic localization), so RTL is unsupported for real users.
- The accessibility walker renders a Stepper as two Buttons, reports a dimmed bound button as enabled, and shows Volume and Decay slider values as null; ui_find_element on the visible label is the cross-check. The pattern chip menu opens with `idb ui tap --duration 1.0` on a chip and its actions are also exposed as accessibility custom actions.
- A verification build must come from `git archive <commit>` into a scratch directory under `build/`, then `xcodegen generate` and `xcodebuild` with its own `-derivedDataPath`; a build from the working tree can include another agent's uncommitted edits.
- A simulator whose preferences daemon has wedged logs `Couldn't write values … Path not accessible` and floods `Couldn't read values … com.apple.assistant.support … Unable to determine access`; focusing any text field then pins the app at 70-90% CPU in `UIDictationController` and the accessibility tree comes back empty. It is a simulator fault (it reproduces on older builds). `xcrun simctl shutdown` then `boot` clears it. Turning dictation off on a simulator (`xcrun simctl spawn <UDID> defaults write com.apple.assistant.support "Dictation Enabled" -bool false`) avoids it.
