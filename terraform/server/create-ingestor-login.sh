#!/usr/bin/env bash
# Creates the database, and a login for the ingestor that owns it and nothing else.
# PostgreSQL runs this once, the first time it starts with an empty disk.
set -euo pipefail

psql -v ON_ERROR_STOP=1 -v password="$(cat /run/secrets/ingestor-password)" <<'SQL'
CREATE ROLE ingestor LOGIN PASSWORD :'password';
CREATE DATABASE river_levels OWNER ingestor;
SQL
