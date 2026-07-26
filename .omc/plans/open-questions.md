# Open Questions

## Puffley MVP (consensus plan, iteration 3) - 2026-07-20

Source: `.omc/plans/puffley-mvp-consensus-plan.md` (supersedes `.omc/drafts/puffley-mvp-consensus-draft.md`).
All five spec open questions are RESOLVED in the plan. The items below are the judgement calls made in resolving them, which the user has not confirmed.

**Iteration 3 changed the shape of this list substantially.** The single most consequential open item — the asymmetric anchor — is now resolved by user direction, and three further items were retired with it rather than answered.

### Unconfirmed judgement calls

- [ ] Default weekly reduction rate 10%, presets Gentle/Steady/Faster = 5/10/15% — motivated by NRT reduce-to-quit (~50% of baseline by week 6); the preset framing is mine. The clinical grounding for the *rate* is recorded as a "reasonable analogy" rather than "grounded" — supervised objective dosing versus self-reported estimates. The choice of geometric *structure* is separately and much more strongly justified (scale invariance is what makes re-anchoring well-defined at all). **This is now the most consequential unconfirmed item in the plan.**
- [ ] `floorTarget = 1`, and the app never auto-sets a target of 0 — auto-zeroing would convert taper into abstinence enforcement, which R1 rejected
- [ ] Day 0 target equals the entered baseline exactly (no reduction on day one) — calibration day
- [ ] **Behavioural re-anchor trigger: actual > target on ≥5 of the trailing 7 calendar days** — replaces the iter-1 threshold of ≥3 upward overrides, which could never fire for a struggling user. Consent is now mandatory before any plan change, and an ignored offer is never an implied yes. Threshold value is arbitrary but tunable. **Known residual:** a user who stops logging entirely has `actual = 0`, never exceeds target, and so remains invisible to this trigger.
- [ ] Onboarding captures baseline via a single number plus optional estimator; NO multi-day observation period — chosen to protect the ≤1 week envelope
- [ ] iOS deployment target 17.0 rather than 18.0 — 18.0 buys better SwiftData predicate/migration behaviour if the demo device allows
- [ ] Delay timer presets {2, 5, 10, 15} minutes, default 5, last-used persisted; adaptive rejected as out-of-scope prediction. *(Minor inconsistency: `docs/ui-spec.md` §8.7 says "5 preselected" and does not mention last-used.)*
- [ ] **Cravings at implementation step 6**, sessions UI at step 8 — so build order matches the documented cut order
- [ ] **`DayRecord` derived on demand rather than stored**, and **`Baseline` folded into `UserProfileModel`** — both depart from the spec's stated ontology. Consequence: baseline history is not retained.
- [ ] **Reflection prefill = `curveTarget(d+1)`** — now a **UX preference, not a correctness matter**. Under Option A the prefill cannot affect plan state. Retained on the grounds that prefilling the actual count would still nudge a user toward ratifying a bad day. Low stakes; reverse freely.
- [ ] **[NEW, iter 3] Estimate-helper input bounds.** `docs/ui-spec.md` §8.2 bounds both estimator inputs and clamps the product to 1–500; the plan does not specify bounds. The UI spec is ahead of the plan. Needs one line in R-2 to align.
- [ ] **[NEW, iter 3] Mascot contrast.** The approved mascot is near-white on a warm off-white canvas, with all contrast carried by its dark outline. Unverified on device. Remedy if it fails is a theme-token ground shadow in SwiftUI, not re-baking the source sheet's blue glow.

### Resolved in iteration 3 (no longer open)

- ~~**The asymmetric anchor rule**~~ — **RESOLVED by user direction: Option A.** The anchor is immutable; reflection submissions apply to one day only, in both directions, and never write plan state. Exactly two consent-gated paths move the anchor: the behavioural re-anchor offer and "Adjust baseline". Rationale: every defect found across three review passes traced to letting a routine daily action mutate durable plan state, and Option C's headline benefit (automatic compounding of success) is itself a hidden state change.
- ~~**Large-drop confirmation threshold**~~ — **RETIRED.** The feature is deleted along with Option C. It existed only to bound a ratchet that Option A does not create. Nothing to confirm.
- ~~**Does Option C's downward ratchet bite in practice?**~~ — **MOOT.** There is no ratchet.
- ~~Whether confirming the suggested target should re-anchor~~ — **RESOLVED: it must not**, and under Option A it structurally cannot. The inclusive boundary created an absorbing fixed point; on Gentle any baseline below 68 never moved at all for the life of the app. Verified by three independent simulations.
- ~~Whether to adopt the Architect's "behavioural leash"~~ — **RESOLVED: rejected**, on the corrected ground that it moves the plan **without consent**. The bare "it allows the target to rise" objection was never discriminating, since the accepted re-anchor offer also raises the target.

### Open decisions deferred to implementation

- [ ] **Should the symmetric thriving-side offer ship?** ("under target 5 of 7 days — want a faster pace?") Deferred from MVP as a second consent-gated flow against a ≤1-week envelope. **Decided by the step-8 pass/fail gate:** if a simulated user under target on ≥5 of 7 days for three consecutive weeks has no way to lock in that progress within two taps from Today, the offer is promoted into scope. This is Option A's one real gap.
- [ ] **DTO mapping timebox** — if the Phase 2 mapping exceeds ~half a day, narrow the store protocol (DTOs for the four read paths, writes as store methods). Decide at the timebox, not before.
- [ ] **Mascot `settled` distinctness** — is `settled` visually distinct enough from `neutral` to justify a separate asset? If not, ship `neutral` in its place; the component degrades with no code change.
