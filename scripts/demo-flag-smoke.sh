#!/bin/bash
# Smoke-test every DEBUG demo route: launch it, wait, confirm the app is still alive and
# actually rendered something. A flag that crashes or falls through to Today is worse
# than no flag — it looks like a broken build in front of a judge.
B=com.puffley.Puffley
D="${DEVICE:-$(xcrun simctl list devices booted | grep -oE '[0-9A-F-]{36}' | head -1)}"
[ -z "$D" ] && { echo "No booted simulator." >&2; exit 1; }
S="${OUT:-$PWD/.demo-flags}"
mkdir -p "$S"; rm -f "$S"/*.png

check() {
  local name="$1"; shift
  xcrun simctl terminate "$D" "$B" >/dev/null 2>&1 || true
  if ! xcrun simctl launch "$D" "$B" "$@" >/dev/null 2>&1; then
    echo "LAUNCH-FAILED  $name"; return
  fi
  sleep 5
  xcrun simctl io "$D" screenshot "$S/$name.png" >/dev/null 2>&1
  # Alive? A crashed app is not in the running list.
  if xcrun simctl spawn "$D" launchctl list 2>/dev/null | grep -qi puffley; then
    local size
    size=$(stat -f%z "$S/$name.png" 2>/dev/null || echo 0)
    echo "ok  ($((size/1000))KB)  $name"
  else
    echo "CRASHED        $name"
  fi
}

check "actionCraving"      -actionCraving
check "cravingPhase-run"   -cravingPhase running
check "cravingPhase-out"   -cravingPhase outcome
check "cravingPhase-esc"   -cravingPhase escalation
check "cravingPhase-talk"  -cravingPhase talkItThrough
check "clinic-consent"     -clinicConsultation -clinicStage consent
check "clinic-clarify"     -clinicConsultation -clinicStage clarify
check "clinic-review"      -clinicConsultation -clinicStage review
check "clinic-unattrib"    -clinicConsultation -clinicStage unattributed
check "clinic-verify"      -clinicConsultation -clinicStage verify
check "clinic-approve"     -clinicConsultation -clinicStage approve
check "clinic-active"      -clinicConsultation -clinicStage active
check "clinic-handoff"     -clinicConsultation -clinicStage handoff
check "startTabLearn"      -startTabLearn
check "startTabPrepare"    -startTabPrepare
check "showSettings"       -showSettings
check "showReflection"     -showReflection
check "showBaseline"       -showBaseline
check "cessationSupport"   -cessationSupport
check "personalPatterns"   -personalPatterns
check "cravingReplay"      -cravingReplay
check "replayLapse"        -cravingReplayLapse
check "replaySparse"       -cravingReplaySparse
check "replayCrisis"       -cravingReplayCrisis
check "whatsDifferent"     -whatsDifferent
check "sharedWindowCard"   -sharedWindowCard
check "goalMode-quit"      -goalMode quitByDate
check "prepareStage-trust" -prepareStage trusted -startTabPrepare
check "onboardingStep"     -onboardingStep 1
check "freshOnboarding"    -freshOnboarding
check "agentSaved"         -agentSaved
check "agentLeavingWork"   -agentLeavingWork
check "loopEpisode"        -loopEpisode
check "todayStatus"        -todayStatus
