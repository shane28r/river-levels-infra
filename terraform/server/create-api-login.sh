#!/usr/bin/env bash
# Creates the API's database login, which can read the readings and change nothing.
# Runs every time the server starts. It is safe to repeat.
set -euo pipefail
cd /opt/river-levels
password=$(cat /run/river-levels/api-password)

# Everything goes in through standard input, so that the password can't be seen in the list
# of running programs. The first line stops PostgreSQL logging the password if a command fails.
docker compose exec -T db psql -U postgres -d river_levels -q -v ON_ERROR_STOP=1 <<SQL
SET log_min_error_statement = panic;
\set password '$password'

SELECT 'CREATE ROLE api' WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'api') \gexec
ALTER ROLE api LOGIN PASSWORD :'password' CONNECTION LIMIT 20;

-- The website gives up after 10 seconds, so the database stops working on the answer too.
ALTER ROLE api SET statement_timeout = '10s';

-- The tables there are now, and any the ingestor creates later.
GRANT SELECT ON ALL TABLES IN SCHEMA public TO api;
ALTER DEFAULT PRIVILEGES FOR ROLE ingestor IN SCHEMA public GRANT SELECT ON TABLES TO api;

-- PostgreSQL lets every login create temporary tables, which could fill the disk.
-- The ingestor still can, because it owns the database.
REVOKE TEMPORARY ON DATABASE river_levels FROM PUBLIC;
SQL
