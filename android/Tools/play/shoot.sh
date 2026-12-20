#!/bin/bash
# Capture the Play Store screenshots from a booted emulator or a phone.
#
#   android/Tools/play/shoot.sh <serial> phone|tablet [WxH]
#
# Seeds the same songs the iOS shoot uses (AppStore/make_song.py) into a
# freshly cleared debug install, then opens each screen through the debug-only
# ScreenshotMode extras. Output goes to the raw capture folders
# android/screenshots/phone/ or android/screenshots/tablet/. `shots play`
# (shots.yaml) copies the phone set into the fastlane supply layout; captures
# never go straight into the Play folder, which shots play rewrites.
#
# WxH overrides the display size for the run (`wm size`) so the shots meet
# Play's aspect rules: a phone's long side at most twice the short, a tablet
# 16:9 for the large-screen listing. Defaults: phone 1080x2160, tablet
# 2560x1440. The density goes with it (a 467 dp wide phone, a 1707 dp wide
# tablet), so the layout is the same whatever device runs the shoot. Size,
# density and rotation are put back at the end.
#
# The display is set TOP + BOTTOM pixels taller and those strips are cropped
# off: they hold the status bar, a phone's notch and the navigation bar.
#
# On a phone that has the Play build, set PKG and APK to a debug build with its
# own application id (an init script with applicationIdSuffix): the script
# clears the data of the package it shoots, and a debug APK can't replace the
# Play one.
#
# Every shot is in its own editor theme, written to the app's preferences
# before launch. 3-themes is a grid made from one capture per theme
# (AppStore/compose/themes_grid.py).
set -euo pipefail
SERIAL=$1 KIND=$2
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$HERE/../../.." && pwd)
ADB=${ADB:-$HOME/Library/Android/sdk/platform-tools/adb}
PKG=${PKG:-dev.individuation.chiptune}
ACTIVITY=$PKG/dev.individuation.chiptune.ui.MainActivity
APK=${APK:-$REPO/android/app/build/outputs/apk/debug/app-debug.apk}
PREFS=chiptune  # SharedPrefsKeyValueStore.FILE_NAME
PREFS_TMP=$(mktemp)
RAW=$REPO/android/screenshots
a() { "$ADB" -s "$SERIAL" "$@"; }

case $KIND in
  phone)  SIZE=${3:-1080x2160} OUT=$RAW/phone DENSITY=370 TOP=110 BOTTOM=140 HOLD="192 1210" STRIP="440 790" ;;
  tablet) SIZE=${3:-2560x1440} OUT=$RAW/tablet DENSITY=240 TOP=125 BOTTOM=130 HOLD="236 771" STRIP="360 420" ;;
  *) echo "kind is phone or tablet" >&2; exit 2 ;;
esac
# ONLY=effects shoots just the hold menu and keeps the rest of the set.
[ "${ONLY:-}" = effects ] || rm -rf "$OUT"
mkdir -p "$OUT"

a install -r "$APK" >/dev/null
a shell pm clear $PKG >/dev/null
ROTATE=$(a shell settings get system accelerometer_rotation)
USER_ROTATE=$(a shell settings get system user_rotation)
restore() {
  a shell am force-stop $PKG
  a shell wm size reset
  a shell wm density reset
  a shell am broadcast -a com.android.systemui.demo -e command exit >/dev/null
  # Right after a display reset the system can write auto-rotate back to what
  # it was during the shoot (seen on a Pixel 3 XL), so let it settle first.
  sleep 3
  a shell settings put system user_rotation "$USER_ROTATE"
  a shell settings put system accelerometer_rotation "$ROTATE"
  echo "auto-rotate back to $(a shell settings get system accelerometer_rotation) (was $ROTATE)"
}
trap restore EXIT
a shell wm size "${SIZE%x*}x$(( ${SIZE#*x} + TOP + BOTTOM ))"
a shell wm density "$DENSITY"
a shell settings put system accelerometer_rotation 0
a shell settings put system user_rotation 0

# A clean status bar: fixed time, full battery and signal, no notifications.
a shell settings put global sysui_demo_allowed 1
demo() { a shell am broadcast -a com.android.systemui.demo -e command "$@" >/dev/null; }
# Resizing the display can restart SystemUI, which drops demo mode, so it is
# re-entered before every shot rather than once.
clean_bar() {
  demo enter
  demo clock -e hhmm 0941
  demo battery -e level 100 -e plugged false
  demo network -e wifi show -e level 4
  demo network -e mobile hide
  demo notifications -e visible false
}
sleep 8

# Seed before the first launch, so the app never writes its "First Loop"
# starter and opens the newest seeded song.
SEED=$(mktemp -d)
python3 "$REPO/AppStore/make_song.py" "$SEED" >/dev/null
a shell run-as $PKG mkdir -p files/Songs
for f in "$SEED"/*.json; do
  b=$(basename "$f")
  a push "$f" /data/local/tmp/"$b" >/dev/null
  a shell "run-as $PKG cp /data/local/tmp/$b files/Songs/$b && rm /data/local/tmp/$b"
done
rm -rf "$SEED"

set_theme() {  # set_theme <theme id>: only that entry and the oscilloscopes (SCOPES=1 shows them), the rest says which song was open
  local file=shared_prefs/$PREFS.xml
  a shell "run-as $PKG sh -c 'mkdir -p shared_prefs; cat $file 2>/dev/null || true'" | python3 -c '
import re, sys
xml = sys.stdin.read()
if "</map>" not in xml:
    xml = "<?xml version=\x271.0\x27 encoding=\x27utf-8\x27 standalone=\x27yes\x27 ?>\n<map>\n</map>\n"
xml = re.sub(r"\s*<string name=\"editorTheme\">[^<]*</string>|\s*<int name=\"showsScopes\"[^>]*/>", "", xml)
print(xml.replace("</map>", "    <string name=\"editorTheme\">%s</string>\n    <int name=\"showsScopes\" value=\"%s\" />\n</map>" % (sys.argv[1], sys.argv[2])), end="")
' "$1" "${SCOPES:-0}" > "$PREFS_TMP"
  a shell "run-as $PKG sh -c 'cat > $file'" < "$PREFS_TMP"
}

open_app() {  # open_app <settle-seconds> <theme id> [extra key]
  local settle=$1 theme=$2 key=${3:-}
  # A phone's screen goes off between shots, and a dark screen captures black.
  a shell input keyevent KEYCODE_WAKEUP
  a shell wm dismiss-keyguard
  a shell am force-stop $PKG
  set_theme "$theme"
  if [ -n "$key" ]; then
    a shell am start -n "$ACTIVITY" --es "$key" YES >/dev/null
  else
    a shell am start -n "$ACTIVITY" >/dev/null
  fi
  # A cold start shows the animated splash for several seconds on an
  # emulator; a short sleep photographs the splash instead of the app.
  sleep "$settle"
  clean_bar
  sleep 1
}

snap() {  # snap <name>: capture whatever is on screen
  local name=$1
  a exec-out screencap -p > "$OUT/$name.png"
  # Play wants 24-bit PNGs; screencap writes RGBA.
  python3 -c 'import sys; from PIL import Image
f, top, bottom = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
im = Image.open(f).convert("RGB")
im.crop((0, top, im.width, im.height - bottom)).save(f)' "$OUT/$name.png" $TOP $BOTTOM
  echo "  $name $(sips -g pixelWidth -g pixelHeight "$OUT/$name.png" | awk '/pixel/{printf "%s ", $2}')"
}

shot() {  # shot <name> <settle-seconds> <theme id> [extra key]
  local name=$1; shift
  open_app "$@"
  snap "$name"
}

effects() {
  # Hold the Pulse 1 note on step 5 (HOLD, in screen pixels) for its effects menu.
  open_app 12 cosmos
  a shell input swipe $HOLD $HOLD 1200
  sleep 2
  snap 3-effects
}

echo "$KIND ($SIZE) -> $OUT"
[ "${ONLY:-}" = effects ] && { effects; exit 0; }
shot 1-grid 12 classic
open_app 12 lava shotPlaying
snap 2-playing
# The playhead lands on a different step each time: copy the best candidate
# (a lit row full of notes) over 2-playing.
mkdir -p "$OUT/playing" "$OUT/themes"
for i in 1 2 3 4 5 6; do snap "playing/$i"; done
for t in classic daybreak candy fairy peach prism arcade lava cosmos lagoon dusk; do
  shot "themes/$t" 8 "$t"
done
python3 "$REPO/AppStore/compose/themes_grid.py" "play-$KIND" "$OUT/themes" "$OUT/3-themes.png"
# Oscilloscopes on and playing, then a tap on their strip (STRIP) fills the
# screen. Copy the best candidate, every track drawing, over 3-scopes.
mkdir -p "$OUT/scopes"
SCOPES=1 open_app 12 prism shotPlaying
snap scopes/strip
a shell input tap $STRIP
sleep 2
for i in 1 2 3 4 5 6 7 8 9 10; do snap "scopes/$i"; done
cp "$OUT/scopes/1.png" "$OUT/3-scopes.png"
effects
if [ "$KIND" = tablet ]; then
  shot 3-arrangement 12 arcade shotArrangement
  shot 4-pattern 12 fairy shotPatternB
else
  shot 3-editor 12 candy shotEditor
  shot 4-arrangement 12 arcade shotArrangement
fi
shot 5-export 12 lagoon shotExport
shot 6-library 12 dusk shotLibrary
a shell am force-stop $PKG
