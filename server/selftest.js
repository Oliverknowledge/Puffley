'use strict';

// Zero-network self-test of the proxy's fail-closed validation (run: npm run
// check, or node selftest.js). No API key required.

const assert = require('assert');
const { validatePacket, validateResponse } = require('./validate');
const { validateMomentPacket, validateMomentResponse } = require('./momentValidate');
const { validateUnderstandingPacket, validateUnderstandingResponse } = require('./understandValidate');
const { validatePatternsPacket, validatePatternsResponse } = require('./patternsValidate');
const { validateReplayPacket, validateReplayResponse } = require('./replayValidate');
const { validateConsultPacket, validateConsultResponse } = require('./consultValidate');
const { foldTurns, mapSpeakers } = require('./consultTranscribe');

const packet = {
  schemaVersion: 1,
  timeWindowLabel: '4–6 PM', startHourLocal: 16, endHourLocal: 18,
  totalRiskEvents: 120, topBucketCount: 44, runnerUpBucketCount: 12,
  observationDays: 14, distinctTopBucketDays: 9,
  confidence: 'established', loggingConsistency: 'stable',
  currentDelayOptionsMinutes: [2, 5, 10, 15], selectedDefaultDelayMinutes: 5,
  allowedReplacementActions: [{ id: 'cold-drink', label: 'Have a cold drink' }, { id: 'short-walk', label: 'Take a short walk' }],
  allowedEnvironmentalActions: [{ id: 'move-vape', label: 'Put your vape somewhere less immediate' }],
  preparednessComparison: null,
};

const good = {
  schemaVersion: 1,
  patternSummary: 'You logged the most events between 4 and 6 PM, across 9 separate days.',
  planSummary: 'About 10 minutes before 4 PM, start a 5-minute delay and have a cold drink.',
  suggestedPreparationOffsetMinutes: 10, suggestedDelayMinutes: 5,
  replacementActionID: 'cold-drink', environmentalActionID: 'move-vape',
  copingStatement: 'This feeling will pass whether or not you vape.',
  evidenceReferences: [{ field: 'timeWindow', claim: 'Most-recorded window is 4–6 PM.' }],
  limitations: ['Puffley describes what you logged, not why.'],
};

let failures = 0;
function expectReject(label, mutate) {
  const r = JSON.parse(JSON.stringify(good));
  mutate(r);
  const res = validateResponse(r, packet);
  if (res.ok) { console.error(`FAIL (should reject): ${label}`); failures++; }
}

assert.ok(validatePacket(packet).ok, 'valid packet accepted');
assert.ok(validateResponse(good, packet).ok, 'valid response accepted');

expectReject('schema mismatch', (r) => { r.schemaVersion = 2; });
expectReject('delay not in options', (r) => { r.suggestedDelayMinutes = 7; });
expectReject('offset out of range', (r) => { r.suggestedPreparationOffsetMinutes = 999; });
expectReject('unknown replacement action', (r) => { r.replacementActionID = 'hack'; });
expectReject('unknown environmental action', (r) => { r.environmentalActionID = 'hack'; });
expectReject('empty evidence refs', (r) => { r.evidenceReferences = []; });
expectReject('cited unavailable comparison', (r) => { r.evidenceReferences.push({ field: 'preparednessComparison', claim: 'x' }); });
expectReject('predictive language', (r) => { r.patternSummary = 'You will crave a vape at 4 PM.'; });
expectReject('causal language', (r) => { r.planSummary = 'Preparing reduces your cravings.'; });
expectReject('medical language', (r) => { r.copingStatement = 'This helps your withdrawal.'; });
expectReject('shame language', (r) => { r.limitations = ['You failed today.']; });
expectReject('over-length pattern', (r) => { r.patternSummary = 'x'.repeat(401); });
expectReject('control characters', (r) => { r.copingStatement = 'ok' + String.fromCharCode(7) + 'bell'; });
expectReject('unknown evidence field', (r) => { r.evidenceReferences = [{ field: 'madeUp', claim: 'x' }]; });

// ---- Moment endpoint (/v1/moment) fail-closed checks ------------------------

const momentPacket = {
  schemaVersion: 1,
  timeWindowLabel: '4–6 PM',
  cravingElapsedSeconds: 240,
  typicalCravingSeconds: 180,
  recentPassRate: { passed: 6, total: 8 },
  confidence: 'established',
};

const momentGood = {
  schemaVersion: 1,
  line: "This one's already lasted longer than most of yours — you're likely near the top of the wave. Just the next few minutes.",
  evidenceReferences: [{ field: 'typicalCraving', claim: "It's past your usual craving length." }],
};

// A packet with the optional facts absent — the facts-only rule must bite.
const thinMomentPacket = {
  schemaVersion: 1,
  timeWindowLabel: null,
  cravingElapsedSeconds: 60,
  typicalCravingSeconds: null,
  recentPassRate: null,
  confidence: 'defaulting',
};

function expectMomentReject(label, mutate, packet) {
  const r = JSON.parse(JSON.stringify(momentGood));
  mutate(r);
  const res = validateMomentResponse(r, packet || momentPacket);
  if (res.ok) { console.error(`FAIL (should reject): ${label}`); failures++; }
}

assert.ok(validateMomentPacket(momentPacket).ok, 'valid moment packet accepted');
assert.ok(validateMomentPacket(thinMomentPacket).ok, 'thin moment packet accepted');
assert.ok(validateMomentResponse(momentGood, momentPacket).ok, 'valid moment response accepted');

expectMomentReject('moment schema mismatch', (r) => { r.schemaVersion = 2; });
expectMomentReject('moment empty line', (r) => { r.line = '   '; });
expectMomentReject('moment line too long', (r) => { r.line = 'x'.repeat(241); });
expectMomentReject('moment empty evidence refs', (r) => { r.evidenceReferences = []; });
expectMomentReject('moment unknown evidence field', (r) => { r.evidenceReferences = [{ field: 'madeUp', claim: 'x' }]; });
expectMomentReject('moment claim too long', (r) => { r.evidenceReferences = [{ field: 'confidence', claim: 'x'.repeat(201) }]; });
expectMomentReject('moment predictive language', (r) => { r.line = 'You will crave a vape in a minute.'; });
expectMomentReject('moment causal language', (r) => { r.line = 'Waiting prevents cravings.'; });
expectMomentReject('moment medical language', (r) => { r.line = 'This helps your withdrawal.'; });
expectMomentReject('moment shame language', (r) => { r.line = 'You failed again.'; });
expectMomentReject('moment control characters', (r) => { r.line = 'ok' + String.fromCharCode(7) + 'bell'; });
// Facts-only (M6): citing a fact absent from the packet is rejected.
expectMomentReject('moment cites unavailable timeWindow',
  (r) => { r.evidenceReferences = [{ field: 'timeWindow', claim: 'Your window is 4-6 PM.' }]; }, thinMomentPacket);
expectMomentReject('moment cites unavailable typicalCraving',
  (r) => { r.evidenceReferences = [{ field: 'typicalCraving', claim: 'Past your usual length.' }]; }, thinMomentPacket);
expectMomentReject('moment cites unavailable recentPassRate',
  (r) => { r.evidenceReferences = [{ field: 'recentPassRate', claim: 'You pass most.' }]; }, thinMomentPacket);
// Packet-side guards.
if (validateMomentPacket({ schemaVersion: 1, cravingElapsedSeconds: -1, confidence: 'defaulting' }).ok) {
  console.error('FAIL (should reject): moment negative elapsed'); failures++;
}
if (validateMomentPacket({ schemaVersion: 1, cravingElapsedSeconds: 10, confidence: 'nope' }).ok) {
  console.error('FAIL (should reject): moment bad confidence'); failures++;
}
if (validateMomentPacket({ schemaVersion: 1, cravingElapsedSeconds: 10, confidence: 'emerging', recentPassRate: { passed: 9, total: 8 } }).ok) {
  console.error('FAIL (should reject): moment passed > total'); failures++;
}

// ---- Understanding endpoint (/v1/understand) fail-closed checks ---------------

const uPacket = {
  schemaVersion: 1,
  userText: 'my friends are all vaping and I had the worst day',
  recommendedMove: 'delay:5',
  allowedTriggers: ['stress', 'emotional', 'social', 'boredom', 'habit', 'celebration', 'alcohol', 'work', 'unknown'],
  timeWindowLabel: '4–6 PM', typicalCravingSeconds: 180, recentPassRate: { passed: 4, total: 6 },
  confidence: 'emerging',
};
const uGood = {
  schemaVersion: 1,
  message: "It sounds like the day and the people around you are making this moment harder. You don't have to match them — just the next five minutes.",
  trigger: 'social', triggerConfidence: 'high', safetyFlag: 'none',
};

function expectUReject(label, mutate) {
  const r = JSON.parse(JSON.stringify(uGood));
  mutate(r);
  if (validateUnderstandingResponse(r, uPacket).ok) { console.error(`FAIL (should reject): ${label}`); failures++; }
}

assert.ok(validateUnderstandingPacket(uPacket).ok, 'valid understanding packet accepted');
assert.ok(validateUnderstandingResponse(uGood, uPacket).ok, 'valid understanding response accepted');

expectUReject('u schema mismatch', (r) => { r.schemaVersion = 2; });
expectUReject('u empty message', (r) => { r.message = '   '; });
expectUReject('u over-length message', (r) => { r.message = 'x'.repeat(241); });
expectUReject('u trigger not allowed', (r) => { r.trigger = 'madeup'; });
expectUReject('u bad triggerConfidence', (r) => { r.triggerConfidence = 'certain'; });
expectUReject('u bad safetyFlag', (r) => { r.safetyFlag = 'maybe'; });
expectUReject('u causal-about-craving (more than the craving)', (r) => { r.message = "This is the situation more than the craving. Just five minutes."; });
expectUReject('u causal (not nicotine)', (r) => { r.message = "It's really about stress, not nicotine. Just five minutes."; });
expectUReject('u diagnosis', (r) => { r.message = "You're depressed — just take the next five minutes."; });
expectUReject('u predictive (shared denylist)', (r) => { r.message = "You'll crave again soon. Just the next five minutes."; });
expectUReject('u control chars', (r) => { r.message = 'ok' + String.fromCharCode(7) + ' five minutes'; });
expectUReject('u minutes do not match the move', (r) => { r.message = 'Just take the next 10 minutes.'; });
// positive: a matching digit form passes the action-match.
if (!validateUnderstandingResponse({ ...uGood, message: 'Just the next 5 minutes.' }, uPacket).ok) {
  console.error('FAIL (should accept): u matching 5 minutes'); failures++;
}
if (validateUnderstandingPacket({ schemaVersion: 1, userText: 'hi', recommendedMove: 'delay:5', allowedTriggers: [], confidence: 'emerging' }).ok) {
  console.error('FAIL (should reject): u empty allowedTriggers'); failures++;
}
if (validateUnderstandingPacket({ schemaVersion: 1, userText: '', recommendedMove: 'delay:5', allowedTriggers: ['unknown'], confidence: 'emerging' }).ok) {
  console.error('FAIL (should reject): u empty userText'); failures++;
}

// ---- Personal-patterns synthesis (/v1/patterns) fail-closed checks -------------

const ppPacket = {
  schemaVersion: 1,
  findings: [
    { id: 'contextIntervention|work|delay:5', contextLabel: 'work-related', interventionLabel: 'a five-minute pause', passed: 6, total: 9, distinctDays: 8, tier: 'moderate' },
    { id: 'hardestContext|work', contextLabel: 'work-related', passed: 6, total: 9, distinctDays: 8, tier: 'moderate' },
  ],
  plansHonoured: { followed: 8, partial: 1, preparedTotal: 10, windowLabel: 'the past two weeks' },
  hardestContextLabel: 'work-related',
};
const ppGood = {
  schemaVersion: 1,
  overview: 'Work-related cravings have been harder lately. A five-minute pause has often been followed by them passing in 6 of 9 recorded moments, and you followed your prepared action in 8 of 10.',
  referencedFindingIDs: ['contextIntervention|work|delay:5', 'hardestContext|work'],
};

function expectPPReject(label, mutate) {
  const r = JSON.parse(JSON.stringify(ppGood));
  mutate(r);
  if (validatePatternsResponse(r, ppPacket).ok) { console.error(`FAIL (should reject): ${label}`); failures++; }
}

assert.ok(validatePatternsPacket(ppPacket).ok, 'valid patterns packet accepted');
assert.ok(validatePatternsResponse(ppGood, ppPacket).ok, 'valid patterns overview accepted');

expectPPReject('pp schema mismatch', (r) => { r.schemaVersion = 2; });
expectPPReject('pp empty overview', (r) => { r.overview = '   '; });
expectPPReject('pp over-length', (r) => { r.overview = 'x'.repeat(321); });
expectPPReject('pp causal (works)', (r) => { r.overview = 'A five-minute pause works for work cravings.'; r.referencedFindingIDs = ['contextIntervention|work|delay:5']; });
expectPPReject('pp evaluative (best)', (r) => { r.overview = 'A five-minute pause is the best for you.'; });
expectPPReject('pp invented number', (r) => { r.overview = 'A pause was followed by passing in 7 of 9 moments.'; });  // 7 not supplied
expectPPReject('pp empty references', (r) => { r.referencedFindingIDs = []; });
expectPPReject('pp unknown finding id', (r) => { r.referencedFindingIDs = ['made-up-id']; });
expectPPReject('pp control chars', (r) => { r.overview = 'ok' + String.fromCharCode(7) + ' moments'; });
// positive: numbers all supplied (6, 9, 8, 10) pass.
if (!validatePatternsResponse({ ...ppGood, overview: 'A five-minute pause was followed by passing in 6 of 9 recorded moments across 8 days.' }, ppPacket).ok) {
  console.error('FAIL (should accept): pp supplied numbers'); failures++;
}

// ---- Replay endpoint (/v1/replay) fail-closed checks --------------------------

const rPacket = {
  schemaVersion: 1,
  userText: 'just finished work, walked past the usual shop, thought one won\'t matter',
  contextLabel: 'work', timeLabel: 'around 5 PM', interventionLabel: 'a 5-minute pause',
  outcomeLabel: 'the craving passed', wasPrepared: false,
  allowedEventKinds: ['context', 'thought', 'feeling'],
  allowedSources: ['userReported', 'claudeInterpretation'],
  allowedInputIDs: ['userText'],
};
const rGood = {
  schemaVersion: 1,
  events: [
    { kind: 'context', source: 'userReported', text: "You said you'd just finished work.", confidence: 'high', supportingInputIDs: ['userText'] },
    { kind: 'context', source: 'userReported', text: 'You walked past the usual shop.', confidence: 'high', supportingInputIDs: ['userText'] },
    { kind: 'thought', source: 'userReported', text: 'You thought, “one won’t matter”.', confidence: 'high', supportingInputIDs: ['userText'] },
    { kind: 'thought', source: 'claudeInterpretation', text: 'This may have been a negotiation thought.', confidence: 'low', supportingInputIDs: ['userText'] },
  ],
  observation: 'The craving may have begun building during the transition out of work.',
  suggestedEarlierPoint: { label: 'As work ends', reason: 'This was the earliest supported context in the replay.' },
};

function expectRReject(label, mutate) {
  const r = JSON.parse(JSON.stringify(rGood));
  mutate(r);
  if (validateReplayResponse(r, rPacket).ok) { console.error(`FAIL (should reject): ${label}`); failures++; }
}

assert.ok(validateReplayPacket(rPacket).ok, 'valid replay packet accepted');
assert.ok(validateReplayResponse(rGood, rPacket).ok, 'valid replay response accepted');

expectRReject('r schema mismatch', (r) => { r.schemaVersion = 2; });
expectRReject('r too many events', (r) => { r.events = Array(7).fill(rGood.events[0]); });
expectRReject('r kind not allowed (outcome)', (r) => { r.events[0].kind = 'outcome'; });
expectRReject('r kind not allowed (intervention)', (r) => { r.events[0].kind = 'intervention'; });
expectRReject('r source not allowed (appRecorded)', (r) => { r.events[0].source = 'appRecorded'; });
expectRReject('r invented timestamp', (r) => { r.events[0].timestamp = '2026-07-23T17:00:00Z'; });
expectRReject('r empty provenance', (r) => { r.events[0].supportingInputIDs = []; });
expectRReject('r provenance not allowed', (r) => { r.events[0].supportingInputIDs = ['timestamp']; });
expectRReject('r empty event text', (r) => { r.events[0].text = '   '; });
expectRReject('r event text too long', (r) => { r.events[0].text = 'x'.repeat(161); });
expectRReject('r bad confidence', (r) => { r.events[0].confidence = 'certain'; });
expectRReject('r causal (caused)', (r) => { r.events[0].text = 'Work caused your craving.'; });
expectRReject('r causal (because)', (r) => { r.observation = 'You craved because you were stressed.'; });
expectRReject('r causal (started when)', (r) => { r.observation = 'The craving started when work ended.'; });
expectRReject('r denylist (predictive)', (r) => { r.events[0].text = "You'll crave again tomorrow."; });
expectRReject('r denylist (diagnosis)', (r) => { r.events[0].text = 'This is a sign of addiction.'; });
expectRReject('r observation too long', (r) => { r.observation = 'x'.repeat(201); });
expectRReject('r earlier label too long', (r) => { r.suggestedEarlierPoint.label = 'x'.repeat(61); });
expectRReject('r earlier reason causal', (r) => { r.suggestedEarlierPoint.reason = 'Because work ends here.'; });
expectRReject('r control characters', (r) => { r.events[0].text = 'ok' + String.fromCharCode(7) + 'bell'; });

// positives: no events (thin) is valid; no observation / no earlier point is valid.
if (!validateReplayResponse({ schemaVersion: 1, events: [] }, rPacket).ok) {
  console.error('FAIL (should accept): r empty events'); failures++;
}
if (!validateReplayResponse({ schemaVersion: 1, events: [rGood.events[0]] }, rPacket).ok) {
  console.error('FAIL (should accept): r single event no observation'); failures++;
}
// packet guards
if (validateReplayPacket({ schemaVersion: 1, userText: '   ', allowedEventKinds: ['context'], allowedSources: ['userReported'], allowedInputIDs: ['userText'] }).ok) {
  console.error('FAIL (should reject): r empty userText'); failures++;
}
if (validateReplayPacket({ schemaVersion: 1, userText: 'hi', allowedEventKinds: [], allowedSources: ['userReported'], allowedInputIDs: ['userText'] }).ok) {
  console.error('FAIL (should reject): r empty allowedEventKinds'); failures++;
}

// ---- Consultation extraction (/v1/consult/extract) — grounding is the product ----
//
// These are the tests the feature's central claim rests on: an item may only appear
// in a plan if somebody genuinely said the words behind it. The transcript below is a
// real diarised consultation (ElevenLabs Scribe output), not a hand-written fixture,
// so the quotes carry the punctuation and phrasing that speech-to-text actually
// produces rather than the tidy strings a fixture author would write.

const consultTurns = [
  { id: 'turn_1', speaker: 'patient', startSeconds: 5.52, text: 'Not brilliant, if I am honest. After work is definitely when I struggle the most. I get in the door, and it is the first thing I reach for.' },
  { id: 'turn_3', speaker: 'patient', startSeconds: 18.86, text: 'Weekends are fine, actually. It is really just that bit between finishing work and eating dinner.' },
  { id: 'turn_5', speaker: 'patient', startSeconds: 29.58, text: 'I would like to get down to under five a day. I am on about 15 at the moment.' },
  { id: 'turn_6', speaker: 'clinician', startSeconds: 34.88, text: "That is a sensible target. Let's have Puffly support you at that point in the evening and get you to hold off for 10 minutes before you reach for it. Sometimes just walking round the block is enough." },
  { id: 'turn_8', speaker: 'clinician', startSeconds: 51.74, text: "Let's park the patches for now. I would rather you did not ask the app about medication at all. Bring anything like that to me, and if you have three bad days in a row, book in to see me sooner rather than waiting." },
];
const consultPacket = { today: '2026-07-25', patientFirstName: 'Sam', transcript: { turns: consultTurns } };

const consultGood = {
  status: 'draft',
  goal: { text: 'Get down to under five a day', evidence: [{ turnId: 'turn_5', speaker: 'patient', quote: 'I would like to get down to under five a day' }] },
  triggers: [{ text: 'Just after finishing work, before dinner', evidence: [{ turnId: 'turn_1', speaker: 'patient', quote: 'After work is definitely when I struggle the most' }] }],
  interventions: [{ text: 'Hold off for 10 minutes before reaching for it', kind: 'delay', evidence: [{ turnId: 'turn_6', speaker: 'clinician', quote: 'get you to hold off for 10 minutes before you reach for it' }] }],
  prohibitions: [{ topic: 'medication', evidence: [{ turnId: 'turn_8', speaker: 'clinician', quote: 'I would rather you did not ask the app about medication at all' }] }],
  escalations: [{ condition: 'If you have three bad days in a row', action: 'book-appointment', evidence: [{ turnId: 'turn_8', speaker: 'clinician', quote: 'if you have three bad days in a row, book in to see me' }] }],
  reviewDate: '2026-08-22',
  patientSummary: 'You agreed to aim for under five a day, focusing on that stretch after work before dinner.',
  uncertainties: [],
  confidence: 'high',
};

function expectConsultReject(label, mutate) {
  const r = JSON.parse(JSON.stringify(consultGood));
  mutate(r);
  if (validateConsultResponse(r, consultPacket).ok) { console.error(`FAIL (should reject): consult ${label}`); failures++; }
}
function expectConsultAccept(label, mutate) {
  const r = JSON.parse(JSON.stringify(consultGood));
  mutate(r);
  const res = validateConsultResponse(r, consultPacket);
  if (!res.ok) { console.error(`FAIL (should accept): consult ${label}\n  -> ${res.error}`); failures++; }
}

assert.ok(validateConsultPacket(consultPacket).ok, 'consult packet accepted');
assert.ok(validateConsultResponse(consultGood, consultPacket).ok, 'consult draft accepted');

// The hard rule: a quote must be REAL, CONTIGUOUS, and from the RIGHT PERSON.
expectConsultReject('a paraphrase is rejected', (r) => { r.goal.evidence[0].quote = 'I want to reduce to fewer than five per day'; });
expectConsultReject('an invented quote is rejected', (r) => { r.goal.evidence[0].quote = 'I have decided to quit completely today'; });
// Both halves are real and both are in turn_5 — but not adjacent. This is the failure
// a naive "are these words present?" check would wave through.
expectConsultReject('a stitched-together quote is rejected', (r) => { r.goal.evidence[0].quote = 'I would like to get down to under five a day at the moment'; });
// The worst error available: real words, wrong mouth. Only the speaker check catches it.
expectConsultReject('the patient\'s words attributed to the clinician', (r) => { r.goal.evidence[0].speaker = 'clinician'; });
expectConsultReject('a quote cited from the wrong turn', (r) => { r.goal.evidence[0].turnId = 'turn_1'; });
expectConsultReject('a citation to a turn that does not exist', (r) => { r.goal.evidence[0].turnId = 'turn_99'; });
expectConsultReject('an item with no evidence', (r) => { r.triggers.push({ text: 'Stress at work', evidence: [] }); });
expectConsultReject('an item with a missing evidence array', (r) => { delete r.triggers[0].evidence; });
expectConsultReject('an invented escalation rule', (r) => { r.escalations.push({ condition: 'If you feel low, call the crisis line', action: 'seek-support', evidence: [{ turnId: 'turn_8', speaker: 'clinician', quote: 'call the crisis line if you feel low' }] }); });
expectConsultReject('a quote too short to verify', (r) => { r.goal.evidence[0].quote = 'to'; });
// One bad quote rejects the plan even when everything else is grounded.
expectConsultReject('one ungrounded item among many', (r) => { r.interventions[0].evidence[0].quote = 'take up jogging every morning'; });

// Clinical vocabulary must never reach the patient, even when the clinician said it.
// Note this holds at ANY length — content is a rejection where mere length is not.
expectConsultReject('a medicine named in patientSummary', (r) => { r.patientSummary = 'Sam, you agreed to start nicotine patches this week.'; });
// A summary slightly over the schema's 320 is ACCEPTED and clipped by the renderer:
// the clinician edits this text before anyone sees it, and discarding a wholly
// grounded extraction over a long closing sentence fails them for nothing.
expectConsultAccept('a slightly over-long summary is clipped, not rejected', (r) => {
  r.patientSummary = 'a'.repeat(360);
});
expectConsultReject('a wildly over-long summary is still rejected', (r) => {
  r.patientSummary = 'a'.repeat(700);
});
expectConsultReject('a medicine named in an intervention', (r) => { r.interventions[0].text = 'Use a nicotine patch when it hits'; });
expectConsultReject('a dose named in the goal', (r) => { r.goal.text = 'Step down to a 14 mg patch'; });

// Shape.
expectConsultReject('a review date in the past', (r) => { r.reviewDate = '2020-01-01'; });
expectConsultReject('an unknown intervention kind', (r) => { r.interventions[0].kind = 'hypnosis'; });
expectConsultReject('an unknown prohibited topic', (r) => { r.prohibitions[0].topic = 'lifestyle'; });
expectConsultReject('an unknown escalation action', (r) => { r.escalations[0].action = 'page-clinician'; });
expectConsultReject('too many triggers', (r) => { r.triggers = Array(5).fill(consultGood.triggers[0]); });
expectConsultReject('a bad status', (r) => { r.status = 'maybe'; });

// What must still be ACCEPTED. A grounding check that rejects genuine speech-to-text
// variation is one clinicians would route around, so these matter as much as the
// rejections above.
expectConsultAccept('ASR punctuation and case variation', (r) => { r.goal.evidence[0].quote = 'i would like to GET DOWN, to under five a day'; });
expectConsultAccept('curly apostrophes still match', (r) => { r.interventions[0].evidence[0].quote = 'get you to hold off for 10 minutes before you reach for it'; });
expectConsultAccept('empty triggers is a valid answer', (r) => { r.triggers = []; });
expectConsultAccept('no review date is a valid answer', (r) => { r.reviewDate = null; });
expectConsultAccept('the same quote supporting two items', (r) => {
  r.escalations[0].evidence[0].quote = 'I would rather you did not ask the app about medication at all';
});

// Clarification mode.
const clarification = {
  status: 'needsClarification',
  questions: [{ id: 'review', question: "I couldn't tell when you'd like this reviewed.", why: 'No timeframe was mentioned.', options: ['2 weeks', '4 weeks', '3 months'] }],
};
assert.ok(validateConsultResponse(clarification, consultPacket).ok, 'clarification accepted');
if (validateConsultResponse({ status: 'needsClarification', questions: [] }, consultPacket).ok) {
  console.error('FAIL (should reject): consult zero questions'); failures++;
}
// The restraint rule, enforced rather than merely asked for in the prompt.
if (validateConsultResponse({ status: 'needsClarification', questions: Array(3).fill(clarification.questions[0]) }, consultPacket).ok) {
  console.error('FAIL (should reject): consult more than two questions'); failures++;
}

// ---- A long-but-good question must not kill the consultation ----
// Observed live: the model asked a perfectly sensible question that ran past 140
// characters, and the entire extraction was refused — the same defect that
// `uncertainties` had, in a second field. A question is READ AND ANSWERED by the
// clinician, never acted on by the app, so length is tolerated and content is policed.
{
  const q = (question, why = 'No timeframe was mentioned.') => ({
    status: 'needsClarification',
    questions: [{ id: 'review', question, why, options: ['2 weeks', '4 weeks'] }],
  });
  const verbose = "I couldn't tell from the conversation whether you'd like the "
    + 'weekend days counted towards the daily target in the same way as the weekdays, '
    + 'or treated separately when you review this with them.';
  if (verbose.length <= 140) {
    console.error('FAIL: the regression fixture must exceed the old cap'); failures++;
  }
  if (!validateConsultResponse(q(verbose), consultPacket).ok) {
    console.error('FAIL: a verbose but well-formed question must not reject the consultation'); failures++;
  }
  // `why` is likewise tolerated past its own cap.
  if (!validateConsultResponse(q('When shall we review?', 'x'.repeat(200)), consultPacket).ok) {
    console.error('FAIL: a verbose `why` must not reject the consultation'); failures++;
  }
  if (validateConsultResponse(q(''), consultPacket).ok) {
    console.error('FAIL (should reject): an empty question is a non-answer'); failures++;
  }
  if (validateConsultResponse(q('x'.repeat(500)), consultPacket).ok) {
    console.error('FAIL (should reject): narrating at length is not asking'); failures++;
  }
  // Options back tappable controls, so they stay tight at the original cap.
  if (validateConsultResponse({ status: 'needsClarification',
        questions: [{ id: 'r', question: 'When shall we review?', why: 'None given.',
                      options: ['x'.repeat(60)] }] }, consultPacket).ok) {
    console.error('FAIL (should reject): an option too long for its button'); failures++;
  }
}

// Packet guards.
if (validateConsultPacket({ today: '25-07-2026', transcript: { turns: consultTurns } }).ok) {
  console.error('FAIL (should reject): consult bad date format'); failures++;
}
if (validateConsultPacket({ today: '2026-07-25', transcript: { turns: [] } }).ok) {
  console.error('FAIL (should reject): consult empty transcript'); failures++;
}
// Duplicate ids would make a citation ambiguous, and an ambiguous citation is one
// that verifies against whichever turn happens to match.
if (validateConsultPacket({ today: '2026-07-25', transcript: { turns: [consultTurns[0], consultTurns[0]] } }).ok) {
  console.error('FAIL (should reject): consult duplicate turn ids'); failures++;
}

// ---- Turn folding (consultTranscribe) ----
// Diarised words in, readable turns out. The speaker mapping is a guess the clinician
// can override, so what is tested here is that it is a CONSISTENT guess and that it
// never silently invents an attribution.
{
  const words = [
    { type: 'word', text: 'Hello', start: 0.1, end: 0.4, speaker_id: 'speaker_0' },
    { type: 'spacing', text: ' ', start: 0.4, end: 0.5, speaker_id: 'speaker_1' },
    { type: 'word', text: 'there', start: 0.5, end: 0.8, speaker_id: 'speaker_0' },
    { type: 'word', text: 'Hi', start: 1.2, end: 1.5, speaker_id: 'speaker_1' },
  ];
  const folded = foldTurns(words);
  // Spacing carries no text and its speaker is an artefact — it must not split a turn.
  assert.strictEqual(folded.length, 2, 'spacing must not start a turn');
  assert.strictEqual(folded[0].text, 'Hello there', 'words join into one turn');
  const { mapped, speakerConfidence } = mapSpeakers(folded);
  assert.strictEqual(mapped[0].speaker, 'clinician', 'first voice is taken as the clinician');
  assert.strictEqual(mapped[1].speaker, 'patient', 'the second voice is the patient');
  // A balanced exchange is a split worth trusting.
  assert.strictEqual(speakerConfidence, 'high', 'a balanced exchange is high confidence');

  // A near-silent second voice is where diarisation most often merges two people, so
  // the confidence drops and the UI gives the "swap speakers" control more weight.
  const lopsided = foldTurns([
    { type: 'word', text: 'So', start: 0, end: 0.2, speaker_id: 'speaker_0' },
    ...Array.from({ length: 19 }, (_, i) => ({ type: 'word', text: 'talking', start: 0.3 + i * 0.2, end: 0.4 + i * 0.2, speaker_id: 'speaker_0' })),
    { type: 'word', text: 'Yes', start: 30, end: 30.2, speaker_id: 'speaker_1' },
  ]);
  assert.strictEqual(mapSpeakers(lopsided).speakerConfidence, 'low', 'a near-silent second voice is low confidence');

  // One voice must NOT become "all clinician" — that would put clinician authority
  // behind whatever was said.
  const solo = mapSpeakers(foldTurns([{ type: 'word', text: 'Alone', start: 0, end: 1, speaker_id: 'speaker_0' }]));
  assert.strictEqual(solo.mapped[0].speaker, 'unknown', 'a single voice stays unattributed');
}

// ---- An over-long uncertainty must not destroy the consultation ----
// A real failure: the model explained its doubt in ~150 characters against a 120 cap,
// and the whole draft was refused — throwing away every grounded quote, trigger and
// prohibition to punish the one field that changes nothing about what Puffley may do.
// Length is now tolerated (the renderer clips to 120); content is still policed.
{
  const turns = [{ id: 'turn_0', speaker: 'clinician',
                   text: 'Lets aim to get you down to about five a day.', startSeconds: 0, endSeconds: 5 }];
  const packet = { today: '2026-07-26', patientFirstName: 'Sam',
                   transcript: { turns, durationSeconds: 5 }, answers: [] };
  const base = {
    status: 'draft',
    goal: { text: 'Five a day',
            evidence: [{ turnId: 'turn_0', speaker: 'clinician', quote: 'down to about five a day' }] },
    triggers: [], interventions: [], prohibitions: [], escalations: [],
    reviewDate: null, patientSummary: 'You agreed to five a day.', confidence: 'medium',
  };
  const withUncertainty = (u) => ({ ...base, uncertainties: [u] });

  const observed = 'No explicit numeric or long-term goal was stated; the goal here is '
    + 'inferred from the discussed trigger and plan, so it is worth confirming with them.';
  assert.ok(observed.length > 120, 'the regression fixture must exceed the old cap');
  assert.ok(validateConsultResponse(withUncertainty(observed), packet).ok,
            'a verbose doubt-note must not reject a wholly-grounded consultation');

  assert.ok(validateConsultResponse(withUncertainty('Whether breaks means every break'), packet).ok,
            'a short uncertainty is still fine');
  assert.ok(!validateConsultResponse(withUncertainty(''), packet).ok,
            'an empty uncertainty is still refused — that is a non-answer, not a long answer');
  assert.ok(!validateConsultResponse(withUncertainty('x'.repeat(400)), packet).ok,
            'narrating at length is still refused');
  assert.ok(!validateConsultResponse(withUncertainty('Whether to increase the dose to 21mg'), packet).ok,
            'clinical language in an uncertainty is refused at any length');
}

// ---- The taper: the numbers the patient's app actually runs on ----
// Every other extracted field narrows what Puffley may SAY. This one pre-fills the
// curve the person follows, so it is held to the same evidence rule as everything else
// plus two of its own: inside the range onboarding accepts, and never increasing.
{
  const turns = [
    { id: 'turn_0', speaker: 'clinician', text: 'How have things been since we last spoke?', startSeconds: 0, endSeconds: 3 },
    { id: 'turn_1', speaker: 'patient', text: 'I am on about 15 at the moment. I would like to get down to under five a day.', startSeconds: 3, endSeconds: 9 },
  ];
  const packet = { today: '2026-07-26', patientFirstName: 'Sam',
                   transcript: { turns, durationSeconds: 9 }, answers: [] };
  const base = {
    status: 'draft',
    goal: { text: 'Get down to under five a day',
            evidence: [{ turnId: 'turn_1', speaker: 'patient', quote: 'get down to under five a day' }] },
    triggers: [], interventions: [], prohibitions: [], escalations: [],
    reviewDate: null, patientSummary: 'You agreed to aim for under five a day.',
    uncertainties: [], confidence: 'medium',
  };
  const quote = (q) => [{ turnId: 'turn_1', speaker: 'patient', quote: q }];
  const withTaper = (taper) => validateConsultResponse({ ...base, taper }, packet);
  const current = { value: 15, evidence: quote('I am on about 15 at the moment') };

  // Absent means absent — a consultation where nobody said a number still yields a plan.
  assert.ok(validateConsultResponse(base, packet).ok, 'a draft with no taper is valid');
  assert.ok(withTaper(null).ok, 'an explicitly null taper is valid');

  assert.ok(withTaper({ currentPerDay: current,
                        targetPerDay: { value: 5, evidence: quote('get down to under five a day') } }).ok,
            'a grounded taper is accepted');
  assert.ok(withTaper({ currentPerDay: current }).ok,
            'the anchor alone is enough — a target is optional');

  // THE GUARANTEE. A number is the easiest thing for a model to compute rather than
  // quote, so grounding is enforced exactly as it is for prose.
  assert.ok(!withTaper({ currentPerDay: { value: 15, evidence: quote('I smoke fifteen cigarettes') } }).ok,
            'a quote that is not in the transcript is refused');
  assert.ok(!withTaper({ currentPerDay: { value: 15, evidence: [] } }).ok,
            'a number with no evidence at all is refused');
  assert.ok(!withTaper({ currentPerDay: { value: 15, evidence: quote('I am on about 15 under five a day') } }).ok,
            'a quote stitched from two separate phrases is refused');
  assert.ok(!withTaper({ currentPerDay: { value: 15,
              evidence: [{ turnId: 'turn_1', speaker: 'clinician', quote: 'I am on about 15 at the moment' }] } }).ok,
            "the patient's words may not be attributed to the clinician");

  // The anchor is what the curve counts down from; without it there is nothing to run.
  assert.ok(!withTaper({ targetPerDay: { value: 5, evidence: quote('get down to under five a day') } }).ok,
            'a taper with no currentPerDay is refused');

  // Values the app could not run.
  for (const value of [0, 501, 15.5]) {
    assert.ok(!withTaper({ currentPerDay: { value, evidence: quote('I am on about 15 at the moment') } }).ok,
              `a currentPerDay of ${value} is refused`);
  }

  // A plan may only ever ask for less. A rising target is a plan to increase someone's
  // nicotine use, which this product will not carry however clearly it was said.
  assert.ok(!withTaper({ currentPerDay: { value: 5, evidence: quote('I am on about 15 at the moment') },
                         targetPerDay: { value: 15, evidence: quote('get down to under five a day') } }).ok,
            'a target above the current number is refused');

  // The rate is a clinical decision the app asks the clinician for. A model returning
  // one has calculated it — exactly what the prompt forbids.
  assert.ok(!withTaper({ currentPerDay: current, weeklyReductionPercent: 10 }).ok,
            'a model-supplied weekly rate is refused');
}

// ---- What may be spoken aloud ----
// A spoken sentence is the one output nobody can skim back over, so the gate in front
// of TTS is the strictest in the server: short, denylist-clean, no clinical terms.
{
  const { speakable } = require('./consultSpeak');

  assert.ok(speakable('When would you like this reviewed?').ok,
            'a plain clarification question may be spoken');
  assert.ok(speakable('Got it — four weeks.').ok, 'a confirmation may be spoken');

  assert.ok(!speakable('').ok, 'empty text is refused');
  assert.ok(!speakable(null).ok, 'a non-string is refused');
  assert.ok(!speakable('x'.repeat(250)).ok, 'a long passage is refused');
  assert.ok(!speakable(`hello${String.fromCharCode(7)}there`).ok,
            'control characters are refused');

  // The failure this gate exists to prevent: Puffley saying something clinical out
  // loud, where nobody can re-read it to catch the problem.
  assert.ok(!speakable('Increase the dose to 21mg').ok, 'dosing advice is never spoken');
  assert.ok(!speakable('You will relapse without the patches').ok,
            'predictive and medication language is never spoken');
}

// ---- An unattributed consultation still produces a plan (prompt v2) ----
// Before v2 the extraction schema offered only clinician|patient, so a transcript whose
// turns were all "unknown" forced the model to guess and the validator rejected every
// guess — an unwinnable state. A one-voice recording must now yield a usable draft
// WITHOUT any of the grounding guarantees being relaxed.
{
  const turns = [
    { id: 'turn_1', speaker: 'unknown', text: 'Lets aim to get you down to about five a day.', startSeconds: 0, endSeconds: 3 },
    { id: 'turn_2', speaker: 'unknown', text: 'The drive home after a late shift is the worst one.', startSeconds: 3, endSeconds: 6 },
  ];
  const packet = { today: '2026-07-25', patientFirstName: 'Sam', transcript: { turns, durationSeconds: 6 }, answers: [] };
  assert.ok(validateConsultPacket(packet).ok, 'an all-unknown transcript is a valid packet');

  const base = {
    status: 'draft', triggers: [], interventions: [], prohibitions: [], escalations: [],
    reviewDate: null, patientSummary: 'You agreed to aim for about five a day.',
    uncertainties: [], confidence: 'medium',
  };

  const honest = { ...base,
    goal: { text: 'Get down to about five a day',
            evidence: [{ turnId: 'turn_1', speaker: 'unknown', quote: 'down to about five a day' }] } };
  assert.ok(validateConsultResponse(honest, packet).ok,
            'evidence that copies "unknown" through is accepted');

  // THE GUARANTEE. Naming a speaker the recording never established is the exact
  // failure this whole feature exists to prevent, and relaxing the schema must not
  // have relaxed this.
  const guessed = { ...base,
    goal: { text: 'Get down to about five a day',
            evidence: [{ turnId: 'turn_1', speaker: 'clinician', quote: 'down to about five a day' }] } };
  assert.ok(!validateConsultResponse(guessed, packet).ok,
            'upgrading "unknown" to a named speaker is still refused');

  // And the grounding rule itself is untouched.
  const invented = { ...base,
    goal: { text: 'Get down to about five a day',
            evidence: [{ turnId: 'turn_1', speaker: 'unknown', quote: 'never said this at all' }] } };
  assert.ok(!validateConsultResponse(invented, packet).ok,
            'an invented quote is still refused, unattributed or not');
}

if (failures) { console.error(`\n${failures} self-test failure(s).`); process.exit(1); }
console.log('server selftest: all validation checks passed');
