#!/usr/bin/env bash
# Pretix Small Organisation restore.
# Usage: ./scripts/restore.sh <backup-dir>
# Restores PostgreSQL, the pretix data volume, and configuration from a
# backup produced by backup.sh. Requires typing RESTORE PRETIX to confirm,
# since it overwrites the current database and data volume.
set -Eeuo pipefail

APP_DIR="${PRETIX_APP_DIR:-/opt/pretix}"
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

log()  { printf '%s\n' "$*"; }
err()  { printf 'ERROR: %s\n' "$*" >&2; }
die()  { err "$*"; exit 1; }

BACKUP_SRC="${1:-}"
[ -n "$BACKUP_SRC" ] || die "Usage: $0 <backup-dir>  (e.g. /opt/pretix/backups/20260822T100000Z)"
[ -d "$BACKUP_SRC" ] || die "Backup directory not found: $BACKUP_SRC"
for f in postgres.sql.gz pretix-data.tar.zst config.tar.zst manifest.txt; do
  [ -f "$BACKUP_SRC/$f" ] || die "Backup at $BACKUP_SRC is missing $f — not a valid backup produced by backup.sh."
done
BACKUP_SRC="$(cd "$BACKUP_SRC" && pwd)"

compose() { (cd "$APP_DIR" && docker compose "$@"); }

confirm() {
  cat <<EOF

WARNING

This will overwrite:
  - the PostgreSQL database (all current events/orders/data)
  - the pretix data volume (uploaded files, invoices, etc.)
  - $APP_DIR/.env and $APP_DIR/config

with the contents of:
  $BACKUP_SRC

manifest:
$(cat "$BACKUP_SRC/manifest.txt")

Type:
RESTORE PRETIX
EOF
  read -r -p "> " typed
  [ "$typed" = "RESTORE PRETIX" ] || { log "Aborted — input did not match."; exit 0; }
}

stage_app_dir() {
  mkdir -p "$APP_DIR"
  mkdir -p "$APP_DIR/docker"
  cp "$REPO_DIR/docker-compose.yml" "$APP_DIR/docker-compose.yml"
  # See install.sh's stage_app_dir for why this must be "/." not a bare dir.
  cp -r "$REPO_DIR/docker/." "$APP_DIR/docker/"
}

restore_config() {
  log "Restoring configuration..."
  docker run --rm \
    -v "$BACKUP_SRC":/backup:ro \
    -v "$APP_DIR":/dest \
    alpine:3.20 \
    sh -c "apk add --no-cache --quiet zstd >/dev/null && zstd -dc /backup/config.tar.zst | tar -C /dest -xf -"
  chmod 600 "$APP_DIR/.env" "$APP_DIR/config/pretix/pretix.cfg" 2>/dev/null || true
}

restore_postgres() {
  log "Starting PostgreSQL..."
  compose up -d postgres
  local i=0
  while [ "$i" -lt 30 ]; do
    [ "$(compose ps --format '{{.Health}}' postgres 2>/dev/null)" = "healthy" ] && break
    sleep 2; i=$((i+1))
  done
  [ "$(compose ps --format '{{.Health}}' postgres 2>/dev/null)" = "healthy" ] || die "PostgreSQL did not become healthy."

  log "Stopping pretix/pretix-worker (if running) before restoring the database..."
  compose stop pretix pretix-worker caddy 2>/dev/null || true

  log "Dropping and recreating database ${POSTGRES_DB}..."
  compose exec -T postgres psql -U "$POSTGRES_USER" -d postgres \
    -c "DROP DATABASE IF EXISTS \"${POSTGRES_DB}\";" \
    -c "CREATE DATABASE \"${POSTGRES_DB}\" OWNER \"${POSTGRES_USER}\";"

  log "Restoring PostgreSQL dump..."
  gunzip -c "$BACKUP_SRC/postgres.sql.gz" | compose exec -T postgres psql -U "$POSTGRES_USER" -d "$POSTGRES_DB"
}

restore_data_volume() {
  log "Restoring pretix data volume..."
  docker run --rm \
    -v pretix_pretix-data:/data \
    -v "$BACKUP_SRC":/backup:ro \
    alpine:3.20 \
    sh -c "apk add --no-cache --quiet zstd >/dev/null && find /data -mindepth 1 -delete && zstd -dc /backup/pretix-data.tar.zst | tar -C /data -xf -"
}

main() {
  confirm
  stage_app_dir
  restore_config

  # shellcheck disable=SC1090
  set -a; source "$APP_DIR/.env"; set +a

  restore_postgres
  restore_data_volume

  log "Starting all services..."
  compose up -d

  cat <<EOF

Restore complete from: $BACKUP_SRC

Run ./scripts/healthcheck.sh to verify, and check the restored event/order
data in https://${PRETIX_DOMAIN}/control/ before trusting this restore.
EOF
}

main "$@"
