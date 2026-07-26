'use strict';

// Consultation transcription. Takes recorded audio and returns speaker-attributed
// turns on a timeline, which is the substrate everything else in the clinician
// feature stands on: an extracted item cites a turn, and a citation is only checkable
// because the turn knows who spoke and when.
//
// ElevenLabs Scribe does the work (diarisation + word-level timestamps). This module
// owns the part that matters to us: folding words into turns, and deciding which
// diarised speaker is the clinician.

const MAX_AUDIO_BYTES = 25 * 1024 * 1024; // ~25 min of compressed speech
const SCRIBE_URL = 'https://api.elevenlabs.io/v1/speech-to-text';
const SCRIBE_MODEL = 'scribe_v1';
// Generous: a 20-minute consultation is a large upload and a slow transcribe, and
// failing a real appointment on a timeout is worse than waiting.
const SCRIBE_TIMEOUT_MS = 180000;

// A gap longer than this between words from the same speaker starts a new turn.
// Purely cosmetic — it keeps a long answer from rendering as one unreadable slab —
// and it is safe because grounding falls back to matching a quote anywhere the same
// speaker spoke, so a quote spanning a fold still verifies.
const TURN_GAP_SECONDS = 2.0;

/**
 * Fold Scribe's word list into speaker turns.
 *
 * Scribe returns every word with a `speaker_id` and start/end times, plus `spacing`
 * entries between them. Spacing is dropped: it carries no text and its speaker
 * attribution is an artefact of whichever word it follows, so letting it start or
 * extend a turn would occasionally hand a pause to the wrong person.
 */
function foldTurns(words) {
  const turns = [];
  for (const w of words || []) {
    if (w.type !== 'word') continue;
    const text = String(w.text || '').trim();
    if (!text) continue;

    const last = turns[turns.length - 1];
    const sameSpeaker = last && last.speakerId === w.speaker_id;
    const continuous = last && w.start - last.endSeconds <= TURN_GAP_SECONDS;

    if (sameSpeaker && continuous) {
      last.words.push(text);
      last.endSeconds = w.end;
    } else {
      turns.push({
        speakerId: w.speaker_id || 'speaker_0',
        words: [text],
        startSeconds: w.start,
        endSeconds: w.end,
      });
    }
  }
  return turns.map((t, i) => ({
    id: `turn_${i}`,
    speakerId: t.speakerId,
    text: joinWords(t.words),
    startSeconds: round(t.startSeconds),
    endSeconds: round(t.endSeconds),
  }));
}

// Scribe emits punctuation attached to words, so a plain space join is right —
// except before a closing punctuation mark that arrived as its own token.
function joinWords(words) {
  return words
    .join(' ')
    .replace(/\s+([,.!?;:])/g, '$1')
    .replace(/\s+/g, ' ')
    .trim();
}

function round(n) {
  return Math.round(Number(n || 0) * 100) / 100;
}

/**
 * Decide which diarised speaker is the clinician.
 *
 * **Whoever speaks first.** A consultation opens with the clinician greeting the
 * patient or asking a question; it is the most reliable signal available without
 * voice enrolment, and enrolment is not something a clinic will do per appointment.
 *
 * This WILL sometimes be wrong, so it is not treated as settled: the value is
 * returned alongside `speakerConfidence`, the recording screen shows who it thinks is
 * who, and the clinician can swap the two with one tap before anything is extracted.
 * A wrong guess that is visible and reversible is a very different thing from a wrong
 * guess buried in a payload — attributing the patient's words to the clinician is the
 * single most damaging error this feature could make.
 */
function mapSpeakers(turns) {
  const ids = [];
  for (const t of turns) if (!ids.includes(t.speakerId)) ids.push(t.speakerId);

  // One voice, or none: everything is unattributed. Guessing "it must all be the
  // clinician" would put the clinician's authority behind whatever was said.
  if (ids.length !== 2) {
    return {
      mapped: turns.map((t) => ({ ...t, speaker: ids.length === 0 ? 'unknown' : 'unknown' })),
      speakerConfidence: 'low',
    };
  }

  const clinicianId = ids[0];
  const mapped = turns.map((t) => ({
    ...t,
    speaker: t.speakerId === clinicianId ? 'clinician' : 'patient',
  }));

  // How lopsided the conversation is. A consultation where one voice says almost
  // nothing is one where diarisation most often merges the two, so the confidence
  // reported to the UI drops and the "swap speakers" affordance gets more prominence.
  const clinicianWords = countWords(mapped, 'clinician');
  const patientWords = countWords(mapped, 'patient');
  const total = clinicianWords + patientWords;
  const minorityShare = total > 0 ? Math.min(clinicianWords, patientWords) / total : 0;

  return { mapped, speakerConfidence: minorityShare < 0.15 ? 'low' : 'high' };
}

function countWords(turns, speaker) {
  return turns
    .filter((t) => t.speaker === speaker)
    .reduce((n, t) => n + t.text.split(/\s+/).filter(Boolean).length, 0);
}

/**
 * Transcribe audio into speaker turns.
 *
 * Returns `{ transcript }` or `{ error }` — never throws, so the endpoint handler
 * stays a straight line and a transcription failure reaches the clinician as a
 * message rather than a stack trace.
 */
async function transcribe(audioBuffer, contentType, apiKey) {
  if (!apiKey) return { error: 'server missing ELEVENLABS_API_KEY' };
  // Node hands this in as a `Buffer` (which has `.length`); Workers hands in an
  // `ArrayBuffer` (which has only `.byteLength`). Both are accepted so this module is
  // the same code on both runtimes — `Blob` and `FormData` below already are.
  const size = audioBuffer ? (audioBuffer.byteLength ?? audioBuffer.length ?? 0) : 0;
  if (size === 0) return { error: 'no audio' };

  const form = new FormData();
  // A `Uint8Array` view rather than the bare buffer: harmless on Node, and it keeps
  // the Blob's length explicit on Workers where `audioBuffer` is an `ArrayBuffer`.
  const bytes = audioBuffer instanceof ArrayBuffer ? new Uint8Array(audioBuffer) : audioBuffer;
  form.append('file', new Blob([bytes], { type: contentType || 'audio/m4a' }), 'consultation.m4a');
  form.append('model_id', SCRIBE_MODEL);
  form.append('diarize', 'true');
  // Two people in a consulting room. Telling Scribe so is markedly more reliable than
  // letting it infer the count, which tends to split one animated speaker in two.
  form.append('num_speakers', '2');
  form.append('timestamps_granularity', 'word');

  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), SCRIBE_TIMEOUT_MS);
  try {
    const resp = await fetch(SCRIBE_URL, {
      method: 'POST',
      signal: controller.signal,
      headers: { 'xi-api-key': apiKey },
      body: form,
    });
    if (!resp.ok) {
      const detail = await resp.text().catch(() => '');
      // An exhausted allowance and a bad key are both 401 upstream. Reported
      // distinctly because they send whoever is debugging in opposite directions.
      if (resp.status === 401 && /quota|limit|exceed/i.test(detail)) {
        return { error: 'transcription allowance exhausted' };
      }
      // The upstream complaint is logged (never returned): a 400 from Scribe is a fact
      // about the request we built, and discarding it made a production-only failure
      // undiagnosable. It stays out of the response body because it is upstream detail
      // a clinician cannot act on.
      console.error('scribe rejected', {
        status: resp.status,
        detail: detail.slice(0, 300),
        bytes: size,
        contentType: contentType || 'audio/m4a',
      });
      return { error: `transcription failed (${resp.status})` };
    }
    const data = await resp.json();
    const turns = foldTurns(data.words);
    if (turns.length === 0) return { error: 'no speech detected' };

    const { mapped, speakerConfidence } = mapSpeakers(turns);
    return {
      transcript: {
        turns: mapped.map(({ speakerId, ...t }) => t),
        durationSeconds: round(data.audio_duration_secs),
        speakerConfidence,
        languageCode: data.language_code || 'eng',
      },
    };
  } catch (e) {
    return { error: e && e.name === 'AbortError' ? 'transcription timed out' : 'transcription network error' };
  } finally {
    clearTimeout(timer);
  }
}

module.exports = { transcribe, foldTurns, mapSpeakers, joinWords, MAX_AUDIO_BYTES };
