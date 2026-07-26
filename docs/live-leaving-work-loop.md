# The Live Leaving-Work Closed Loop — completion report

Puffley notices a real-world transition, reasons across the context with Claude,
acts through the Recovery Engine, observes the outcome, learns, and changes what it
does next time — through the **production** pathways, verified live on the Simulator.

Branch: `feature/live-leaving-work-loop`.

## 1. Exact production event path

```
CLLocationManager (real region monitoring + containment over didUpdateLocations)
  └─ WorkRegionMonitor.fireExit()                     // real Core Location exit
      └─ RootRouter.handleWorkRegionExit()            // the ONE handler (prod + demo)
          ├─ AgentContextBuilder.build(state)         // on-device privacy reduction
          │     → RiskContext + [AgentEvidenceItem]   // categories only, no coords/text
          ├─ HTTPAgentProposalClient.propose()        // POST /v1/agent (live Claude)
          │     → AgentProposalValidator.validateOutcome()   // in-app defence in depth
          ├─ RealWorldAgentState.evaluate(proposal, permissions, source)
          │     └─ AgentActionPolicy.decide()          // 9 ordered gates (authority)
          └─ pendingNudge → AgentNudgeSheet            // provenance-grounded, cancellable
              └─ accept() → pendingPreparedLaunch → CravingFlowView + Live Activity
                  └─ onDismiss → finishAgentEpisode(outcome)
                      └─ AgentEpisodeBuilder → RecoveryLoopState.recordEpisode()
                          → RecoveryLearning (updates shared model OR explicit no-change)
                          → EpisodeOutcomeView ("what happened / learned / changes next")
                          → onSeePlan → Prepare tab (PreparationPlanner reconsiders window)
```

The debug arg `-seedLeavingWorkDemo` seeds **data only** (opt-in, a saved Work
region, a prepared window, two prior episode clusters) and starts real sensing. The
nudge is produced only by a real `simctl location` change that fires the real exit.

## 2. Claude request & response contracts (`/v1/agent`)

**Request** (coarse, on-device-derived; no coordinates, no free text):
```
{ signal, placeLabel, localHour, weekday, todayDescriptor,
  priorCravingsInContext, preparation, preparedDelayMinutes,
  recentResisted, recentLapsed,
  evidence: [ { id, descriptor, outcome, hourBucket, weekdayKind } ] }
```

**Response** (validated server-side and again in-app):
```
{ interpretation, alternativeInterpretation|null, confidence: low|medium|high,
  supportingEvidenceIDs[], contradictingEvidenceIDs[],
  proposedActionID: startPreparedPause|none, userFacingReason }
```

Validation (both `server/agentValidate.js` and Swift `AgentProposalValidator`):
enum-checks confidence + action; every cited evidence ID (supporting **and**
contradicting) must be one supplied; reason ≤160 chars and required iff an action is
proposed; no action while `unprepared`; predictive/coercive/certainty language
denied in interpretation, alternative, and reason. Fails closed (HTTP 502 / throw).

## 3. Why Claude is necessary in this case

The agent doesn't fire a fixed rule ("left work → nudge"). It reasons across the
person's own clusters and decides which today resembles. Verified live:

- **Today = mental-exhaustion (a cluster that lapsed):** proposes the pause, cites
  the lapse-prone episodes as *supporting* and the resisted one as *contradicting*,
  and offers a credible alternative ("could be an ordinary end-of-day").
- **Today = social (a cluster always resisted):** flips *supporting*/*contradicting*
  to the social cluster — the reasoning tracks the evidence, not a constant.
- **Unprepared:** returns `proposedActionID: "none"` — an explicit, reasoned
  no-action.

A one-rule lookup or static template cannot produce the "which cluster is today most
like, and which is it not like" judgement with grounded supporting *and*
contradicting evidence. The deterministic engine remains the authority: it re-checks
grounding and language, and every policy gate still decides whether anything surfaces.

## 4. Deterministic policy decision trace (live run)

```
handleWorkRegionExit place=work prepared=prepared priorCravings=5 evidence=5
  today=mentalExhaustion authorized=true optedIn=true
Claude ACTION conf=medium support=2 contra=3
  reason="Mental exhaustion after work has sometimes preceded harder moments…"
Policy gates: crisis✓ consent✓ permission✓ allowlist✓ confidence(medium≥medium)✓
  freshness✓ history(5≥1)✓ prepared✓ cooldown✓  → SURFACE
result pendingNudge=true   // Claude-sourced (distinct from the fallback line)
```

## 5. Demo reset-and-run

`scripts/demo-leaving-work.sh` (online) / `OFFLINE=1 scripts/demo-leaving-work.sh`
(fallback). It confirms the proxy is healthy, grants location, stands inside the
saved region, launches `-seedLeavingWorkDemo`, then drives a real location change
away from work so the real exit fires. Requires `server/.env` with
`ANTHROPIC_API_KEY`, `PUFFLEY_PROXY_SECRET`, and `AGENT_MODEL=claude-sonnet-5`.

## 6. Online & offline screenshots

- Online (live Claude): the nudge shows Claude's reasoned line — *"Mental exhaustion
  after work has sometimes preceded harder moments for you before."*
- Offline (proxy stopped): the same real path takes the deterministic fallback —
  *"You've just left work, and this has been a difficult window before."*

(See the scratchpad captures referenced in the delivery message.)

## 7–9. Episode provenance, learning, preparation

The accepted pause's outcome becomes an `EpisodeSummary` (source=claude, cited
evidence carried), recorded into the shared `PersonalRecoveryState`. Learning either
updates the model (e.g. strengthens the leaving-work hypothesis / high-risk window)
or records an explicit no-change; the "what changes next" card states which. When the
window moves, `PreparationPlanner` reconsiders and the Prepare tab shows "this plan
changed because…". The final visible change is traceable to the exact supporting
episode IDs the proposal cited.

## 10. Failure-path results

Verified live or by contract test:
- Proxy 502 / timeout / offline → deterministic fallback nudge (or silence). ✓ live
- Malformed / truncated model JSON → 502, one retry, then fallback. ✓ (root-caused a
  `max_tokens` truncation from extended thinking; raised the agent budget to 2500).
- Rejected proposal (ungrounded evidence / prohibited language) → throw → fallback. ✓ tests
- No-action (Claude declines) → stay silent, no fallback override. ✓ live curl + tests
- Policy suppressions — not opted in, permission denied, below confidence, stale
  context, insufficient history, unprepared, cooldown, crisis — ✓ `AgentActionPolicyTests`.
- Craving passes / vapes → episode outcome resisted / lapsed → learning. ✓ downstream

Never allowed to break craving support: every agent failure is fail-closed and the
craving flow is independent of the agent and the network.

## 11. Files & commits

Server: `server/agentPrompt.js`, `server/agentValidate.js`, `/v1/agent` in
`server/index.js` (per-endpoint model + token budget).
Swift: `AgentProposalClient.swift`, `WorkRegionMonitor.swift`,
`AgentContextBuilder.swift`; enriched `AgentProposal.swift` + `RiskContext.swift`;
`EpisodeSummary.descriptor`; router wiring + `-seedLeavingWorkDemo` in `PuffleyApp.swift`;
`Config/Puffley-Info.plist` (location usage). Tests: `AgentLiveLoopTests.swift`.

## 13. Honest remaining demo risks

- The proxy must be reachable and the key valid; sonnet-5 latency is ~5–15 s, so the
  nudge is not instant (fallback covers any failure).
- Simulator region monitoring is made reliable via a containment check over real
  location updates; on a physical device, OS geofence delivery timing varies.
- The user-facing "save your Work region" + opt-in Settings UI is not yet built — the
  demo seeds the saved region directly (data-only). Production needs that consent UI.
- `todayDescriptor` derives from the most-recent in-context episode; a live capture of
  the current moment's tag would strengthen it further.
