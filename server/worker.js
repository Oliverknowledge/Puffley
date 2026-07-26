// Puffley's proxy, as a Cloudflare Worker.
//
// The same server as `index.js`, with the Node HTTP layer swapped for the Workers
// fetch handler. Everything that decides *behaviour* — every prompt, every packet
// validator, every response validator — is imported unchanged from the same modules
// the Node server uses. That is deliberate: the safety properties of this service live
// in those files, and a migration that forked them would be a migration that quietly
// changed what Puffley is allowed to say.
//
// WHAT ACTUALLY DIFFERS FROM `index.js`, AND WHY
//
//   1. `process.env` → `env`. Workers has no ambient environment; secrets arrive as a
//      per-request argument. Every module that needed a key now takes it as a
//      parameter, which is how they were already written.
//
//   2. `readBody`'s streaming cap → `request.arrayBuffer()` with a Content-Length
//      pre-check. Workers enforces its own body limits upstream, and the platform
//      buffers the body before the handler runs, so the mid-stream abort the Node
//      version does has nothing to abort.
//
//   3. **The localhost fallback is gone, and the shared secret is now mandatory.**
//      This is the one intentional behaviour change, and it is a tightening. Node's
//      rule was "require the secret if set, else localhost only", where the second
//      branch was a safe default: an unconfigured server was still unreachable from
//      anywhere but the machine it ran on. On Workers there is no localhost — every
//      request arrives from the internet — so that same branch would fail *open*,
//      publishing an endpoint backed by a live Anthropic key. A missing secret is
//      therefore a 500 (the server is misconfigured), never an open door.

import { validatePacket, validateResponse } from './validate.js';
import { validateMomentPacket, validateMomentResponse } from './momentValidate.js';
import { validateUnderstandingPacket, validateUnderstandingResponse } from './understandValidate.js';
import { SYSTEM_PROMPT, PROMPT_VERSION, userMessage } from './systemPrompt.js';
import { MOMENT_SYSTEM_PROMPT, MOMENT_PROMPT_VERSION, momentUserMessage } from './momentPrompt.js';
import { UNDERSTAND_SYSTEM_PROMPT, UNDERSTAND_PROMPT_VERSION, understandUserMessage } from './understandPrompt.js';
import { validatePatternsPacket, validatePatternsResponse } from './patternsValidate.js';
import { PATTERNS_SYSTEM_PROMPT, PATTERNS_PROMPT_VERSION, patternsUserMessage } from './patternsPrompt.js';
import { validateReplayPacket, validateReplayResponse } from './replayValidate.js';
import { REPLAY_SYSTEM_PROMPT, REPLAY_PROMPT_VERSION, replayUserMessage } from './replayPrompt.js';
import { validateAgentPacket, validateAgentResponse } from './agentValidate.js';
import { AGENT_SYSTEM_PROMPT, AGENT_PROMPT_VERSION, agentUserMessage } from './agentPrompt.js';
import { validateStrategyPacket, validateStrategyResponse } from './strategyValidate.js';
import { STRATEGY_SYSTEM_PROMPT, STRATEGY_PROMPT_VERSION, strategyUserMessage } from './strategyPrompt.js';
import { validateConsultPacket, validateConsultResponse } from './consultValidate.js';
import { CONSULT_SYSTEM_PROMPT, CONSULT_PROMPT_VERSION, consultUserMessage } from './consultPrompt.js';
import { transcribe, MAX_AUDIO_BYTES } from './consultTranscribe.js';
import { speak } from './consultSpeak.js';

const MAX_BODY_BYTES = 8 * 1024;
const ANTHROPIC_URL = 'https://api.anthropic.com/v1/messages';

const json = (obj, status = 200) =>
  new Response(JSON.stringify(obj), {
    status,
    headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' },
  });

/**
 * Compare the caller's key against the configured secret in constant time.
 *
 * A plain `===` on a secret leaks its length and its matching prefix through timing.
 * That is a small channel against a random 48-character secret, but this is the only
 * thing standing between the public internet and a live Anthropic key, so it gets the
 * primitive designed for the job.
 */
function secretMatches(presented, expected) {
  if (typeof presented !== 'string' || presented.length === 0) return false;
  const a = new TextEncoder().encode(presented);
  const b = new TextEncoder().encode(expected);
  // `timingSafeEqual` throws on length mismatch, which would itself be a length oracle
  // — so unequal lengths are rejected uniformly before it is called.
  if (a.byteLength !== b.byteLength) return false;
  return crypto.subtle.timingSafeEqual(a, b);
}

async function callClaude(env, system, userContent, maxTokens, model, timeoutMs) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs || 20000);
  try {
    const resp = await fetch(ANTHROPIC_URL, {
      method: 'POST',
      signal: controller.signal,
      headers: {
        'content-type': 'application/json',
        'x-api-key': env.ANTHROPIC_API_KEY,
        'anthropic-version': '2023-06-01',
      },
      body: JSON.stringify({
        model: model || env.ANTHROPIC_MODEL || 'claude-sonnet-5',
        max_tokens: maxTokens || 1024,
        system,
        messages: [{ role: 'user', content: userContent }],
      }),
    });
    if (!resp.ok) return { error: `anthropic ${resp.status}` };
    const data = await resp.json();
    const text = (data.content || []).filter((b) => b.type === 'text').map((b) => b.text).join('').trim();
    const start = text.indexOf('{');
    const end = text.lastIndexOf('}');
    if (start < 0 || end <= start) return { error: 'no json in model output' };
    let parsed;
    try { parsed = JSON.parse(text.slice(start, end + 1)); } catch { return { error: 'malformed json' }; }
    return { parsed };
  } catch (e) {
    return { error: e && e.name === 'AbortError' ? 'timeout' : 'network' };
  } finally {
    clearTimeout(timer);
  }
}

/**
 * The endpoint table, built per request so each entry can read its model from `env`.
 *
 * In Node this was a module-level constant reading `process.env` at import time. Here
 * it is a function: module-level state in a Worker is shared across requests and
 * outlives them, so anything derived from `env` is built inside the request rather
 * than captured once at startup.
 */
function endpoints(env) {
  return {
    '/v1/prepare': {
      validatePacket, system: SYSTEM_PROMPT, userMessage,
      maxTokens: 1024, validateResponse,
    },
    '/v1/moment': {
      validatePacket: validateMomentPacket, system: MOMENT_SYSTEM_PROMPT,
      userMessage: momentUserMessage, maxTokens: 512,
      validateResponse: validateMomentResponse,
    },
    '/v1/understand': {
      validatePacket: validateUnderstandingPacket, system: UNDERSTAND_SYSTEM_PROMPT,
      userMessage: understandUserMessage, maxTokens: 512,
      validateResponse: validateUnderstandingResponse,
    },
    '/v1/patterns': {
      validatePacket: validatePatternsPacket, system: PATTERNS_SYSTEM_PROMPT,
      userMessage: patternsUserMessage, maxTokens: 1024,
      validateResponse: validatePatternsResponse,
    },
    '/v1/replay': {
      validatePacket: validateReplayPacket, system: REPLAY_SYSTEM_PROMPT,
      userMessage: replayUserMessage, maxTokens: 1024,
      validateResponse: validateReplayResponse,
    },
    '/v1/strategy': {
      validatePacket: validateStrategyPacket, system: STRATEGY_SYSTEM_PROMPT,
      userMessage: strategyUserMessage, maxTokens: 1024,
      validateResponse: validateStrategyResponse,
      model: env.AGENT_MODEL || 'claude-sonnet-5',
    },
    '/v1/consult/extract': {
      validatePacket: validateConsultPacket, system: CONSULT_SYSTEM_PROMPT,
      userMessage: consultUserMessage, maxTokens: 4096,
      validateResponse: validateConsultResponse,
      model: env.CONSULT_MODEL || 'claude-sonnet-5',
      maxBodyBytes: 512 * 1024,
      timeoutMs: 120000,
    },
    '/v1/agent': {
      validatePacket: validateAgentPacket, system: AGENT_SYSTEM_PROMPT,
      userMessage: agentUserMessage, maxTokens: 8192,
      validateResponse: validateAgentResponse,
      model: env.AGENT_MODEL || 'claude-sonnet-5',
      timeoutMs: 60000,
    },
  };
}

/**
 * Read the body, refusing anything over the cap.
 *
 * Content-Length is checked first so an oversized upload is refused without being
 * materialised. It is a claim by the client rather than a fact, so the actual byte
 * length is re-checked afterwards — the header check is an optimisation, the second
 * one is the guarantee.
 */
async function readBody(request, limit) {
  const declared = Number(request.headers.get('content-length') || 0);
  if (declared > limit) return { tooLarge: true };
  const buffer = await request.arrayBuffer();
  if (buffer.byteLength > limit) return { tooLarge: true };
  return { buffer };
}

async function handleTranscribe(request, env) {
  if (!env.ELEVENLABS_API_KEY) return json({ error: 'server missing ELEVENLABS_API_KEY' }, 500);
  const { buffer, tooLarge } = await readBody(request, MAX_AUDIO_BYTES);
  if (tooLarge) return json({ error: 'payload too large' }, 413);

  const { transcript, error } = await transcribe(
    buffer, request.headers.get('content-type'), env.ELEVENLABS_API_KEY);
  if (error) return json({ error }, 502);
  return json(transcript);
}

async function handleSpeak(request, env) {
  if (!env.ELEVENLABS_API_KEY) return json({ error: 'server missing ELEVENLABS_API_KEY' }, 500);
  const { buffer, tooLarge } = await readBody(request, MAX_BODY_BYTES);
  if (tooLarge) return json({ error: 'payload too large' }, 413);

  let packet;
  try { packet = JSON.parse(new TextDecoder().decode(buffer)); }
  catch { return json({ error: 'invalid json' }, 400); }

  const { audio, contentType, status, error } = await speak(packet.text, env.ELEVENLABS_API_KEY);
  if (error) return json({ error }, status || 502);

  return new Response(audio, {
    status: 200,
    headers: {
      'Content-Type': contentType,
      'Content-Length': String(audio.byteLength),
      'Cache-Control': 'no-store',
    },
  });
}

export default {
  async fetch(request, env, ctx) {
    try {
      const url = new URL(request.url);
      const path = url.pathname;

      if (request.method === 'GET' && path === '/health') {
        return json({
          ok: true,
          promptVersion: PROMPT_VERSION,
          momentPromptVersion: MOMENT_PROMPT_VERSION,
          understandPromptVersion: UNDERSTAND_PROMPT_VERSION,
          patternsPromptVersion: PATTERNS_PROMPT_VERSION,
          replayPromptVersion: REPLAY_PROMPT_VERSION,
          agentPromptVersion: AGENT_PROMPT_VERSION,
          strategyPromptVersion: STRATEGY_PROMPT_VERSION,
          consultPromptVersion: CONSULT_PROMPT_VERSION,
          transcription: Boolean(env.ELEVENLABS_API_KEY),
          speech: Boolean(env.ELEVENLABS_API_KEY),
        });
      }

      const isPost = request.method === 'POST';
      const isTranscribe = isPost && path === '/v1/consult/transcribe';
      const isSpeak = isPost && path === '/v1/consult/speak';
      const table = endpoints(env);
      const endpoint = isPost ? table[path] : undefined;
      if (!endpoint && !isTranscribe && !isSpeak) return json({ error: 'not found' }, 404);

      // See the header note: on Workers the secret is required, because the
      // "localhost only" alternative does not exist here and would fail open.
      if (!env.PUFFLEY_PROXY_SECRET) {
        return json({ error: 'server missing PUFFLEY_PROXY_SECRET' }, 500);
      }
      if (!secretMatches(request.headers.get('x-puffley-key'), env.PUFFLEY_PROXY_SECRET)) {
        return json({ error: 'unauthorized' }, 401);
      }

      if (isTranscribe) return await handleTranscribe(request, env);
      if (isSpeak) return await handleSpeak(request, env);

      if (!env.ANTHROPIC_API_KEY) return json({ error: 'server missing ANTHROPIC_API_KEY' }, 500);

      const { buffer, tooLarge } = await readBody(request, endpoint.maxBodyBytes || MAX_BODY_BYTES);
      if (tooLarge) return json({ error: 'payload too large' }, 413);

      let packet;
      try { packet = JSON.parse(new TextDecoder().decode(buffer)); }
      catch { return json({ error: 'invalid json' }, 400); }

      const pv = endpoint.validatePacket(packet);
      if (!pv.ok) return json({ error: `bad packet: ${pv.error}` }, 400);

      const ask = () => callClaude(env, endpoint.system, endpoint.userMessage(packet),
                                   endpoint.maxTokens, endpoint.model, endpoint.timeoutMs);
      let { parsed, error } = await ask();
      // The model occasionally answers in prose instead of strict JSON; one retry
      // recovers it far more often than it fails twice in a row.
      if (error === 'no json in model output' || error === 'malformed json') {
        ({ parsed, error } = await ask());
      }
      if (error) return json({ error }, 502);

      const rv = endpoint.validateResponse(parsed, packet);
      if (!rv.ok) return json({ error: `rejected: ${rv.error}` }, 502);

      return json(parsed);
    } catch (err) {
      // Explicit, structured, and fail-closed. `passThroughOnException` would hand the
      // request to the origin — there is no origin here, and a proxy holding a live API
      // key should never respond to its own bug with anything but a refusal.
      console.error('unhandled', { message: err?.message, stack: err?.stack });
      return json({ error: 'internal error' }, 500);
    }
  },
};
