#!/usr/bin/env bash
# Pretix Small Organisation uninstall.
# Requires typing UNINSTALL PRETIX to proceed at all. Defaults to keeping
# your data (database, uploads, backups) — full data wipe requires a
# second, separate explicit confirmation. Never deletes anything silently.
set -Eeuo pipefail

APP_DIR="${PRETIX_APP_DIR:-/opt/pretix}"
ENV_FILE="$APP_DIR/.env"

log()  { printf '%s\n' "$*"; }
err()  { printf 'ERROR: %s\n' "$*" >&2; }
die()  { err "$*"; exit 1; }

[ -f "$ENV_FILE" ] || die "$ENV_FILE not found — nothing appears to be installed at $APP_DIR."
# shellcheck disable=SC1090
set -a; source "$ENV_FILE"; set +a

compose() { (cd "$APP_DIR" && docker compose "$@"); }

confirm_uninstall() {
  cat <<EOF

WARNING

This will remove the pretix Docker deployment at $APP_DIR
(domain: ${PRETIX_DOMAIN:-unknown}).

Have you created and verified a backup? See ./scripts/backup.sh and
docs/operations/restore.md — a backup you have never restored is not one
you can trust.

Type:
UNINSTALL PRETIX
EOF
  read -r -p "> " typed
  [ "$typed" = "UNINSTALL PRETIX" ] || { log "Aborted — input did not match."; exit 0; }
}

ask_retain_data() {
  # Called as `retain_data="$(ask_retain_data)"` — this function's stdout
  # IS its return value, so anything meant only for the screen (this blank
  # line included) must go to stderr. A bare `echo` here previously leaked
  # a leading newline into the captured value, so `[ "$retain_data" =
  # "true" ]` never matched even when the user answered yes — confirmed by
  # an actual test where "Y" still fell through to the destructive path.
  echo >&2
  read -r -p "Keep your data (database, uploads, backups) in case you reinstall later? [Y/n]: " retain
  [[ "$retain" =~ ^[Nn]$ ]] && echo "false" || echo "true"
}

confirm_full_wipe() {
  cat <<EOF

SECOND WARNING

This will permanently delete:
  - the PostgreSQL database (all events, orders, attendee data)
  - the pretix data volume (uploaded files, invoices)
  - Redis and Caddy volumes

Backups under $APP_DIR/backups will be handled separately next.

Type:
DELETE MY DATA
EOF
  read -r -p "> " typed
  [ "$typed" = "DELETE MY DATA" ] || { log "Keeping volumes — proceeding as if you chose to retain data."; return 1; }
  return 0
}

ask_delete_backups() {
  local backup_dir="${BACKUP_DIR:-$APP_DIR/backups}"
  [ -d "$backup_dir" ] || return 1
  local count
  count="$(find "$backup_dir" -mindepth 1 -maxdepth 1 -type d -name '????????T??????Z' 2>/dev/null | wc -l)"
  [ "$count" -eq 0 ] && return 1
  echo
  echo "$count backup(s) exist under $backup_dir."
  read -r -p "Also delete them? This is usually not what you want. [y/N]: " del
  [[ "$del" =~ ^[Yy]$ ]]
}

main() {
  confirm_uninstall

  local retain_data
  retain_data="$(ask_retain_data)"

  if [ "$retain_data" = "true" ]; then
    log "Stopping and removing containers (keeping volumes and $APP_DIR)..."
    compose down
    cat <<EOF

Done. Containers removed; your data, .env, and config are untouched at
$APP_DIR.

To reinstall against this same data: run ./scripts/install.sh --resume.
To remove the data too, run this script again and choose not to retain it.
EOF
    exit 0
  fi

  local wipe_volumes=false
  if confirm_full_wipe; then
    wipe_volumes=true
  fi

  if [ "$wipe_volumes" = true ]; then
    log "Stopping containers and removing volumes..."
    compose down -v
  else
    log "Stopping and removing containers (keeping volumes)..."
    compose down
  fi

  local delete_backups=false
  if ask_delete_backups; then
    delete_backups=true
  fi

  if [ "$delete_backups" = true ]; then
    local backup_dir="${BACKUP_DIR:-$APP_DIR/backups}"
    [ -n "$backup_dir" ] && [ "$backup_dir" != "/" ] || die "Refusing to delete a suspicious backup directory: '$backup_dir'"
    log "Deleting backups at $backup_dir..."
    rm -rf "${backup_dir:?}"/*
  fi

  cat <<EOF

Done.
Volumes removed: $wipe_volumes
Backups removed: $delete_backups

$APP_DIR itself (docker-compose.yml, docker/, config/, scripts/$( [ "$delete_backups" = false ] && echo ", backups/" )) was left in place. Remove it manually if you no longer want it:
  sudo rm -rf $APP_DIR
EOF
}

main "$@"
