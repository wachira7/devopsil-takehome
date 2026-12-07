#!/usr/bin/env bash
# Runs ON the EC2 VM, as root, started by the pipeline through SSM Run Command.
# The release files (image, compose file, Nginx config, this script) have
# already been downloaded from S3 into /opt/notes/releases/<sha>/.
#
# Usage: deploy.sh <git-sha> <aws-region> <db-password-parameter-name>
set -euo pipefail

SHA="$1"
REGION="$2"
DB_PARAM="$3"

APP_DIR=/opt/notes
REL_DIR="$APP_DIR/releases/$SHA"
COMPOSE=(docker compose --project-directory "$APP_DIR" -f "$APP_DIR/docker-compose.yml")

log() { echo "[deploy $(date +%H:%M:%S)] $*"; }

# Point the stack at an image tag and (re)start it. Compose only recreates
# containers whose configuration changed, so the database keeps running.
start_stack() {
  local tag="$1" password
  password="$(aws ssm get-parameter --region "$REGION" --name "$DB_PARAM" \
    --with-decryption --query Parameter.Value --output text)"
  # .env is readable by root only (umask 077 in a subshell, so the rest of the script is unaffected).
  (umask 077; printf 'IMAGE_TAG=%s\nDB_PASSWORD=%s\n' "$tag" "$password" > "$APP_DIR/.env")
  "${COMPOSE[@]}" up -d --remove-orphans
}

# Wait up to 60 s for /readyz, which only answers 200 once the app can reach the database.
wait_ready() {
  log "waiting up to 60 s for /readyz"
  for _ in $(seq 1 30); do
    # -s without -S: a failed attempt is expected while the app starts, so don't print it.
    if curl -fs -o /dev/null http://127.0.0.1:3000/readyz; then return 0; fi
    sleep 2
  done
  return 1
}

log "deploying $SHA"
PREVIOUS="$(cat "$APP_DIR/current" 2>/dev/null || true)"

log "loading image"
gunzip -c "$REL_DIR/image.tar.gz" | docker load

install -m 0644 "$REL_DIR/docker-compose.prod.yml" "$APP_DIR/docker-compose.yml"
start_stack "$SHA"

if ! wait_ready; then
  log "new release is not ready; recent app logs:"
  "${COMPOSE[@]}" logs --tail 30 app || true
  if [ -n "$PREVIOUS" ] && [ "$PREVIOUS" != "$SHA" ]; then
    log "rolling back to $PREVIOUS"
    start_stack "$PREVIOUS"
    wait_ready && log "rollback to $PREVIOUS is healthy" || log "rollback is NOT healthy either"
  fi
  exit 1 # fail the pipeline either way, so a bad release is visible
fi

echo "$SHA" > "$APP_DIR/current"
log "app is ready"

# Nginx: install the site config only if it validates, otherwise keep the old one.
if ! cmp -s "$REL_DIR/nginx-site.conf" /etc/nginx/sites-available/default; then
  cp /etc/nginx/sites-available/default /etc/nginx/sites-available/default.bak
  install -m 0644 "$REL_DIR/nginx-site.conf" /etc/nginx/sites-available/default
  if nginx -t; then
    systemctl reload nginx
    log "nginx config updated"
  else
    mv /etc/nginx/sites-available/default.bak /etc/nginx/sites-available/default
    log "new nginx config is invalid; kept the previous one"
    exit 1
  fi
fi

# Housekeeping: keep the 3 newest releases on disk and as images (for rollback).
ls -1t "$APP_DIR/releases" | tail -n +4 | xargs -r -I{} rm -rf "$APP_DIR/releases/{}"
docker images notes-api --format '{{.Tag}}' | tail -n +4 \
  | xargs -r -I{} docker rmi "notes-api:{}" >/dev/null 2>&1 || true

log "done: $SHA is live at /app/"
