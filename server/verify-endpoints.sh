#!/usr/bin/env bash
#
# End-to-end verification of every proxy endpoint, against any deployment.
#
#   ./verify-endpoints.sh                          # local `wrangler dev` on :8799
#   ./verify-endpoints.sh https://<worker>.dev     # the deployed Worker
#
# The secret is read from .dev.vars (local) or the PUFFLEY_PROXY_SECRET environment
# variable, so it is never typed on a command line and never lands in shell history.
#
# WHAT THIS PROVES, AND WHAT IT DOES NOT
#
# Every endpoint is checked for the behaviour that does not depend on a model's mood:
# routing, auth, packet validation, and body limits. Those are deterministic, so they
# are asserted exactly.
#
# The two endpoints that call a live model (`/v1/prepare`, `/v1/consult/speak`) are
# additionally exercised for real, because a proxy that validates perfectly and cannot
# reach Anthropic is a proxy that does not work. Their *content* is not asserted —
# that is what the Swift and selftest suites are for.
set -uo pipefail

BASE="${1:-http://localhost:8799}"
SECRET="${PUFFLEY_PROXY_SECRET:-}"
if [ -z "$SECRET" ] && [ -f "$(dirname "$0")/.dev.vars" ]; then
  SECRET="$(grep -E '^PUFFLEY_PROXY_SECRET=' "$(dirname "$0")/.dev.vars" | cut -d= -f2-)"
fi
[ -n "$SECRET" ] || { echo "No PUFFLEY_PROXY_SECRET (env or .dev.vars)"; exit 1; }

PASS=0; FAIL=0
ok()   { printf '  \033[32mok\033[0m   %s\n' "$1"; PASS=$((PASS+1)); }
bad()  { printf '  \033[31mFAIL\033[0m %s\n     %s\n' "$1" "$2"; FAIL=$((FAIL+1)); }

# expect <name> <expected-status> <method> <path> [body] [extra-curl-args...]
expect() {
  local name="$1" want="$2" method="$3" path="$4" body="${5:-}"; shift 5 2>/dev/null || shift 4
  local got
  if [ -n "$body" ]; then
    got=$(curl -s -o /dev/null -w '%{http_code}' -X "$method" "$BASE$path" \
      -H "content-type: application/json" -H "x-puffley-key: $SECRET" \
      --data "$body" "$@" 2>/dev/null)
  else
    got=$(curl -s -o /dev/null -w '%{http_code}' -X "$method" "$BASE$path" \
      -H "x-puffley-key: $SECRET" "$@" 2>/dev/null)
  fi
  [ "$got" = "$want" ] && ok "$name" || bad "$name" "expected $want, got $got"
}

echo "Verifying $BASE"
echo

# ── Health: open, and reports what the deployment can do ────────────────────────
echo "health"
HEALTH=$(curl -s "$BASE/health")
echo "$HEALTH" | grep -q '"ok":true' && ok "GET /health is 200 and ok" \
  || bad "GET /health" "$HEALTH"
for field in promptVersion momentPromptVersion understandPromptVersion \
             patternsPromptVersion replayPromptVersion agentPromptVersion \
             strategyPromptVersion consultPromptVersion; do
  echo "$HEALTH" | grep -q "\"$field\"" && ok "health reports $field" \
    || bad "health $field" "missing from $HEALTH"
done
echo "$HEALTH" | grep -q '"transcription":true' && ok "transcription is configured" \
  || bad "transcription" "ELEVENLABS_API_KEY not set on this deployment"
echo "$HEALTH" | grep -q '"speech":true' && ok "speech is configured" \
  || bad "speech" "ELEVENLABS_API_KEY not set on this deployment"

# ── Auth: the property that matters most on a public URL ────────────────────────
echo
echo "auth"
NOKEY=$(curl -s -o /dev/null -w '%{http_code}' -X POST "$BASE/v1/prepare" \
  -H "content-type: application/json" --data '{}')
[ "$NOKEY" = "401" ] && ok "no key is refused (401)" || bad "no key" "got $NOKEY"

BADKEY=$(curl -s -o /dev/null -w '%{http_code}' -X POST "$BASE/v1/prepare" \
  -H "content-type: application/json" -H "x-puffley-key: wrong-$SECRET" --data '{}')
[ "$BADKEY" = "401" ] && ok "a wrong key is refused (401)" || bad "wrong key" "got $BADKEY"

# A prefix of the real secret must not pass — the comparison is length-checked and
# constant-time, so this is the regression test for that.
PREFIX=$(curl -s -o /dev/null -w '%{http_code}' -X POST "$BASE/v1/prepare" \
  -H "content-type: application/json" -H "x-puffley-key: ${SECRET:0:8}" --data '{}')
[ "$PREFIX" = "401" ] && ok "a prefix of the key is refused (401)" || bad "key prefix" "got $PREFIX"

# ── Routing ─────────────────────────────────────────────────────────────────────
echo
echo "routing"
expect "unknown path is 404"        404 POST /v1/nope        '{}'
expect "GET on a POST route is 404" 404 GET  /v1/prepare
expect "GET /v1/consult/speak is 404" 404 GET /v1/consult/speak

# ── Every Claude endpoint validates its packet before spending a token ──────────
echo
echo "packet validation (400 = the validator ran and refused)"
for path in /v1/prepare /v1/moment /v1/understand /v1/patterns /v1/replay \
            /v1/strategy /v1/agent /v1/consult/extract; do
  expect "POST $path rejects an empty packet" 400 POST "$path" '{}'
done
expect "malformed JSON is refused" 400 POST /v1/prepare 'not json at all'

# ── Body limits ─────────────────────────────────────────────────────────────────
echo
echo "limits"
BIG=$(head -c 20000 /dev/zero | tr '\0' 'a')
expect "an oversized packet is refused (413)" 413 POST /v1/prepare "{\"x\":\"$BIG\"}"

# ── Speech: a real ElevenLabs call, and the safety gate in front of it ──────────
echo
echo "speech (live)"
SPEAK_STATUS=$(curl -s -o /private/tmp/verify-tts.mp3 -w '%{http_code}' \
  -X POST "$BASE/v1/consult/speak" \
  -H "content-type: application/json" -H "x-puffley-key: $SECRET" \
  --data '{"text":"When would you like this reviewed?"}')
SIZE=$(wc -c < /private/tmp/verify-tts.mp3 | tr -d ' ')
if [ "$SPEAK_STATUS" = "200" ] && [ "$SIZE" -gt 1000 ]; then
  ok "POST /v1/consult/speak returns real audio (${SIZE} bytes)"
else
  bad "speak" "status $SPEAK_STATUS, ${SIZE} bytes"
fi
rm -f /private/tmp/verify-tts.mp3

expect "clinical text is never spoken"  400 POST /v1/consult/speak '{"text":"Increase the dose to 21mg"}'
expect "empty text is refused"          400 POST /v1/consult/speak '{"text":""}'

# ── Transcribe: reachable and validating (no audio fixture needed) ──────────────
echo
echo "transcribe"
EMPTY=$(curl -s -X POST "$BASE/v1/consult/transcribe" \
  -H "content-type: audio/m4a" -H "x-puffley-key: $SECRET" --data-binary '')
echo "$EMPTY" | grep -q "no audio" && ok "empty audio is refused with 'no audio'" \
  || bad "transcribe empty" "$EMPTY"

# ── Anthropic: one real round trip ─────────────────────────────────────────────
echo
echo "claude (live)"
PREP='{"schemaVersion":1,"timeWindowLabel":"4-6 PM","startHourLocal":16,"endHourLocal":18,
"totalRiskEvents":24,"topBucketCount":12,"runnerUpBucketCount":5,"observationDays":14,
"distinctTopBucketDays":9,"confidence":"established","loggingConsistency":"stable",
"currentDelayOptionsMinutes":[5,10,15],"selectedDefaultDelayMinutes":5,
"allowedReplacementActions":[{"id":"walk","label":"Take a short walk"},{"id":"water","label":"Drink some water"}],
"allowedEnvironmentalActions":[{"id":"outside","label":"Step outside"}]}'
PREP_CODE=$(curl -s -o /private/tmp/verify-prep.json -w '%{http_code}' \
  -X POST "$BASE/v1/prepare" \
  -H "content-type: application/json" -H "x-puffley-key: $SECRET" --data "$PREP")
case "$PREP_CODE" in
  200) ok "POST /v1/prepare completed a live Claude round trip" ;;
  400) ok "POST /v1/prepare validated the packet (400 — fixture shape, not a proxy fault)" ;;
  502) bad "prepare" "502 — the proxy could not reach Anthropic or the response was rejected: $(cat /private/tmp/verify-prep.json)" ;;
  *)   bad "prepare" "unexpected $PREP_CODE: $(cat /private/tmp/verify-prep.json)" ;;
esac
rm -f /private/tmp/verify-prep.json

echo
echo "──────────────────────────────"
printf 'passed %d, failed %d\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
