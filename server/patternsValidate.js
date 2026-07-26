'use strict';

// Server-side mirror of the personal-patterns synthesis contract (§7). Validates
// the packet and Claude's overview and fails closed. Observational-only + facts-only:
// every number in the overview must be one the engine supplied.

const { firstDenylistHit } = require('./validate');

const SCHEMA = 1;
const MAX_OVERVIEW = 320;

// Causal / evaluative / significance language forbidden in a personal-patterns overview.
const CAUSAL = [
  'works', 'caused', 'causes', 'proved', 'proof', 'best', 'definitely',
  'because of', 'guarantee', 'significant', 'significance',
];

function hasControlChars(s) {
  return /[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]/.test(String(s));
}
function isInt(n) { return Number.isInteger(n); }

function validatePatternsPacket(p) {
  if (typeof p !== 'object' || p === null) return { ok: false, error: 'packet not an object' };
  if (p.schemaVersion !== SCHEMA) return { ok: false, error: 'request schema mismatch' };
  if (!Array.isArray(p.findings)) return { ok: false, error: 'findings not an array' };
  for (const f of p.findings) {
    if (!f || typeof f.id !== 'string' || typeof f.contextLabel !== 'string') return { ok: false, error: 'bad finding' };
    if (!isInt(f.passed) || !isInt(f.total) || !isInt(f.distinctDays)) return { ok: false, error: 'bad finding counts' };
  }
  if (p.plansHonoured != null) {
    const h = p.plansHonoured;
    if (!isInt(h.followed) || !isInt(h.partial) || !isInt(h.preparedTotal)) return { ok: false, error: 'bad plansHonoured' };
  }
  return { ok: true };
}

// The set of integers the engine actually supplied — the only numbers the overview
// may contain (facts-only).
function suppliedNumbers(packet) {
  const nums = new Set();
  for (const f of packet.findings || []) {
    nums.add(f.passed); nums.add(f.total); nums.add(f.distinctDays);
  }
  if (packet.plansHonoured) {
    nums.add(packet.plansHonoured.followed);
    nums.add(packet.plansHonoured.partial);
    nums.add(packet.plansHonoured.preparedTotal);
  }
  return nums;
}

function validatePatternsResponse(r, packet) {
  if (typeof r !== 'object' || r === null) return { ok: false, error: 'response not an object' };
  if (r.schemaVersion !== SCHEMA) return { ok: false, error: 'response schema mismatch' };
  if (typeof r.overview !== 'string' || r.overview.trim().length === 0) return { ok: false, error: 'empty overview' };
  if (r.overview.length > MAX_OVERVIEW) return { ok: false, error: 'overview too long' };
  if (hasControlChars(r.overview)) return { ok: false, error: 'control characters' };

  const lower = r.overview.toLowerCase();
  for (const term of CAUSAL) if (lower.includes(term)) return { ok: false, error: `causal/evaluative: ${term}` };
  const hit = firstDenylistHit([r.overview]);
  if (hit) return { ok: false, error: `prohibited language: ${hit}` };

  // Facts-only: every integer token in the overview must be a supplied number.
  const supplied = suppliedNumbers(packet);
  const tokens = r.overview.match(/\d+/g) || [];
  for (const t of tokens) {
    if (!supplied.has(parseInt(t, 10))) return { ok: false, error: `invented number: ${t}` };
  }

  // referencedFindingIDs must be present and a subset of the supplied finding ids.
  if (!Array.isArray(r.referencedFindingIDs) || r.referencedFindingIDs.length === 0)
    return { ok: false, error: 'empty referencedFindingIDs' };
  const ids = new Set((packet.findings || []).map((f) => f.id));
  for (const id of r.referencedFindingIDs) if (!ids.has(id)) return { ok: false, error: `unknown finding id: ${id}` };

  return { ok: true };
}

module.exports = { validatePatternsPacket, validatePatternsResponse };
