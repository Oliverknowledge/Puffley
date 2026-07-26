#!/bin/bash
# Start the local proxy that DEBUG builds talk to — and never leave a stale one running.
#
# This exists because of a real, expensive failure. A DEBUG build resolves to
# `localhost:8788`, so the app on the simulator talks to whatever node process happens to
# hold that port. One left running from the previous evening was serving consult prompt
# v2 — from before the uncertainty-validator fix — while the deployed Worker was on v4 and
# correct. The result was a bug that had genuinely been fixed, reappearing on screen for
# hours, in a build that contained the fix.
#
# So this kills whatever is on the port first, then reports the version it is actually
# serving against the version in the tree. If those two disagree, you are debugging a
# ghost.
set -euo pipefail
cd "$(dirname "$0")/.."

PORT="${PORT:-8788}"

EXISTING="$(lsof -ti :"$PORT" 2>/dev/null || true)"
if [ -n "$EXISTING" ]; then
  echo "Killing existing server on :${PORT} (pid $EXISTING)"
  # Started before the last commit to server/? Then it is definitely stale.
  STARTED="$(ps -p "$EXISTING" -o lstart= 2>/dev/null || echo unknown)"
  echo "  it had been running since: $STARTED"
  kill $EXISTING 2>/dev/null || true
  sleep 2
fi

[ -f server/.env ] || { echo "server/.env missing — the local server needs the API keys." >&2; exit 1; }

echo "Starting local proxy on :${PORT}..."
( cd server && set -a && . ./.env && set +a && PORT="$PORT" exec node index.js ) \
  > /tmp/puffley-local-server.log 2>&1 &
sleep 4

SERVED="$(curl -s -m 8 "http://localhost:$PORT/health" 2>/dev/null \
  | python3 -c 'import json,sys; print(json.load(sys.stdin).get("consultPromptVersion","?"))' 2>/dev/null || echo '?')"
INTREE="$(sed -n 's/^const CONSULT_PROMPT_VERSION = \([0-9]*\).*/\1/p' server/consultPrompt.js)"

echo
echo "  serving consult prompt v$SERVED   (source tree is v$INTREE)"
if [ "$SERVED" = "$INTREE" ]; then
  echo "  MATCH — the simulator is talking to current code."
else
  echo "  MISMATCH — restart failed, or the port is held by something else." >&2
  echo "  Logs: /tmp/puffley-local-server.log" >&2
  exit 1
fi
echo
echo "DEBUG builds now reach current code. Release builds ignore this and use the"
echo "deployed Worker, which is the right thing on a real phone."
