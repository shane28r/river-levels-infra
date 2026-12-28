#!/usr/bin/env bash
# Fetches the passwords and starts PostgreSQL. Runs every time the server starts.
set -euo pipefail
cd /opt/river-levels
source .env

password() {
  aws ssm get-parameter --region "$AWS_REGION" --name "$PASSWORD_PATH/$1" \
    --with-decryption --query Parameter.Value --output text
}
admin=$(password admin-password)
ingestor=$(password ingestor-password)

# /run is kept in memory, never on disk. Only root can open the folder. The files inside
# are readable so that PostgreSQL, which doesn't run as root, can read them.
install -d -m 700 /run/river-levels
printf %s "$admin" > /run/river-levels/admin-password
printf %s "$ingestor" > /run/river-levels/ingestor-password
chmod 444 /run/river-levels/*-password

docker compose up --detach --wait db

# Remembered on the data disk, so that a new server carries on with the same choice.
if [ -e /data/schedule-on ]; then
  systemctl enable --now river-levels-ingest.timer
fi
