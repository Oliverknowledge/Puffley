# Deploying Puffley's proxy

The proxy runs on **Cloudflare Workers** at
`https://puffley-proxy.puffley-ogs.workers.dev`.

The same code also still runs as a plain Node server (`node server/index.js`), which is
what DEBUG builds and the demo scripts talk to. Both are the same service: every prompt
and every validator is one shared file, imported by both entry points.

---

## The two entry points

| | Node | Workers |
|---|---|---|
| File | `server/index.js` | `server/worker.js` |
| Used by | DEBUG builds, `scripts/demo-*.sh` | Release builds |
| Config | `server/.env` | `wrangler secret` + `wrangler.jsonc` vars |
| Run | `node server/index.js` | deployed |

Everything that decides *behaviour* — the prompts, the packet validators, the response
validators, the speech gate — lives in the 17 shared modules both import unchanged. A
change to any of them changes both, which is the point: forking them would let the
deployed service quietly diverge from the one the test suite covers.

---

## Deploying

```bash
cd server
npx wrangler deploy
```

Secrets are set once and persist across deploys:

```bash
npx wrangler secret put ANTHROPIC_API_KEY
npx wrangler secret put ELEVENLABS_API_KEY
npx wrangler secret put PUFFLEY_PROXY_SECRET
npx wrangler secret list          # confirm all three
```

Non-secret settings (`ANTHROPIC_MODEL`, `AGENT_MODEL`, `CONSULT_MODEL`) live in
`wrangler.jsonc` under `vars`.

---

## Verifying

```bash
cd server
./verify-endpoints.sh                                          # local wrangler dev
./verify-endpoints.sh https://puffley-proxy.puffley-ogs.workers.dev   # deployed
```

32 checks: health, auth (including a timing-safe prefix rejection), routing, packet
validation on all 8 Claude endpoints, body limits, a **live ElevenLabs** call, and a
**live Claude** round trip. The script reads the secret from `.dev.vars` or
`$PUFFLEY_PROXY_SECRET`, never from a command-line argument.

Local development:

```bash
cd server && npx wrangler dev --port 8799 --local
```

`.dev.vars` holds the local secrets. It is gitignored, like `.env`.

---

## What changed for Workers, and why

Three things. The rest of the code is byte-identical between runtimes.

**1. `process.env` → `env`.** Workers has no ambient environment; secrets arrive per
request. Modules that need a key already took it as a parameter.

**2. Body reading.** Node streams and aborts mid-upload; Workers buffers before the
handler runs, so `readBody` checks `Content-Length` first (cheap, and a client claim)
then re-checks the actual byte length (the guarantee).

**3. The auth rule is stricter — the one deliberate behaviour change.**

Node's rule was *"require the shared secret if set, else localhost only."* That second
branch was a safe default: an unconfigured server was unreachable from anywhere but the
machine it ran on.

On Workers there is no localhost. Every request arrives from the internet, so the same
branch would fail **open** — publishing an endpoint backed by a live Anthropic key. So
on Workers the secret is **mandatory**: a missing `PUFFLEY_PROXY_SECRET` is a 500 (the
server is misconfigured), never an open door. The comparison uses
`crypto.subtle.timingSafeEqual`.

---

## The app's secret, and what it is worth

Release builds read `PuffleyProxySecret` from `Info.plist`, injected at build time from
`Config/Secrets.xcconfig` (gitignored; see `Secrets.xcconfig.example`).

**This is obfuscation, not security.** Anyone who unpacks the shipped `.ipa` can read
the string. It raises the cost of casually abusing the API keys the proxy holds; it does
not make that impossible.

What does the real work is elsewhere: the proxy never returns the upstream keys, every
endpoint validates its packet before spending a token, and the secret is rotatable in
one command —

```bash
npx wrangler secret put PUFFLEY_PROXY_SECRET   # new value
# update Config/Secrets.xcconfig to match, rebuild
```

— after which older builds fail closed rather than continuing to spend credits.

A build with no xcconfig produces an unexpanded `$(PUFFLEY_PROXY_SECRET)` placeholder.
`ClaudeProxyConfig` treats that as absent rather than sending it, so the failure is a
missing config rather than a 401 that looks like a server fault.

---

## Base URLs

`ClaudeProxyConfig.defaultBaseURL` splits on build configuration:

- **DEBUG** → `http://localhost:8788` (unchanged; the demo scripts and simulator keep
  working exactly as before)
- **Release** → the deployed Worker

`-CLAUDE_PROXY_BASE_URL <url>` still overrides both and persists, for testing a
deployment from a device.

---

## Known limit: long transcriptions

`/v1/consult/transcribe` accepts up to 25 MB and allows ElevenLabs Scribe 180 s. Workers
bills CPU time, not wall-clock time spent awaiting `fetch`, so a long transcription is
not automatically fatal — but a 20-minute consultation has **not** been tested against
the deployed Worker, only short clips.

If long consultations start failing there, the fix is not a bigger timeout: it is moving
transcription off the request path (a queue, or keeping that one endpoint on a Node
host). Verified so far: short audio and the empty-audio rejection.
