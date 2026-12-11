#!/bin/bash
# Dev loop against the running compose stack: copy code in and compile.  usage: dev/sync.sh [iris-container] [webgateway-container]
set -e
C=${1:-floor-loop-iris-1}
WG=${2:-floor-loop-webgateway-1}
cd "$(dirname "$0")/.."
docker exec -u root $C mkdir -p /home/irisowner/floorloop /usr/irissys/mgr/python/floorloop
docker cp data/. $C:/home/irisowner/floorloop/data/
docker cp web/. $C:/home/irisowner/floorloop/web/
docker cp src/. $C:/home/irisowner/floorloop/src/
docker cp src/python/floorloop/. $C:/usr/irissys/mgr/python/floorloop/
docker exec -u root $C chown -R irisowner:irisowner /home/irisowner/floorloop /usr/irissys/mgr/python/floorloop
docker exec -i $C iris session IRIS -U SC <<'EOF'
set sc=$system.OBJ.LoadDir("/home/irisowner/floorloop/src/cls","ck",.err,1) write !,"LOAD ",$system.Status.GetErrorText(sc),!
kill ^FloorLoop("dashCache"), ^FloorLoop("linesCache"), ^FloorLoop("pdfCache")
halt
EOF
# python modules stay imported in the CSP server jobs: drop the gateway connections so the next request gets fresh jobs
docker restart "$WG" >/dev/null 2>&1 || true
