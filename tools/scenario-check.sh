#!/bin/bash
# Scenario analysis check: builds and starts Floor Loop, then follows line 1 (Dark Chocolate Santas) through SCO's
# scenario analysis: the run and its three options, the issue analysis that reads them, Done (the run is resolved with the
# picked option's snapshot and SCO calls FloorLoop.SAM.Applied), Undo (a new run). Prints a log.
# usage: tools/scenario-check.sh   (from the repo root; Docker with Compose, curl, python3)
set -uo pipefail
rm -rf webgateway/durable     # the web gateway's state from an earlier run makes it refuse to start
T=${TMPDIR:-/tmp}; export T
B=${FLOORLOOP_URL:-http://localhost:52773}
A=$B/api/floorloop
t0=$(date +%s)
el() { echo "   [$(( $(date +%s) - t0 )) s]"; }
iris_do() { printf '%s\nhalt\n' "$1" | docker compose exec -T iris iris session IRIS -U SC 2>&1 | grep -v '^$' | tail -${2:-40}; }
echo "== build and start"
docker compose up -d --build >$T/fl-build.log 2>&1 || { tail -80 $T/fl-build.log; exit 1; }
grep -E "SCO scenario|scenario|COMPILE|ERROR|error #" $T/fl-build.log | tail -30
el
for i in $(seq 1 120); do curl -sf -m 5 "$A/health" >/dev/null && break; sleep 5; done; el
echo "== install log"
iris_do 'set k="" for { set k=$order(^FloorLoop("log",k),1,v) quit:k=""  write v,! }' 60
echo "== ^FloorLoop(sam)"
iris_do 'zwrite ^FloorLoop("sam")' 40
dump_runs() {
  iris_do 'set rs=##class(%SQL.Statement).%ExecDirect(,"SELECT uid,status,templateName,recommendation,resolution,resolutionType,message,issueAnalysisId,startTime,endTime FROM SC_Core_Analytics_SAM_Data.ScenarioAnalysis ORDER BY ID") while rs.%Next() { write rs.uid," | ",rs.status," | ",rs.templateName," | rec=",rs.recommendation," | res=",rs.resolution," ",rs.resolutionType," | ",$e(rs.message,1,200)," | ia=",rs.issueAnalysisId," | ",rs.startTime," -> ",rs.endTime,! }' 30
  iris_do 'set rs=##class(%SQL.Statement).%ExecDirect(,"SELECT a.ID, a.issueId, a.status, a.scenarioAnalysisId, a.actionTaken, a.statusMessage FROM SC_Core_Data_Internal.IssueAnalysis a JOIN SC_Data.Issue i ON i.ID = a.issueId WHERE i.triggerObjectId = ? ORDER BY a.ID","FloorLoopPartsToOrder") while rs.%Next() { write rs.ID," issue=",rs.issueId," ",rs.status," sam=",rs.scenarioAnalysisId," act=",rs.actionTaken," msg=",$e(rs.statusMessage,1,150),! }' 30
}
echo "== SCO scenario analysis runs and the order lines' issue analyses"
for i in $(seq 1 36); do
  S=$(curl -sf -m 60 "$A/lines/B-PART008" | python3 -c "import json,sys; l=json.load(sys.stdin); print((l.get('analysis') or {}).get('status'), (l['facts'].get('sam') or {}).get('status'))" 2>/dev/null)
  case "$S" in workflow\ Complete*) break;; esac; sleep 5
done; el; echo "   line 1: $S"
dump_runs
echo "== line 1 options"
curl -sf -m 60 "$A/lines/B-PART008" | python3 -c "
import json,sys; l=json.load(sys.stdin)
print(json.dumps(l['facts'].get('sam'), indent=1))
for o in (l.get('analysis') or {}).get('options') or []: print(' ', o['n'], o['name'], '| rec' if o['recommended'] else '', '| cost', o['cost'], '|', o['data'])
" ; RUN=$(curl -sf -m 60 "$A/lines/B-PART008" | python3 -c "import json,sys; print((json.load(sys.stdin)['facts'].get('sam') or {}).get('run') or '')")
echo "== GET /scenario/$RUN"; curl -s -m 30 "$A/scenario/$RUN" | head -c 3000; echo
echo "== Done A"
curl -s -m 90 -X POST -H 'Content-Type: application/json' -d '{"option":"A","note":"scenario check","who":"check"}' "$A/lines/B-PART008/done" | head -c 600; echo
for i in $(seq 1 30); do sleep 4; C=$(iris_do 'write $get(^FloorLoop("sam","chosen","PART008"))' 3 | tail -1); case "$C" in *resolved*|*no*|*not*) break;; esac; done; el
echo "   choose: $C"
sleep 15
dump_runs
echo "== GET /scenario/$RUN after Done"; curl -s -m 30 "$A/scenario/$RUN" | python3 -c "import json,sys; d=json.load(sys.stdin); print(d.get('status'), d.get('resolution'), d.get('resolutionType'), d.get('message'), len(d.get('report') or []))"
curl -sf -m 60 "$A/lines/B-PART008" | python3 -c "import json,sys; l=json.load(sys.stdin); print('done', l['done'], 'acted', [a.get('number') for a in l.get('acted') or []], 'lostAfter', l['facts'].get('lostAfter'), 'sam', (l['facts'].get('sam') or {}).get('status'), (l['facts'].get('sam') or {}).get('chosen'))"
echo "== Undo"
curl -s -m 90 -X POST "$A/lines/B-PART008/undo" | head -c 300; echo
for i in $(seq 1 40); do
  sleep 5
  S=$(curl -sf -m 60 "$A/lines/B-PART008" | python3 -c "import json,sys; l=json.load(sys.stdin); s=l['facts'].get('sam') or {}; print((l.get('analysis') or {}).get('status'), s.get('status'), s.get('run'))" 2>/dev/null)
  case "$S" in workflow\ Complete*) [ "${S##* }" != "$RUN" ] && break;; esac
done; el; echo "   after undo: $S (first run $RUN)"
dump_runs
echo "== errors in messages.log / Ens event log"
docker compose exec -T iris sh -c 'grep -iE "error|<[A-Z]+>" /usr/irissys/mgr/messages.log | tail -15'
iris_do 'set rs=##class(%SQL.Statement).%ExecDirect(,"SELECT TOP 25 TimeLogged, ConfigName, Text FROM Ens_Util.Log WHERE Type IN (2,3) ORDER BY ID DESC") while rs.%Next() { write rs.TimeLogged," ",rs.ConfigName," ",$e(rs.Text,1,300),! }' 30
iris_do 'zwrite ^FloorLoop("sam","err")' 10
iris_do 'zwrite ^FloorLoop("actErr")' 10
echo "== Verify()"
iris_do 'do ##class(FloorLoop.Setup).Verify()' 60
el
echo "== END"
