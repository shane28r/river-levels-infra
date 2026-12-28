#!/usr/bin/env bash
# Runs and manages the ingestor by hand. See usage below.
set -euo pipefail

usage() {
  cat <<'TEXT'
ingest                          load the days since the last one loaded
ingest --start-date=2024-01-01  load every day from this date up to today
ingest --date=2024-09-15        load one day

ingest log                      follow the log. Ctrl+C stops watching, not the load
ingest status                   what is running, and the newest days loaded
ingest missing                  days in the archive that haven't been loaded
ingest stop                     stop the current load

ingest schedule on              load new days every day at 12:00 UTC
ingest schedule off             stop doing that
TEXT
}

[ "$(id -u)" -eq 0 ] || exec sudo "$0" "$@"

service=river-levels-ingest.service
timer=river-levels-ingest.timer

query() {
  docker exec river-levels-db-1 psql -U postgres -d river_levels -At -c "$1"
}

start() {
  if systemctl is-active --quiet "$service"; then
    echo "The ingestor is already running. Watch it with: ingest log" >&2
    exit 1
  fi
  if ! systemctl is-active --quiet river-levels.service; then
    echo "The database isn't running yet. See why with: sudo journalctl -u river-levels" >&2
    exit 1
  fi
  rm -f /run/river-levels/options
  [ $# -eq 0 ] || printf '%s\n' "$@" > /run/river-levels/options
  systemctl start "$service"
  echo "Started. It carries on if you disconnect. Watch it with: ingest log"
}

valid_date() {
  [[ "$1" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] && date -d "$1" > /dev/null 2>&1
}

case "${1:-}" in
  "") start ;;
  --start-date=* | --date=*)
    # The ingestor ignores a date it can't read and starts from somewhere else, so check first.
    if [ $# -ne 1 ] || ! valid_date "${1#*=}"; then
      echo "Give one date, written like 2024-09-15" >&2
      exit 1
    fi
    start "$1"
    ;;
  log) journalctl --unit "$service" --lines 50 --follow --output cat ;;
  status)
    systemctl is-active --quiet "$service" && echo "Ingestor: running" || echo "Ingestor: not running"
    systemctl is-active --quiet "$timer" && echo "Daily schedule: on" || echo "Daily schedule: off"
    echo "Newest days loaded:"
    query "SELECT substring(file_name FROM '\d{4}-\d\d-\d\d') FROM processed_file ORDER BY 1 DESC LIMIT 5"
    df -h --output=used,avail,pcent /data
    ;;
  missing)
    source /opt/river-levels/.env
    loaded=$(query "SELECT substring(file_name FROM '\d{4}-\d\d-\d\d') FROM processed_file ORDER BY 1")
    [ -n "$loaded" ] || { echo "Nothing has been loaded yet"; exit 0; }
    first=$(head -n 1 <<< "$loaded")
    aws s3 ls "s3://$ARCHIVE_BUCKET/readings-full-" | grep -oE '[0-9]{4}-[0-9]{2}-[0-9]{2}\.csv\.gz' |
      cut -c1-10 | sort -u | awk -v first="$first" '$0 >= first' > /run/river-levels/archive-days
    echo "In the archive since $first, but not loaded:"
    comm -23 /run/river-levels/archive-days <(sort -u <<< "$loaded")
    echo "(end of list)"
    ;;
  stop)
    systemctl stop "$service"
    echo "Stopped. The day it was loading isn't kept. Run the same command again to carry on."
    ;;
  schedule)
    case "${2:-}" in
      on)
        touch /data/schedule-on
        systemctl enable --now "$timer"
        ;;
      off)
        rm -f /data/schedule-on
        systemctl disable --now "$timer"
        ;;
      *) usage; exit 1 ;;
    esac
    ;;
  help | --help | -h) usage ;;
  *) usage >&2; exit 1 ;;
esac
