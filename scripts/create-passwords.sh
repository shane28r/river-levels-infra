#!/usr/bin/env bash
# Makes up the three database passwords and saves them, encrypted, in AWS Parameter Store.
# It is safe to run again. It never shows a password, and never replaces one that already exists.
set -euo pipefail
export AWS_REGION=${AWS_REGION:-eu-west-2}

for name in admin-password ingestor-password api-password; do
  parameter=/river-levels/db/$name
  if aws ssm get-parameter --name "$parameter" --query Parameter.Name --output text > /dev/null 2>&1; then
    echo "$parameter already exists, so it was left alone"
    continue
  fi
  # Passed through a file, so that it can't be seen in the list of running programs.
  file=$(mktemp)
  trap 'rm -f "$file"' EXIT
  printf '{"Name":"%s","Type":"SecureString","Value":"%s"}' "$parameter" "$(openssl rand -hex 24)" > "$file"
  aws ssm put-parameter --cli-input-json "file://$file" > /dev/null
  rm -f "$file"
  echo "$parameter created"
done
