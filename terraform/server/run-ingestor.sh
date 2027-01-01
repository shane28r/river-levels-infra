#!/usr/bin/env bash
# Runs the ingestor once, then updates the table behind the website's daily graphs.
# Used by both the daily schedule and the "ingest" command.
set -euo pipefail
cd /opt/river-levels
export DOCKER_CONFIG=/opt/river-levels/docker

# Left by stop-ingestor.sh.
stopping=/run/river-levels/stopping
rm -f "$stopping"

# Options left by the "ingest" command, one per line. A scheduled run has none.
options=()
if [ -e /run/river-levels/options ]; then
  mapfile -t options < /run/river-levels/options
  rm /run/river-levels/options
fi

load() {
  INGESTOR_PASSWORD=$(cat /run/river-levels/ingestor-password)
  export INGESTOR_PASSWORD

  docker compose --profile ingestor pull --quiet ingestor ||
    echo "WARNING: couldn't fetch the stable image, so using the copy already on the server"
  docker rm --force river-levels-ingestor > /dev/null 2>&1 || true

  # The ingestor logs a line for every 100 readings. Those are left out of the log.
  docker compose run --rm --no-TTY --name river-levels-ingestor ingestor "${options[@]}" < /dev/null 2>&1 |
    sed --unbuffered '/Processing record/d'
}

# The name lets stop-ingestor.sh find this work in the database and stop it.
# The ingestor's login owns the table, and the API's login can read whatever that login creates.
database() {
  docker exec --interactive --env PGAPPNAME=daily-maximums --env PGOPTIONS="${PGOPTIONS:-}" \
    river-levels-db-1 psql -U ingestor -d river_levels --quiet \
    --set ON_ERROR_STOP=1 --set SHOW_CONTEXT=never "$@"
}

# Only looks at readings added since the last time. The first time, that is all of them.
refresh() {
  echo "Updating the daily maximums"
  PGOPTIONS="-c client_min_messages=warning" database < daily-maximums.sql
  database -c "CALL public.refresh_daily_maximums()" < /dev/null
  database -c "VACUUM (ANALYZE) public.daily_maximum" < /dev/null
  echo "The daily maximums are up to date"
}

failed=0
if [ "${options[0]:-}" != refresh ]; then
  # In the background so that a failure inside it is noticed, but doesn't end this script.
  load &
  wait $! || failed=$?

  # "ingest stop" updates the daily maximums itself, once the load has stopped.
  [ ! -e "$stopping" ] || exit 0

  [ "$failed" -eq 0 ] || echo "ERROR: the ingestor failed. The days it finished are kept."

  # Removes older versions of the image.
  docker image prune --force > /dev/null || true
fi

refresh
exit "$failed"
