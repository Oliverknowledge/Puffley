'use strict';

// Server-side mirror of the app's replay contract (craving-replay §6). Validates the
// packet and Claude's response and fails closed: an invalid response is never returned
// to the app, which then shows its deterministic (app-recorded-only) replay. Claude
// contributes LEAD-UP events only — the engine owns timestamps/interventions/outcomes.

const { firstDenylistHit } = require('./validate');

const SCHEMA = 1;
const MAX_TEXT = 500;          // packet userText
const MAX_EVENTS = 6;
const MAX_EVENT_TEXT = 160;
const MAX_OBSERVATION = 200;
const MAX_LABEL = 60;
const MAX_REASON = 200;
const CONFIDENCES = ['low', 'medium', 'high'];

// Causal / attribution language forbidden anywhere (P-R2). Keep in sync with
// ReplayValidator.swift.
const CAUSAL = ['caused', 'causes', 'because', 'the trigger was', 'started when',
  'made you', 'proves', 'proved', 'led to', 'leads to', 'due to', 'this is why', 'the reason was'];

function hasControlChars(s) {
  return /[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]/.test(String(s));
}
function causalHit(s) {
  const lower = String(s).toLowerCase();
  for (const term of CAUSAL) if (lower.includes(term)) return term;
  return null;
}

function validateReplayPacket(p) {
  if (typeof p !== 'object' || p === null) return { ok: false, error: 'packet not an object' };
  if (p.schemaVersion !== SCHEMA) return { ok: false, error: 'request schema mismatch' };
  if (typeof p.userText !== 'string' || p.userText.trim().length === 0) return { ok: false, error: 'missing userText' };
  if (p.userText.length > MAX_TEXT) return { ok: false, error: 'userText too long' };
  for (const k of ['allowedEventKinds', 'allowedSources', 'allowedInputIDs']) {
    if (!Array.isArray(p[k]) || p[k].length === 0) return { ok: false, error: `missing ${k}` };
  }
  if (p.contextLabel != null && typeof p.contextLabel !== 'string') return { ok: false, error: 'bad contextLabel' };
  if (p.timeLabel != null && typeof p.timeLabel !== 'string') return { ok: false, error: 'bad timeLabel' };
  if (p.interventionLabel != null && typeof p.interventionLabel !== 'string') return { ok: false, error: 'bad interventionLabel' };
  if (p.outcomeLabel != null && typeof p.outcomeLabel !== 'string') return { ok: false, error: 'bad outcomeLabel' };
  if (p.wasPrepared != null && typeof p.wasPrepared !== 'boolean') return { ok: false, error: 'bad wasPrepared' };
  return { ok: true };
}

function validateReplayResponse(r, packet) {
  if (typeof r !== 'object' || r === null) return { ok: false, error: 'response not an object' };
  if (r.schemaVersion !== SCHEMA) return { ok: false, error: 'response schema mismatch' };
  if (!Array.isArray(r.events)) return { ok: false, error: 'events not an array' };
  if (r.events.length > MAX_EVENTS) return { ok: false, error: 'too many events' };

  const allowedKinds = new Set(packet.allowedEventKinds);
  const allowedSources = new Set(packet.allowedSources);
  const allowedIDs = new Set(packet.allowedInputIDs);

  for (const e of r.events) {
    if (typeof e !== 'object' || e === null) return { ok: false, error: 'event not an object' };
    if (typeof e.text !== 'string' || e.text.trim().length === 0) return { ok: false, error: 'empty event text' };
    if (e.text.length > MAX_EVENT_TEXT) return { ok: false, error: 'event text too long' };
    if (hasControlChars(e.text)) return { ok: false, error: 'control characters' };
    if (!allowedKinds.has(e.kind)) return { ok: false, error: `kind not allowed: ${e.kind}` };
    if (!allowedSources.has(e.source)) return { ok: false, error: `source not allowed: ${e.source}` };
    // Any timestamp key present is an invented time (P-R3).
    if ('timestamp' in e) return { ok: false, error: 'invented timestamp' };
    if (!Array.isArray(e.supportingInputIDs) || e.supportingInputIDs.length === 0)
      return { ok: false, error: 'empty provenance' };
    for (const id of e.supportingInputIDs) if (!allowedIDs.has(id)) return { ok: false, error: `provenance not allowed: ${id}` };
    if (!CONFIDENCES.includes(e.confidence)) return { ok: false, error: 'bad confidence' };
    const ch = causalHit(e.text); if (ch) return { ok: false, error: `causal language: ${ch}` };
    const dh = firstDenylistHit([e.text]); if (dh) return { ok: false, error: `prohibited language: ${dh}` };
  }

  if (r.observation != null) {
    if (typeof r.observation !== 'string') return { ok: false, error: 'bad observation' };
    if (r.observation.length > MAX_OBSERVATION) return { ok: false, error: 'observation too long' };
    if (hasControlChars(r.observation)) return { ok: false, error: 'control characters' };
    const ch = causalHit(r.observation); if (ch) return { ok: false, error: `causal language: ${ch}` };
    const dh = firstDenylistHit([r.observation]); if (dh) return { ok: false, error: `prohibited language: ${dh}` };
  }

  if (r.suggestedEarlierPoint != null) {
    const p = r.suggestedEarlierPoint;
    if (typeof p !== 'object') return { ok: false, error: 'bad earlier point' };
    if (typeof p.label !== 'string' || p.label.length > MAX_LABEL) return { ok: false, error: 'earlier label length' };
    if (typeof p.reason !== 'string' || p.reason.length > MAX_REASON) return { ok: false, error: 'earlier reason length' };
    for (const s of [p.label, p.reason]) {
      if (hasControlChars(s)) return { ok: false, error: 'control characters' };
      const ch = causalHit(s); if (ch) return { ok: false, error: `causal language: ${ch}` };
      const dh = firstDenylistHit([s]); if (dh) return { ok: false, error: `prohibited language: ${dh}` };
    }
  }

  return { ok: true };
}

module.exports = { validateReplayPacket, validateReplayResponse };
