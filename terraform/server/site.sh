#!/usr/bin/env bash
# Releases and checks the website and its API. See usage below.
set -euo pipefail

usage() {
  cat <<'TEXT'
site release                start using the API and client images tagged "stable"
site status                 what is running, its version and its memory use
site log api|client|db      follow one part's log. Ctrl+C stops watching, nothing else
TEXT
}

[ "$(id -u)" -eq 0 ] || exec sudo "$0" "$@"

cd /opt/river-levels
source .env
export DOCKER_CONFIG=/opt/river-levels/docker

status() {
  local service container
  printf '%-8s %-10s %-10s %-16s %s\n' PART STATE HEALTH VERSION MEMORY
  for service in db api client; do
    container=$(docker compose ps --all --quiet "$service")
    if [ -z "$container" ]; then
      printf '%-8s %s\n' "$service" "not created"
      continue
    fi
    printf '%-8s %-10s %-10s %-16s %s\n' "$service" \
      "$(docker inspect --format '{{.State.Status}}' "$container")" \
      "$(docker inspect --format '{{if .State.Health}}{{.State.Health.Status}}{{else}}-{{end}}' "$container")" \
      "$(version "$service" "$container")" \
      "$(docker stats --no-stream --format '{{.MemUsage}}' "$container")"
  done
}

# The API and client images carry their version as a label. The database's is its image tag.
version() {
  if [ "$1" = db ]; then
    docker inspect --format '{{.Config.Image}}' "$2"
  else
    docker inspect --format '{{index .Config.Labels "org.opencontainers.image.version"}}' "$2"
  fi
}

# Empty if the image isn't on the server.
image_id() {
  docker image inspect --format '{{.Id}}' "$1" 2> /dev/null || true
}

release() {
  if ! systemctl is-active --quiet river-levels.service; then
    echo "The server hasn't finished starting. See why with: sudo journalctl -u river-levels" >&2
    exit 1
  fi

  local old_api old_client
  old_api=$(image_id "$API_IMAGE")
  old_client=$(image_id "$CLIENT_IMAGE")

  # Fetch both before touching anything. If one is missing, put the "stable" tags back as they
  # were, so that a restart doesn't pick up half of a release.
  if ! docker compose pull --quiet api client; then
    [ -z "$old_api" ] || docker tag "$old_api" "$API_IMAGE"
    [ -z "$old_client" ] || docker tag "$old_client" "$CLIENT_IMAGE"
    echo "Couldn't fetch both images, so nothing has changed. Has each one been promoted?" >&2
    exit 1
  fi

  API_PASSWORD=$(cat /run/river-levels/api-password)
  export API_PASSWORD
  # --no-deps leaves the database and any load alone.
  if ! docker compose up --detach --no-deps --wait --wait-timeout 120 api client; then
    status
    cat >&2 <<'TEXT'

The new version isn't healthy. See why with: site log api   or: site log client
To go back, run Promote in GitHub for the older version, then run: site release
TEXT
    exit 1
  fi

  # Removes older versions of the images.
  docker image prune --force > /dev/null
  echo "Released."
  status
}

case "${1:-}" in
  release) release ;;
  status) status ;;
  log)
    case "${2:-}" in
      api | client | db) docker compose logs --no-log-prefix --tail 50 --follow "$2" ;;
      *) usage >&2; exit 1 ;;
    esac
    ;;
  help | --help | -h) usage ;;
  *) usage >&2; exit 1 ;;
esac
