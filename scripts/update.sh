#!/usr/bin/env bash
# Pretix Small Organisation update.
# Applies whatever versions are currently pinned in docker-compose.yml /
# docker/pretix.Dockerfile (bump those manually first, per
# docs/deployment/updates.md) — this script never floats to `latest` and
# never bumps a version on its own. Always backs up first. Never deletes
# volumes.
set -Eeuo pipefail

APP_DIR="${PRETIX_APP_DIR:-/opt/pretix}"
ENV_FILE="$APP_DIR/.env"

log()  { printf '%s\n' "$*"; }
err()  { printf 'ERROR: %s\n' "$*" >&2; }
die()  { err "$*"; exit 1; }

[ -f "$ENV_FILE" ] || die "$ENV_FILE not found — is pretix installed? Run scripts/install.sh first."
# shellcheck disable=SC1090
set -a; source "$ENV_FILE"; set +a

compose() { (cd "$APP_DIR" && docker compose "$@"); }

show_current_versions() {
  log "== Current versions =="
  compose images 2>/dev/null || true
}

check_backup() {
  log "== Backup =="
  local backup_dir="${BACKUP_DIR:-$APP_DIR/backups}"
  local latest
  latest="$(find "$backup_dir" -mindepth 1 -maxdepth 1 -type d -name '????????T??????Z' -printf '%f\n' 2>/dev/null | sort | tail -1)"
  if [ -n "$latest" ]; then
    log "Most recent existing backup: $latest"
  else
    log "No existing backup found."
  fi
  log "Taking a fresh backup before updating..."
  "$APP_DIR/scripts/backup.sh"
}

pull_and_build() {
  log "== Pulling base images =="
  compose pull postgres redis caddy

  log "== Building pretix image from the currently pinned Dockerfile =="
  compose build pretix pretix-worker
}

apply_update() {
  log "== Applying update =="
  compose run --rm pretix upgrade
  compose up -d
  log "Waiting for pretix to become healthy..."
  local i=0
  while [ "$i" -lt 30 ]; do
    [ "$(compose ps --format '{{.Health}}' pretix 2>/dev/null)" = "healthy" ] && { log "pretix healthy."; return; }
    sleep 2; i=$((i+1))
  done
  die "pretix did not become healthy after the update. Check: docker compose -f $APP_DIR/docker-compose.yml logs pretix pretix-worker"
}

run_healthcheck() {
  log "== Health check =="
  "$APP_DIR/scripts/healthcheck.sh"
}

main() {
  show_current_versions
  check_backup
  pull_and_build
  apply_update

  # healthcheck.sh's exit code reflects its worst result (0/1/2), which
  # under `set -e` would otherwise kill this script before it could report
  # anything — same class of bug found and fixed in healthcheck.sh itself.
  local status=0
  run_healthcheck || status=$?

  log "== Update complete =="
  show_current_versions
  exit "$status"
}

main "$@"
