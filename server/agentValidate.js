'use strict';

// Server-side mirror of the Real-World Recovery Agent contract. Validates the
// agent packet and Claude's structured proposal, and fails closed. The on-device
// AgentProposalValidator re-checks everything after this — this is defence in
// depth, not the only gate.

const { firstDenylistHit } = require('./validate');

const MAX_REASON = 160;
const MAX_INTERP = 240;
const CONFIDENCE = new Set(['low', 'medium', 'high']);
const ACTIONS = new Set(['startPreparedPause', 'none']);

// Predictive / certain / coercive framing the agent must never use — mirrors
// Swift's ProhibitedAgentLanguage.phrases so both sides reject the same text.
const AGENT_PROHIBITED = [
  'we know', "you're about to", 'you are about to', 'about to vape',
  'you will vape', "you'll vape", 'going to vape', 'predict', 'prediction',
  'definitely', 'certain', 'guaranteed', 'always vape', 'you need to',
  'you must', 'detected that you', 'we can tell',
];

function hasControlChars(s) {
  return /[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]/.test(String(s));
}
function isInt(n) { return Number.isInteger(n); }
function prohibitedHit(s) {
  const lower = String(s).toLowerCase();
  return AGENT_PROHIBITED.find((p) => lower.includes(p)) || firstDenylistHit([s]);
}

function validateAgentPacket(p) {
  if (typeof p !== 'object' || p === null) return { ok: false, error: 'packet not an object' };
  if (typeof p.signal !== 'string') return { ok: false, error: 'missing signal' };
  if (typeof p.placeLabel !== 'string' || p.placeLabel.length === 0) return { ok: false, error: 'missing placeLabel' };
  if (!isInt(p.localHour) || p.localHour < 0 || p.localHour > 23) return { ok: false, error: 'bad localHour' };
  if (!isInt(p.weekday) || p.weekday < 1 || p.weekday > 7) return { ok: false, error: 'bad weekday' };
  if (!isInt(p.priorCravingsInContext) || p.priorCravingsInContext < 0) return { ok: false, error: 'bad priorCravingsInContext' };
  if (p.preparation !== 'prepared' && p.preparation !== 'unprepared') return { ok: false, error: 'bad preparation' };
  if (!Array.isArray(p.evidence)) return { ok: false, error: 'evidence not an array' };
  for (const e of p.evidence) {
    if (!e || typeof e.id !== 'string' || typeof e.descriptor !== 'string') return { ok: false, error: 'bad evidence entry' };
  }
  return { ok: true };
}

function validateAgentResponse(r, packet) {
  if (typeof r !== 'object' || r === null) return { ok: false, error: 'response not an object' };

  // Enum fields.
  if (!CONFIDENCE.has(r.confidence)) return { ok: false, error: 'bad confidence' };
  if (!ACTIONS.has(r.proposedActionID)) return { ok: false, error: 'action not allowlisted' };

  // Interpretation + alternative.
  if (typeof r.interpretation !== 'string' || r.interpretation.trim().length === 0) return { ok: false, error: 'empty interpretation' };
  if (r.interpretation.length > MAX_INTERP) return { ok: false, error: 'interpretation too long' };
  if (r.alternativeInterpretation != null) {
    if (typeof r.alternativeInterpretation !== 'string') return { ok: false, error: 'bad alternativeInterpretation' };
    if (r.alternativeInterpretation.length > MAX_INTERP) return { ok: false, error: 'alternative too long' };
  }

  // Evidence arrays must be grounded: every cited ID was supplied.
  const supplied = new Set((packet.evidence || []).map((e) => e.id));
  for (const key of ['supportingEvidenceIDs', 'contradictingEvidenceIDs']) {
    if (!Array.isArray(r[key])) return { ok: false, error: `${key} not an array` };
    for (const id of r[key]) if (!supplied.has(id)) return { ok: false, error: `ungrounded ${key}: ${id}` };
  }

  // Reason: required iff an action is proposed; length-bounded; calm.
  if (typeof r.userFacingReason !== 'string') return { ok: false, error: 'missing userFacingReason' };
  if (r.proposedActionID === 'startPreparedPause') {
    if (r.userFacingReason.trim().length === 0) return { ok: false, error: 'empty reason for action' };
    if (r.userFacingReason.length > MAX_REASON) return { ok: false, error: 'reason too long' };
    // An action can only be proposed when a prepared plan exists.
    if (packet.preparation !== 'prepared') return { ok: false, error: 'action proposed while unprepared' };
  }

  // No prediction / coercion / certainty anywhere the user could see or that
  // frames the interpretation.
  for (const field of [r.interpretation, r.alternativeInterpretation || '', r.userFacingReason]) {
    if (hasControlChars(field)) return { ok: false, error: 'control characters' };
    const hit = prohibitedHit(field);
    if (hit) return { ok: false, error: `prohibited language: ${hit}` };
  }

  return { ok: true };
}

module.exports = { validateAgentPacket, validateAgentResponse };
