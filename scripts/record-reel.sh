#!/bin/bash
# Film the app being used, and turn it into the README's GIF.
#
# `simctl` can screenshot but cannot tap, so the taps come from DemoReelUITest, which
# exists to be filmed: it drives real controls at a readable pace. This script records
# the screen while that test runs, then cuts the three beats together.
#
# Encoding is a two-pass palette job. GIF is capped at 256 colours, and Puffley's
# screens are mostly soft off-white gradients — exactly what a generic palette wrecks,
# banding the background into visible steps. Generating a palette from these frames and
# dithering against it is the difference between "clean product shot" and "1998".
set -euo pipefail
cd "$(dirname "$0")/.."

DEVICE="${DEVICE:-$(xcrun simctl list devices booted | grep -oE '[0-9A-F-]{36}' | head -1)}"
[ -z "$DEVICE" ] && { echo "No booted simulator." >&2; exit 1; }

OUT="${OUT:-$PWD/.demo-reel}"
mkdir -p "$OUT"
# Address the simulator by UDID, never by name: several installed runtimes share a
# device name, and a name-only destination is ambiguous enough that xcodebuild declines
# to build at all and merely prints the candidate list.
DEST="id=$DEVICE"

# One beat per test: each gets its own recording, so a slow launch in one cannot push
# the others out of frame. Cheap to re-shoot a single beat this way, too.
beats=(testReelConsultationReview testReelCravingCarriesThePlan testReelTodayAndCloud)

# Filming is skippable: the cut is what gets iterated on, and re-shooting three clips
# to try a different trim point wastes two minutes per attempt.
if [ "${SKIP_FILMING:-0}" != "1" ]; then
for beat in "${beats[@]}"; do
  echo "Filming $beat"
  xcrun simctl io "$DEVICE" recordVideo --codec h264 --force "$OUT/$beat.mov" &
  REC=$!
  sleep 1.5   # let the recorder actually start before the app appears

  xcrun xcodebuild test-without-building \
    -project Puffley.xcodeproj -scheme Puffley -destination "$DEST" \
    -only-testing:"PuffleyUITests/DemoReelUITest/$beat" >/dev/null 2>&1 || true

  sleep 1.0   # hold the last frame so the cut doesn't clip it
  kill -INT $REC 2>/dev/null || true
  wait $REC 2>/dev/null || true
done
fi

echo "Encoding"
# Cut to the four windows where the app is actually on screen.
#
# Every clip opens on the springboard while the runner installs and launches, and the
# craving beat returns to it mid-clip when the primed app is terminated so the plan can
# be re-read from disk. Those gaps are the reason this is an explicit window list
# rather than a single head trim: concatenating the raw clips would put ten seconds of
# iOS home screen inside a fifteen-second product reel.
#
# Windows were read off contact sheets of the actual footage
# (`ffmpeg -vf fps=1/2,tile=`), not guessed — re-derive them after any pacing change.
#
#   0  review    10.6→15.4  the draft, and its quotes
#   1  active      6.6→9.4  the plan goes live
#   1  craving   12.6→16.4  the payoff: her sentence, at the moment
#   2  today      6.2→17.4  the cloud gaining weight, at 1.9x
#
# The ramp is the one segment sped up: it is legible faster than it is interesting, and
# 1.9x is what makes it read as one continuous fill instead of four separate numbers.
#
# Input 1 is `split` before being trimmed twice. A filter input is a single stream, so
# consuming it with one `trim` leaves the second nothing to read and the beat silently
# vanishes from the cut — which is exactly what happened to "the plan is active".
FILTER="[1:v]split=2[p][q];
        [0:v]trim=10.6:15.4,setpts=PTS-STARTPTS[a];
        [p]trim=6.6:9.4,setpts=PTS-STARTPTS[b];
        [q]trim=12.6:16.4,setpts=PTS-STARTPTS[c];
        [2:v]trim=6.2:17.4,setpts=(PTS-STARTPTS)/1.9[d];
        [a][b][c][d]concat=n=4:v=1:a=0,fps=12,scale=420:-2:flags=lanczos[out]"
# scale height is -2, not -1: h264 requires even dimensions, and this aspect ratio
# rounds to an odd 913, which makes libx264 refuse to open the encoder at all.

ffmpeg -y -loglevel error \
  -i "$OUT/${beats[0]}.mov" -i "$OUT/${beats[1]}.mov" -i "$OUT/${beats[2]}.mov" \
  -filter_complex "$FILTER" -map "[out]" "$OUT/reel.mp4"

ffmpeg -y -loglevel error -i "$OUT/reel.mp4" \
  -vf "palettegen=stats_mode=diff" "$OUT/palette.png"

ffmpeg -y -loglevel error -i "$OUT/reel.mp4" -i "$OUT/palette.png" \
  -lavfi "paletteuse=dither=bayer:bayer_scale=3:diff_mode=rectangle" \
  -loop 0 "$OUT/reel.gif"

mkdir -p docs/media
cp "$OUT/reel.gif" docs/media/puffley-flow.gif
echo "→ docs/media/puffley-flow.gif ($(du -h docs/media/puffley-flow.gif | cut -f1))"
