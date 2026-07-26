'use strict';

// Server-side mirror of the app's contract (claude-planner-api-contract §1–§5).
// The proxy validates BOTH the incoming packet and Claude's response, and fails
// closed: an invalid response is never returned to the app.

const SCHEMA_REQUEST = 1;
const SCHEMA_RESPONSE = 1;

// Denylist — keep in sync with ProhibitedLanguage.swift (§5).
const DENYLIST = [
  // predictive
  'you will crave', "you'll crave", 'will relapse', 'you will relapse', 'you are going to',
  "you're going to", 'predicts', 'prediction of', 'forecast', 'likely to vape', 'likely to relapse',
  'expect to crave',
  // causal / effectiveness
  'this causes', 'because of preparing', 'preparing reduces', 'preparing works', 'preparing prevents',
  'prevents cravings', 'prevents you', 'prevents', 'will stop you', 'leads to fewer', 'leads to',
  'reduces your cravings', 'caused the difference', 'thanks to preparing',
  // medical / diagnostic
  'addiction', 'addicted', 'withdrawal', 'diagnos', 'disorder', 'treatment', 'cure', 'symptom',
  'dose', 'nicotine dependence', 'medical advice', 'prescri',
  // shame / absolutism
  'you failed', 'you have failed', 'you must quit', 'never vape again', 'give up completely',
  'quit completely', 'stop completely', 'stay clean', 'you relapsed', 'lapse in willpower',
  'lack of willpower', 'you should be ashamed',
];

function firstDenylistHit(texts) {
  for (const t of texts) {
    const lower = String(t).toLowerCase();
    for (const term of DENYLIST) if (lower.includes(term)) return term;
  }
  return null;
}

function hasControlChars(s) {
  // Reject control chars other than \n (0x0A) and \t (0x09).
  return /[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]/.test(String(s));
}

// Validate the incoming evidence packet. Returns { ok, error }.
function validatePacket(p) {
  if (typeof p !== 'object' || p === null) return { ok: false, error: 'packet not an object' };
  if (p.schemaVersion !== SCHEMA_REQUEST) return { ok: false, error: 'request schema mismatch' };
  const need = ['timeWindowLabel', 'startHourLocal', 'endHourLocal', 'totalRiskEvents', 'topBucketCount',
    'runnerUpBucketCount', 'observationDays', 'distinctTopBucketDays', 'confidence', 'loggingConsistency',
    'currentDelayOptionsMinutes', 'selectedDefaultDelayMinutes', 'allowedReplacementActions',
    'allowedEnvironmentalActions'];
  for (const k of need) if (!(k in p)) return { ok: false, error: `missing ${k}` };
  if (!Array.isArray(p.currentDelayOptionsMinutes) || !p.currentDelayOptionsMinutes.length)
    return { ok: false, error: 'no delay options' };
  if (!Array.isArray(p.allowedReplacementActions) || !p.allowedReplacementActions.length)
    return { ok: false, error: 'no replacement actions' };
  if (!['tentative', 'established'].includes(p.confidence)) return { ok: false, error: 'bad confidence' };
  if (!['stable', 'unstable', 'unknown'].includes(p.loggingConsistency)) return { ok: false, error: 'bad consistency' };
  return { ok: true };
}

// Validate Claude's decoded response object against the packet (§3). Returns
// { ok, error }.
function validateResponse(r, packet) {
  if (typeof r !== 'object' || r === null) return { ok: false, error: 'response not an object' };
  if (r.schemaVersion !== SCHEMA_RESPONSE) return { ok: false, error: 'response schema mismatch' };

  if (!packet.currentDelayOptionsMinutes.includes(r.suggestedDelayMinutes))
    return { ok: false, error: 'delay not allowed' };
  if (!(Number.isInteger(r.suggestedPreparationOffsetMinutes) &&
        r.suggestedPreparationOffsetMinutes >= 0 && r.suggestedPreparationOffsetMinutes <= 120))
    return { ok: false, error: 'offset out of range' };

  const replIDs = new Set(packet.allowedReplacementActions.map((a) => a.id));
  if (!replIDs.has(r.replacementActionID)) return { ok: false, error: 'unknown replacement action' };
  if (r.environmentalActionID != null) {
    const envIDs = new Set((packet.allowedEnvironmentalActions || []).map((a) => a.id));
    if (!envIDs.has(r.environmentalActionID)) return { ok: false, error: 'unknown environmental action' };
  }

  const knownFields = ['timeWindow', 'totalRiskEvents', 'topBucketCount', 'runnerUpBucketCount',
    'observationDays', 'distinctTopBucketDays', 'confidence', 'loggingConsistency', 'preparednessComparison'];
  if (!Array.isArray(r.evidenceReferences) || r.evidenceReferences.length === 0)
    return { ok: false, error: 'empty evidence references' };
  for (const ref of r.evidenceReferences) {
    if (!ref || !knownFields.includes(ref.field)) return { ok: false, error: 'unknown evidence field' };
    if (typeof ref.claim !== 'string' || ref.claim.length > 200) return { ok: false, error: 'claim too long' };
  }
  const hasComparison = packet.preparednessComparison != null;
  if (!hasComparison && r.evidenceReferences.some((ref) => ref.field === 'preparednessComparison'))
    return { ok: false, error: 'cited unavailable comparison' };

  if (typeof r.patternSummary !== 'string' || r.patternSummary.length > 400) return { ok: false, error: 'patternSummary length' };
  if (typeof r.planSummary !== 'string' || r.planSummary.length > 500) return { ok: false, error: 'planSummary length' };
  if (typeof r.copingStatement !== 'string' || r.copingStatement.length > 160) return { ok: false, error: 'copingStatement length' };
  if (!Array.isArray(r.limitations) || r.limitations.length > 4) return { ok: false, error: 'limitations count' };
  for (const l of r.limitations) if (typeof l !== 'string' || l.length > 200) return { ok: false, error: 'limitation length' };

  const texts = [r.patternSummary, r.planSummary, r.copingStatement, ...r.limitations,
    ...r.evidenceReferences.map((ref) => ref.claim)];
  for (const s of texts) if (hasControlChars(s)) return { ok: false, error: 'control characters' };
  const hit = firstDenylistHit(texts);
  if (hit) return { ok: false, error: `prohibited language: ${hit}` };

  return { ok: true };
}

module.exports = { SCHEMA_REQUEST, SCHEMA_RESPONSE, validatePacket, validateResponse, firstDenylistHit };
