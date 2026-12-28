#!/usr/bin/env bash
# Runs the ingestor once. Used by both the daily schedule and the "ingest" command.
set -euo pipefail
cd /opt/river-levels
export DOCKER_CONFIG=/opt/river-levels/docker
INGESTOR_PASSWORD=$(cat /run/river-levels/ingestor-password)
export INGESTOR_PASSWORD

# Options left by the "ingest" command, one per line. A scheduled run has none.
options=()
if [ -e /run/river-levels/options ]; then
  mapfile -t options < /run/river-levels/options
  rm /run/river-levels/options
fi

docker compose --profile ingestor pull --quiet ingestor ||
  echo "WARNING: couldn't fetch the stable image, so using the copy already on the server"
docker rm --force river-levels-ingestor > /dev/null 2>&1 || true

# The ingestor logs a line for every 100 readings. Those are left out of the log.
docker compose run --rm --no-TTY --name river-levels-ingestor ingestor "${options[@]}" < /dev/null 2>&1 |
  sed --unbuffered '/Processing record/d'

# Removes older versions of the image.
docker image prune --force > /dev/null
