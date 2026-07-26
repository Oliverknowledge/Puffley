#!/bin/bash
# Make Puffley say something out loud, through the real ElevenLabs voice on the deployed
# proxy. For the hackathon: a one-command way to demo the voice without recording a
# consultation first.
#
#   ./scripts/speak.sh                       # says the default clarification question
#   ./scripts/speak.sh "How quickly should Sam cut down each week?"
#   ./scripts/speak.sh --save out.mp3 "..."  # keep the audio instead of just playing it
#
# What this is NOT: a second voice pipeline. It posts to the same `/v1/consult/speak`
# endpoint the app uses, so whatever you hear here is exactly what the app would say —
# same voice, same guard, same failure behaviour.
set -euo pipefail
cd "$(dirname "$0")/.."

URL="${PUFFLEY_PROXY_URL:-https://puffley-proxy.puffley-ogs.workers.dev}"
SECRET="$(sed -n 's/^PUFFLEY_PROXY_SECRET *= *//p' Config/Secrets.xcconfig 2>/dev/null | tr -d ' \r')"
[ -z "$SECRET" ] && { echo "No PUFFLEY_PROXY_SECRET in Config/Secrets.xcconfig" >&2; exit 1; }

SAVE=""
if [ "${1:-}" = "--save" ]; then SAVE="${2:?--save needs a filename}"; shift 2; fi

# The default is a real clarification question — the thing the app actually speaks when a
# consultation left the taper rate unsaid.
#
# Assigned with an `if` rather than `${*:-default}`: the default contains an apostrophe,
# and bash parses the inside of `${...}` before expanding it, so "didn't" terminated the
# substitution and the script printed its own source.
if [ "$#" -gt 0 ]; then
  TEXT="$*"
else
  TEXT="Sorry, I didn't catch that. Gentle, steady, or faster?"
fi

if [ -n "$SAVE" ]; then OUT="$SAVE"; else OUT="$(mktemp -t puffley-speak).mp3"; fi

echo "Saying: \"$TEXT\""

# `-w` prints the status after the body, so a JSON error and an audio success are both
# handled: the endpoint returns audio/mpeg on success and application/json on refusal.
STATUS="$(curl -s -m 60 -o "$OUT" -w '%{http_code}' -X POST "$URL/v1/consult/speak" \
  -H 'content-type: application/json' \
  -H "x-puffley-key: $SECRET" \
  --data "$(python3 -c 'import json,sys; print(json.dumps({"text": sys.argv[1]}))' "$TEXT")")"

if [ "$STATUS" != "200" ]; then
  echo "Refused (HTTP $STATUS):" >&2
  cat "$OUT" >&2; echo >&2
  # The guard is deliberate, so say which rule is likely to have fired rather than
  # leaving someone to guess at a 502.
  echo >&2
  echo "The speak endpoint refuses, by design:" >&2
  echo "  - anything over 200 characters (nobody can re-read a spoken passage)" >&2
  echo "  - clinical vocabulary (doses, medication names, diagnoses)" >&2
  echo "  - the shared denylist (predictive, causal or shaming phrasing)" >&2
  exit 1
fi

BYTES="$(stat -f%z "$OUT" 2>/dev/null || stat -c%s "$OUT")"
echo "Got $((BYTES / 1024)) KB of audio → $OUT"
if [ -n "$SAVE" ]; then
  echo "Saved. Play it with: afplay \"$OUT\""
else
  afplay "$OUT" 2>/dev/null || echo "(afplay unavailable — the file is at $OUT)"
fi
