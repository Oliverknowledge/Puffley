# Puffley — Final Messaging, UI & Demo Audit
_Feature-frozen. Written from the running `main` build (`cb5f2de`), the full copy source, and real device screenshots. Optimised for the user understanding, trusting, and remembering the product — not for sounding impressive._

---

## 0. Headline findings (read this first)

**The good news.** The AI surfaces are, sentence-for-sentence, better written than almost anything a hackathon panel will see today. The non-causal discipline ("observations… not statements about what made the difference"), the visible provenance, the honest fallback labelling, and the slip-recovery framing are genuinely differentiated and clinically defensible.

**The three problems that actually cost points:**

1. **The first screen contradicts the thesis.** `main` opens on **Today**, which is a puff **counter** — a giant "`0` of 49 today", "49 left today", `+1`/`+5` buttons, and a `Today / Progress / Settings` tab bar. Everything that makes Puffley "a recovery companion, not a puff-counting app" lives *behind* a pill or fires from outside the app. A judge who lands here for 20 seconds sees the exact product you claim not to be. **This is the single biggest messaging risk and it is structural, not copy.**

2. **One idea, many names (now fixed).** "Claude's interpretation of your context" was labelled **three different ways** — `Puffley's read`, `Puffley, reading today`, `Puffley's reading`. Unified to **`Puffley's read`** everywhere in this pass.

3. **A residual causal claim + a dead ternary (both fixed).** The loop said "with the pause, the craving passed" (a causal implication the app elsewhere forbids), and the Strategy card's section title was the same string on both branches of a `changed ?` ternary. Both corrected.

**Recommendation: MERGE this pass** (6 copy strings + 1 test, green 1049/0, zero logic touched) — but it is *not* what wins. Two blind reviewers (a committed quitter and a rejection-oriented judge), working independently, landed the product at **~25% for top-3 — "top decile of taste, median on proof, usually finishes fourth."** They converged on findings this copy pass can only partly address: the demo **opens backwards** (both said start with the *moment*, not the argument), one **live line fabricates a felt state** ("today's stress"), and the **AI's necessity is asserted, not shown**. Two of the six fixes below were added *because both reviewers flagged them*. The structural Today-as-counter risk and the "show your inputs / show a rejected proposal" proof gap are out of scope for a copy pass and carried into §14/§17 as the real levers.

---

## 1. Puffley voice guide

**Who Puffley is:** a calm, observant companion who has been paying attention, states only what it actually knows, and gets out of the way. Not a coach, not a therapist, not a cheerleader.

**Four fixed principles**
- **Say what you saw, not what it means.** "Leaving work has preceded a craving" — never "leaving work makes you crave."
- **Uncertainty is a feature, shown not hidden.** Every interpretation carries an out ("It could also be an ordinary end to the day").
- **Shrink over time.** The more Puffley knows, the fewer words it uses and the less it asks.
- **Never punish.** No streaks, no resets, no red, no disappointed mascot.

**Register by moment**

| Moment | Sentence length | Tone | Do | Don't |
|---|---|---|---|---|
| **During a craving** | ≤ 8 words on the primary line; one idea per screen | Steady, present | "Hold. It passes." | Explanations, choices, stats |
| **After success** | 1–2 short sentences | Quiet acknowledgement | "The craving passed." State the fact. | "Amazing!", "You crushed it!", confetti |
| **After a lapse** | 2 sentences max before the forward line | Level, dignified | "You vaped this time — and your progress is intact." | "It's okay!", "Don't worry!", minimising, forced silver-lining |
| **AI interpretation** | Layered: fact → read → alternative → uncertainty | Considered, tentative | Separate the four visually | Fusing read and fact into one confident sentence |
| **Healthcare / safety** | Direct, literal | Plain, no personality | "Puffley doesn't provide medical treatment or advice." | Mascot voice, cleverness, brand warmth |
| **Progressive autonomy** | Shortest of all | Matter-of-fact | "Puffley handled this." | "I know you so well now", omniscience |

**AI interpretation — the four-layer rule (this is the trust engine)**
1. **Known fact** (sensed/logged): "You left work." — neutral ink.
2. **Supported observation**: "This has been a hard window for you." — grounded in counts.
3. **The read** (`Puffley's read`, the interpretation): "Today's stress echoes the tougher afternoons…" — accent, clearly the model's.
4. **Alternative + uncertainty**: "It could also be an ordinary end to the day." — quiet, always present.

**Banned patterns** (enforce in review):
motivational clichés · "you've got this" · therapy-speak ("hold space", "your journey") · any causal verb about outcomes ("made", "caused", "because you…", "worked") · fake certainty / confidence numbers · gratuitous "AI/Claude/agentic/personalised" · mind-reading ("I know exactly how you feel") · exposed architecture ("the model", "the engine", "validator") in normal-user copy · repeated reassurance · streak/guilt/reset language.

---

## 2. Copy-risk inventory (the material findings)

Voice key: I=instructional, S=supportive, E=explanatory, AI=interpretation, D=deterministic fact, SA=safety, H=healthcare, C=CTA.

| # | Current copy | Screen / state | Voice | Risk | Verdict |
|---|---|---|---|---|---|
| 1 | `Puffley's read` / `Puffley, reading today` / `Puffley's reading` | Nudge / Rule-compare / Replay | AI | **Inconsistent** — 3 names, 1 concept | **FIXED → `Puffley's read`** |
| 2 | "…and this time, with the pause, the craving passed." | Loop outcome (What Puffley learned) | D→AI | **Causal overclaim** on n=1; violates app's own doctrine | **FIXED → "you started the pause, and the craving passed"** |
| 3 | `result.changed ? "What I'm changing" : "What I'm changing"` | Strategy card title | AI | **Dead ternary / repeated string**; title says "changing" when nothing changed | **FIXED → no-change branch now "What I'm watching"** |
| 4 | "Tomorrow's already handled." | Prepare header, trusted | S | Mild **overclaim** ("handled" before anything happened) | Keep — high-impact line; flagged optional (§9) |
| 5 | "0 / of 49 today / 49 left today / Tomorrow: 49" + `+1`/`+5` | Today (default landing) | D | **Reads as a puff counter** — contradicts the thesis on the first screen | Structural, not copy → §14 top risk |
| 6 | "I'm having a craving" (orange) vs "Reflect on today" (green), side by side | Today, top | C | Two competing entry CTAs; the recovery value is the left one but they read as equals | §9 optional (hierarchy) |
| 7 | "These are observations from your own records, not statements about what made the difference." | Personal Patterns | E | **Exemplary.** Keep verbatim; it's the honesty benchmark | Do not touch |
| 8 | "Your location never leaves your device — Puffley only works out a 'left work' moment on the phone." | Settings | H/E | **Exemplary** privacy copy | Do not touch |
| 9 | "Puffley offers behavioural support and doesn't provide medical treatment or advice." | Cessation support | H/SA | Correct, necessary, plainly worded | Do not touch |
| 10 | "You vaped this time — and your progress is intact. One moment doesn't erase the days behind it." | Slip recovery | S | Strong; dignified, non-minimising | Do not touch |
| 11 | "Seen this enough times to be sure — I'll just get it ready from now on." | Trusted nudge tag | S | Long for a peak, but it *is* the autonomy proof; legible on device | Keep |
| 12 | "A simple rule / same every day … blind to what today is actually like." | Rule-compare | E | Fair and technically defensible (a geofence rule genuinely only checks place + count) | Do not touch |
| 13 | "No change yet" vs "Plan updated" | Outcome / Strategy / Slip | D | Consistent, honest system-state label used across 3 screens | Do not touch (good reuse) |
| 14 | "How was this calculated?" | Risk window / Patterns | E | Consistent, trustworthy affordance | Do not touch |

**Duplicated ideas expressed differently:** the "AI read" label (#1, fixed). Otherwise the vocabulary is unusually disciplined — "the craving passed", "No change yet / Plan updated", and "How was this calculated?" are reused verbatim across screens, which is *good* consistency, not redundancy.

---

## 3. Screen scorecard (0–10, not inflated)

Dimensions: Clr=clarity, Hier=hierarchy, Emo=emotional fit, Con=concision, Tru=trust, Dist=distinctiveness, Acc=accessibility, Demo=demo readability.

| Screen | Clr | Hier | Emo | Con | Tru | Dist | Acc | Demo | Note |
|---|---|---|---|---|---|---|---|---|---|
| **Today (landing)** | 8 | 7 | 6 | 8 | 6 | 3 | 8 | 7 | Clean, but says "counter", not "companion" |
| **Rule vs Puffley** | 9 | 9 | 8 | 8 | 9 | **10** | 8 | 9 | The strongest screen in the app |
| **Leaving-work nudge** | 8 | 8 | 9 | 7 | 8 | 9 | 8 | 8 | Peak moment; "read" + alternative land well |
| **Trusted nudge** | 9 | 9 | 8 | 8 | 8 | 9 | 8 | 8 | Autonomy proof visible; "Not now" sits low in the sheet |
| **Loop outcome** | 9 | 8 | 8 | 7 | 9 | 8 | 8 | 8 | 1-2-3 structure reads instantly; causal fix helps trust |
| **Slip recovery** | 9 | 8 | **10** | 8 | 9 | 9 | 8 | 8 | Emotionally the best-judged screen |
| **Strategy review** | 7 | 7 | 8 | 6 | 8 | 7 | 8 | 6 | Useful, but densest; nearest thing to an "AI log" |
| **Personal Patterns** | 8 | 8 | 7 | 7 | **10** | 7 | 8 | 6 | Trust benchmark; too dense to project |
| **Settings / privacy** | 9 | 8 | 7 | 8 | **10** | 7 | 8 | 7 | Privacy line is a credibility asset |
| **Cessation / NHS** | 9 | 8 | 8 | 8 | 9 | 6 | 8 | 7 | Right tone for safety; keep out of the main demo |
| **Craving flow (Running)** | 9 | 9 | 9 | **10** | 8 | 7 | 9 | 8 | "Hold. It passes." — model craving copy |

Lowest scores cluster on **distinctiveness of Today** (3) and **demo-readability of the dense analytical screens** (Strategy/Patterns, 6). Both are addressed in the demo scripts (§6) by *what you show and in what order*, not by redesign.

---

## 4. Old → proposed copy (this pass)

| Screen | Old | New | Why |
|---|---|---|---|
| Rule-compare header | "Puffley, reading today" | **"Puffley's read"** | Unify the AI-read label; drop the awkward gerund-comma |
| Replay provenance tag | "Puffley's reading" | **"Puffley's read"** | Same unification; crisper as a provenance chip beside "Recorded by Puffley" / "You said" |
| Loop outcome (learned) | "…with the pause, the craving passed." | **"…you started the pause, and the craving passed."** | Two sequential facts, no implied causation — matches the app's own non-causal standard |
| Strategy card title (no-change) | "What I'm changing" (both branches) | **"What I'm watching"** | Kills the dead ternary; honest when nothing changed; matches the `pause.circle` icon |
| Trusted nudge tag | "Seen this enough times **to be sure** — I'll just get it ready…" | "**This pattern's held steady**, so I'll get it ready for you from now on." | Remove certainty from n≈3 (both reviewers); keep the autonomy meaning |
| Loop outcome (learned) | "…you started the pause, and the craving passed." | "…**you had your pause ready.**" | Drop base-rate causation (Reviewer B); outcome already stated one section above |
| Code comment | "…the 'Puffley, reading today' side…" | "…the 'Puffley's read' side…" | Keep the source consistent with the shipped label |

Not changed on purpose: everything in §2 rows 7–14. Correct copy was left alone.

---

## 5. Selected positioning

- **Primary positioning line:** **"Puffley learns when quitting gets hard, and gets quieter the more it learns you."**
  (Combines the two true, differentiated claims — real-moment support + progressive autonomy — in one breath. Beats a bare "AI recovery companion", which every entrant will say.)
- **Supporting line:** "A slip becomes information, not a reset."
- **Demo opening sentence:** "Every quit-vaping app is a rule that nags you the same way every day. Watch what happens when the app can actually read the day instead."
- **Demo closing sentence:** "The better Puffley gets, the less you hear from it — the goal is a companion that works itself out of a job."
- **App-Store-style description:** "Puffley is a calm companion for cutting down on vaping. It learns the moments that are hard for *you* — like the walk home from work — and quietly prepares support before the craving hits. It never shames a slip; it uses it to plan a better tomorrow. Private by design: your location and your words stay on your phone."
- **Judge-facing technical explanation:** "A deterministic on-device engine owns safety and every action. Claude runs behind a fail-closed proxy on coarse categorical data — no key on device, no coordinates, no raw text — and only *proposes*: it interprets ambiguous context across the user's own competing evidence and may act or stay quiet. The engine validates and disposes of every proposal, so the AI can be wrong without ever being unsafe."
- **User-facing "why Claude" explanation:** "Puffley reads which of *your* days this is — not just where you are — so it only speaks up when today actually looks hard."

Judges and users are addressed differently on purpose: users never see "proxy", "validator", or "deterministic".

---

## 6. The demo scripts

### 6a. 3-minute version (exact) — **REVISED after blind review**

> My first draft opened on the Rule-vs-Puffley screen. **Both blind reviewers independently rejected that** — the user ("the moment, not the argument"; "show me it working before you tell me why it's clever") and the judge ("you're showing me the defence before the exhibit"; "beats 1 and 2 look like the same screen twice"). Reviewer B's fix is adopted below: **replace the authored rule with the same person on two real days** — same geofence, same 5pm exit, opposite decisions, the handful of facts Claude saw visible both times. This makes the AI's necessity *checkable live* instead of asserted, kills the strawman rule, and removes a duplicate screen and one live-latency wait in one stroke.

Pre-flight: proxy warm (fire one live call before you walk on). Never open Today on stage. Stage the two-day contrast so the second day's live call is the only wait.

| Time | Presenter says | On screen | Action / cover |
|---|---|---|---|
| 0:00–0:15 | "This is a companion for cutting down on vaping. Watch it read the same moment on two different days." | **Day A** — leaving work, 5pm | Set the frame in one sentence *first*. |
| 0:15–0:45 | "Tuesday, I leave work. Here's the handful of things it knows — and its read: this looks like a hard afternoon. It offers a pause, with the competing reading right under it." | **Day A nudge** + the inputs Claude saw + "It could also be an ordinary end to the day." | Read the alternative line aloud — the trust beat. |
| 0:45–1:05 | "I start the pause. The craving passes. The loop closes — what happened, what it noticed, what's ready for tomorrow." | **Loop outcome** 1-2-3 card | Scroll once. Land on "Plan updated". |
| 1:05–1:40 | "Now Thursday. **Same place, same time.** But these facts are different — and it reads today as an easy evening and **stays quiet**. That restraint is the one thing a fixed rule can't do." | **Day B** — same geofence/time, different visible inputs → **no nudge** (held-back) | This is the hook, and now it's a demonstration, not a claim. |
| 1:40–2:05 | "The more a pattern holds, the less it asks — the nudge shrinks to one tap." | **Trusted nudge** ("Puffley handled this" → "Start it") | Contrast the shrunk ask against Day A's full nudge. |
| 2:05–2:35 | "And the moment every other app loses you: a slip. No reset, no shame — it uses it to revise the plan." | **Slip recovery** | Let "your progress is intact" sit for a beat. |
| 2:35–3:00 | "Private by design — your location and words never leave the phone. And the better it gets, the less you hear from it: you'll need *it* less over time." | Calm hold on the slip screen / vision | Close. Note the SAMPLE-badge integrity out loud if asked. |

Story arc: **hook**=Day-B restraint, now *shown* (1:05) · **rising tension**=the real-world trigger (0:15) · **AI proof**=two days, opposite decisions, inputs visible (the whole spine) · **emotional peak**=slip recovery (2:05) · **healthcare proof**=privacy + non-causal loop (throughout) · **closed-loop proof**=outcome card (0:45) · **final line**=you'll need it less (2:35, corrected per Reviewer A — the user, not the app, is the subject).

**Where the presenter is still doing the interface's job:** at 1:05 you must *say* "restraint is the one thing a rule can't do" — but now the two-day contrast on screen backs the sentence, so it's a caption, not an argument. Everything else the UI carries.

**Requires a demo helper (does not exist yet):** a two-day staged sequence that shows both live reads with their inputs. This is a *presentation* helper over the real pipeline (permitted), not a logic change — build it before the event, or fall back to the single-nudge + held-back-SAMPLE version and narrate the second day.

**Feature tour risk:** cut Strategy Review, Personal Patterns, Progress, Goal modes, and the NHS surface from the 3-minute run. They are Q&A material. Reviewer B's cheapest high-value add if there's spare time: **one screen where Claude proposes something and the engine visibly rejects it** — it's the only thing that proves the safety layer is real.

### 6b. 90-second version (irreducible)
Rule-compare (held-back) → live leaving-work nudge + read → outcome card → slip recovery → closing line. Drop the trusted-nudge autonomy beat (describe it in one sentence instead of showing it). Same arc, one fewer screen.

### 6c. 30-second pitch (one sentence, one AI moment, one outcome)
"Most quit-vaping apps nag you on the same schedule every day; Puffley reads whether *today* is actually hard — here it decides your evening looks fine and stays quiet — and when you do slip, it turns that into a better plan instead of resetting a streak."

**Never show unless asked in Q&A:** the raw Strategy Review log, Progress charts, Goal-mode picker, the puff counter on Today, any Settings beyond the one privacy line, the offline SAMPLE state (mention it, don't stage it).

---

## 7. AI-presentation audit

Can the user tell the sources apart? Mostly yes, and better than the field:

| Source | How it's marked | Distinguishable? |
|---|---|---|
| Sensed fact | neutral eyebrow ("You left work") | ✅ |
| User-reported | "You said" tag (Replay), input hint | ✅ |
| Deterministic calc | plain counts, "How was this calculated?" | ✅ |
| Claude interpretation | **`Puffley's read`** (now unified), accent + sparkle | ✅ (was ⚠️ — 3 labels) |
| Alternative reading | quiet secondary line, always present | ✅ |
| Engine-approved action | "Plan updated" / "No change yet" chip | ✅ |
| Sample/fallback | **SAMPLE** badge + "not a live call" line | ✅ impossible to confuse |

- **Is "Puffley's read" the best label?** Yes — short, plain-English, possessive (it's *Puffley's*, owned and fallible), and now the single term. Keep.
- **Is "A simple rule" fair?** Yes. A geofence/threshold rule genuinely only checks place + count; the copy says exactly that. Defensible under scrutiny.
- **Does the comparison overstate what rules can do?** No — if anything it's generous to the rule (gives it a coherent sentence). Safe.
- **Evidence chips** ("2 that looked like today", "3 that didn't") are readable and honestly show *contradicting* evidence — rare and credible.
- **Is restraint as visible as action?** Now yes — the held-back variant is a first-class screen with its own green payoff line, and it's the demo's opening beat.
- **Is Strategy Review an "AI log"?** It's the closest thing to one. It survives because it's observational and numberless, but keep it out of the timed demo (§6).
- **Verbosity:** the live outputs are prompt-capped and the views use `fixedSize`; nothing overflowed on device. The one long line ("Seen this enough times…") is the autonomy proof and stays legible.

Every visible claim now supports the thesis sentence — *"A fixed policy reacts to known signals; Claude interprets ambiguous context across competing evidence and may act or stay quiet."* The held-back beat is the literal demonstration of the last clause.

---

## 8. (reviewers — see §9/§10)

---

## 9. Reviewer A — committed quitter (blind)

_Independent reviewer, given only the demo beats + verbatim copy, no product framing, no sight of Reviewer B._

**Scores:** Do-I-get-it **5/10** · Respect **7/10** · Trust **5/10** · Would-I-keep-it **6/10**

**Strongest line:** "A slip is information, not a reset." — the whole product in five words, aimed at the moment every previous attempt died.
**Weakest line:** "So Puffley held back — the rule would have interrupted you; Puffley read today and didn't." — self-congratulation, in green, for a non-event, on the first screen, answering a question the user never asked.

**Key findings (verbatim):**
- **Doesn't understand it for 40+ seconds.** "The first thing you showed me is the app deciding NOT to do anything. That's a strange handshake… 'Why not just a rule?' is an objection I never had." The cold-open answers a question users don't hold before saying what the app is.
- **Respected, not talked down to** — no streaks, no cheerleading, low demands ("more than most of these apps"). Docked for constant third-person ("Puffley noticed/held back/handled") reading as child-directed next to a cutesy name, and for narrating the user's own actions back to them ("What happened: You left work…").
- **The slip screen is the best thing in the product** and addresses the exact failure mode that killed three prior quits — **on one condition:** "'your progress is intact' has to be literally true everywhere else. If I tap through and find a counter that says 0… the sentence becomes a lie." (Directly indicts risk §14.1.)
- **"Today's stress" is mind-reading.** "You don't know I'm stressed. I left a building. Claiming to read my internal state from a geofence is the exact overstep that makes me feel watched instead of helped." Wants "this window has been hard for you before" instead.
- **Hedges are good but watch the dosage:** "One hedge is honesty. Every hedge is hedging" — a confident claim + escape hatch on every read starts to feel like a horoscope.
- **"Puffley handled this" overclaims credit** on the exact screen asking for more trust; "sure" is too big a word for five observations.
- **The closing line is backwards:** "an app that promises it will 'eventually need you less' has it backwards. I don't care what the app needs. Tell me I'll need IT less."
- **The single change:** "Cut the 'Why not just a rule?' screen from the opening and start with the leaving-work nudge — the moment, not the argument… Show me it working before you tell me why it's clever."

**Verdict:** "I'd install it, and I'd probably still have it in a week — more than I can say for the last three." Retention hinges entirely on whether the reads are right on days without a script; "today's stress" is the phrase that will make it feel surveilling the first time it's wrong on a good day.

## 10. Reviewer B — rejection-oriented judge (blind)

_Independent reviewer, given only the demo beats + verbatim copy + the stated architecture, no sight of Reviewer A._

**Scores:** Comprehension **7/10** · AI-necessity **5/10** · Credibility/Healthcare **5/10** · Demo-coherence **6/10** · Memorability **7/10**
**Verdict: BORDERLINE. Top-3 probability: 25%.** "You are in the top decile of taste today and roughly median on proof. That combination usually finishes fourth."

**Strongest line:** "It could also be an ordinary end to the day." — "the best sentence in the entire product. An AI volunteering the interpretation that undercuts its own reason for interrupting you… the one line a rule genuinely would not emit. Build the pitch around this, not the comparison card."
**Weakest line:** "Seen this enough times to be sure…" — certainty from small n, contradicting the uncertainty posture. **Most dangerous line:** "you started the pause, and the craving passed."

**The three rejection reasons (verbatim priority):**
1. **The AI-necessity claim is unfalsifiable from the stage and partly self-refuting.** "You never show the inputs, you tell me the inputs are coarse categories, and you beat a rule you wrote to lose. I cannot distinguish your read from a lookup table… Coarse categories are enumerable. A lookup table over an enumerable input space IS a rule." The comparator is a strawman ("only checks place and a count"); the AI case rests on **one abstention**; and the **fail-closed fallback IS the fixed policy beat 1 discredits** — at highest risk it degrades into the "blind" rule.
2. **Two sentences break clinical trust in the beat meant to build it.** "you started the pause, and the craving passed" claims the base rate (cravings self-terminate in minutes regardless). "Today's stress echoes…" narrates a felt state that may not have been observed — **"an AI telling a patient what they feel… one fabricated interior state costs more than five good features earn."**
3. **Safety is asserted, never demonstrated.** "A validator that never says no is indistinguishable from no validator." No rejected proposal shown, no plan diff behind "[Plan updated]", "learned" = counting (n==3), "trusted" = a threshold on a counter "dressed as the AI maturing."

**Healthcare gaps a clinician asks about (in order):** dose/nicotine strength & trajectory; adjunctive-to-NRT framing; **age gating** (largest vaping cohort is under 25, much under 18 — "a live regulatory issue you appear not to have considered"); withdrawal/mood & a crisis pathway ("if you have one, it isn't on stage"); explicit consent for continuous location; falsifiability ("show you know what evidence would look like"). Credits: naming Marlatt, the SAMPLE badge ("a genuine integrity signal — say it out loud on stage"), the scope disclaimer, "preceded" not "caused", "your progress is intact" paired with a real increase in support.

**Demo:** beats 1–5 are a real spine; 6–7 are an appended tail (Strategy Review "reads as an LLM response pasted into a card"; beat 7 is three features in 20 seconds). The 5–15s live latency at beat 2 is "dead air at your most important moment." Beats 1 and 2 "look like the same screen twice."

**The one change that most moves the verdict:** "Collapse beats 1 and 2 into a single live moment shown on two consecutive days — same geofence, same 5pm exit, opposite decisions — with the inputs Claude received visible on screen both times." It converts the central claim from assertion to something the room can check, kills the strawman (the comparator becomes the other day), and removes the duplicate-screen + one latency wait in one stroke. **Cheapest runner-up:** show one Claude proposal the engine rejects.

---

## 8b. Synthesis — where the two blind reviewers converge (this is the real signal)

Two reviewers who could not see each other's work, from opposite motivations (keep-using vs. reject), **independently agreed on four things**. Convergence across hostile lenses is the strongest evidence in this report:

1. **The demo opens backwards.** A: "start with the moment, not the argument." B: "you're showing me the defence before the exhibit." **Both reject my §6 recommendation to open on Rule-vs-Puffley.** → §6 revised.
2. **"Today's stress" is the single most damaging line** — fabricated interior state from a geofence. A: "makes me feel watched instead of helped." B: "an AI telling a patient what they feel." → §14 risk #1.
3. **The outcome line still overclaims causation** even after my first fix. B named it "most dangerous." → **fixed again** (Fix 6).
4. **"…to be sure" contradicts the uncertainty posture** the product sells. A: "'sure' is a big word for five observations." B: "you cannot sell calibration and certainty in the same three minutes." → **fixed** (Fix 5).

They also independently named the **same strongest asset**: the honest alternative line ("It could also be an ordinary end to the day") / the slip screen. The product's best material is its *humility*, not its cleverness — the pitch should be built on the line a rule can't emit, not on a rule drawn up to lose.

---

## 11. Implemented changes (this pass)

Six copy fixes + one test. The first four were found in the audit; the last two were **added after both blind reviewers independently flagged them** (convergent must-fix).

1. **Unified the AI-read label** to `Puffley's read` — `AgentReasoningCompareView` ("Puffley, reading today"→) and `ReplayCopy.provenanceTag` ("Puffley's reading"→), plus the matching test and a stale source comment. (`AgentNudgeView` already used it.)
2. **Fixed the repeated-sentence bug** in `StrategyView` — the no-change branch now reads "What I'm watching" instead of duplicating "What I'm changing".
3. **Removed the residual causal claim** in `RecoveryLearning`, step 1 ("with the pause, the craving passed" → "you started the pause, and the craving passed").
4. **Test updated:** `ReplayAccessibilityTests` now asserts the unified label.
5. **[post-review] Removed false certainty** in the trusted nudge — "Seen this enough times **to be sure** — I'll just get it ready…" → "**This pattern's held steady**, so I'll get it ready for you from now on." Both reviewers: certainty from n≈3 contradicts the uncertainty posture the product sells.
6. **[post-review] Removed the base-rate/causal juxtaposition** in `RecoveryLearning`, step 2 ("you started the pause, and the craving passed" → "**you had your pause ready**"). Reviewer B's "most dangerous line": cravings self-terminate regardless, and the outcome is already stated in the "What happened" section above it — so the causal restatement was both redundant and misleading. Now states the fact (pattern) + what was different (preparedness), no outcome-causation.

Preserved: all production logic, safety/provenance, online/offline honesty, Dynamic Type (`fixedSize` intact), VoiceOver labels (the changed strings carry their own accessible text). No server prompts touched. No merge performed. Affected suites re-run green after every edit.

---

## 12. Before/after screenshots

Captured from the running Debug build on iPhone 17 (iOS 26.1):
- `01-today.png` — real production Today (the counter-first landing — evidence for §14).
- `10-settings.png` — real Settings + the privacy line (credibility asset).
- `11-nudge.png` — **live** trusted nudge ("Puffley handled this" → "Start it"; live read "Today looks more like the harder evenings you've had after work than the easy ones").

The six changed strings are copy-only within already-verified layouts. `11-nudge.png` is a real render of the trusted-nudge layout that carries Fix 5's familiarity-tag component (showing the pre-change wording); the new string is a drop-in within the identical layout, compiled and test-green. The async live-AI routes (`-strategyReview`, `-agentRuleCompare`) and the nudge-overlay re-capture could not be re-screenshotted reliably this session due to a known simctl timing artifact (the AI routes fire a 5–15s live call and set their destination only on return; the nudge sheet animates up after a variable delay — both race the screenshot). All are code-verified and were screenshot-verified in prior sessions. No changed string sits on an unverified layout, and every edit compiled and passed its suite.

## 13. Final test count
**1049 unit tests, 0 failures** (full `PuffleyTests`). Count unchanged because all six fixes are copy within existing coverage and no test was added or removed (one assertion updated). Affected suites (Replay, RecoveryLoop, ReplayLearning, AgentLiveLoop, PersonalPatternsCopy, MinimumQuestion) re-run green after every edit, including the two post-review fixes.

## 14. Remaining messaging risks (ranked — post-review)

1. **"Today's stress echoes…" fabricates a felt state.** *Both* reviewers' top or near-top concern — "an AI telling a patient what they feel" (judge), "the exact overstep that makes me feel watched" (user). **This is LIVE server-generated output**, not a static string I can fix in this copy pass, so it is flagged, not fixed. Two paths, and which one applies depends on the data: **(a)** if "stress" was *user-reported* (a `CravingTrigger`/`todayDescriptor` the person tagged), surface the provenance — "the stress you noted", not a bare assertion; **(b)** if it was *inferred* from place+time, it must be removed from the prompt's allowed outputs. **Must-fix before the demo** via a server-prompt guardrail (forbid asserting unobserved interior states) + on-screen provenance. Highest single credibility risk in the product.
2. **The AI's necessity is asserted, not demonstrated (structural).** The judge could not distinguish the read from a lookup table because the *inputs are never shown* and the comparator is an authored strawman, and the fail-closed fallback *is* the rule the pitch discredits. The §6 two-day/inputs-visible restructure is the messaging mitigation; a genuine fix ("show one rejected proposal", "show the inputs") is a demo-helper/product change, out of scope here but the biggest available point-gain.
3. **Today is a puff counter, and it's the first screen.** "0 of 49 today / +1 / +5 / Today·Progress·Settings" is the product the thesis disowns; Reviewer A warned the slip screen's "your progress is intact" becomes *a lie* the moment the user taps through to a counter at 0. Not copy — demo around it (§6), and re-frame the landing surface in a future scoped change.
4. **"of 49" seed number** reads as alarming/odd (49 what?). Demo hygiene: seed a smaller, legible baseline.
5. **Cutesy third-person + "Puffley" name.** Both reviewers flagged the constant third-person self-reference and the plush/vape-adjacent name as the thing that reads "wellness app / not serious." Not fixable in copy without a naming decision; note for positioning.
6. **"Tomorrow's already handled." / "Puffley handled this."** mild credit-overclaim ("it got a timer ready; I'm the one who has to not vape"). Watch; candidate for a later softening to "set up"/"got ready".
7. **Trusted-nudge sheet detent** places "Not now" below the initial fold (scroll-reachable). Fine projected; worth a detent tweak.
8. **Strategy Review density** — the nearest thing to an AI log; keep it out of the timed demo (both reviewers).

## 15. Does it communicate "AI recovery companion" without explanation?

**With the revised §6 demo: mostly.** The two-day contrast makes "reads *your* day, not just your location" checkable in ~60 seconds. But per the judge, the *necessity* of AI (vs a good heuristic) is still arguable until the inputs are visible — which is exactly what the revised opening now puts on screen. **On a cold install landing on Today: no** — a new user sees a counter first (risk §14.3). Verdict: it communicates its thesis *when curated and when it shows its inputs*; it does not yet communicate it *by default*, and it does not *prove* AI-necessity without the two-day/inputs move.

## 16. Where the demo should end

**End on the slip recovery**, then the one-line vision. Both blind reviewers independently named it the most memorable asset ("A slip is information, not a reset" — A's single remembered line; "sticks" — B). It's the highest-emotion, most-differentiated beat and it embodies the thesis. Order: autonomy → **slip** → vision line. **But note the reviewers' real priority:** the demo's problem was never the *ending* — it was the *opening and the proof*. Fixing where you *start* (§6) buys more than fixing where you stop. And correct the vision line itself: "**you'll need it less**", not "it will need you less" (Reviewer A).

## 17. Final recommendation

**MERGE this copy pass.** Six strings + one test, green (1049/0 + affected suites re-run green after every edit), reversible, zero logic touched. It removes concrete, convergently-identified credibility liabilities — the multi-named AI, two causal/base-rate overclaims, false certainty from small n, and a dead-ternary title — while adding no risk. Two of the six were added *because* both independent reviewers flagged them, which is the strongest evidence they were real.

**But do not mistake a merged copy pass for a winning demo.** The blind judge put Puffley at **~25% for top-3 — BORDERLINE, "top decile of taste, median on proof, usually finishes fourth."** That gap is *not* closed by copy. It closes with three things this pass deliberately did **not** do (all out of scope for a feature-frozen copy edit, all higher-leverage than anything above):
- **Fix "today's stress"** (a live prompt guardrail against asserting unobserved states) — the single biggest credibility liability.
- **Show the inputs + a second day** in the demo (§6) — converts AI-necessity from assertion to proof.
- **Show one rejected proposal** — the only thing that proves the safety layer is real.

Merge this now; then spend the remaining time before the event on those three, not on more features. The product's best material — its *humility* ("It could also be an ordinary end to the day"; "a slip is information") — is genuinely first-place-grade. What's holding it at fourth is that it currently *tells* the room the AI is necessary instead of *showing* it.
