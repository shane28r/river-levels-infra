#!/usr/bin/env bash
# Fetches the passwords, then starts PostgreSQL, the API and the website.
# Runs every time the server starts.
set -euo pipefail
cd /opt/river-levels
source .env
export DOCKER_CONFIG=/opt/river-levels/docker

password() {
  aws ssm get-parameter --region "$AWS_REGION" --name "$PASSWORD_PATH/$1" \
    --with-decryption --query Parameter.Value --output text
}
admin=$(password admin-password)
ingestor=$(password ingestor-password)
api=$(password api-password)

# /run is kept in memory, never on disk. Only root can open the folder. The files inside
# are readable so that PostgreSQL, which doesn't run as root, can read them.
install -d -m 700 /run/river-levels
printf %s "$admin" > /run/river-levels/admin-password
printf %s "$ingestor" > /run/river-levels/ingestor-password
printf %s "$api" > /run/river-levels/api-password
chmod 444 /run/river-levels/*-password

docker compose up --detach --wait db

# Remembered on the data disk, so that a new server carries on with the same choice.
if [ -e /data/schedule-on ]; then
  systemctl enable --now river-levels-ingest.timer
fi

# If anything from here on fails, the database and ingestor carry on without the website.
./create-api-login.sh ||
  echo "WARNING: couldn't set up the API's login. To try again: sudo /opt/river-levels/create-api-login.sh"

# Uses the images already on the server, and only fetches one that isn't there.
API_PASSWORD=$api docker compose up --detach --wait --wait-timeout 120 api client ||
  echo "WARNING: the website didn't start. Once the cause is fixed, run: site release"
