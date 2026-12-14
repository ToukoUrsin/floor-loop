#!/bin/bash
# Freshen check: a cached list that still says line 1's options are being worked out (status "created") while SCO's issue
# analysis already waits in Workflow is read again from SCO on the next GET: the line offers its options at once.
# usage: tools/fresh-check.sh   (Floor Loop running via docker compose, line 1 open with its options)
set -uo pipefail
A=${FLOORLOOP_URL:-http://localhost:52773}/api/floorloop; K=B-PART008
iris_do() { printf '%s\nhalt\n' "$1" | docker compose exec -T iris iris session IRIS -U SC 2>&1 | grep -v '^$' | tail -${2:-20}; }
st() { curl -s -m 60 "$A/lines/$K" | python3 -c "import json,sys; l=json.load(sys.stdin); a=l.get('analysis') or {}; print(a.get('status'), a.get('run'), len(a.get('options') or []))"; }
echo "before: $(st)"
iris_do 'set h="" for { set h=$order(^FloorLoop("linesCache",h),1,c) quit:h=""  set all={}.%FromJSON($listget(c,2)), it=all.lines.%GetIterator() while it.%GetNext(.i,.l) { if l.key="B-PART008" { set l.analysis.status="created", l.analysis.options=[] } }  set ^FloorLoop("linesCache",h)=$listbuild($listget(c,1),all.%ToJSON())  write "patched ",h,! }' 5
s=$(st); echo "after stale patch, read: $s"
case "$s" in workflow*3) echo "FRESH OK";; *) echo "FRESH FAIL"; exit 1;; esac
