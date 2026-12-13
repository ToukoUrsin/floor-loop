#!/bin/bash
# The clean-install check: a fresh clone, docker compose up, Verify(), the REST API, one Done that raises a purchase
# order in SCO, and the store-call backtest rerun from the contest CSVs. Prints a log; logs/clean-install.txt is its last run.
# usage: tools/clean-install-check.sh            (from the repo root; needs Docker with Compose, curl, python3)
set -euo pipefail
T=${TMPDIR:-/tmp}; export T
B=${FLOORLOOP_URL:-http://localhost:52773}
echo "== commit $(git rev-parse --short HEAD 2>/dev/null || cat .commit 2>/dev/null || echo unknown), $(date -u +%FT%TZ), $(uname -sm), $(nproc) cores"
if git rev-parse 2>/dev/null; then FILES=$(git ls-files); else FILES=$(find . -type f -not -path './.git/*'); fi
echo "== files: $(echo "$FILES" | wc -l); csv files in the repo: $(echo "$FILES" | grep -ci '\.csv$' || true)"
echo "== docker compose up -d --build"
t0=$(date +%s)
# FL_NOCACHE=1: build every layer again (no Docker build cache), as on a machine that never built Floor Loop
if [ "${FL_NOCACHE:-0}" = 1 ]; then docker compose build --no-cache >$T/fl-build.log 2>&1 || { tail -50 $T/fl-build.log; exit 1; }; echo "   built without cache in $(( $(date +%s) - t0 )) s"; fi
docker compose up -d --build >>$T/fl-build.log 2>&1 || { tail -50 $T/fl-build.log; exit 1; }
echo "   built and started in $(( $(date +%s) - t0 )) s"
echo "== wait for Floor Loop"
for i in $(seq 1 180); do if curl -sf -m 5 "$B/api/floorloop/health"; then echo; break; fi; sleep 5; done
echo "   up after $(( $(date +%s) - t0 )) s"
echo "== Verify()"
printf 'do ##class(FloorLoop.Setup).Verify()\nhalt\n' | docker compose exec -T iris iris session IRIS -U SC | tee $T/fl-verify.txt
grep -q "ALL OK" $T/fl-verify.txt
echo "== REST API"
curl -sf "$B/api/floorloop/fefo/candy%20canes" | head -c 400; echo
curl -sf "$B/api/floorloop/lot/LOT%20b271d9a8" | tee $T/fl-lot.json | head -c 300; echo
grep -q '"verdict": *"DON' $T/fl-lot.json
echo "== line 1 (Dark Chocolate Santas): Done with option A"
for i in $(seq 1 60); do
  S=$(curl -sf "$B/api/floorloop/lines" | python3 -c "import json,sys; l=[x for x in json.load(sys.stdin)['lines'] if x['key']=='B-PART008'][0]; print((l.get('analysis') or {}).get('status'), l['facts'].get('lost'), l['title'])")
  case "$S" in workflow*) break;; esac; sleep 5
done
echo "   SCO issue analysis: $S"
curl -sf -X POST -H 'Content-Type: application/json' -d '{"option":"A","note":"clean-install check","who":"check"}' "$B/api/floorloop/lines/B-PART008/done" | head -c 400; echo
for i in $(seq 1 40); do
  P=$(curl -sf "$B/api/floorloop/lines" | python3 -c "import json,sys; l=[x for x in json.load(sys.stdin)['lines'] if x['key']=='B-PART008'][0]; po=[a for a in l.get('acted') or [] if a.get('kind')=='po']; print(json.dumps({'po': [a['number'] for a in po], 'qty': sum(y['qty'] for a in po for y in a['lines']), 'shortAfter': l['facts'].get('lostAfter')}) if po and l['facts'].get('ordered') else '')")
  [ -n "$P" ] && break; sleep 3
done
echo "   purchase order in SCO and the plan replayed with it: $P"; [ -n "$P" ]
echo "$P" | grep -q '"shortAfter": 0'
echo "== store-call backtest, rerun from the contest CSVs"
bash analysis/get_dataset.sh
python3 analysis/promise_backtest.py analysis/dataset $T/fl-bt.json
python3 - <<'EOF'
import json
import os
a, b = json.load(open("analysis/promise_backtest.json")), json.load(open(os.environ["T"] + "/fl-bt.json"))
for k in ("floorloop", "days_left", "odds"):
    x, y = a["point"][k]["miss_prec_top20pct"], b["point"][k]["miss_prec_top20pct"]
    print("  ", k, round(100 * x, 1), "->", round(100 * y, 1)); assert abs(x - y) < 1e-9
print("   backtest reproduced")
EOF
echo "== ALL CHECKS PASSED"
