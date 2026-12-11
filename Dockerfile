# Floor Loop on InterSystems Supply Chain Orchestrator Community Edition.
# The build loads the contest dataset into SC_Data, compiles Floor Loop into the SC namespace, builds the IRIS BI cubes,
# creates the SCO Business KPIs, raises the SCO Issues and adds Floor Loop's items to SCO's production.
#   docker compose up -d --build      then open http://localhost:52773/floorloop/index.html
# IRIS Community Edition refuses to start on hosts with more than 20 cores. On such a host build with:
#   DOCKER_BUILDKIT=0 docker build --cpuset-cpus 0-3 -t floor-loop .
ARG IMAGE=containers.intersystems.com/intersystems/supplychainorchestrator-community:2026.1-1.7.3
FROM $IMAGE

USER root
RUN mkdir -p /home/irisowner/floorloop/cache && chown -R irisowner:irisowner /home/irisowner/floorloop
COPY requirements.txt /tmp/requirements.txt
RUN python3 -m pip install --no-cache-dir --break-system-packages --target /usr/irissys/mgr/python -r /tmp/requirements.txt \
 && chown -R irisowner:irisowner /usr/irissys/mgr/python

COPY --chown=irisowner:irisowner src/python/floorloop /usr/irissys/mgr/python/floorloop
COPY --chown=irisowner:irisowner src /home/irisowner/floorloop/src
COPY --chown=irisowner:irisowner data /home/irisowner/floorloop/data
COPY --chown=irisowner:irisowner merge.cpf iris.script /home/irisowner/floorloop/

USER irisowner
ENV ISC_CPF_MERGE_FILE=/home/irisowner/floorloop/merge.cpf
RUN iris start IRIS \
 && iris session IRIS < /home/irisowner/floorloop/iris.script \
 && iris stop IRIS quietly

# The web files last, so a change to them does not rerun the install above.
COPY --chown=irisowner:irisowner web /home/irisowner/floorloop/web
