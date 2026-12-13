#!/bin/bash
# Apache first (the static app answers within a second), then IRIS in the foreground.
/usr/sbin/apache2 -f /home/irisowner/wg/httpd.conf -k start
# warm the Python side of the REST jobs once IRIS answers, so the first visitor's list comes back fast
( for i in $(seq 1 120); do
    if curl -s -m 5 -o /dev/null -w '%{http_code}' http://127.0.0.1:8080/api/floorloop/health | grep -q 200; then
      curl -s -m 60 -o /dev/null http://127.0.0.1:8080/api/floorloop/lines
      curl -s -m 60 -o /dev/null http://127.0.0.1:8080/api/floorloop/dashboard
      curl -s -m 60 -o /dev/null http://127.0.0.1:8080/api/floorloop/weather
      curl -s -m 60 -o /dev/null http://127.0.0.1:8080/api/floorloop/dashboard.pdf
      # the lot check and the item pick read stock tables a cold machine has not touched yet
      curl -s -m 60 -o /dev/null "http://127.0.0.1:8080/api/floorloop/lot?soft=1&code=6af9dd79"
      curl -s -m 60 -o /dev/null "http://127.0.0.1:8080/api/floorloop/fefo/candy%20canes"
      curl -s -m 60 -o /dev/null http://127.0.0.1:8080/api/floorloop/stats
      break
    fi
    sleep 1
  done ) &
exec /iris-main --check-caps false
