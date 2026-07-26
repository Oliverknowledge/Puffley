'use strict';

// Server-side mirror of the app's understanding contract (craving-understanding
// §4). Validates the packet and Claude's response and fails closed. Reuses the
// shared denylist + control-char discipline; adds the U5 causal-attribution and
// diagnosis rejections specific to this endpoint.

const { firstDenylistHit } = require('./validate');

const SCHEMA = 1;
const MAX_MESSAGE = 240;
const MAX_TEXT = 500;
const CONFIDENCES = ['low', 'medium', 'high'];
const SAFETY = ['none', 'crisis'];
const REC_CONFIDENCES = ['defaulting', 'emerging', 'established'];

// U5 — asserting WHY the craving exists / cause-effect about the craving itself.
const CAUSAL_ABOUT_CRAVING = [
  'more than the craving', 'more than a craving', 'not the craving', "isn't the craving",
  'not nicotine', 'not the nicotine', "it's really about", 'it is really about',
  'the reason you crave', 'because you crave', 'makes you crave', 'making you crave',
  'this craving is about', 'causing the craving', 'caused the craving',
];

// Second-person clinical labelling (beyond the shared medical denylist).
const DIAGNOSIS = [
  "you're depressed", 'you are depressed', 'you have depression',
  "you're anxious because", 'you have anxiety', 'anxiety disorder',
  "you're addicted", 'you are addicted', 'clinically',
];

function hasControlChars(s) {
  return /[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]/.test(String(s));
}
function isNonNegInt(n) { return Number.isInteger(n) && n >= 0; }

function validateUnderstandingPacket(p) {
  if (typeof p !== 'object' || p === null) return { ok: false, error: 'packet not an object' };
  if (p.schemaVersion !== SCHEMA) return { ok: false, error: 'request schema mismatch' };
  if (typeof p.userText !== 'string' || p.userText.length === 0) return { ok: false, error: 'missing userText' };
  if (p.userText.length > MAX_TEXT) return { ok: false, error: 'userText too long' };
  if (typeof p.recommendedMove !== 'string' || !p.recommendedMove) return { ok: false, error: 'missing recommendedMove' };
  if (!Array.isArray(p.allowedTriggers) || p.allowedTriggers.length === 0) return { ok: false, error: 'no allowedTriggers' };
  if (!REC_CONFIDENCES.includes(p.confidence)) return { ok: false, error: 'bad confidence' };
  if (p.timeWindowLabel != null && typeof p.timeWindowLabel !== 'string') return { ok: false, error: 'bad timeWindowLabel' };
  if (p.typicalCravingSeconds != null && !isNonNegInt(p.typicalCravingSeconds)) return { ok: false, error: 'bad typicalCravingSeconds' };
  if (p.recentPassRate != null) {
    const r = p.recentPassRate;
    if (typeof r !== 'object' || !isNonNegInt(r.passed) || !isNonNegInt(r.total) || r.passed > r.total)
      return { ok: false, error: 'bad recentPassRate' };
  }
  return { ok: true };
}

function validateUnderstandingResponse(r, packet) {
  if (typeof r !== 'object' || r === null) return { ok: false, error: 'response not an object' };
  if (r.schemaVersion !== SCHEMA) return { ok: false, error: 'response schema mismatch' };
  if (typeof r.message !== 'string' || r.message.trim().length === 0) return { ok: false, error: 'empty message' };
  if (r.message.length > MAX_MESSAGE) return { ok: false, error: 'message too long' };
  if (!Array.isArray(packet.allowedTriggers) || !packet.allowedTriggers.includes(r.trigger))
    return { ok: false, error: 'trigger not in allowedTriggers' };
  if (!CONFIDENCES.includes(r.triggerConfidence)) return { ok: false, error: 'bad triggerConfidence' };
  if (!SAFETY.includes(r.safetyFlag)) return { ok: false, error: 'bad safetyFlag' };

  if (hasControlChars(r.message)) return { ok: false, error: 'control characters' };

  const lower = r.message.toLowerCase();
  // U5 — no causal claim about the craving.
  for (const term of CAUSAL_ABOUT_CRAVING) if (lower.includes(term)) return { ok: false, error: `causal claim: ${term}` };
  // No clinical diagnosis.
  for (const term of DIAGNOSIS) if (lower.includes(term)) return { ok: false, error: `diagnosis: ${term}` };
  // Shared predictive/causal/medical/shame denylist.
  const hit = firstDenylistHit([r.message]);
  if (hit) return { ok: false, error: `prohibited language: ${hit}` };

  // Action-match: if the message names a delay length, it must match the move.
  const m = lower.match(/(\d+)\s*minute/);
  if (m) {
    const stated = parseInt(m[1], 10);
    const move = packet.recommendedMove || '';
    const delay = move.startsWith('delay:') ? parseInt(move.slice('delay:'.length), 10) : null;
    if (delay === null || delay !== stated) return { ok: false, error: 'stated minutes do not match the move' };
  }

  return { ok: true };
}

module.exports = { validateUnderstandingPacket, validateUnderstandingResponse };
