'use strict';

// Puffley Claude proxy (claude-planner-api-contract §0, §6). Zero-dependency
// Node (>=18, uses global fetch). Holds the Anthropic key, builds the trusted
// system prompt server-side, calls Claude, validates the JSON, and fails closed.
//
// Run:  ANTHROPIC_API_KEY=sk-... node server/index.js
// The iOS app posts a PreparationEvidencePacket to POST /v1/prepare and receives
// a validated ClaudePreparationResponse (or an error, on which the app falls
// back to its deterministic offer).

const http = require('http');
const { validatePacket, validateResponse } = require('./validate');
const { validateMomentPacket, validateMomentResponse } = require('./momentValidate');
const { validateUnderstandingPacket, validateUnderstandingResponse } = require('./understandValidate');
const { SYSTEM_PROMPT, PROMPT_VERSION, userMessage } = require('./systemPrompt');
const { MOMENT_SYSTEM_PROMPT, MOMENT_PROMPT_VERSION, momentUserMessage } = require('./momentPrompt');
const { UNDERSTAND_SYSTEM_PROMPT, UNDERSTAND_PROMPT_VERSION, understandUserMessage } = require('./understandPrompt');
const { validatePatternsPacket, validatePatternsResponse } = require('./patternsValidate');
const { PATTERNS_SYSTEM_PROMPT, PATTERNS_PROMPT_VERSION, patternsUserMessage } = require('./patternsPrompt');
const { validateReplayPacket, validateReplayResponse } = require('./replayValidate');
const { REPLAY_SYSTEM_PROMPT, REPLAY_PROMPT_VERSION, replayUserMessage } = require('./replayPrompt');
const { validateAgentPacket, validateAgentResponse } = require('./agentValidate');
const { AGENT_SYSTEM_PROMPT, AGENT_PROMPT_VERSION, agentUserMessage } = require('./agentPrompt');
const { validateStrategyPacket, validateStrategyResponse } = require('./strategyValidate');
const { STRATEGY_SYSTEM_PROMPT, STRATEGY_PROMPT_VERSION, strategyUserMessage } = require('./strategyPrompt');
const { validateConsultPacket, validateConsultResponse } = require('./consultValidate');
const { CONSULT_SYSTEM_PROMPT, CONSULT_PROMPT_VERSION, consultUserMessage } = require('./consultPrompt');
const { transcribe, MAX_AUDIO_BYTES } = require('./consultTranscribe');
const { speak } = require('./consultSpeak');

const PORT = parseInt(process.env.PORT || '8788', 10);
const API_KEY = process.env.ANTHROPIC_API_KEY || '';
const ELEVENLABS_API_KEY = process.env.ELEVENLABS_API_KEY || '';
const MODEL = process.env.ANTHROPIC_MODEL || 'claude-sonnet-5';
const PROXY_SECRET = process.env.PUFFLEY_PROXY_SECRET || ''; // optional shared secret
const MAX_BODY_BYTES = 8 * 1024;
const ANTHROPIC_URL = 'https://api.anthropic.com/v1/messages';

function send(res, status, obj) {
  const body = JSON.stringify(obj);
  res.writeHead(status, { 'Content-Type': 'application/json', 'Content-Length': Buffer.byteLength(body) });
  res.end(body);
}

function isLocal(req) {
  const a = req.socket.remoteAddress || '';
  return a === '127.0.0.1' || a === '::1' || a === '::ffff:127.0.0.1';
}

async function callClaude(system, userContent, maxTokens, model, timeoutMs) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs || 20000);
  try {
    const resp = await fetch(ANTHROPIC_URL, {
      method: 'POST',
      signal: controller.signal,
      headers: {
        'content-type': 'application/json',
        'x-api-key': API_KEY,
        'anthropic-version': '2023-06-01',
      },
      body: JSON.stringify({
        model: model || MODEL,
        max_tokens: maxTokens || 1024,
        system,
        messages: [{ role: 'user', content: userContent }],
      }),
    });
    if (!resp.ok) return { error: `anthropic ${resp.status}` };
    const data = await resp.json();
    const text = (data.content || []).filter((b) => b.type === 'text').map((b) => b.text).join('').trim();
    // Extract the JSON object (strip any accidental fences).
    const start = text.indexOf('{');
    const end = text.lastIndexOf('}');
    if (start < 0 || end <= start) {
      if (process.env.AGENT_DEBUG) console.error('[no-json] stop=%s len=%d raw=%j', data.stop_reason, text.length, text.slice(0, 300));
      return { error: 'no json in model output' };
    }
    let parsed;
    try { parsed = JSON.parse(text.slice(start, end + 1)); } catch { return { error: 'malformed json' }; }
    return { parsed };
  } catch (e) {
    return { error: e && e.name === 'AbortError' ? 'timeout' : 'network' };
  } finally {
    clearTimeout(timer);
  }
}

// Each POST endpoint is the same fail-closed pipeline with its own packet
// validator, trusted system prompt, and response validator.
const ENDPOINTS = {
  '/v1/prepare': {
    validatePacket,
    system: SYSTEM_PROMPT,
    userMessage,
    maxTokens: 1024,
    validateResponse,
  },
  '/v1/moment': {
    validatePacket: validateMomentPacket,
    system: MOMENT_SYSTEM_PROMPT,
    userMessage: momentUserMessage,
    maxTokens: 512,
    validateResponse: validateMomentResponse,
  },
  '/v1/understand': {
    validatePacket: validateUnderstandingPacket,
    system: UNDERSTAND_SYSTEM_PROMPT,
    userMessage: understandUserMessage,
    maxTokens: 512,
    validateResponse: validateUnderstandingResponse,
  },
  '/v1/patterns': {
    validatePacket: validatePatternsPacket,
    system: PATTERNS_SYSTEM_PROMPT,
    userMessage: patternsUserMessage,
    maxTokens: 400,
    validateResponse: validatePatternsResponse,
  },
  '/v1/replay': {
    validatePacket: validateReplayPacket,
    system: REPLAY_SYSTEM_PROMPT,
    userMessage: replayUserMessage,
    maxTokens: 600,
    validateResponse: validateReplayResponse,
  },
  // The Real-World Recovery Agent's reasoning endpoint. Uses a stronger model by
  // default (AGENT_MODEL) because the whole point is cross-evidence disambiguation
  // — deciding which prior cluster today resembles — not narration.
  '/v1/strategy': {
    validatePacket: validateStrategyPacket,
    system: STRATEGY_SYSTEM_PROMPT,
    userMessage: strategyUserMessage,
    maxTokens: 2500,
    validateResponse: validateStrategyResponse,
    model: process.env.AGENT_MODEL || 'claude-sonnet-5',
  },
  // Consultation extraction. A transcript is far larger than any other packet here,
  // so this endpoint carries its own body cap rather than the 8 KB default — widening
  // MAX_BODY_BYTES for every endpoint to suit one of them would loosen six others
  // that have no reason to accept more.
  '/v1/consult/extract': {
    validatePacket: validateConsultPacket,
    system: CONSULT_SYSTEM_PROMPT,
    userMessage: consultUserMessage,
    // Extraction emits a large structured object AFTER an extended reasoning pass, so
    // the budget has to cover both. A tight cap truncates the JSON mid-write.
    maxTokens: 8000,
    validateResponse: validateConsultResponse,
    maxBodyBytes: 512 * 1024,
    // A long transcript at this token budget takes well over the default 20s.
    timeoutMs: 180000,
    model: process.env.CONSULT_MODEL || 'claude-sonnet-5',
  },
  '/v1/agent': {
    validatePacket: validateAgentPacket,
    system: AGENT_SYSTEM_PROMPT,
    userMessage: agentUserMessage,
    // Generous headroom: a strong reasoning model spends most of the budget on
    // (invisible) thinking tokens before emitting the JSON, so a tight cap
    // truncates the object mid-write (stop_reason=max_tokens). 2500 comfortably
    // fits the thinking pass plus the small structured payload.
    maxTokens: 2500,
    validateResponse: validateAgentResponse,
    model: process.env.AGENT_MODEL || 'claude-sonnet-5',
  },
};

/**
 * Read a request body up to `limit` bytes, then hand it over as one Buffer.
 *
 * Rejecting mid-stream rather than after full receipt is deliberate: an oversized
 * upload is refused as soon as it exceeds the cap, so a malformed client cannot make
 * the process hold an unbounded buffer.
 */
function readBody(req, res, limit, done) {
  let size = 0;
  const chunks = [];
  let aborted = false;
  req.on('data', (c) => {
    if (aborted) return;
    size += c.length;
    if (size > limit) {
      aborted = true;
      send(res, 413, { error: 'payload too large' });
      req.destroy();
      return;
    }
    chunks.push(c);
  });
  req.on('end', () => { if (!aborted) done(Buffer.concat(chunks)); });
}

/**
 * Transcription. Not part of the ENDPOINTS pipeline: it takes raw audio rather than a
 * JSON packet, calls ElevenLabs rather than Anthropic, and has no system prompt or
 * response validator to run — so routing it through a pipeline built for all four
 * would mean four special cases inside the generic handler.
 */
async function handleTranscribe(req, res) {
  if (!ELEVENLABS_API_KEY) return send(res, 500, { error: 'server missing ELEVENLABS_API_KEY' });
  readBody(req, res, MAX_AUDIO_BYTES, async (audio) => {
    const { transcript, error } = await transcribe(audio, req.headers['content-type'], ELEVENLABS_API_KEY);
    if (error) return send(res, 502, { error });
    return send(res, 200, transcript);
  });
}

/**
 * Speak one clarification question or confirmation aloud.
 *
 * A small JSON request answered with audio bytes, so it sits alongside
 * `handleTranscribe` rather than inside the Claude pipeline: no system prompt, no
 * response validator, and the reply is not JSON. The safety check lives in
 * `consultSpeak.speakable`, which refuses anything that is not a short, denylist-clean
 * sentence — a spoken line is the one output nobody can skim back over.
 */
async function handleSpeak(req, res) {
  if (!ELEVENLABS_API_KEY) return send(res, 500, { error: 'server missing ELEVENLABS_API_KEY' });
  readBody(req, res, 8 * 1024, async (body) => {
    let packet;
    try { packet = JSON.parse(body.toString('utf8')); }
    catch { return send(res, 400, { error: 'invalid json' }); }

    const { audio, contentType, status, error } = await speak(packet.text, ELEVENLABS_API_KEY);
    if (error) return send(res, status || 502, { error });

    // `speak` returns an ArrayBuffer so the same module works on Workers; Node's
    // `res.end` wants a Buffer, and this view copies nothing.
    const mp3 = Buffer.from(audio);
    res.writeHead(200, {
      'Content-Type': contentType,
      'Content-Length': mp3.length,
      'Cache-Control': 'no-store',
    });
    return res.end(mp3);
  });
}

const server = http.createServer((req, res) => {
  if (req.method === 'GET' && req.url === '/health') {
    return send(res, 200, { ok: true, promptVersion: PROMPT_VERSION, momentPromptVersion: MOMENT_PROMPT_VERSION, understandPromptVersion: UNDERSTAND_PROMPT_VERSION, patternsPromptVersion: PATTERNS_PROMPT_VERSION, replayPromptVersion: REPLAY_PROMPT_VERSION, agentPromptVersion: AGENT_PROMPT_VERSION, strategyPromptVersion: STRATEGY_PROMPT_VERSION, consultPromptVersion: CONSULT_PROMPT_VERSION, transcription: Boolean(ELEVENLABS_API_KEY), speech: Boolean(ELEVENLABS_API_KEY) });
  }

  const isTranscribe = req.method === 'POST' && req.url === '/v1/consult/transcribe';
  const isSpeak = req.method === 'POST' && req.url === '/v1/consult/speak';
  const endpoint = req.method === 'POST' ? ENDPOINTS[req.url] : undefined;
  if (!endpoint && !isTranscribe && !isSpeak) return send(res, 404, { error: 'not found' });

  // Abuse protection: require the shared secret if configured, else localhost only.
  if (PROXY_SECRET) {
    if (req.headers['x-puffley-key'] !== PROXY_SECRET) return send(res, 401, { error: 'unauthorized' });
  } else if (!isLocal(req)) {
    return send(res, 401, { error: 'localhost only (set PUFFLEY_PROXY_SECRET to allow remote)' });
  }

  if (isTranscribe) return handleTranscribe(req, res);
  if (isSpeak) return handleSpeak(req, res);

  if (!API_KEY) return send(res, 500, { error: 'server missing ANTHROPIC_API_KEY' });

  readBody(req, res, endpoint.maxBodyBytes || MAX_BODY_BYTES, async (body) => {
    let packet;
    try { packet = JSON.parse(body.toString('utf8')); }
    catch { return send(res, 400, { error: 'invalid json' }); }

    const pv = endpoint.validatePacket(packet);
    if (!pv.ok) return send(res, 400, { error: `bad packet: ${pv.error}` });

    const ask = () => callClaude(endpoint.system, endpoint.userMessage(packet),
                                 endpoint.maxTokens, endpoint.model, endpoint.timeoutMs);
    let { parsed, error } = await ask();
    // The model occasionally answers in prose instead of strict JSON; one retry
    // recovers it far more often than it fails twice in a row.
    if (error === 'no json in model output' || error === 'malformed json') {
      ({ parsed, error } = await ask());
    }
    if (error) return send(res, 502, { error });

    const rv = endpoint.validateResponse(parsed, packet);
    if (!rv.ok) return send(res, 502, { error: `rejected: ${rv.error}` });

    return send(res, 200, parsed);
  });
});

server.listen(PORT, () => {
  // eslint-disable-next-line no-console
  console.log(`Puffley Claude proxy on http://localhost:${PORT} (model=${MODEL}, promptVersion=${PROMPT_VERSION})`);
});
