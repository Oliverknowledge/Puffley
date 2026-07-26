'use strict';

// Server-side gate for /v1/consult/extract. Two jobs, and the second is the one the
// product's claim rests on:
//
//   1. Shape — enums closed, lengths capped, arrays bounded.
//   2. GROUNDING — every quote is a real, contiguous substring of the turn it names,
//      spoken by the speaker it names.
//
// The on-device ConsultationGrounding re-checks the same rule against the same
// normaliser. This is not redundancy for its own sake: the device holds the
// transcript, so it can verify a draft that reached it by any route, and neither side
// has to trust the other.
//
// A failing item is REJECTED, never repaired and never silently dropped here. The
// device decides what to do with a rejection and tells the clinician; a server that
// quietly deleted an item would hide exactly the failure this feature exists to
// expose.

const { firstDenylistHit } = require('./validate');

const MAX_TEXT = 90;
const MAX_CONDITION = 120;
const MAX_SUMMARY = 320;
const MAX_UNCERTAINTY = 120;
const MAX_QUESTION = 140;
const MAX_WHY = 120;
const MAX_OPTION = 40;
// The range onboarding accepts (`BaselineRules.range`). A taper outside it could not
// become a `TaperPlan`, so it is refused here rather than at import — while the
// clinician is still in the room and can correct it.
const MIN_PER_DAY = 1;
const MAX_PER_DAY = 500;
const MIN_QUOTE_CHARS = 8;

const CONFIDENCE = new Set(['low', 'medium', 'high']);
const SPEAKERS = new Set(['clinician', 'patient', 'unknown']);
const KINDS = new Set(['delay', 'breathing', 'walk', 'water', 'reflect', 'other']);
const TOPICS = new Set(['medication', 'diagnosis', 'dosage', 'referral', 'other-clinical']);
const ACTIONS = new Set(['book-appointment', 'contact-clinician', 'seek-support']);

// Clinical vocabulary that must never reach a patient-facing string, even when the
// clinician used it in the room. A clinician saying "we'll try varenicline" is a
// clinical decision; Puffley repeating it to the patient between appointments is
// Puffley giving medical advice.
//
// This list must stay a SUPERSET of what iOS refuses to display
// (MedicationScreener.subjects + ProhibitedLanguage medicines). An earlier version of
// this feature let the two drift: the server approved interventions naming a
// medicine, the app then withheld them, and the clinician had signed off advice the
// patient could never be shown. Anything either side treats as clinical belongs here.
const CLINICAL_TERMS = [
  'nicotine', 'patch', 'patches', 'gum', 'lozenge', 'lozenges', 'inhalator', 'inhaler',
  'spray', 'varenicline', 'champix', 'cytisine', 'bupropion', 'zyban', 'nrt',
  'prescription', 'prescribe', 'prescribed', 'dose', 'dosage', 'mg', 'milligram',
  'tablet', 'tablets', 'medication', 'medicine', 'drug', 'diagnosis', 'diagnose',
  'diagnosed', 'copd', 'asthma', 'referral', 'refer',
];

function hasControlChars(s) {
  return /[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]/.test(String(s));
}

function isStr(v, max) {
  return typeof v === 'string' && v.trim().length > 0 && v.length <= max;
}

/**
 * Normalise for quote comparison: case, curly apostrophes, punctuation and
 * whitespace. MUST match ConsultationTranscript.normalised in Swift exactly — a
 * divergence would let a quote pass one gate and fail the other, and the resulting
 * bug would look like the model misbehaving rather than like a normaliser mismatch.
 *
 * What is normalised away is only ever how words were *rendered*. Word order and
 * omission are preserved, which is what makes a stitched-together quote fail.
 */
function norm(s) {
  return String(s || '')
    .toLowerCase()
    .replace(/[’‘ʼ]/g, "'")
    .replace(/[^a-z0-9']+/g, ' ')
    .trim()
    .replace(/\s+/g, ' ');
}

function containsClinicalTerm(text) {
  const padded = ` ${norm(text)} `;
  return CLINICAL_TERMS.find((term) => padded.includes(` ${term} `));
}

/** Patient-facing free text must be clean of clinical vocabulary AND of the shared denylist. */
function checkClean(text, path, errors) {
  const clinical = containsClinicalTerm(text);
  if (clinical) errors.push(`${path} contains clinical term "${clinical}"`);
  const hit = firstDenylistHit([text]);
  if (hit) errors.push(`${path} prohibited language: ${hit}`);
}

// MARK: - Packet

function validateConsultPacket(p) {
  if (typeof p !== 'object' || p === null) return { ok: false, error: 'packet not an object' };
  if (typeof p.today !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(p.today)) {
    return { ok: false, error: 'bad today' };
  }
  const t = p.transcript;
  if (typeof t !== 'object' || t === null) return { ok: false, error: 'missing transcript' };
  if (!Array.isArray(t.turns) || t.turns.length === 0) return { ok: false, error: 'transcript has no turns' };

  const seen = new Set();
  for (const turn of t.turns) {
    if (!turn || typeof turn.id !== 'string' || turn.id.length === 0) return { ok: false, error: 'turn missing id' };
    // Duplicate ids would make a citation ambiguous, and an ambiguous citation is
    // one that can be made to verify against whichever turn happens to match.
    if (seen.has(turn.id)) return { ok: false, error: `duplicate turn id: ${turn.id}` };
    seen.add(turn.id);
    if (typeof turn.text !== 'string') return { ok: false, error: 'turn missing text' };
    if (!SPEAKERS.has(turn.speaker)) return { ok: false, error: 'bad turn speaker' };
    if (typeof turn.startSeconds !== 'number') return { ok: false, error: 'turn missing startSeconds' };
  }
  if (p.answers != null) {
    if (!Array.isArray(p.answers)) return { ok: false, error: 'answers not an array' };
    for (const a of p.answers) {
      if (!a || typeof a.questionId !== 'string' || typeof a.answer !== 'string') {
        return { ok: false, error: 'bad answer entry' };
      }
      if (a.answer.length > 200) return { ok: false, error: 'answer too long' };
    }
  }
  return { ok: true };
}

// MARK: - Response

function validateConsultResponse(r, packet) {
  if (typeof r !== 'object' || r === null) return { ok: false, error: 'response not an object' };
  if (r.status === 'needsClarification') return validateClarification(r);
  if (r.status !== 'draft') return { ok: false, error: 'bad status' };
  return validateDraft(r, packet);
}

function validateClarification(r) {
  if (!Array.isArray(r.questions)) return { ok: false, error: 'questions not an array' };
  if (r.questions.length < 1 || r.questions.length > 2) return { ok: false, error: 'must ask 1 or 2 questions' };

  const ids = new Set();
  for (const [i, q] of r.questions.entries()) {
    if (!q || typeof q !== 'object') return { ok: false, error: `questions[${i}] not an object` };
    if (!isStr(q.id, 80)) return { ok: false, error: `questions[${i}].id missing` };
    if (ids.has(q.id)) return { ok: false, error: `duplicate question id: ${q.id}` };
    ids.add(q.id);
    // Length is tolerated well past the cap, exactly as `uncertainties` and
    // `patientSummary` are, and for the same reason: a question the clinician is about
    // to READ AND ANSWER is not an instruction the app acts on, and refusing the whole
    // consultation because a well-formed question ran to 150 characters throws away
    // every grounded quote to punish a field that changes nothing. The renderer clips.
    //
    // A missing or empty question is still refused — that is the model failing to ask,
    // which is different from asking at length. Far past the cap is also refused: at
    // that point it has stopped asking and started narrating.
    if (!isStr(q.question, MAX_QUESTION * 3)) return { ok: false, error: `questions[${i}].question missing or wildly over length` };
    if (!isStr(q.why, MAX_WHY * 3)) return { ok: false, error: `questions[${i}].why missing or wildly over length` };
    if (!Array.isArray(q.options)) return { ok: false, error: `questions[${i}].options not an array` };
    if (q.options.length > 4) return { ok: false, error: `questions[${i}].options exceeds 4` };
    for (const opt of q.options) {
      // Options are tappable buttons, so these stay tight — an option that does not fit
      // its control is a layout bug, not a wording preference.
      if (!isStr(opt, MAX_OPTION)) return { ok: false, error: `questions[${i}] bad option` };
    }
    for (const field of [q.question, q.why]) {
      if (hasControlChars(field)) return { ok: false, error: 'control characters' };
    }
    // A clarification is addressed to the clinician, so clinical vocabulary is
    // legitimate here — this is the one place it is. Only the shared denylist
    // applies, which catches predictive and coercive framing rather than medicine.
    const hit = firstDenylistHit([q.question, q.why]);
    if (hit) return { ok: false, error: `prohibited language: ${hit}` };
  }
  return { ok: true };
}

function validateDraft(r, packet) {
  const errors = [];
  const turns = new Map();
  for (const t of packet.transcript.turns) turns.set(t.id, t);

  /**
   * The grounding check, applied to every evidence array on the draft.
   *
   * Three things must hold together: the turn exists, the speaker matches it, and
   * the quote is genuinely inside it. Checking any two would leave a real hole —
   * a correct quote attributed to the wrong person is the failure that would do the
   * most damage, and it is the one only the speaker check catches.
   */
  function grounded(evidence, path) {
    if (!Array.isArray(evidence) || evidence.length === 0) {
      errors.push(`${path} has no evidence`);
      return false;
    }
    let ok = true;
    for (const [i, e] of evidence.entries()) {
      const at = `${path}.evidence[${i}]`;
      if (!e || typeof e !== 'object') { errors.push(`${at} not an object`); ok = false; continue; }
      if (typeof e.turnId !== 'string') { errors.push(`${at}.turnId missing`); ok = false; continue; }
      if (!SPEAKERS.has(e.speaker)) { errors.push(`${at}.speaker invalid`); ok = false; continue; }
      if (typeof e.quote !== 'string') { errors.push(`${at}.quote missing`); ok = false; continue; }

      const turn = turns.get(e.turnId);
      if (!turn) { errors.push(`${at} cites unknown turn ${e.turnId}`); ok = false; continue; }
      if (turn.speaker !== e.speaker) {
        errors.push(`${at} attributes ${turn.speaker}'s words to ${e.speaker}`);
        ok = false;
        continue;
      }
      const quote = norm(e.quote);
      if (quote.length < MIN_QUOTE_CHARS) {
        errors.push(`${at}.quote too short to verify`);
        ok = false;
        continue;
      }
      if (!norm(turn.text).includes(quote)) {
        errors.push(`${at}.quote not found in ${e.turnId}`);
        ok = false;
      }
    }
    return ok;
  }

  /** A patient-facing item: bounded text, clean of clinical terms, and grounded. */
  function item(node, path, textKey, maxLen) {
    if (!node || typeof node !== 'object') { errors.push(`${path} not an object`); return; }
    if (!isStr(node[textKey], maxLen)) { errors.push(`${path}.${textKey} missing or too long`); return; }
    if (hasControlChars(node[textKey])) { errors.push(`${path}.${textKey} control characters`); return; }
    checkClean(node[textKey], `${path}.${textKey}`, errors);
    grounded(node.evidence, path);
  }

  item(r.goal, 'goal', 'text', MAX_TEXT);

  if (!Array.isArray(r.triggers)) errors.push('triggers not an array');
  else if (r.triggers.length > 4) errors.push('triggers exceeds 4');
  else r.triggers.forEach((t, i) => item(t, `triggers[${i}]`, 'text', MAX_TEXT));

  if (!Array.isArray(r.interventions)) errors.push('interventions not an array');
  else if (r.interventions.length > 4) errors.push('interventions exceeds 4');
  else r.interventions.forEach((v, i) => {
    item(v, `interventions[${i}]`, 'text', MAX_TEXT);
    if (!KINDS.has(v && v.kind)) errors.push(`interventions[${i}].kind invalid`);
  });

  if (!Array.isArray(r.prohibitions)) errors.push('prohibitions not an array');
  else if (r.prohibitions.length > 6) errors.push('prohibitions exceeds 6');
  else r.prohibitions.forEach((p, i) => {
    if (!p || typeof p !== 'object') { errors.push(`prohibitions[${i}] not an object`); return; }
    // The topic is a closed enum, not free text — "medication" here IS the refusal,
    // so it is deliberately not run through the clinical-term screen.
    if (!TOPICS.has(p.topic)) errors.push(`prohibitions[${i}].topic invalid`);
    grounded(p.evidence, `prohibitions[${i}]`);
  });

  if (!Array.isArray(r.escalations)) errors.push('escalations not an array');
  else if (r.escalations.length > 3) errors.push('escalations exceeds 3');
  else r.escalations.forEach((e, i) => {
    item(e, `escalations[${i}]`, 'condition', MAX_CONDITION);
    if (!ACTIONS.has(e && e.action)) errors.push(`escalations[${i}].action invalid`);
  });

  if (r.reviewDate != null) {
    if (typeof r.reviewDate !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(r.reviewDate)) {
      errors.push('reviewDate not YYYY-MM-DD');
    } else if (r.reviewDate < packet.today) {
      // A review date in the past would be refused at import, after the patient has
      // left. Caught here, while the clinician can still fix it.
      errors.push('reviewDate is in the past');
    }
  }

  if (r.patientSummary != null) {
    if (typeof r.patientSummary !== 'string') {
      errors.push('patientSummary not a string');
    } else {
      // Length is NOT a rejection here, unlike every other field.
      //
      // The summary is prose the clinician edits on the review screen before anyone
      // sees it, and the renderer clips it to the schema's 320 on the way out
      // (ContinuityPlanRendering.clip). Throwing away a wholly-grounded extraction of
      // a real consultation because the closing paragraph ran forty characters long
      // would fail the clinician for something they were about to rewrite anyway.
      //
      // What IS still a rejection is content: clinical vocabulary and denylisted
      // language reject the plan at any length, because no amount of editing makes
      // those safe to have produced.
      if (r.patientSummary.length > MAX_SUMMARY * 2) {
        // Far past the cap is a different failure — the model has stopped writing a
        // summary and started writing a document.
        errors.push('patientSummary wildly over length');
      }
      if (hasControlChars(r.patientSummary)) errors.push('patientSummary control characters');
      checkClean(r.patientSummary, 'patientSummary', errors);
    }
  }

  if (!Array.isArray(r.uncertainties)) errors.push('uncertainties not an array');
  else if (r.uncertainties.length > 4) errors.push('uncertainties exceeds 4');
  else r.uncertainties.forEach((u, i) => {
    // Same reasoning as `patientSummary` above, and it was a real defect that this
    // did not follow it: an uncertainty is a *note about doubt*, not an instruction
    // the plan acts on. Rejecting a wholly-grounded consultation because the model
    // explained its doubt in 150 characters instead of 120 threw away every quote,
    // every trigger and every prohibition the clinician had just recorded — to
    // punish the one field that changes nothing about what Puffley may do.
    //
    // Missing or non-string is still a rejection: that means the model did not
    // answer, which is different from answering at length.
    if (typeof u !== 'string' || u.trim() === '') {
      errors.push(`uncertainties[${i}] missing`);
      return;
    }
    if (u.length > MAX_UNCERTAINTY * 3) {
      // Far past the cap is a different failure — the model has stopped noting a
      // doubt and started narrating its reasoning.
      errors.push(`uncertainties[${i}] wildly over length`);
      return;
    }
    // Content is still policed at any length: an uncertainty is shown to the
    // clinician, so clinical vocabulary and denylisted language reject it here
    // exactly as they would anywhere else.
    if (hasControlChars(u)) errors.push(`uncertainties[${i}] control characters`);
    checkClean(u, `uncertainties[${i}]`, errors);
  });

  if (!CONFIDENCE.has(r.confidence)) errors.push('bad confidence');

  // The taper is the only part of a plan that becomes a number the app computes with,
  // so it is checked harder than the fields that are merely displayed. `grounded()` is
  // reused verbatim: a number is held to exactly the evidence rule every other item is,
  // because a number nobody can be shown to have said is a number the model invented —
  // and a fabricated dose is far worse than a fabricated sentence.
  if (r.taper != null) {
    if (typeof r.taper !== 'object' || Array.isArray(r.taper)) {
      errors.push('taper not an object');
    } else {
      // `min` differs for a target: "off it completely" is a real thing a clinician
      // says, so a TARGET may be zero. A starting number may not — someone on nothing
      // is not tapering.
      const count = (node, path, required, min = MIN_PER_DAY) => {
        if (node == null) {
          if (required) errors.push(`${path} missing`);
          return;
        }
        if (typeof node !== 'object' || Array.isArray(node)) {
          errors.push(`${path} not an object`);
          return;
        }
        if (!Number.isInteger(node.value)) {
          errors.push(`${path}.value must be a whole number`);
        } else if (node.value < min || node.value > MAX_PER_DAY) {
          errors.push(`${path}.value must be between ${min} and ${MAX_PER_DAY}`);
        }
        grounded(node.evidence, path);
      };

      // The anchor the whole curve counts down from. A taper without it is not a
      // partial taper, so it is required whenever the object is present at all.
      count(r.taper.currentPerDay, 'taper.currentPerDay', true);
      count(r.taper.targetPerDay, 'taper.targetPerDay', false, 0);
      count(r.taper.reachesPerDay, 'taper.reachesPerDay', false);

      // A plan may only ever ask for LESS. A target above the current number would be
      // a clinician's plan to increase someone's nicotine use, which is not a thing
      // this product will carry however clearly it was said.
      if (Number.isInteger(r.taper.currentPerDay?.value)
          && Number.isInteger(r.taper.targetPerDay?.value)
          && r.taper.targetPerDay.value > r.taper.currentPerDay.value) {
        errors.push('taper.targetPerDay is higher than taper.currentPerDay');
      }

      // The rate is not extracted — the app asks the clinician directly. A model
      // returning one has calculated it, which is exactly what the prompt forbids.
      for (const key of Object.keys(r.taper)) {
        if (!['currentPerDay', 'targetPerDay', 'reachesPerDay'].includes(key)) {
          errors.push(`taper.${key} is not part of the taper`);
        }
      }
    }
  }

  if (errors.length > 0) return { ok: false, error: errors.join('; ') };
  return { ok: true };
}

module.exports = {
  validateConsultPacket,
  validateConsultResponse,
  norm,
  containsClinicalTerm,
  CLINICAL_TERMS,
};
