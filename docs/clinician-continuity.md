# The clinician continuity workflow

The consultation is the source of truth. The clinician never fills in a form: they
talk to their patient as they normally would, and Puffley turns what was agreed into a
Continuity Plan that both of them check before it becomes real.

**The AI never creates authority. The clinician creates authority.** The AI extracts,
organises, verifies and executes — and every claim it makes is quoted.

---

## The flow

| Step | Screen | What holds |
|---|---|---|
| 1 | `ConsentView` | Nothing touches the microphone until the tap. Four honest promises, including that the audio is deleted. |
| 2 | `RecordingView` | Live waveform, no live commentary. Puffley never interrupts because it has nothing to interrupt with. |
| 3 | `ProcessingView` | Two named stages. The audio is destroyed the moment the transcript exists. |
| 4 | `ClarificationView` | One or two questions, **only** if something is genuinely unresolved. Skippable. Asked once, never twice. |
| 5 | `DraftReviewView` | A document, not a form. Every line editable in place; every line's evidence one tap away. |
| 6 | `PatientVerificationView` | "This is what Puffley understood." Both answers are real. |
| 7 | `ClinicianApprovalView` | The only place a draft becomes a plan. Requires the patient's confirmation. |
| 8 | `PlanHandoffView` | A QR code containing the whole plan. Nothing is fetched at scan time. |
| 9 | `ContinuityProofView` | The same question, asked twice through the real code path. |

---

## Where the trust actually comes from

### Every quote is verbatim, and checked twice

`server/consultValidate.js` verifies each quote is a **contiguous substring** of the
turn it names, spoken by the **speaker** it names. `ConsultationGrounding` then re-runs
the same rule on-device against the transcript the device holds — so a draft that
arrived from a stale or modified proxy is still held to it. Both sides normalise
identically (case, curly apostrophes, punctuation), so genuine speech-to-text variation
passes while paraphrases, inventions, stitched-together fragments and misattributions
do not.

An item that fails is **dropped and reported** on the review screen, never silently
discarded. (An imported *plan* is refused whole — a finished instruction set can't be
half-applied. A *draft* is on its way to review, so one bad quote shouldn't throw away
nine good items.)

### Speaker attribution is a guess the clinician can correct

Diarisation labels whoever speaks first as the clinician. That's the best signal
available without voice enrolment, it is sometimes wrong, and `speakerConfidence`
reports when the split is doubtful. Attributing the patient's words to the clinician is
the most damaging error available, so it's visible and reversible rather than buried.

### A plan can only ever subtract

`medication` is refused with or without a plan (`ContinuityAuthority.alwaysProhibited`).
A plan is a QR code with no signature, so it may narrow what Puffley does and never
widen it. The review screen shows the medication boundary with no remove control,
because offering to delete something undeletable would be a lie about who's in charge.

### The clinician's own words never borrow the AI's provenance

An item the clinician typed carries `Copy.clinicianAuthoredSource`, not a fabricated
quote. An item they *edited* keeps its original quote — they changed the phrasing of
something genuinely said.

---

## Running it

```sh
# Proxy (needs ANTHROPIC_API_KEY and ELEVENLABS_API_KEY in server/.env)
cd server && node --env-file=.env index.js
npm run check          # validator selftests, no network, no key

# App
./scripts/verify.sh    # full suite
```

### Demo flags

```sh
-clinicConsultation                      # from consent, the real path (real mic)
-clinicConsultation -clinicStage review  # the draft, with an edit, a removal, an uncertainty
-clinicConsultation -clinicStage clarify # the clarification question
-clinicConsultation -clinicStage verify  # the patient screen
-clinicConsultation -clinicStage approve # the approval gate
-clinicConsultation -clinicStage handoff # the scannable QR
```

Every stage past `consent` is seeded from `ClinicPreviewFixture` — a **real** diarised
consultation and a draft whose every quote passes the app's own grounding check.

### The demo, in ninety seconds

1. Settings → **For clinicians** → *Record a consultation*.
2. Read the four promises aloud. Start recording. Have the consultation.
3. Finish. Transcribing → drafting (~8s on a one-minute consultation).
4. On the review screen, tap a line's source: the exchange appears, with the cited
   words marked *inside* the surrounding sentence and both speakers' turns around it.
5. Edit one line — watch the attribution flip to "You edited this".
6. Show the patient. They confirm. Approve.
7. QR appears. **Tap "See what this changes for them."**

Step 7 is the point. Both answers on that screen come from
`MedicationBoundary.result` — the same function the craving flow calls — asked once with
no plan and once with this plan. Nothing is hardcoded. If the plan stopped changing
Puffley's behaviour, the screen would stop showing a difference.

---

## Verified

- **Live pipeline**, real recorded audio → 11 diarised turns → draft in ~7s, every
  citation independently confirmed verbatim and correctly attributed.
- **The QR on screen** decodes to a real `puffley://plan` URL that the existing patient
  importer accepts — the receiving half needed no change.
- **1,247 tests green**, 51 of them new.

## Known limits

- Speaker mapping is first-speaker-wins; there is no voice enrolment.
- `other-clinical` prohibitions are recorded and displayed but add no detection
  vocabulary — there is no honest keyword set for "clinical in some unspecified way".
- Transcription needs the network. Everything else degrades to writing the plan by
  hand, which is always one tap away.
