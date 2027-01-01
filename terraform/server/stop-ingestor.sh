#!/usr/bin/env bash
# Stops a load or a refresh. river-levels-ingest.service runs this when it is told to stop.
set -uo pipefail

# The service also runs this after finishing by itself, when there is nothing to stop.
[ -n "${MAINPID:-}" ] || exit 0

# Tells run-ingestor.sh and "ingest status" that this is on purpose.
touch /run/river-levels/stopping

if [ -n "$(docker ps --quiet --filter name=^river-levels-ingestor$)" ]; then
  docker stop river-levels-ingestor > /dev/null
fi

# A refresh would carry on inside the database, so the database has to be told to stop it.
docker exec river-levels-db-1 psql -U postgres --quiet --output /dev/null -c \
  "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE application_name = 'daily-maximums'"
