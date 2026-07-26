'use strict';

// Server-side mirror of the app's moment contract (craving-recommendation §8;
// ClaudeMoment.swift `ClaudeMomentValidator`). Validates BOTH the incoming
// packet and Claude's response, and fails closed: an invalid line is never
// returned to the app (which falls back to its deterministic composed line).
//
// Reuses the shared denylist + control-char scan from validate.js so the moment
// endpoint and the plan endpoint can never drift apart on prohibited language.

const { firstDenylistHit } = require('./validate');

const MOMENT_SCHEMA_REQUEST = 1;
const MOMENT_SCHEMA_RESPONSE = 1;
const MAX_LINE = 240;
const MAX_CLAIM = 200;

const MOMENT_FIELDS = ['timeWindow', 'cravingElapsed', 'typicalCraving', 'recentPassRate', 'confidence'];
const CONFIDENCES = ['defaulting', 'emerging', 'established'];

function hasControlChars(s) {
  // Reject control chars other than \n (0x0A) and \t (0x09).
  return /[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]/.test(String(s));
}

function isNonNegativeInt(n) {
  return Number.isInteger(n) && n >= 0;
}

// Validate the incoming moment packet. Returns { ok, error }.
function validateMomentPacket(p) {
  if (typeof p !== 'object' || p === null) return { ok: false, error: 'packet not an object' };
  if (p.schemaVersion !== MOMENT_SCHEMA_REQUEST) return { ok: false, error: 'request schema mismatch' };
  if (!isNonNegativeInt(p.cravingElapsedSeconds)) return { ok: false, error: 'bad cravingElapsedSeconds' };
  if (!CONFIDENCES.includes(p.confidence)) return { ok: false, error: 'bad confidence' };
  if (p.timeWindowLabel != null && typeof p.timeWindowLabel !== 'string')
    return { ok: false, error: 'bad timeWindowLabel' };
  if (p.typicalCravingSeconds != null && !isNonNegativeInt(p.typicalCravingSeconds))
    return { ok: false, error: 'bad typicalCravingSeconds' };
  if (p.recentPassRate != null) {
    const r = p.recentPassRate;
    if (typeof r !== 'object' || !isNonNegativeInt(r.passed) || !isNonNegativeInt(r.total) || r.passed > r.total)
      return { ok: false, error: 'bad recentPassRate' };
  }
  return { ok: true };
}

// Validate Claude's decoded moment response against the packet (facts-only, M6).
// Returns { ok, error }.
function validateMomentResponse(r, packet) {
  if (typeof r !== 'object' || r === null) return { ok: false, error: 'response not an object' };
  if (r.schemaVersion !== MOMENT_SCHEMA_RESPONSE) return { ok: false, error: 'response schema mismatch' };
  if (typeof r.line !== 'string' || r.line.trim().length === 0) return { ok: false, error: 'empty line' };
  if (r.line.length > MAX_LINE) return { ok: false, error: 'line too long' };
  if (!Array.isArray(r.evidenceReferences) || r.evidenceReferences.length === 0)
    return { ok: false, error: 'empty evidence references' };

  for (const ref of r.evidenceReferences) {
    if (!ref || !MOMENT_FIELDS.includes(ref.field)) return { ok: false, error: 'unknown evidence field' };
    if (typeof ref.claim !== 'string' || ref.claim.length > MAX_CLAIM) return { ok: false, error: 'claim too long' };
    // Facts-only: may not cite a fact the packet did not supply.
    if (ref.field === 'timeWindow' && packet.timeWindowLabel == null)
      return { ok: false, error: 'cited unavailable timeWindow' };
    if (ref.field === 'typicalCraving' && packet.typicalCravingSeconds == null)
      return { ok: false, error: 'cited unavailable typicalCraving' };
    if (ref.field === 'recentPassRate' && packet.recentPassRate == null)
      return { ok: false, error: 'cited unavailable recentPassRate' };
  }

  const texts = [r.line, ...r.evidenceReferences.map((ref) => ref.claim)];
  for (const s of texts) if (hasControlChars(s)) return { ok: false, error: 'control characters' };
  const hit = firstDenylistHit(texts);
  if (hit) return { ok: false, error: `prohibited language: ${hit}` };

  return { ok: true };
}

module.exports = {
  MOMENT_SCHEMA_REQUEST, MOMENT_SCHEMA_RESPONSE,
  validateMomentPacket, validateMomentResponse,
};
