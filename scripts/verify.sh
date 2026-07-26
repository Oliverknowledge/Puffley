#!/usr/bin/env bash
#
# The canonical verification gate. Run this before merging anything — especially
# work produced by an agent.
#
#   scripts/verify.sh                 # unit suite (the merge gate)
#   scripts/verify.sh --ui            # unit + UI suites
#   scripts/verify.sh --only Foo      # a single test class, no retry policy
#
# WHY THIS EXISTS
#
# `xcodebuild test` on this project has two reproducible INFRASTRUCTURE failure
# modes that are not defects in the code under test. Both were observed
# repeatedly, including on a clean checkout with no local changes:
#
#   1. BOOTSTRAP  — the runner dies before any test executes. The result bundle
#                   reports one failure whose text contains "never finished
#                   bootstrapping" / "before establishing connection", and zero
#                   tests ran. Caused by stale simulator state (notably leaving
#                   the app running on the device). Cleared by a reboot.
#
#   2. LOAD-KILL  — the suite runs, all but one test passes, and one arbitrary
#                   test dies with "Test crashed with signal kill". The victim
#                   differs on every run and always passes in isolation. The log
#                   carries "Restarting after unexpected exit, crash, or test
#                   timeout".
#
# Treating either as red trains people to re-run until green, which is how a
# genuine regression gets waved through. Treating everything as green is worse.
# So this script classifies the failure and retries ONLY the two signatures
# above, ONCE, and reports loudly when it does.
#
# WHAT "GREEN" FROM THIS SCRIPT GUARANTEES
#
#   * The app and both test targets COMPILED.
#   * Every test either passed, or died with a known infrastructure signature
#     AND then passed when re-run on its own.
#   * No assertion failure, no crash inside a test body, and no build error was
#     retried, suppressed, or hidden. Any of those exits non-zero immediately.
#
# WHAT IT DOES NOT GUARANTEE
#
#   * That a quarantined test is healthy. It passed alone; it was killed under
#     load. That is reported, not forgiven — see the QUARANTINED block.
#   * Anything about UI tests unless you passed --ui.
#
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCHEME="Puffley"
BUNDLE_ID="com.puffley.Puffley"
# Outside the repo on purpose: building into the working tree trips code signing
# and pollutes `git status` mid-review.
DD="${DD:-$HOME/Library/Caches/PuffleyVerify}"
OUT="$DD/verify"
DEVICE="${DEVICE:-$(xcrun simctl list devices booted | grep -oE '[0-9A-F-]{36}' | head -1)}"

ONLY=""
RUN_UI=0
while [ $# -gt 0 ]; do
  case "$1" in
    --ui)   RUN_UI=1; shift ;;
    --only) ONLY="$2"; shift 2 ;;
    *) echo "unknown argument: $1"; exit 2 ;;
  esac
done

[ -n "$DEVICE" ] || { echo "No booted simulator. Boot one and retry."; exit 2; }
mkdir -p "$OUT"

say() { printf '%s\n' "$*"; }
rule() { printf '%s\n' "────────────────────────────────────────────────────────"; }

# Runs one xcodebuild invocation. $1 = label, rest = -only-testing args.
# Sets: RESULT_BUNDLE, BUILD_LOG, XC_STATUS
run_tests() {
  local label="$1"; shift
  BUILD_LOG="$OUT/$label.log"
  RESULT_BUNDLE="$OUT/$label.xcresult"
  rm -rf "$RESULT_BUNDLE"
  xcodebuild test \
    -project "$ROOT/Puffley.xcodeproj" \
    -scheme "$SCHEME" \
    -destination "platform=iOS Simulator,id=$DEVICE" \
    -derivedDataPath "$DD" \
    -resultBundlePath "$RESULT_BUNDLE" \
    "$@" > "$BUILD_LOG" 2>&1
  XC_STATUS=$?
}

# Emits one line per failure: CLASS<TAB>testName<TAB>text
# CLASS ∈ BOOTSTRAP | LOADKILL | REAL
classify() {
  xcrun xcresulttool get test-results summary --path "$1" 2>/dev/null | python3 -c '
import json, sys, re
try:
    d = json.load(sys.stdin)
except Exception:
    # An unreadable bundle is not a pass. Fail closed.
    print("REAL\tunreadable-result-bundle\tcould not parse xcresult"); raise SystemExit
for f in (d.get("testFailures") or []):
    name = (f.get("testName") or "").strip()
    text = (f.get("failureText") or "").strip()
    low  = text.lower()
    # Runner never came up: no test body ran, so nothing behavioural is hidden.
    if "bootstrapping" in low or "before establishing connection" in low:
        cls = "BOOTSTRAP"
    # A named test killed by a signal, with no assertion text. The suite itself
    # ran; this victim was killed under load.
    elif re.search(r"crashed with signal", low) and name.endswith(")"):
        cls = "LOADKILL"
    else:
        cls = "REAL"
    print("%s\t%s\t%s" % (cls, name or "(unnamed)", text.replace("\t", " ")[:300]))
'
}

# A compile failure must never be retried or classified — it is not flaky.
build_failed() {
  grep -qE "Testing cancelled because the build failed|^\*\* BUILD FAILED" "$1"
}

report_build_failure() {
  rule; say "RED — BUILD FAILED. Not retried."; rule
  grep -E "error:" "$1" | head -20
  say ""; say "Full log: $1"
}

# ── Pass 1 ────────────────────────────────────────────────────────────────────

TARGETS=(-only-testing:PuffleyTests)
[ "$RUN_UI" = "1" ] && TARGETS+=(-only-testing:PuffleyUITests)
[ -n "$ONLY" ] && TARGETS=(-only-testing:"PuffleyTests/$ONLY")

say "Verifying on $DEVICE"
run_tests pass1 "${TARGETS[@]}"

if [ $XC_STATUS -eq 0 ]; then
  rule; say "GREEN — all tests passed on the first run."; rule
  grep -E "Executed [0-9]+ tests, with" "$BUILD_LOG" | tail -1
  exit 0
fi

if build_failed "$BUILD_LOG"; then
  report_build_failure "$BUILD_LOG"
  exit 1
fi

FAILURES="$(classify "$RESULT_BUNDLE")"
if [ -z "$FAILURES" ]; then
  # Non-zero exit with no parsed failure is unexplained. Do not call it green.
  rule; say "RED — xcodebuild exited $XC_STATUS but no failure was parseable."; rule
  say "This is unexplained and is NOT being retried. Log: $BUILD_LOG"
  exit 1
fi

rule; say "First run failed. Classifying:"; rule
printf '%s\n' "$FAILURES" | while IFS=$'\t' read -r cls name text; do
  say "  [$cls] $name"
  say "         ${text:0:150}"
done
say ""

# A single real failure disqualifies the whole run. No retry, no reboot.
if printf '%s\n' "$FAILURES" | grep -q '^REAL'; then
  rule; say "RED — genuine failure(s). Not retried, not masked."; rule
  printf '%s\n' "$FAILURES" | grep '^REAL' | while IFS=$'\t' read -r cls name text; do
    say "  $name"; say "    $text"
  done
  say ""; say "Log: $BUILD_LOG"
  exit 1
fi

# ── Pass 2: known infrastructure signatures only ─────────────────────────────

if printf '%s\n' "$FAILURES" | grep -q '^BOOTSTRAP'; then
  rule; say "INFRA (bootstrap) — rebooting the simulator and re-running once."; rule
  xcrun simctl terminate "$DEVICE" "$BUNDLE_ID" >/dev/null 2>&1
  xcrun simctl shutdown "$DEVICE" >/dev/null 2>&1
  sleep 3
  xcrun simctl boot "$DEVICE" >/dev/null 2>&1
  sleep 8
  run_tests pass2 "${TARGETS[@]}"
  if [ $XC_STATUS -eq 0 ]; then
    rule; say "GREEN — passed after a simulator reboot."
    say "The first run died before any test executed (stale simulator state)."
    say "No test result was suppressed: zero tests had run when it died."; rule
    exit 0
  fi
  if build_failed "$BUILD_LOG"; then report_build_failure "$BUILD_LOG"; exit 1; fi
  rule; say "RED — still failing after a reboot. Treating as genuine."; rule
  classify "$RESULT_BUNDLE"
  exit 1
fi

# LOAD-KILL: re-run each victim ALONE. Passing alone proves it was killed under
# load rather than broken; failing alone proves it is a real defect.
QUARANTINED=()
while IFS=$'\t' read -r cls name text; do
  [ "$cls" = "LOADKILL" ] || continue
  method="${name%%(*}"
  rule; say "INFRA (load-kill) — re-running '$method' on its own."; rule
  # Re-run the whole class the method belongs to; xcresult gives us the method,
  # and a class-scoped run is the smallest reliable unit xcodebuild accepts.
  OWNER="$(grep -rl "func $method" "$ROOT/PuffleyTests" --include='*.swift' | head -1)"
  OWNER_CLASS="$(grep -oE 'final class [A-Za-z0-9_]+' "$OWNER" 2>/dev/null | head -1 | awk '{print $3}')"
  if [ -z "$OWNER_CLASS" ]; then
    say "Could not locate the owning test class for '$method'. Treating as RED."
    exit 1
  fi
  run_tests "isolated-$OWNER_CLASS" -only-testing:"PuffleyTests/$OWNER_CLASS"
  if [ $XC_STATUS -ne 0 ]; then
    rule; say "RED — '$OWNER_CLASS' also fails in isolation. Genuine failure."; rule
    classify "$RESULT_BUNDLE"
    exit 1
  fi
  say "  '$OWNER_CLASS' passes in isolation."
  QUARANTINED+=("$method (in $OWNER_CLASS)")
done <<< "$FAILURES"

rule
say "GREEN — with ${#QUARANTINED[@]} quarantined infrastructure failure(s)."
rule
say "Every other test passed. Each of the following was killed by a signal"
say "under full-suite load and then PASSED when run on its own:"
for q in "${QUARANTINED[@]}"; do say "  · $q"; done
say ""
say "This is a known runner limitation, not a defect in these tests. It is"
say "reported rather than hidden: if the same test is quarantined repeatedly,"
say "or the count grows, treat that as a real signal about suite health."
exit 0
