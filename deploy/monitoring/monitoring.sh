#!/usr/bin/env bash
# Runs ON the EC2 VM, as root, started by the pipeline through SSM Run Command
# after the app deploy. The pipeline has already unpacked this directory
# (deploy/monitoring from Git) into /opt/monitoring.
#
# Usage: monitoring.sh <aws-region> <smtp-password-parameter> <alert-email-parameter>
set -euo pipefail

REGION="$1"
SMTP_PARAM="$2"
EMAIL_PARAM="$3"

MON_DIR=/opt/monitoring
COMPOSE=(docker compose --project-directory "$MON_DIR" -f "$MON_DIR/docker-compose.yml")

# User IDs the containers run as (set by their images).
ALERTMANAGER_UID=65534 # nobody
GRAFANA_UID=472

log() { echo "[monitoring $(date +%H:%M:%S)] $*"; }

get_param() {
  aws ssm get-parameter --region "$REGION" --name "$1" --with-decryption \
    --query Parameter.Value --output text
}

# --- Secrets ------------------------------------------------------------------
# Each container gets its own secrets directory, readable only by the user it
# runs as (and root). Files are written with umask 077 so they are never
# readable by others, even for a moment.
install -d -m 0700 -o "$ALERTMANAGER_UID" -g "$ALERTMANAGER_UID" "$MON_DIR/secrets/alertmanager"
install -d -m 0700 -o "$GRAFANA_UID" -g 0 "$MON_DIR/secrets/grafana"

log "writing the SMTP password from $SMTP_PARAM"
# Read into a variable first: on this VM the aws CLI (a snap) writes NOTHING
# when its output is redirected straight into a file, and still exits 0.
# Command substitution, as in deploy.sh, works.
smtp_password="$(get_param "$SMTP_PARAM")"
[ -n "$smtp_password" ] || { log "SMTP password parameter came back empty"; exit 1; }
(umask 077; printf '%s' "$smtp_password" > "$MON_DIR/secrets/alertmanager/smtp_password")
unset smtp_password
chown "$ALERTMANAGER_UID:$ALERTMANAGER_UID" "$MON_DIR/secrets/alertmanager/smtp_password"

# Grafana admin password: made once on the VM and never sent anywhere.
# Read it with: sudo cat /opt/monitoring/secrets/grafana/admin_password
if [ ! -s "$MON_DIR/secrets/grafana/admin_password" ]; then
  log "generating the Grafana admin password"
  (umask 077; openssl rand -base64 18 > "$MON_DIR/secrets/grafana/admin_password")
  chown "$GRAFANA_UID:0" "$MON_DIR/secrets/grafana/admin_password"
fi

# --- Alertmanager config ------------------------------------------------------
# The alert address is kept out of the public repo: fill it in from SSM.
email="$(get_param "$EMAIL_PARAM")"
[ -n "$email" ] || { log "alert email parameter came back empty"; exit 1; }
sed "s|__ALERT_EMAIL__|$email|g" "$MON_DIR/alertmanager/alertmanager.yml.tmpl" \
  > "$MON_DIR/alertmanager/alertmanager.yml"

# --- Start / update -----------------------------------------------------------
log "starting the stack"
# --quiet-pull: image download progress would fill SSM's 24,000-character
# output limit and hide any real error.
"${COMPOSE[@]}" up -d --remove-orphans --quiet-pull

# Config files are bind-mounted directories, so compose cannot see that they
# changed and will not restart anything; restart the three that read them
# (Grafana polls its dashboard folder by itself). A restart, not SIGHUP:
# SIGHUP kills a process that has not yet set up its handler, which is what
# happened to a just-created Prometheus on the first deploy (exit code 129).
# Costs a few seconds of monitoring per deploy; Prometheus keeps its data
# and restores pending alert timers on start.
"${COMPOSE[@]}" restart prometheus alertmanager blackbox-exporter

# Wait for Prometheus to be ready, then check every target is being scraped.
log "waiting up to 60 s for Prometheus"
for _ in $(seq 1 30); do
  if curl -fs -o /dev/null http://127.0.0.1:9090/-/ready; then break; fi
  sleep 2
done
curl -fs -o /dev/null http://127.0.0.1:9090/-/ready || { log "Prometheus is NOT ready"; exit 1; }

# A target's first scrape can take up to one interval (30 s), so allow 45 s.
log "checking scrape targets"
# Requires at least one target: just after a restart the list can be empty,
# and an empty list has no unhealthy targets in it.
for _ in $(seq 1 15); do
  targets="$(curl -fs http://127.0.0.1:9090/api/v1/targets || echo '{}')"
  down="$(jq -r '.data.activeTargets // [] | if length == 0 then "no targets discovered yet"
    else .[] | select(.health != "up") | "\(.labels.job) \(.health) \(.lastError)" end' <<<"$targets")"
  [ -z "$down" ] && break
  sleep 3
done
if [ -n "$down" ]; then
  log "targets not up yet:"
  echo "$down"
else
  log "all targets up"
fi

"${COMPOSE[@]}" ps --format 'table {{.Service}}\t{{.Status}}'
log "done"
