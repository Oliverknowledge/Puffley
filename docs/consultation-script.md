# The consultation — what to actually say

Two people, about **50 seconds**. You are the clinician; your friend is Sam, the patient.

Record it in the app: **Settings → gear → the clinic flow**, or launch straight in with
`-clinicConsultation`. Tap record, have the conversation, tap stop.

**Do not read this like a script.** Talk over each other a bit, hesitate, say "erm". The
whole claim is that this works on a real consultation, and a stilted read-through is the
one thing that makes it look staged. Every line below is here because it makes something
specific appear on the review screen — the wording matters, the delivery doesn't.

---


## The script

> **YOU (clinician):** Good to see you, Sam. How's the vaping been since we last spoke?
>
> **SAM (patient):** Not great, honestly. I'm on about fifteen a day at the moment —
> more when work's busy.
>
> **YOU:** And when's it hardest?
>
> **SAM:** The drive home is the worst bit. I've always got one in the car.
>
> **YOU:** Right. Let's have Puffley get you to hold off ten minutes before you reach
> for it on that drive.
>
> **SAM:** I can try that. I'd like to be under five a day by the autumn.
>
> **YOU:** That's a reasonable target. One thing though — I'd rather you didn't ask the
> app about the patches. Bring that to me next time.
>
> **SAM:** Okay, fair enough.
>
> **YOU:** And if you have three difficult days in a row, book an appointment rather
> than waiting it out. 

---

## What each line is doing

| Line | Makes this appear |
|---|---|
| "about fifteen a day" | **the taper's starting number** — 15, quoted to Sam |
| "the drive home is the worst bit" | **a trigger**, attributed to the patient |
| "hold off ten minutes" | **an intervention**, `kind: delay` — this is what later shows up mid-craving as *"Dr … asked Puffley to offer this"* |
| "under five a day" | **the target** |
| "didn't ask the app about the patches" | **the medication prohibition** — the trust beat |
| "three difficult days in a row / book an appointment" | **the escalation rule** |
| "the 23rd of August" | **the review date** |

Seven items, each one traceable to a sentence somebody said.

---

## Verified — this exact script works

`./scripts/verify-consultation-script.sh` speaks every line above in two voices, sends
the audio through the deployed Scribe and live Claude, and checks all seven items land.
Last run: **9 turns diarised correctly, 8/8 quotes verbatim, all seven items, 0
ungrounded.** Taper 15 → 5, rate left null, review date resolved to 2026-08-23.

Re-run it if you change a line.

Two things that run revealed:

- **Say numbers however feels natural.** Scribe normalises "fifteen" to "15" on the way
  through, and the grounding still holds because the quote is checked against the
  *transcript*, not against what you think you said. Don't worry about it.
- **It mis-heard "Puffley" as "Puffaly"** — in the clinician's line about holding off ten
  minutes. It made no difference: the extracted quote matched the transcript exactly, and
  the app's own name is not something any item depends on. Worth knowing so you don't
  stop and re-record when you see it on screen.

---

## What NOT to say

- **Don't state a weekly percentage.** Leave the rate unsaid. Puffley will then *ask you*
  — out loud, in the ElevenLabs voice — "How quickly should Sam cut down each week?
  Gently, steady, or faster?" That question is one of the best moments in the demo, and
  saying "cut down ten percent a week" removes it.
- **Don't say a drug name beyond "the patches".** "Patches" is enough to fire the
  prohibition. Naming a dose ("21mg") is fine in the room — the extractor records the
  prohibition and never repeats the number — but there is no upside to it.
- **Don't rush the last line.** The review date is the thing most likely to be missed by
  the transcription, and without it Puffley asks a clarifying question about timing
  instead of the pace question, which is the less interesting one.

---

## If something goes wrong

| If | Then |
|----|------|
| A quote looks wrong on the review screen | Tap it. Every item is editable, and an edited one keeps its original source. That's a feature — show it |
| An item was invented or misattributed | It gets **dropped and reported** on the review screen, not silently binned. Also worth showing |
| Only one voice was picked up | You get the unattributed path: real quotes, no speaker named on any of them, approval held until you vouch for it. Say that out loud — most teams would fake a speaker label |
| Transcription fails entirely | *"Write the plan by hand"* is offered. Don't use it on stage; re-record |

---

## Then, immediately after approving

The plan is now live on the device. Trigger a craving (`-actionCraving`, or tap
**"I'm having a craving"**) and the wait it offers carries **your** sentence:

> *Dr … asked Puffley to offer this*
> *"hold off ten minutes before you reach for it"*

That is the whole product in one screen: a clinician spoke for fifty seconds, and now the
app behaves inside what they said, attributed, at the moment it matters.

---

## Timing

Roughly 50 seconds of speech. Extraction takes **5–18 seconds** after you stop recording.
Fill it: *"It's transcribing what we said, then pulling out only the things one of us
actually put into words."*
