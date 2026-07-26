'use strict';

// Server-side mirror of the ClaudeTransitionProposal contract. Validates the
// strategy packet and Claude's proposal, fails closed. The on-device
// RecoveryTransitionValidator re-checks everything after this — defence in depth.

const { firstDenylistHit } = require('./validate');

const KINDS = new Set([
  'hypothesisCreated', 'hypothesisStrengthened', 'triggerShiftDetected',
  'learningQuestionCreated', 'noChangeInsufficientEvidence',
]);
const CONFIDENCE = new Set(['insufficient', 'low', 'medium', 'high']);
// Causal / certainty language the strategy layer must never use.
const CAUSAL = [
  'caused', 'causes', 'because of', 'proves', 'proved', 'made you', 'led to',
  'leads to', 'due to', 'definitely', 'guarantee', 'guarantees', 'certainly',
];

function hasControlChars(s) { return /[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]/.test(String(s)); }
function prohibited(s) {
  const lower = String(s).toLowerCase();
  return CAUSAL.find((p) => lower.includes(p)) || firstDenylistHit([s]);
}

function validateStrategyPacket(p) {
  if (typeof p !== 'object' || p === null) return { ok: false, error: 'packet not an object' };
  if (!Number.isInteger(p.schemaVersion)) return { ok: false, error: 'missing schemaVersion' };
  if (!Array.isArray(p.evidence)) return { ok: false, error: 'evidence not an array' };
  for (const e of p.evidence) {
    if (!e || typeof e.id !== 'string') return { ok: false, error: 'bad evidence entry' };
  }
  if (p.hypotheses != null && !Array.isArray(p.hypotheses)) return { ok: false, error: 'hypotheses not an array' };
  return { ok: true };
}

function validateStrategyResponse(r, packet) {
  if (typeof r !== 'object' || r === null) return { ok: false, error: 'response not an object' };
  if (r.schemaVersion !== packet.schemaVersion) return { ok: false, error: 'schemaVersion mismatch' };
  if (!KINDS.has(r.proposedTransitionKind)) return { ok: false, error: 'unknown transition kind' };
  if (!CONFIDENCE.has(r.confidence)) return { ok: false, error: 'bad confidence' };
  if (typeof r.allowsNoChange !== 'boolean') return { ok: false, error: 'allowsNoChange not bool' };
  if (typeof r.provenance !== 'string' || r.provenance.trim().length === 0) return { ok: false, error: 'empty provenance' };
  if (typeof r.uncertainty !== 'string' || r.uncertainty.trim().length === 0) return { ok: false, error: 'empty uncertainty' };
  if (typeof r.payload !== 'object' || r.payload === null) return { ok: false, error: 'missing payload' };

  // Evidence grounding: every cited ID was supplied.
  if (!Array.isArray(r.evidenceReferences)) return { ok: false, error: 'evidenceReferences not an array' };
  const supplied = new Set((packet.evidence || []).map((e) => e.id));
  for (const id of r.evidenceReferences) if (!supplied.has(id)) return { ok: false, error: `ungrounded evidence: ${id}` };

  // A strengthen must target a real hypothesis id.
  if (r.proposedTransitionKind === 'hypothesisStrengthened') {
    const hypIds = new Set((packet.hypotheses || []).map((h) => h.id));
    if (!hypIds.has(r.payload.hypothesisID)) return { ok: false, error: 'strengthen target not found' };
  }

  // No causal / certainty language anywhere the user could see.
  for (const field of [r.provenance, r.uncertainty, ...Object.values(r.payload).map(String)]) {
    if (hasControlChars(field)) return { ok: false, error: 'control characters' };
    const hit = prohibited(field);
    if (hit) return { ok: false, error: `prohibited language: ${hit}` };
  }
  return { ok: true };
}

module.exports = { validateStrategyPacket, validateStrategyResponse };
