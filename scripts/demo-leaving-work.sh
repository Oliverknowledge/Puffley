#!/usr/bin/env bash
#
# Reset-and-run the LIVE Leaving-Work closed loop on the Simulator, on stage.
#
# It drives the REAL production path — nothing here presents a nudge directly:
#   Core Location region exit → on-device context → live Claude (/v1/agent) →
#   deterministic policy → provenance-grounded nudge.
# Debug args only (a) seed data + a saved Work region and (b) simulate the
# location change. The handler, Claude client, validator, and policy all run.
#
# Usage:
#   scripts/demo-leaving-work.sh                 # full reset + run, online (live Claude)
#   OFFLINE=1 scripts/demo-leaving-work.sh       # run with the proxy stopped (fallback path)
#
# Requires: a booted simulator, a built & installed Puffley.app, server/.env with
# ANTHROPIC_API_KEY (+ PUFFLEY_PROXY_SECRET), and AGENT_MODEL=claude-sonnet-5.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUNDLE="com.puffley.Puffley"
DEVICE="${DEVICE:-$(xcrun simctl list devices booted | grep -oE '[0-9A-F-]{36}' | head -1)}"
WORK_LAT="37.7858"; WORK_LON="-122.4064"          # the seeded Work region centre
AWAY_LAT="37.8199"; AWAY_LON="-122.4783"          # ~7 km away, outside the 150 m region

[ -n "$DEVICE" ] || { echo "No booted simulator. Boot one and retry."; exit 1; }
echo "Device: $DEVICE"

# 1. Proxy: start unless OFFLINE. Loads .env; the agent endpoint uses AGENT_MODEL.
if [ "${OFFLINE:-0}" = "1" ]; then
  echo "OFFLINE mode: stopping any proxy so the app takes the deterministic fallback."
  pkill -f "node index.js" 2>/dev/null || true
else
  if ! curl -s "http://localhost:8788/health" >/dev/null 2>&1; then
    echo "Starting proxy…"
    ( cd "$ROOT/server"; set -a; . ./.env; set +a; PORT=8788 node index.js >/tmp/puffley-proxy.log 2>&1 & )
    sleep 2
  fi
  curl -s "http://localhost:8788/health" | grep -q agentPromptVersion \
    && echo "Proxy healthy (/v1/agent live)." || { echo "Proxy not healthy"; exit 1; }
fi

# The proxy secret the app must present (server enforces PUFFLEY_PROXY_SECRET).
SECRET="$(grep -E '^PUFFLEY_PROXY_SECRET=' "$ROOT/server/.env" | cut -d= -f2-)"

# 2. Grant location up-front (no tap needed), and stand INSIDE the region.
xcrun simctl terminate "$DEVICE" "$BUNDLE" 2>/dev/null || true
xcrun simctl privacy "$DEVICE" grant location "$BUNDLE" 2>/dev/null || true
# NOTE: notifications cannot be pre-granted. `simctl privacy grant notifications` is
# rejected ("Operation not permitted") — Apple allows location, camera and the rest, but
# not this one. The nudge is delivered as a banner as well as a sheet, so on a fresh
# install iOS asks, and the alert lands on top of the nudge that triggered it.
#
# So: run this script ONCE before the demo and tap Allow. The grant survives until the app
# is uninstalled, and the second run is clean. Do not reinstall between the rehearsal and
# the real thing.
xcrun simctl location "$DEVICE" set "$WORK_LAT,$WORK_LON"
echo "Standing inside the saved Work region."

# 3. Launch: seed data + region + start real sensing (this does NOT show a nudge).
xcrun simctl launch "$DEVICE" "$BUNDLE" -seedLeavingWorkDemo -CLAUDE_PROXY_SECRET "$SECRET" >/dev/null
echo "Launched and sensing. Waiting for the first inside fix…"
sleep 4

# 4. THE MOMENT: leave work. This is a real Core Location change → real exit event.
echo "Leaving work now (driving a real location change)…"
xcrun simctl location "$DEVICE" set "$AWAY_LAT,$AWAY_LON"
echo "Left the region. Claude is reasoning across your past clusters…"
echo "Watch the device: the nudge appears when the live call returns (usually 5–15 s)."
