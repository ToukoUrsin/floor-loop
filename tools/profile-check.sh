#!/bin/bash
# Where the CPU goes: builds and starts Floor Loop, then a Done and an Undo on line 1, with the CPU each step used
# (^FloorLoop("prof"): count, CPU ms, wall s) and the whole container's CPU seconds per phase.
# usage: tools/profile-check.sh   (from the repo root; Docker with Compose, curl, python3)
set -uo pipefail
rm -rf webgateway/durable
B=http://localhost:52773; A=$B/api/floorloop; K=B-PART008
iris_do() { printf '%s\nhalt\n' "$1" | docker compose exec -T iris iris session IRIS -U SC 2>&1 | grep -v '^$' | tail -${2:-60}; }
cpu() { docker compose exec -T iris sh -c 'head -1 /proc/stat' | awk '{print ($2+$3+$4+$7+$8)/100}'; }
prof() { iris_do 'set s="" for { set s=$order(^FloorLoop("prof",s),1,v) quit:s=""  write $justify(s,26)," n=",$listget(v,1)," cpu_ms=",$listget(v,2)," wall_s=",$justify($listget(v,3),0,1),! }' 60; }
docker compose up -d --build >/tmp/fl-build.log 2>&1 || { tail -60 /tmp/fl-build.log; exit 1; }
grep -E "ERROR|error #" /tmp/fl-build.log | tail -10
for i in $(seq 1 120); do curl -sf -m 5 "$A/health" >/dev/null && break; sleep 5; done
for i in $(seq 1 60); do s=$(curl -s -m 60 "$A/lines/$K" | python3 -c "import json,sys; print((json.load(sys.stdin).get('analysis') or {}).get('status'))" 2>/dev/null); [ "$s" = workflow ] && break; sleep 5; done
echo "line 1: $s"; sleep 60
echo "== idle 60 s"; c0=$(cpu); sleep 60; c1=$(cpu); echo "cpu s: $(python3 -c "print(round($c1-$c0,1))")"
iris_do 'kill ^FloorLoop("prof") write "reset",!' 3
echo "== Done A, then 90 s"; c0=$(cpu)
curl -s -m 70 -o /dev/null -w 'done %{http_code} %{time_total}\n' -X POST -H 'Content-Type: application/json' -d '{"by":"web","option":"A","note":"profile"}' $A/lines/$K/done
sleep 90; c1=$(cpu); echo "cpu s: $(python3 -c "print(round($c1-$c0,1))")"; prof
iris_do 'kill ^FloorLoop("prof") write "reset",!' 3
echo "== Undo, then 150 s"; c0=$(cpu)
curl -s -m 70 -o /dev/null -w 'undo %{http_code} %{time_total}\n' -X POST $A/lines/$K/undo
sleep 150; c1=$(cpu); echo "cpu s: $(python3 -c "print(round($c1-$c0,1))")"; prof
curl -s -m 60 "$A/lines/$K" | python3 -c "import json,sys; l=json.load(sys.stdin); a=l.get('analysis') or {}; print('line 1 after undo:', a.get('status'), a.get('run'), len(a.get('options') or []), l.get('done'))"
iris_do 'kill ^FloorLoop("prof") write "reset",!' 3
echo "== GET /lines x5, /dashboard, /stats, then 30 s"; c0=$(cpu)
for i in 1 2 3 4 5; do curl -s -m 60 -o /dev/null $A/lines; done; curl -s -m 60 -o /dev/null $A/dashboard; curl -s -m 60 -o /dev/null $A/stats
sleep 30; c1=$(cpu); echo "cpu s: $(python3 -c "print(round($c1-$c0,1))")"; prof
echo "== END"
