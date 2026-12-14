#!/bin/bash
# Builds and starts Floor Loop, waits until every line is analysed (SCO's scenario runs included), then writes numbers.json,
# web/numbers.json and web/snapshot.json from it (analysis/make_numbers.py). usage: tools/make-numbers.sh (repo root)
set -euo pipefail
rm -rf webgateway/durable     # the web gateway's state from an earlier run makes it refuse to start
B=${FLOORLOOP_URL:-http://localhost:52773}
docker compose up -d --build >/tmp/fl-build.log 2>&1 || { tail -60 /tmp/fl-build.log; exit 1; }
for i in $(seq 1 120); do curl -sf -m 5 "$B/api/floorloop/health" >/dev/null && break; sleep 5; done
for i in $(seq 1 60); do
  N=$(curl -sf -m 60 "$B/api/floorloop/lines" | python3 -c "import json,sys; L=json.load(sys.stdin)['lines']; print(sum(1 for l in L if (l.get('analysis') or {}).get('status')=='workflow' and (l['kind']!='order' or ((l['facts'].get('sam') or {}).get('status')=='Complete'))), len(L))")
  echo "analysed: $N"; set -- $N; [ "$1" = "$2" ] && break; sleep 10
done
python3 analysis/make_numbers.py "$B"
docker compose down >/dev/null 2>&1 || true
