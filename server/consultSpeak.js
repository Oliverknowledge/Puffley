'use strict';

// Text-to-speech for the clarification conversation.
//
// The clinician has just finished talking to a patient; making them stop and type is
// the one moment this feature can't afford a keyboard. So Puffley asks its question
// out loud and listens for the answer, using the Scribe pipeline that already exists
// for the consultation itself.
//
// WHAT MAY BE SPOKEN, AND WHY IT IS NARROW
//
// Only two kinds of string ever reach this module:
//
//   1. A clarification question Claude wrote, which `consultValidate` has already
//      length-capped and run through the clinical denylist.
//   2. A confirmation Puffley composes deterministically by echoing the clinician's
//      own transcribed words back to them.
//
// Neither is free-form model output being read aloud. That distinction matters: a
// spoken sentence is the one form of output nobody can skim back over, so this is the
// last place an unvetted string should reach. `speakable()` re-checks anyway — the
// same fail-closed habit as every other boundary here, because a second gate costs a
// regex and the failure it prevents is Puffley saying something clinical in a voice.

const { firstDenylistHit } = require('./validate');
const { containsClinicalTerm } = require('./consultValidate');

const TTS_URL = 'https://api.elevenlabs.io/v1/text-to-speech';
// Rachel — a calm, unhurried English voice. Deliberately not a "brand" voice: this is
// a clinical assistant asking one short question, and anything performative would be
// wrong in a consulting room.
const DEFAULT_VOICE_ID = '21m00Tcm4TlvDq8ikWAM';
// Flash: this is a live conversational turn with a clinician waiting, so latency is
// the quality that matters most. The sentences are short and plain.
const DEFAULT_MODEL = 'eleven_flash_v2_5';
const TTS_TIMEOUT_MS = 20000;

// One question or one short confirmation. Anything longer is not a thing Puffley
// should be saying out loud mid-appointment, and a long spoken passage is a long
// passage nobody can re-read.
const MAX_SPEAKABLE = 200;

/**
 * Whether this text may be spoken aloud.
 *
 * @returns {{ok: true} | {ok: false, error: string}}
 */
function speakable(text) {
  if (typeof text !== 'string') return { ok: false, error: 'text missing' };
  const trimmed = text.trim();
  if (!trimmed) return { ok: false, error: 'text empty' };
  if (trimmed.length > MAX_SPEAKABLE) return { ok: false, error: 'text too long to speak' };
  // Control characters would be read out as noise, and their presence means the
  // string did not come from where it claims to have come from.
  for (const ch of trimmed) {
    const code = ch.codePointAt(0);
    if (code < 0x20 || code === 0x7f) {
      return { ok: false, error: 'text contains control characters' };
    }
  }
  const hit = firstDenylistHit([trimmed]);
  if (hit) return { ok: false, error: `prohibited language: ${hit}` };
  const clinical = containsClinicalTerm(trimmed);
  if (clinical) return { ok: false, error: `clinical term: ${clinical}` };
  return { ok: true };
}

/**
 * Synthesise speech. Returns `{ audio, contentType }` or `{ status, error }`.
 *
 * Never throws: a voice failure must degrade to the written question on screen, not
 * take down the consultation the clinician has already recorded.
 */
async function speak(text, apiKey, options = {}) {
  if (!apiKey) return { status: 500, error: 'server missing ELEVENLABS_API_KEY' };

  const check = speakable(text);
  if (!check.ok) return { status: 400, error: check.error };

  const voiceId = options.voiceId || process.env.ELEVENLABS_VOICE_ID || DEFAULT_VOICE_ID;
  const modelId = options.modelId || process.env.ELEVENLABS_TTS_MODEL || DEFAULT_MODEL;

  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), TTS_TIMEOUT_MS);
  try {
    const resp = await fetch(`${TTS_URL}/${encodeURIComponent(voiceId)}`, {
      method: 'POST',
      signal: controller.signal,
      headers: {
        'xi-api-key': apiKey,
        'Content-Type': 'application/json',
        Accept: 'audio/mpeg',
      },
      body: JSON.stringify({
        text: text.trim(),
        model_id: modelId,
        voice_settings: { stability: 0.5, similarity_boost: 0.75 },
      }),
    });

    if (!resp.ok) {
      const detail = await resp.text().catch(() => '');
      // Same distinction the transcriber draws: an exhausted allowance and a bad key
      // are both 401 upstream and send whoever is debugging in opposite directions.
      if (resp.status === 401 && /quota|limit|exceed/i.test(detail)) {
        return { status: 502, error: 'speech allowance exhausted' };
      }
      return { status: 502, error: `speech failed (${resp.status})` };
    }

    // An `ArrayBuffer` rather than a `Buffer`: both runtimes can put one straight into
    // a response body, and `Buffer` does not exist on Workers.
    const audio = await resp.arrayBuffer();
    if (audio.byteLength === 0) return { status: 502, error: 'speech returned no audio' };
    return { audio, contentType: 'audio/mpeg' };
  } catch (err) {
    if (err && err.name === 'AbortError') return { status: 504, error: 'speech timed out' };
    return { status: 502, error: 'speech failed' };
  } finally {
    clearTimeout(timer);
  }
}

module.exports = { speak, speakable, MAX_SPEAKABLE, DEFAULT_VOICE_ID };
