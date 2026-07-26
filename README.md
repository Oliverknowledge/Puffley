# Puffley

**A clinician configures it by talking. Every line it says can be traced to something they actually said.**

<div align="center">
<img src="docs/media/hero.png" alt="Puffley: the consultation becomes a grounded plan, the plan reaches the patient mid-craving, and the day is counted without judgement" width="100%">
</div>

<div align="center">

Built for the *Build the Future of Healthcare* hackathon · London, 25–26 July 2026

**[▶ Watch the demo](https://www.youtube.com/watch?v=SJDM17uGLW8)**

</div>

---

## The Problem

```
Millions attempt to quit vaping every year.

Support usually ends when the appointment does.

Cravings happen in seconds, not weeks.

Clinicians cannot continuously monitor recovery.
```

A clinician says *"you're on about fifteen, let's get you under five, and hold off ten
minutes on the drive home"* — and then nothing carries it. The patient opens an app that
has never heard of them and starts guessing at their own numbers.

The gap isn't motivation. It's that **nothing carries the clinician's intent into the
moment the craving actually happens.**

---

## Our Solution

A clinician talks to their patient for a minute, as they normally would. Puffley
listens, drafts a **Continuity Plan**, both people check it, and from then on the app
behaves inside that plan — including at 5pm on a Tuesday when the person is standing
outside work deciding whether to vape.

```
consultation → transcript → grounded draft → two-person approval → the app's behaviour
```

**The one rule everything rests on:**

> An item may only appear in a plan if somebody actually said the words behind it.

Every extracted line carries a verbatim quote and the turn it came from. That is checked
**twice, independently** — once on the server against the transcript, and again
on-device against the transcript the phone holds. Neither side trusts the other.

Paraphrases, inventions, quotes stitched from two real fragments, and misattributions
all fail. Ordinary speech-to-text variation (case, curly apostrophes, punctuation)
passes, because a check clinicians route around protects nobody.

---

## Demo

<div align="center">
<img src="docs/media/puffley-flow.gif" alt="The full flow: consultation draft, plan activation, a craving carrying the clinician's words, and the day's count" width="300">
</div>

**[▶ Full video walkthrough](https://www.youtube.com/watch?v=SJDM17uGLW8)**

Every frame is the real app under real taps — the reel is filmed by a UI test
(`scripts/record-reel.sh`), not assembled from mockups.

---

## Key Features

### Grounded consultation capture

<img src="docs/media/flow-consultation.gif" alt="Scrolling the drafted plan, each item showing the quote it came from" width="260" align="right">

Six items drawn from one minute of talking. Every line carries the quote it came from
and who said it. Tap any source to hear what was actually said.

Puffley flags what it *wasn't* sure about rather than guessing — and asks at most one or
two clarifying questions, out loud, so a clinician who has just finished a consultation
never has to stop and type.

<br clear="right">

### The plan reaches the moment

<img src="docs/media/flow-craving.gif" alt="A craving screen naming the clinician and quoting her sentence" width="260" align="right">

*"Dr Amara Chen asked Puffley to offer this"* — with her actual sentence underneath, at
the moment somebody reaches for their vape.

Not a generic coping tip. The specific thing their clinician agreed to, quoted.

<br clear="right">

### The day, without judgement

<img src="docs/media/flow-cloud.gif" alt="The mascot cloud gaining weight as the day's count rises" width="260" align="right">

The cloud gains weight as the count rises. No red, no streak, no notification telling
anyone they're behind.

It falls as readily as it rises — an undo lightens it immediately. The heaviest stage is
terminal, so the screen can never escalate against the user.

<br clear="right">

### Recovery Passport

A clinician-readable summary the patient owns and can copy as text. Every number on it
was counted from what they logged — never estimated, never inferred.

---

## How It Works

```
              Consultation
                    ↓
             AI drafts plan
                    ↓
           Clinician reviews
                    ↓
           Patient approves
                    ↓
          Patient follows plan
                    ↓
        Daily recovery updates
                    ↓
             AI adapts plan
                    ↓
      Clinician monitors progress
```

**Authority only ever moves forward, and only a person moves it.**

```
   AI drafts  ──►  cannot verify
                   cannot approve
                   cannot set a taper rate it calculated
                   cannot state a number the engine didn't count

   Patient    ──►  attests: "this is what we agreed"
                          ↓
   Clinician  ──►  attests: "this is care I stand behind"
                          ↓
                   the plan becomes real
```

Going back clears a stale yes rather than carrying it forward.

---

## AI Architecture

```
        Patient data
              ↓
       Context Engine
              ↓
       Recovery Model
              ↓
      Adaptive Planner
              ↓
        Interventions
              ↓
      Clinician Review
```

**Where the model sits in the request path:**

```
   iOS app ──► Cloudflare Worker ──► Claude / ElevenLabs
                     │
                     ├─ validates every packet IN
                     ├─ validates every response OUT
                     └─ holds the only API keys

   response ──► on-device re-validation ──► deterministic reducer ──► UI
```

**The AI never decides anything.** It proposes; a deterministic validator and reducer
dispose.

### Why this needs a model, not an `if` statement

The app ships its own rebuttal. `-agentRuleCompare` runs a real leaving-work signal
through **both** a deterministic rule and a live Claude read, and shows them side by
side.

| | Deterministic rule | Claude |
|---|---|---|
| Fires on | place and count | the moment weighed against the person's own past ones |
| Behaviour | the same way every day | frequently **holds back where the rule would have interrupted** |
| Shows | a decision | why, with evidence for *and* against |

Neither side is scripted. If the live call fails, the fallback is badged `SAMPLE` on
screen; nothing canned is ever presented as a live reading.

---

## Clinical Safety

```
Every AI recommendation requires clinician approval.

No unsupported medical advice.

Confidence-aware generation.

Human always in control.
```

**Enforced, not promised:**

- **Medication advice is refused unconditionally.** Ask Puffley about your patches and
  it saves the question for your prescriber instead of answering it. Identical whether a
  clinician is involved or not.
- **A plan may only ever subtract.** It can add prohibitions; it can never remove one the
  app already enforces.
- **Grounding is checked twice**, on two machines, against the same normaliser — so a
  draft from a stale or modified proxy is still held to it.
- **A failing item is dropped and reported**, never silently discarded.
- **Nothing canned is presented as live.** Fallbacks are badged on screen.

All demo data is synthetic, generated from a fixed seed. No real patient data exists
anywhere in this project.

---

## Tech Stack

![SwiftUI](https://img.shields.io/badge/SwiftUI-0D1117?style=for-the-badge&logo=swift&logoColor=F05138)
![SwiftData](https://img.shields.io/badge/SwiftData-0D1117?style=for-the-badge&logo=apple&logoColor=white)
![Claude](https://img.shields.io/badge/Claude_Sonnet_5-0D1117?style=for-the-badge&logo=anthropic&logoColor=D97757)
![ElevenLabs](https://img.shields.io/badge/ElevenLabs-0D1117?style=for-the-badge&logo=elevenlabs&logoColor=white)
![Cloudflare Workers](https://img.shields.io/badge/Cloudflare_Workers-0D1117?style=for-the-badge&logo=cloudflare&logoColor=F38020)
![Node.js](https://img.shields.io/badge/Node.js-0D1117?style=for-the-badge&logo=node.js&logoColor=339933)

| Layer | What it does |
|---|---|
| **iOS app** (SwiftUI, SwiftData) | Everything the person sees. Owns all their data locally |
| **Cloudflare Worker** | The only thing holding API keys. Validates every packet in and every response out |
| **Claude (Sonnet 5)** | Reads consultations, interprets moments, proposes strategy changes |
| **ElevenLabs** | Scribe for transcription; Flash TTS for the spoken clarification |

Endpoints: `/v1/agent`, `/v1/consult/{extract,transcribe,speak}`, `/v1/moment`,
`/v1/patterns`, `/v1/prepare`, `/v1/replay`, `/v1/strategy`, `/v1/understand`

The Worker and the Node server import the same 21 prompt and validator modules
unchanged, so the deployed service cannot quietly diverge from the one the tests cover.

---

## Running Locally

```bash
# Tests — the canonical gate (1402 tests)
./scripts/verify.sh

# Server validators, no network needed
node server/selftest.js

# Put a simulator into a clean demo state and warm the model
./scripts/demo-reset.sh

# Re-film the README reel
./scripts/record-reel.sh
```

The app needs `Config/Secrets.xcconfig` (gitignored) with a `PUFFLEY_PROXY_SECRET`
matching the deployed Worker. Without one it sends no key and the proxy refuses it,
which is the correct failure.

See [`docs/demo-script.md`](docs/demo-script.md) for the 60-second walkthrough and
[`docs/deployment.md`](docs/deployment.md) for the Worker.

---

## Project Structure

```
Puffley/
├── Puffley/                    iOS app
│   ├── Features/
│   │   ├── Clinic/             consultation capture, grounding, review
│   │   ├── Continuity/         the plan: schema, decoder, taper activation
│   │   ├── Craving/            the moment: interventions, understanding
│   │   ├── Progress/           trends, escalation watch
│   │   ├── Passport/           clinician-readable summary
│   │   └── RealWorldAgent/     leaving-work sensing and nudges
│   ├── Domain/                 goals, taper maths — no UI, no network
│   └── DesignSystem/           tokens, components, the mascot
├── server/                     one proxy, two entry points
│   ├── index.js                Node (DEBUG builds, demo scripts)
│   ├── worker.js               Cloudflare Worker (release)
│   └── *Prompt.js / *Validate.js   shared by both, unchanged
├── shared/                     the Continuity Plan JSON schema
├── PuffleyTests/               1402 tests — the canonical gate
├── PuffleyUITests/             flow tests, and the reel's tap driver
└── docs/                       demo script, deployment, UI spec
```

**Scale:** ~38k lines of Swift, ~22k lines of tests, ~3k lines of server. The
test-to-code ratio is the point: nearly every rule above is a test that fails loudly if
someone weakens it.

---

## What It Is Not

Puffley counts what you log and offers what you — or you and your clinician — already
chose. It doesn't decide whether you have a condition, doesn't tell you what to take or
how much, and doesn't replace a GP, a pharmacist, or a stop-smoking service. This is
stated in the app itself, not just here.

---

# Future Vision

> *Everything below describes where this could go over 5–10 years. None of it is
> implemented. The sections above describe what actually exists today.*

Recovery is continuous. Care is episodic. Closing that gap — without removing the
clinician from it — is the whole research direction.

---

## The Living Recovery Model

Today a plan is a document: written once, read many times, stale the moment the person
changes. The direction is a plan that is **a model, not a document** — one that every
interaction updates.

```
  consultation transcripts ──┐
  cravings ──────────────────┤
  puff logs ─────────────────┤
  successful interventions ──┤
  failed interventions ──────┼──►  LIVING RECOVERY MODEL  ──►  today's plan
  behavioural trends ────────┤          (continuously              for this
  time of day ───────────────┤           re-estimated)              person
  routines ──────────────────┤
  wearable signals* ─────────┤
  location / context* ───────┘
                                            │
              * future, consent-gated       ▼
                                    every change carries
                                    the evidence that caused it
```

**Design constraints carried forward from today's system:**

- Every inferred parameter keeps a pointer to the observations that produced it
- A model update a clinician can't interrogate is a model update that shouldn't ship
- Signals are opt-in individually — not one blanket consent

---

## AI That Adapts As Recovery Changes

The same level of involvement for everybody is the wrong default. Involvement should be
a **function of how recovery is actually going**.

```
EARLY RECOVERY              STABILISING                CONFIDENT
─────────────               ───────────                ─────────
lots of logging      ──►    less manual input   ──►    passive monitoring
frequent check-ins          fewer notifications        near-silent
structured plans            lighter structure          intervene only on drift

        ▲                                                    │
        │                                                    │
        └──────────── motivation drops, or drift ────────────┘
                                 │
                                 ▼
                    ┌────────────────────────────┐
                    │  support increases         │
                    │  different strategies tried│
                    │  trusted contacts involved │
                    │  clinician review, earlier │
                    └────────────────────────────┘
```

> **The system should get quieter as someone gets better, and louder only when the
> evidence says to.** Silence is a feature earned by trajectory, not a setting.

---

## Human Connection Never Disappears

This is the part we would refuse to compromise.

```
        Patient
           ↓
          AI          documentation · monitoring · pattern detection
           ↓          routine follow-up · personalised drafts
       Clinician
           ↓          empathy · trust · judgement
        Patient       difficult conversations · motivation
```

**Not this:**

```
        Patient  ──►  AI  ──►  Patient        ✗   clinician removed
```

| AI handles | Humans provide |
|---|---|
| Documentation | Empathy |
| Monitoring | Trust |
| Pattern detection | Judgement |
| Routine follow-up | Difficult conversations |
| Personalised plan drafts | Motivation |

The AI's job is to give a clinician back the hours that documentation takes, and to hand
them a patient's last eight weeks in a form they can read in thirty seconds. It is not
to have the conversation for them.

---

## Continuous Care Between Appointments

Care today happens every 4–8 weeks. Recovery happens every day. Appointments should
become **checkpoints in a continuous process**, not the process itself.

```
  Appointment
      ↓
  Recovery Plan
      ↓
  Daily Adaptation  ←──────────────┐
      ↓                            │
  Behaviour Changes                │  continuous loop,
      ↓                            │  runs for weeks
  AI Updates Plan                  │
      ↓                            │
  Clinician Dashboard  ────────────┘
      ↓
  Next Appointment
  (already informed by everything above)
```

**What changes for the clinician:** they walk into the room already knowing what
happened. No recall, no reconstruction, no "how have things been?" as an information-
gathering exercise.

---

## Possible Future Implementations

> **None of these exist.** They are the directions this architecture makes reachable.

| Capability | What it would do |
|---|---|
| **AI-generated consultation summaries** | Structured notes from the recording, clinician-corrected |
| **Dynamic recovery plans** | Plans that re-estimate weekly rather than at review dates |
| **Passive behavioural understanding** | Fewer taps; more inference from what already happens |
| **Adaptive intervention engine** | Learn which strategies work *for this person* |
| **Smart taper generation** | Propose curves from observed behaviour, clinician-approved |
| **Predictive relapse detection** | Flag drift days before it becomes a lapse |
| **Family / support network integration** | Consented, patient-controlled, opt-in per contact |
| **Wearable integration** | Sleep, HRV, activity as craving-context signals |
| **NHS integration** | Plans that flow to and from existing clinical records |
| **Cross-device recovery companion** | Watch, phone, and desktop as one continuous context |
| **Multi-modal AI understanding** | Voice tone and text together, not text alone |
| **Population-level research insights** | Anonymous, aggregate, opt-in — what works at scale |
| **Personalised recommendation engine** | Match interventions to people, not to averages |

---

## Future Patient Workflow

The end-to-end journey, 5–10 years out:

```
  Patient books appointment
            ↓
  Clinician consultation
            ↓
  AI drafts recovery plan
            ↓
  Clinician reviews
            ↓
  Patient approves
            ↓
  ┌─────────────────────────────┐
  │  Daily recovery             │
  │        ↓                    │
  │  Recovery model updates     │   weeks to months
  │        ↓                    │
  │  Adaptive interventions     │
  └─────────────────────────────┘
            ↓
  Clinician notified if risk increases
            ↓
  Next appointment
  (informed by months of recovery, not by memory)
```

**The shift:** the appointment stops being where care happens and becomes where care is
*directed*. Everything between them stops being a gap.

---

## Team

Built at the Build the Future of Healthcare hackathon, London, 25–26 July 2026.

| | |
|---|---|
| **Oliver Stevenson** | [@Oliverknowledge](https://github.com/Oliverknowledge) |
