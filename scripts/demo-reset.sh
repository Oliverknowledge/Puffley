#!/bin/bash
# Put the simulator into a known-good demo state, and warm the model.
#
# Two things this exists to prevent, both of which have actually happened:
#
#   1. **A poisoned opening frame.** DemoDataSeeder is idempotent per install, so it
#      never re-seeds — but every `+1`/`+5` tap from a rehearsal persists. After a few
#      run-throughs Today opens on "16 over today's limit" under a heavy grey cloud,
#      which is the worst possible first impression for a cessation app. Only a
#      reinstall clears it.
#
#   2. **A cold model on the first live call.** The proxy's Claude reads take 6–16s
#      warm; the first call after idle is worse. Fire a throwaway request first and
#      demo the second one.
#
# Usage:  ./scripts/demo-reset.sh              (reset + warm, land on Today)
#         ./scripts/demo-reset.sh -startTabLearn   (…and open a specific screen)
set -euo pipefail
cd "$(dirname "$0")/.."

BUNDLE=com.puffley.Puffley
DEVICE="${DEVICE:-$(xcrun simctl list devices booted | grep -oE '[0-9A-F-]{36}' | head -1)}"
[ -z "$DEVICE" ] && { echo "No booted simulator. Boot one first." >&2; exit 1; }

# Always build. `xcodebuild` is incremental, so this costs seconds when nothing changed
# and is the only way to be sure the app on the simulator is the code in the tree.
#
# The previous version reused whatever Puffley.app it could find and only built when it
# found none — which handed over a build from half an hour earlier, missing the last four
# commits, while printing "Ready". A demo script that silently installs stale code is
# worse than one that has no opinion about building at all.
if [ -z "${APP:-}" ]; then
  echo "Building (incremental — seconds if nothing changed)…"
  xcodebuild build -scheme Puffley -destination "id=$DEVICE" -configuration Debug -quiet \
    || { echo "Build failed. Fix that first." >&2; exit 1; }
  APP="$(find ~/Library/Developer/Xcode/DerivedData -name Puffley.app -path "*Debug-iphonesimulator*" -print0 2>/dev/null \
        | xargs -0 ls -td 2>/dev/null | head -1)"
fi
[ -n "$APP" ] && [ -d "$APP" ] || { echo "No Puffley.app after building. Check the scheme." >&2; exit 1; }

# State plainly how old the binary is against the last commit, so "Ready" can never again
# mean "ready with yesterday's code".
BUILT_AT="$(stat -f '%Sm' -t '%H:%M:%S' "$APP/Puffley" 2>/dev/null || echo '?')"
COMMIT_AT="$(git log -1 --format='%cd' --date=format:'%H:%M:%S' 2>/dev/null || echo '?')"
echo "Binary : built $BUILT_AT   (last commit $COMMIT_AT)"

echo "Device : $DEVICE"
echo "App    : $APP"

# Accessibility text size can be left contaminated by a screenshot run, and it silently
# breaks layout tests and demo framing alike.
xcrun simctl ui "$DEVICE" content_size medium 2>/dev/null || true
xcrun simctl status_bar "$DEVICE" override --time "9:41" --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3 2>/dev/null || true

echo "Wiping the app (this is the only way to clear rehearsal taps)…"
xcrun simctl terminate "$DEVICE" "$BUNDLE" 2>/dev/null || true
xcrun simctl uninstall "$DEVICE" "$BUNDLE" 2>/dev/null || true
xcrun simctl install "$DEVICE" "$APP"

# Pre-grant every permission the demo can touch. A fresh install pops the microphone
# prompt as soon as Prepare appears, and a system modal landing mid-demo is both dead
# time and a lost sentence. Granting up front is exactly what a returning user's device
# looks like, so nothing is being faked — only the first-run prompt is skipped.
for SERVICE in microphone location location-always camera notifications; do
  xcrun simctl privacy "$DEVICE" grant "$SERVICE" "$BUNDLE" 2>/dev/null || true
done

# Warm the deployed model so the first *demoed* call is not the first call.
SECRET="$(sed -n 's/^PUFFLEY_PROXY_SECRET *= *//p' Config/Secrets.xcconfig 2>/dev/null | tr -d ' \r')"
if [ -n "$SECRET" ]; then
  echo "Warming the proxy…"
  curl -s -m 60 -o /dev/null -X POST https://puffley-proxy.puffley-ogs.workers.dev/v1/agent \
    -H 'content-type: application/json' -H "x-puffley-key: $SECRET" \
    -d '{"signal":"leftSavedWorkRegion","placeLabel":"work","localHour":17,"weekday":3,
         "priorCravingsInContext":6,"preparation":"prepared",
         "evidence":[{"id":"e1","descriptor":"stressful","outcome":"resisted","hourBucket":"afternoon","weekdayKind":"weekday"}]}' \
    && echo "  proxy warm" || echo "  WARNING: warm-up failed — check the network before demoing"
else
  echo "  WARNING: no Config/Secrets.xcconfig — live Claude will fail closed to SAMPLE"
fi

echo "Launching…"
xcrun simctl launch "$DEVICE" "$BUNDLE" "$@" >/dev/null
echo
echo "Ready. Today should read ~25 puffs left under a light cloud."
echo "If it says anything is over the limit, this script did not run — rerun it."
