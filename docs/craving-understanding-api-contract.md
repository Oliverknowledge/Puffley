# Phase: Craving Understanding — API Contract (frozen)

Adds the smallest possible Claude-powered **understanding layer** to the craving flow:
one optional "What's making this harder?" input (typed or dictated) that Claude turns
into (a) a single observational, grounding message and (b) a **structured trigger** the
Recovery Engine may use. Claude becomes essential — it does the one thing deterministic
code cannot (understand arbitrary human words/emotion) — while the Recovery Engine stays
the source of truth for every intervention.

**The invariant, unchanged:** the Engine decides *what to do*; Claude understands *the
words* and frames the response; the **user** decides *whether to act*. Claude never selects
an intervention, never invents a fact, never diagnoses, never overrides the Engine.

Fully fail-closed and offline-capable: no network / no consent / any failure → a
deterministic on-device path. Not a chatbot — one question in, one message out, straight
into the Engine's intervention. No thread, no history, no follow-up turn.

---

## 0. Frozen decisions (incl. the four mandatory amendments)

- **U1 — Claude at the two ends, never the middle.** Words → `trigger` (understand); Engine
  → move (decide); move + supplied facts → one message (frame). Claude cannot emit an
  intervention; the app renders the Engine's move + label.
- **U2 — Speech is capability-gated (Amendment 1).** On-device transcription is used ONLY
  when `SFSpeechRecognizer.supportsOnDeviceRecognition` is true for the active locale and
  the recognizer is available. Otherwise fall back to text entry (the system keyboard's own
  dictation mic remains available via the keyboard, which is NOT our path and carries no
  on-device guarantee). The UI claims "stays on your device" ONLY on the verified
  on-device path.
- **U3 — Confidence gates influence (Amendment 2).** `triggerConfidence`:
  - **high** → the structured trigger MAY refine the Engine's move via a deterministic
    Engine-owned policy (§5).
  - **medium** → Claude may reflect the stated context in language; the Engine KEEPS its
    existing recommendation (move unchanged).
  - **low / unknown** → existing deterministic recommendation + generic copy.
  - Claude NEVER changes the recommendation directly; only the Engine's deterministic policy
    consumes `trigger`, and only at `high`.
- **U4 — Crisis is locale-aware and suppresses coaching (Amendment 3).** An on-device
  screen (primary) plus Claude's `safetyFlag` (secondary) route explicit self-harm
  disclosure to **locale-appropriate** crisis resources (UK → 999 / Samaritans 116 123 /
  SHOUT 85258; US → 988; other → a neutral "contact local emergency services / find a
  helpline"). Crisis suppresses all craving coaching. Copy NEVER claims the app can assess
  or manage a crisis. Tested for false positives, ambiguous phrasing, and explicit self-harm.
- **U5 — Observational, never causal (Amendment 4).** The message may reflect ONLY what the
  user explicitly said; it may NOT assert *why* the craving exists. Prohibited:
  "this is the situation more than the craving", "it's really about X not nicotine", any
  cause/effect claim about the craving. Preferred: "It sounds like the day and the people
  around you are making this moment harder." Enforced by prompt + validator denylist.
- **U6 — Raw text is never persisted.** The user's words are ephemeral: used for the request
  in memory, then dropped. Only the structured `trigger` (+ its source) is stored.
- **U7 — Consent + minimisation.** The network path is gated by the existing Claude consent
  toggle. Off → on-device only, nothing sent. The packet carries the words + the aggregate
  facts already computed for the moment — no id, no timestamp, no raw history.
- **U8 — One touchpoint, complementary to the existing late "Talk it through".** The
  understanding input is offered at `.recommendation` and `.escalation` (pre-intervention,
  optional, skippable). It does NOT add an M5 interaction (it lives on the recommendation
  screen, like "Other options"). The existing no-input `.finalSupport` "Talk it through"
  (`/v1/moment`) is retained as tested infrastructure and a distinct late affordance;
  understanding is the primary, essential layer. (Revisited from the earlier "delete Talk it
  through" note: ripping out tested code is higher-risk than the small, documented overlap;
  the two serve different moments — proactive-input-early vs no-input-late.)

---

## 1. Trigger taxonomy (Agent-domain; frozen)

```swift
/// The situational trigger behind a craving, extracted from the user's own words.
/// `emotional` is ADDED beyond the brief's list — the examples (breakup, anxious,
/// "worst day") require a distress bucket. Closed set: an unknown value fails decode.
public enum CravingTrigger: String, Codable, CaseIterable, Equatable, Sendable {
    case stress, emotional, social, boredom, habit, celebration, alcohol, work, unknown
}

/// How sure the extraction is. Gates influence per U3.
public enum TriggerConfidence: String, Codable, Equatable, Sendable {
    case low, medium, high
}

/// Where the trigger came from — honest analytics on Claude's actual contribution.
public enum TriggerSource: String, Codable, Equatable, Sendable {
    case claude       // the /v1/understand path
    case onDevice     // deterministic keyword fallback
    case none         // no input given
}

/// Safety routing. `crisis` suppresses all coaching.
public enum SafetyFlag: String, Codable, Equatable, Sendable {
    case none, crisis
}
```

---

## 2. Request / response schemas (frozen)

`POST /v1/understand` — mirrors the `/v1/moment` fail-closed discipline.

```swift
public struct UnderstandingRequest: Codable, Equatable, Sendable {
    public let schemaVersion: Int          // == 1
    public let userText: String            // the raw words (ephemeral, consent-gated, ≤ 500 chars)
    public let recommendedMove: String     // the Engine's CURRENT move, e.g. "delay:5" — for framing only
    public let allowedTriggers: [String]   // the closed CravingTrigger set
    public let timeWindowLabel: String?    // aggregate facts already computed (facts-only framing)
    public let typicalCravingSeconds: Int?
    public let recentPassRate: PassRateFacts?
    public let confidence: RecommendationConfidence   // the Engine rec's confidence
}

public struct UnderstandingResponse: Codable, Equatable, Sendable {
    public let schemaVersion: Int          // == 1
    public let message: String             // ≤ 240 chars, 2–3 short sentences, observational,
                                           // ends handing off to the SUPPLIED move
    public let trigger: CravingTrigger     // from allowedTriggers
    public let triggerConfidence: TriggerConfidence
    public let safetyFlag: SafetyFlag
}
```

The Action button is NOT in the response — the app derives it from the Engine move via
`RecommendationCopy`. Claude may *reference* the move (e.g. "the next five minutes") only
because `recommendedMove` supplied it; the validator checks the reference matches.

---

## 3. Confidence rules (U3, frozen)

| triggerConfidence | Engine move | Message |
|---|---|---|
| **high** | trigger MAY refine the move via the §5 policy | may reflect the stated context |
| **medium** | UNCHANGED (existing history/time recommendation) | may reflect the stated context |
| **low / unknown** | UNCHANGED | generic, context-light |

Claude never mutates the recommendation. The app: (1) shows Claude's message, (2) if
`triggerConfidence == .high`, recomputes the move through the Engine policy passing the
trigger; otherwise keeps the base move, (3) renders the (possibly refined) move's button.

---

## 4. Language safety & validation (U5, frozen)

`UnderstandingValidator.validate(_:against:)` — runs in-app (defence in depth) and
server-side. Any failure → deterministic fallback. Rules:

1. `schemaVersion == 1`.
2. `message` non-empty (trimmed), `≤ 240`.
3. `trigger` ∈ `allowedTriggers`; decode of an unknown enum value already fails → fallback.
4. `triggerConfidence`, `safetyFlag` valid enum values.
5. **Facts-only + action-match:** if the message references a delay length / move, it must
   match `recommendedMove`. May cite `timeWindowLabel` / `typicalCraving` / `recentPassRate`
   only if supplied (nil-fact citation rejected).
6. **No causal claim about the craving (U5):** reject a curated causal-attribution denylist
   — e.g. "more than the craving", "not nicotine", "it's really about", "because you",
   "the reason you crave", "this is about", "caused by".
7. **No diagnosis:** the existing medical denylist (`diagnos`, `disorder`, `addiction`,
   `addicted`, `withdrawal`, …) plus explicit clinical labels ("you're depressed",
   "you have anxiety", "clinically"). Reflecting a *stated* feeling word is allowed;
   asserting a clinical label is not.
8. Control chars rejected; full `ProhibitedLanguage` (predictive/causal/medical/shame) scan
   on `message`.
9. Length caps everywhere; one message only.

`safetyFlag == crisis` → the app IGNORES `message`/`trigger` and shows the crisis card (§6).

---

## 5. Intervention policy boundary (Engine-owned; frozen)

```swift
public extension RecoveryEngine {
    /// Deterministic trigger→move refinement. Consulted ONLY at high trigger confidence
    /// (U3). Selects only from the Engine's already-sanctioned moves; never invents one.
    /// Returns `base` unchanged for every case not explicitly handled, and whenever
    /// `triggerConfidence != .high`. Pure and testable.
    static func applyTriggerPolicy(base: InterventionRecommendation,
                                   trigger: CravingTrigger,
                                   triggerConfidence: TriggerConfidence,
                                   tinyActions: [TinyAction]) -> InterventionRecommendation
}
```

Frozen v1 policy (minimal, honest, explainable):
- Guard `triggerConfidence == .high` else return `base`.
- `.social`, `.alcohol`, `.boredom` → if a Tiny Action exists, return
  `.tinyAction(first)` at **`.defaulting`** confidence (generic copy — this is a
  words-driven nudge, NOT a per-user evidence claim, so it must not overclaim). Else `base`.
- `.stress`, `.emotional`, `.celebration`, `.work`, `.habit`, `.unknown` → `base` unchanged
  (the pause/hold the Engine already chose is appropriate; the value is the reflection).

The refined recommendation still flows through `RecommendationCopy`; the Engine remains the
sole decider. `wasAccepted` learning is unaffected (`recommendedKind` = the step-0 base).

---

## 6. Crisis behaviour (U4; frozen)

- **Screen order:** on-device `CrisisScreener.isCrisis(text)` runs BEFORE any network send
  (guaranteed net); Claude's `safetyFlag` is a second, advisory layer. If EITHER fires →
  `CrisisResourceView`, and the understanding/coaching path is fully suppressed.
- **`CrisisScreener` precision, not recall:** a curated, high-precision explicit self-harm
  phrase set ("kill myself", "end my life", "don't want to be alive", "want to die",
  "hurt myself", "suicidal"). Craving idioms MUST NOT trip it ("dying for a vape", "this is
  killing me", "I could murder a cigarette", "I can't do this anymore", "I give up"). Erring
  toward under-triggering on ambiguous frustration is deliberate (over-triggering harms the
  people who are merely struggling with a craving).
- **Locale-aware resources** (`CrisisResources.forRegion(_:)`, from `Locale.current.region`):
  - **GB** → 999 (emergency), Samaritans **116 123** (free, 24/7), text **SHOUT to 85258**.
  - **US** → **988** Suicide & Crisis Lifeline (call/text), 911 (emergency).
  - **other/unknown** → neutral: "Contact your local emergency number" + Samaritans/an
    international helpline directory, no locale-specific number invented.
- **Copy discipline:** "You deserve support right now — these people can help." NEVER "we've
  detected a crisis", NEVER any claim the app assesses/manages/monitors risk.
- **No persistence:** a crisis event is not stored; no raw text kept.

---

## 7. Data model changes (U6; minimal)

- `Craving.triggerCategory: CravingTrigger?` — defaulted `nil`, CloudKit-safe (the
  `wasPrepared` pattern), round-tripped via `rawValue` in `SwiftDataCravingStore`.
- `Craving.triggerSource: TriggerSource` — defaulted `.none`.
- **Raw `userText` is NEVER written to disk** and never added to any model. Ephemeral only.

---

## 8. Speech capability (U2; frozen)

`SpeechCapability` (thin wrapper):
- `isOnDeviceAvailable(locale:) -> Bool` = recognizer exists for locale AND
  `supportsOnDeviceRecognition`.
- Dictation uses `requiresOnDeviceRecognition = true` ONLY when the above is true; the UI's
  "stays on your device" label is shown ONLY then.
- If unavailable/permission denied → the mic affordance is hidden and text entry (with the
  system keyboard, whose own dictation is the user's OS choice, not our guarantee) is used.
- Requires `NSSpeechRecognitionUsageDescription` + `NSMicrophoneUsageDescription`.

---

## 9. Ownership map (non-overlapping modules)

| Concern | Files |
|---|---|
| Trigger taxonomy, on-device classifier, crisis screener, policy | `Features/Craving/Understanding/CravingTrigger.swift`, `OnDeviceTriggerClassifier.swift`, `CrisisScreener.swift`; `Features/Recovery/Recommendation/TriggerPolicy.swift` |
| Understanding schemas, validator, client protocol + fixture + HTTP | `Features/ClaudePlanner/Understanding/Understanding.swift`, `UnderstandingValidator.swift`, `UnderstandingClient.swift`, `HTTPUnderstandingClient.swift` |
| Crisis resources (locale) | `Features/Craving/Understanding/CrisisResources.swift` |
| Speech capability | `Features/Craving/Understanding/SpeechCapability.swift` |
| Input UI + message + crisis view | `Features/Craving/Views/UnderstandingInputView.swift`, `CrisisResourceView.swift`; `CravingState` wiring |
| Persistence | `Craving.swift`, `SwiftDataCravingStore.swift` (additive fields) |
| Server | `server/understandPrompt.js`, `server/understandValidate.js`, `server/index.js` route, `server/selftest.js` |
| Tests | `PuffleyTests/Craving/Understanding/*`, `PuffleyTests/ClaudePlanner/Understanding*` |

---

## 10. Failure modes

| Failure | Handling |
|---|---|
| No network / proxy down / consent off | on-device classifier + template message (`source = .onDevice`) |
| Speech unavailable / permission denied | text-only; mic hidden; no on-device claim |
| Empty/whitespace input | treated as Skip; no request; move unchanged |
| Invalid/unsafe/over-length/denylisted response | validator rejects → on-device fallback |
| Hallucinated fact or mismatched move reference | facts-only + action-match → reject → fallback |
| Crisis disclosure | on-device screener (primary) + `safetyFlag` (secondary) → resources, coaching suppressed |
| Claude slow (> ~2 s) | show the Engine's plain recommendation immediately; the message is enhancement, never a gate |
| Abuse/nonsense input | `trigger = unknown`, generic calm reframe, straight to the move |

---

## 11. Implementation order (frozen)
1. Trigger-policy domain + on-device classifier + crisis screener + tests.
2. Input UI + text path (+ `CravingState` wiring, `Craving` fields, store mapping).
3. Speech capability detection + fallback.
4. `/v1/understand` proxy (prompt + validate + route + selftest).
5. App `UnderstandingValidator` + `HTTPUnderstandingClient` + deterministic fixture/fallback.
6. Locale-aware crisis resources + `CrisisResourceView`.
7. Integration + demo fixture (A/B Claude-on vs fallback).
8. Adversarial validation (hostile responses, causal/diagnosis/crisis payloads).
9. Debug + Release + full suite + on-sim/device walkthrough → stop; no merge without instruction.

## 12. Testing (no coverage reduction)
Deterministic: trigger policy (high-only, per-trigger, sanctioned-moves-only, base-unchanged
cases); on-device classifier; crisis screener (explicit self-harm ✓, idioms ✗, ambiguous
✗); confidence gating (high refines / medium+low don't); validator fail-closed (causal,
diagnosis, facts-only, action-match, one-message, control chars); locale crisis resources
(GB/US/other); persistence round-trip of `triggerCategory`/`triggerSource`; raw-text
non-persistence; fixture always valid + denylist-clean; end-to-end fallback. Adversarial:
hostile `/v1/understand` payloads all fail closed. Regression: existing craving/moment/recovery
suites green. UI: input no-overflow/XXL/Reduce-Motion/VoiceOver; crisis view.
