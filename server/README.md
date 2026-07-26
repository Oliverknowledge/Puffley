# Puffley Claude proxy

Tiny zero-dependency Node (>=18) proxy for the evidence-grounded Claude
preparation planner (`docs/claude-planner-api-contract.md`). It holds the
Anthropic key, builds the **trusted, versioned system prompt** server-side, calls
the Anthropic Messages API, and **validates both** the incoming evidence packet
and Claude's JSON response, failing closed. The iOS app never sees the key and
never trusts an unvalidated response.

## Why a proxy

An API key must never ship in the app, bundle, source control, or UserDefaults.
The app calls only this narrow endpoint; the key lives in `ANTHROPIC_API_KEY`
here.

## Run locally

```sh
cd server
export ANTHROPIC_API_KEY=sk-ant-...      # required; keep it out of git
node index.js                            # -> http://localhost:8788
```

The iOS app (DEBUG) points at `http://localhost:8788` by default (ATS allows
local networking). Override the app's base URL via the `CLAUDE_PROXY_BASE_URL`
launch argument / build setting.

## Endpoints

- `GET /health` → `{ ok, promptVersion }`
- `POST /v1/prepare` — body: a `PreparationEvidencePacket` (contract §1);
  returns a validated `ClaudePreparationResponse` (§2), or an error status on
  which the app falls back to its deterministic offer.

## Config

| Env | Default | Meaning |
|---|---|---|
| `ANTHROPIC_API_KEY` | — | required |
| `ANTHROPIC_MODEL` | `claude-sonnet-5` | model id |
| `PORT` | `8788` | listen port |
| `PUFFLEY_PROXY_SECRET` | — | if set, requires header `x-puffley-key`; else localhost-only |

## Test (no key, no network)

```sh
npm run check      # node --check on each file + selftest.js
```

`selftest.js` exercises the fail-closed validator against a valid response and a
battery of hostile ones (invented delay, unknown action, predictive/causal/
medical/shame language, cited-unavailable comparison, over-length, control
characters, unknown evidence field) — all must be rejected.

## Production note

For a real deployment, terminate TLS (HTTPS) in front of this and set
`PUFFLEY_PROXY_SECRET`; the localhost-HTTP path is for local development/demo.
