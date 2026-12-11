# One-machine image for the public demo: Apache (with the InterSystems Web Gateway module that ships inside IRIS)
# serves the static app at once, while IRIS starts behind it. Build the main image first:
#   DOCKER_BUILDKIT=0 docker build --cpuset-cpus 0-3 -t floor-loop .
#   docker build -f fly/Dockerfile -t floor-loop-fly .
ARG BASE=floor-loop
FROM $BASE
USER root
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends apache2 \
 && rm -rf /var/lib/apt/lists/* \
 && mkdir -p /home/irisowner/wg/temp && chown -R irisowner:irisowner /home/irisowner/wg
COPY --chown=irisowner:irisowner fly/httpd.conf fly/CSP.ini fly/start.sh fly/merge.cpf /home/irisowner/wg/
RUN chmod +x /home/irisowner/wg/start.sh
USER irisowner
# smaller buffers than the compose build: the demo machine has 512 MB
ENV ISC_CPF_MERGE_FILE=/home/irisowner/wg/merge.cpf
# public demo only: a line marked done reopens after 10 minutes, so the next visitor finds the full list
ENV FLOORLOOP_REOPEN_MINUTES=10
# the image holds a finished hourly run, so a machine waking from idle skips the run at start (the hourly ones go on)
ENV FLOORLOOP_SKIP_BOOT_RUN=1
# answer the first visitor from cache: build the list, KPI values and PDFs for the demo host once, inside the image
ARG DEMO_HOST=https://hk-holiday-rush-supply-ch.fly.dev
RUN iris start IRIS \
 && printf 'set ^FloorLoop("reopenMinutes")=10\nfor i=1:1:300 { quit:$get(^FloorLoop("lastRun"))'"'"'=""  hang 1 }\ndo ##class(FloorLoop.REST).Prewarm("%s")\nhalt\n' "$DEMO_HOST" | iris session IRIS -U SC \
 && iris stop IRIS quietly
# the small-machine settings are in iris.cpf now: no merge (a second IRIS start) on every wake
ENV ISC_CPF_MERGE_FILE=
EXPOSE 8080
ENTRYPOINT ["/tini", "--", "/home/irisowner/wg/start.sh"]
