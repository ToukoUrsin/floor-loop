#!/bin/bash
# Race check: Done, Undo and a Done tapped right after the Undo on line 1 (the Santas), on a running Floor Loop.
# Each call must answer within 15 s; the Done after Undo answers 409 "still working out" (nothing closed) until SCO's
# issue analysis has the options again, then closes as usual. Prints a log; exit 1 on a slow or wrong answer.
# usage: FLOORLOOP_URL=http://localhost:52773 tools/race-check.sh
set -uo pipefail
B=${FLOORLOOP_URL:-http://localhost:52773}; A=$B/api/floorloop; K=B-PART008; bad=0
call() { # method path body -> prints "code seconds body"
  curl -s -m 70 -o /tmp/rc.out -w '%{http_code} %{time_total}' -X "$1" -H 'Content-Type: application/json' ${3:+-d "$3"} "$A$2"; echo " $(head -c 220 /tmp/rc.out)"; }
check() { # label "code secs body" allowed-codes
  set -- "$1" "$2" "$3"; c=${2%% *}; s=$(echo "$2" | cut -d' ' -f2); echo "$1: $2"
  case " $3 " in *" $c "*) ;; *) echo "  FAIL code $c"; bad=1;; esac
  python3 -c "import sys; sys.exit(0 if float('$s') < 15 else 1)" || { echo "  FAIL slow $s s"; bad=1; }; }
for i in $(seq 1 60); do s=$(curl -s -m 60 "$A/lines/$K" | python3 -c "import json,sys; print((json.load(sys.stdin).get('analysis') or {}).get('status'))" 2>/dev/null); [ "$s" = workflow ] && break; sleep 5; done
echo "line 1 analysis: $s"
check "done A" "$(call POST /lines/$K/done '{"by":"web","option":"A","note":"race check"}')" "200 202"
for i in $(seq 1 40); do d=$(curl -s -m 60 "$A/lines/$K" | python3 -c "import json,sys; print(json.load(sys.stdin).get('done'))" 2>/dev/null); [ "$d" = True ] && break; sleep 3; done; echo "  line done: $d"
sleep 4
check "undo" "$(call POST /lines/$K/undo)" "200 202 409"
check "done A right after undo" "$(call POST /lines/$K/done '{"by":"web","option":"A","note":"race check 2"}')" "409 200"
check "undo again (if that closed it)" "$(call POST /lines/$K/undo)" "200 202 409"
check "lines" "$(call GET /lines)" "200"
for i in $(seq 1 40); do s=$(curl -s -m 60 "$A/lines/$K" | python3 -c "import json,sys; l=json.load(sys.stdin); a=l.get('analysis') or {}; s=(l.get('facts') or {}).get('sam') or {}; print(a.get('status'), a.get('run'), len(a.get('options') or []), s.get('status','-'), l.get('done'))" 2>/dev/null); echo "  t+$((i*5)) s: $s"; case "$s" in workflow*Complete\ False|workflow*-\ False) break;; esac; sleep 5; done
case "$s" in workflow*Complete\ False|workflow*-\ False) echo "options back";; *) echo "FAIL options not back"; bad=1;; esac
check "done A once options are back" "$(call POST /lines/$K/done '{"by":"web","option":"A","note":"race check 3"}')" "200 202"
for i in $(seq 1 40); do d=$(curl -s -m 60 "$A/lines/$K" | python3 -c "import json,sys; print(json.load(sys.stdin).get('done'))" 2>/dev/null); [ "$d" = True ] && break; sleep 3; done; echo "  line done: $d"
check "undo" "$(call POST /lines/$K/undo)" "200 202"
[ $bad = 0 ] && echo "RACE OK" || echo "RACE FAIL"
exit $bad
