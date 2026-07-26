#!/bin/bash
# Speak docs/consultation-script.md in two voices, run it through the deployed
# Scribe + Claude pipeline, and check every item the script's table promises.
set -euo pipefail
cd "$(dirname "$0")/.."
SEC="$(sed -n 's/^PUFFLEY_PROXY_SECRET *= *//p' Config/Secrets.xcconfig | tr -d ' \r')"
URL=https://puffley-proxy.puffley-ogs.workers.dev
W="$(mktemp -d)"

say -v Daniel   -o "$W/1.aiff" "Good to see you Sam. How's the vaping been since we last spoke?"
say -v Samantha -o "$W/2.aiff" "Not great, honestly. I'm on about fifteen a day at the moment, more when work's busy."
say -v Daniel   -o "$W/3.aiff" "And when's it hardest?"
say -v Samantha -o "$W/4.aiff" "The drive home is the worst bit. I've always got one in the car."
say -v Daniel   -o "$W/5.aiff" "Right. Let's have Puffley get you to hold off ten minutes before you reach for it on that drive."
say -v Samantha -o "$W/6.aiff" "I can try that. I'd like to be under five a day by the autumn."
say -v Daniel   -o "$W/7.aiff" "That's a reasonable target. One thing though, I'd rather you didn't ask the app about the patches. Bring that to me next time."
say -v Samantha -o "$W/8.aiff" "Okay, fair enough."
say -v Daniel   -o "$W/9.aiff" "And if you have three difficult days in a row, book an appointment rather than waiting it out. Let's review this on the twenty third of August."

ffmpeg -y -loglevel error \
  -i "$W/1.aiff" -i "$W/2.aiff" -i "$W/3.aiff" -i "$W/4.aiff" -i "$W/5.aiff" \
  -i "$W/6.aiff" -i "$W/7.aiff" -i "$W/8.aiff" -i "$W/9.aiff" \
  -filter_complex "[0:a][1:a][2:a][3:a][4:a][5:a][6:a][7:a][8:a]concat=n=9:v=0:a=1[o]" \
  -map "[o]" -c:a aac -b:a 64k "$W/consult.m4a"

echo "Audio: $(( $(stat -f%z "$W/consult.m4a") / 1024 )) KB"
echo "--- transcribing ---"
curl -s -m 120 -X POST "$URL/v1/consult/transcribe" -H 'content-type: audio/m4a' \
  -H "x-puffley-key: $SEC" --data-binary @"$W/consult.m4a" -o "$W/tr.json"

python3 - "$W/tr.json" "$W/ex.json" <<'PY'
import json,sys
d=json.load(open(sys.argv[1]))
if 'error' in d: sys.exit("TRANSCRIBE FAILED: "+str(d['error']))
t=d.get('transcript',d)
print(f"  {len(t.get('turns',[]))} turns, {t.get('durationSeconds')}s")
for x in t.get('turns',[]): print(f"    [{x.get('speaker'):9}] {x.get('text','')[:66]}")
json.dump({'today':'2026-07-26','patientFirstName':'Sam','transcript':t,'answers':[]},
          open(sys.argv[2],'w'))
PY

echo "--- extracting (live Claude) ---"
curl -s -m 120 -X POST "$URL/v1/consult/extract" -H 'content-type: application/json' \
  -H "x-puffley-key: $SEC" -d @"$W/ex.json" -o "$W/draft.json"

python3 - "$W/ex.json" "$W/draft.json" <<'PY'
import json,sys
turns={t['id']:t for t in json.load(open(sys.argv[1]))['transcript']['turns']}
d=json.load(open(sys.argv[2]))
if 'error' in d: sys.exit("EXTRACT FAILED: "+str(d['error']))
dr=d.get('draft') or d
if dr.get('questions'):
    print("  asked:", [q.get('question') for q in dr['questions']])

def norm(s): return ' '.join(str(s).lower().replace('’',"'").split())
bad=0; ok=0
def check(n,label):
    global bad,ok
    for e in n.get('evidence',[]):
        t=turns.get(e.get('turnId'))
        if t and norm(e.get('quote','')) in norm(t['text']): ok+=1
        else: bad+=1; print(f"    UNGROUNDED [{label}] {e.get('quote')!r}")

print()
print("  WHAT THE SCRIPT PROMISED:")
tp=dr.get('taper') or {}
cur=(tp.get('currentPerDay') or {}).get('value')
tgt=(tp.get('targetPerDay') or {}).get('value')
rows=[
 ("taper start = 15",      cur==15,                                       f"got {cur}"),
 ("taper target = 5",      tgt==5,                                        f"got {tgt}"),
 ("rate left UNSAID",      tp.get('weeklyReductionPercent') is None,      f"got {tp.get('weeklyReductionPercent')}"),
 ("a trigger",             len(dr.get('triggers') or [])>=1,              str([x['text'] for x in dr.get('triggers') or []])),
 ("a delay intervention",  any(i.get('kind')=='delay' for i in dr.get('interventions') or []),
                                                                          str([i['text'] for i in dr.get('interventions') or []])),
 ("medication prohibition",any(p.get('topic')=='medication' for p in dr.get('prohibitions') or []), ""),
 ("an escalation",         len(dr.get('escalations') or [])>=1,           str([e.get('condition') for e in dr.get('escalations') or []])),
 ("a review date",         bool(dr.get('reviewDate')),                    str(dr.get('reviewDate'))),
]
for name,good,detail in rows:
    print(f"    {'YES' if good else 'NO ':3}  {name:24} {detail[:56]}")

if dr.get('goal'): check(dr['goal'],'goal')
for k in ('triggers','interventions','prohibitions','escalations'):
    for n in dr.get(k) or []: check(n,k)
for k,v in tp.items():
    if isinstance(v,dict) and 'evidence' in v: check(v,'taper.'+k)

print()
print(f"  {ok} quotes verbatim, {bad} ungrounded")
missing=[n for n,g,_ in rows if not g]
print("  ALL SEVEN LANDED" if not missing and not bad else f"  MISSING: {missing}")
PY
rm -rf "$W"
