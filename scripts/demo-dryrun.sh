#!/bin/bash
# Walk the demo script's exact command sequence, screenshot every beat, and time it.
#
# The point is to catch the two failures a written script cannot: a beat that shows the
# wrong screen, and a beat that takes longer than its slot. Both have already happened
# here — the payoff beat was documented without the step that activates the plan, so it
# would have shown an unattributed craving screen, and the live read takes ~23s against
# a 60-second total.
#
# Run it after ANY change to the demo flags, and once on the morning of.
set -euo pipefail
cd "$(dirname "$0")/.."

BUNDLE=com.puffley.Puffley
DEVICE="${DEVICE:-$(xcrun simctl list devices booted | grep -oE '[0-9A-F-]{36}' | head -1)}"
[ -z "$DEVICE" ] && { echo "No booted simulator." >&2; exit 1; }
OUT="${OUT:-$PWD/.demo-dryrun}"
mkdir -p "$OUT"; rm -f "$OUT"/*.png

shot()     { xcrun simctl io "$DEVICE" screenshot "$OUT/$1.png" >/dev/null 2>&1; }
relaunch() { xcrun simctl terminate "$DEVICE" "$BUNDLE" >/dev/null 2>&1 || true
             xcrun simctl launch "$DEVICE" "$BUNDLE" "$@" >/dev/null 2>&1; }

echo "Beat 1 — the consultation"
relaunch -clinicConsultation -clinicStage review; sleep 4; shot 1-review

echo "Beat 2 — the refusal (same screen, scrolled by hand on the day)"

echo "Beat 3 — activate the plan FIRST, then the craving"
# Without this the craving screen carries no clinician attribution and the payoff line
# — "Dr Chen asked Puffley to offer this" — simply is not there.
relaunch -clinicConsultation -clinicStage active; sleep 4; shot 2-plan-active
relaunch -actionCraving;                          sleep 4; shot 3-craving

echo "Beat 4 — why not just a rule (LIVE Claude; the only unscripted latency)"
t0=$(date +%s)
relaunch -agentRuleCompare; sleep 2; shot 4-rule-waiting

# Poll for the resolved state rather than sleeping a fixed span — a fixed sleep reports
# its own duration, not the app's, which is how this beat was mis-measured as 24s when
# it had actually landed at 8s. The "Got it" button only exists once the read is in, so
# its appearance is the signal.
resolved=""
for _ in $(seq 1 40); do
  sleep 1
  xcrun simctl io "$DEVICE" screenshot "$OUT/5-rule-resolved.png" >/dev/null 2>&1
  # A resolved card carries several more lines of text than the waiting one, so the PNG
  # is markedly larger: measured at ~228 KB waiting against ~365 KB resolved. 300 KB
  # sits in the gap with room on both sides.
  if [ "$(stat -f%z "$OUT/5-rule-resolved.png" 2>/dev/null || echo 0)" -gt 300000 ]; then
    resolved=$(( $(date +%s) - t0 )); break
  fi
done
echo "  waiting state at 2s, resolved by ${resolved:-">40"}s"

echo "Beat 5 — close on the Passport"
relaunch -startTabLearn; sleep 4; shot 6-learn

echo
echo "Screenshots in $OUT — check by eye, in order:"
echo "  3-craving.png   MUST say \"Dr Amara Chen asked Puffley to offer this\""
echo "  4-rule-waiting  MUST show the rule card and \"Reading today against…\""
echo "  5-rule-resolved MUST show a real read, no spinner"
echo "  6-learn.png     MUST include the \"Dr Amara Chen agreed — 5 a day\" row"
ls "$OUT"/*.png | wc -l | xargs echo "captured:"
