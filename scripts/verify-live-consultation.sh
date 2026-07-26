#!/bin/bash
# End-to-end proof against the DEPLOYED stack: real audio → ElevenLabs Scribe →
# live Claude → a grounded draft, with every quote checked back against the transcript.
#
# `scripts/verify.sh` and `server/selftest.js` both run offline against fixtures, which
# is right for a gate — but neither can catch a stale deploy, a rotated key, or a prompt
# change that makes the model stop quoting properly. Those are exactly the failures that
# only appear on stage. This script is the one that would have caught the deployed-Worker
# drift that rejected good plans on a real phone.
#
# Needs: network, Config/Secrets.xcconfig, ffmpeg and `say` (both stock on macOS).
set -euo pipefail
cd "$(dirname "$0")/.."

URL=https://puffley-proxy.puffley-ogs.workers.dev
SEC="$(sed -n 's/^PUFFLEY_PROXY_SECRET *= *//p' Config/Secrets.xcconfig | tr -d ' \r')"
[ -z "$SEC" ] && { echo "No PUFFLEY_PROXY_SECRET in Config/Secrets.xcconfig" >&2; exit 1; }
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT

echo "1/4  Synthesising a two-speaker consultation…"
# Two distinct voices so Scribe has a real diarisation job, not a solo recording.
say -v Daniel   -o "$WORK/a.aiff" "Good to see you Sam. How has the vaping been?"
say -v Samantha -o "$WORK/b.aiff" "Not great. I am on about fifteen a day at the moment. The drive home is the worst bit."
say -v Daniel   -o "$WORK/c.aiff" "Then let us have Puffley get you to hold off ten minutes before you reach for it. I would rather you did not ask the app about the patches. Let us review on the twenty third of August."
ffmpeg -y -loglevel error -i "$WORK/a.aiff" -i "$WORK/b.aiff" -i "$WORK/c.aiff" \
  -filter_complex "[0:a][1:a][2:a]concat=n=3:v=0:a=1[o]" -map "[o]" -c:a aac -b:a 64k "$WORK/consult.m4a"

echo "2/4  Transcribing (ElevenLabs Scribe)…"
curl -s -m 120 -X POST "$URL/v1/consult/transcribe" \
  -H 'content-type: audio/m4a' -H "x-puffley-key: $SEC" \
  --data-binary @"$WORK/consult.m4a" -o "$WORK/tr.json"

python3 - "$WORK/tr.json" "$WORK/extract.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
if 'error' in d:
    sys.exit(f"  TRANSCRIBE FAILED: {d['error']}")
t = d.get('transcript', d)
turns = t.get('turns', [])
if not turns:
    sys.exit("  TRANSCRIBE FAILED: no turns")
print(f"  {len(turns)} turns, {t.get('durationSeconds')}s")
for x in turns:
    print(f"    [{x.get('speaker')}] {x.get('text','')[:70]}")
json.dump({'today': '2026-07-26', 'patientFirstName': 'Sam',
           'transcript': t, 'answers': []}, open(sys.argv[2], 'w'))
PY

echo "3/4  Extracting (live Claude)…"
curl -s -m 120 -X POST "$URL/v1/consult/extract" \
  -H 'content-type: application/json' -H "x-puffley-key: $SEC" \
  -d @"$WORK/extract.json" -o "$WORK/draft.json"

echo "4/4  Checking every quote against the transcript…"
python3 - "$WORK/extract.json" "$WORK/draft.json" <<'PY'
import json, sys
turns = {t['id']: t for t in json.load(open(sys.argv[1]))['transcript']['turns']}
d = json.load(open(sys.argv[2]))
if 'error' in d:
    sys.exit(f"  EXTRACT FAILED: {d['error']}")
draft = d.get('draft') or d

if draft.get('questions'):
    print("  Model asked for clarification instead of drafting:")
    for q in draft['questions']:
        print(f"    Q: {q.get('question')}")
    print("  (Valid behaviour — it refuses to guess. Re-run for a fuller transcript.)")
    sys.exit(0)

def norm(s):
    return ' '.join(str(s).lower().replace('’', "'").split())

ok = bad = 0
def check(node, label):
    global ok, bad
    for e in node.get('evidence', []):
        turn = turns.get(e.get('turnId'))
        if turn and norm(e.get('quote', '')) in norm(turn['text']):
            ok += 1
        else:
            bad += 1
            print(f"    UNGROUNDED [{label}]: {e.get('quote')!r}")
        if turn and e.get('speaker') and e['speaker'] != turn['speaker']:
            bad += 1
            print(f"    MISATTRIBUTED [{label}]: claims {e['speaker']}, was {turn['speaker']}")

if draft.get('goal'):
    check(draft['goal'], 'goal')
for key in ('triggers', 'interventions', 'prohibitions', 'escalations'):
    for node in draft.get(key) or []:
        check(node, key)
for key, val in (draft.get('taper') or {}).items():
    if isinstance(val, dict) and 'evidence' in val:
        check(val, f'taper.{key}')

taper = draft.get('taper') or {}
if taper:
    cur = (taper.get('currentPerDay') or {}).get('value')
    tgt = (taper.get('targetPerDay') or {}).get('value')
    print(f"  taper: current={cur} target={tgt} rate={taper.get('weeklyReductionPercent')}")
if any(p.get('topic') == 'medication' for p in draft.get('prohibitions') or []):
    print("  medication prohibition: caught")
unc = draft.get('uncertainties') or []
print(f"  uncertainties: {len(unc)}" + (f" (longest {max(len(u) for u in unc)} chars)" if unc else ""))

print()
if bad:
    sys.exit(f"RED — {bad} ungrounded or misattributed quote(s) out of {ok + bad}")
print(f"GREEN — {ok}/{ok} quotes verbatim and correctly attributed.")
PY
