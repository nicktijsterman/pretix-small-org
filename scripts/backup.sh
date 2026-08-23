#!/usr/bin/env bash
# Pretix Small Organisation backup.
# Produces $BACKUP_DIR/<timestamp>/{postgres.sql.gz,pretix-data.tar.zst,
# config.tar.zst,manifest.txt}, then applies grandfather-father-son
# retention (BACKUP_RETENTION_DAILY/WEEKLY/MONTHLY). Never deletes the
# backup it just created, never deletes if it would leave zero backups.
set -Eeuo pipefail

APP_DIR="${PRETIX_APP_DIR:-/opt/pretix}"
ENV_FILE="$APP_DIR/.env"

log()  { printf '%s\n' "$*"; }
err()  { printf 'ERROR: %s\n' "$*" >&2; }
die()  { err "$*"; exit 1; }

[ -f "$ENV_FILE" ] || die "$ENV_FILE not found — is pretix installed? Run scripts/install.sh first."
# shellcheck disable=SC1090
set -a; source "$ENV_FILE"; set +a

BACKUP_DIR="${BACKUP_DIR:-$APP_DIR/backups}"
BACKUP_RETENTION_DAILY="${BACKUP_RETENTION_DAILY:-7}"
BACKUP_RETENTION_WEEKLY="${BACKUP_RETENTION_WEEKLY:-4}"
BACKUP_RETENTION_MONTHLY="${BACKUP_RETENTION_MONTHLY:-3}"

compose() { (cd "$APP_DIR" && docker compose "$@"); }

check_disk_space() {
  local avail_mb
  avail_mb="$(df -Pm "$BACKUP_DIR" 2>/dev/null | awk 'NR==2 {print $4}')"
  if [ -z "$avail_mb" ] || [ "$avail_mb" -lt 500 ]; then
    err "Less than 500MB free at $BACKUP_DIR (found: ${avail_mb:-unknown}MB). Backup may fail or leave you with no room for the next one."
  fi
}

run_backup() {
  local ts dir
  ts="$(date -u +%Y%m%dT%H%M%SZ)"
  dir="$BACKUP_DIR/$ts"
  mkdir -p "$dir"

  log "Backing up PostgreSQL..."
  compose exec -T postgres pg_dump -U "$POSTGRES_USER" "$POSTGRES_DB" | gzip -9 > "$dir/postgres.sql.gz"
  [ -s "$dir/postgres.sql.gz" ] || die "postgres.sql.gz is empty — aborting, not rotating old backups."

  log "Backing up pretix data volume..."
  # docker-compose.yml pins `name: pretix`, so Compose's volume naming
  # (<project>_<volume-key>) makes this deterministic.
  docker run --rm \
    -v pretix_pretix-data:/data:ro \
    -v "$dir":/backup \
    alpine:3.20 \
    sh -c "apk add --no-cache --quiet zstd >/dev/null && tar -C /data -cf - . | zstd -q -T0 -o /backup/pretix-data.tar.zst"
  [ -s "$dir/pretix-data.tar.zst" ] || die "pretix-data.tar.zst is empty — aborting, not rotating old backups."

  log "Backing up configuration..."
  docker run --rm \
    -v "$APP_DIR/.env":/src/.env:ro \
    -v "$APP_DIR/config":/src/config:ro \
    -v "$dir":/backup \
    alpine:3.20 \
    sh -c "apk add --no-cache --quiet zstd >/dev/null && tar -C /src -cf - .env config | zstd -q -o /backup/config.tar.zst"

  cat > "$dir/manifest.txt" <<EOF
timestamp=$ts
hostname=$(hostname)
pretix_domain=${PRETIX_DOMAIN:-unknown}
postgres_db=${POSTGRES_DB:-unknown}
postgres_dump_bytes=$(stat -c%s "$dir/postgres.sql.gz" 2>/dev/null || echo unknown)
pretix_data_bytes=$(stat -c%s "$dir/pretix-data.tar.zst" 2>/dev/null || echo unknown)
config_bytes=$(stat -c%s "$dir/config.tar.zst" 2>/dev/null || echo unknown)
EOF

  log "Backup complete: $dir"
}

# --- retention (grandfather-father-son) ---------------------------------
apply_retention() {
  local -a backups
  mapfile -t backups < <(find "$BACKUP_DIR" -mindepth 1 -maxdepth 1 -type d -name '????????T??????Z' -printf '%f\n' | sort)
  local n=${#backups[@]}
  [ "$n" -eq 0 ] && return

  declare -A keep=()

  # daily: last N backups, unconditionally
  local daily_start=$(( n > BACKUP_RETENTION_DAILY ? n - BACKUP_RETENTION_DAILY : 0 ))
  for ((i = daily_start; i < n; i++)); do keep["${backups[$i]}"]=1; done

  # weekly: newest backup per ISO week, among backups older than the daily window,
  # for the WEEKLY most recent distinct weeks present
  # Explicit =() (not just `local -a`/`local -A`) — under `set -u`, an
  # array left truly empty (the population loop below can legitimately
  # never run, e.g. on the very first backup) triggered a real "unbound
  # variable" failure without this on this bash version.
  local -A week_newest=()
  local -a week_order=()
  for ((i = 0; i < daily_start; i++)); do
    local b="${backups[$i]}" wk
    wk="$(date -u -d "${b:0:8} ${b:9:2}:${b:11:2}:${b:13:2}" +%G-%V 2>/dev/null)" || continue
    [ -z "${week_newest[$wk]:-}" ] && week_order+=("$wk")
    week_newest["$wk"]="$b" # later iteration overwrites with newer backup (array is ascending)
  done
  local wcount=${#week_order[@]}
  local wstart=$(( wcount > BACKUP_RETENTION_WEEKLY ? wcount - BACKUP_RETENTION_WEEKLY : 0 ))
  for ((i = wstart; i < wcount; i++)); do keep["${week_newest[${week_order[$i]}]}"]=1; done

  # monthly: newest backup per calendar month, among backups not already kept
  local -A month_newest=()
  local -a month_order=()
  for ((i = 0; i < daily_start; i++)); do
    local b="${backups[$i]}"
    [ -n "${keep[$b]:-}" ] && continue
    local mo
    mo="$(date -u -d "${b:0:8} ${b:9:2}:${b:11:2}:${b:13:2}" +%Y-%m 2>/dev/null)" || continue
    [ -z "${month_newest[$mo]:-}" ] && month_order+=("$mo")
    month_newest["$mo"]="$b"
  done
  local mcount=${#month_order[@]}
  local mstart=$(( mcount > BACKUP_RETENTION_MONTHLY ? mcount - BACKUP_RETENTION_MONTHLY : 0 ))
  for ((i = mstart; i < mcount; i++)); do keep["${month_newest[${month_order[$i]}]}"]=1; done

  # never delete everything
  if [ "${#keep[@]}" -eq 0 ] && [ "$n" -gt 0 ]; then
    keep["${backups[-1]}"]=1
  fi

  for b in "${backups[@]}"; do
    if [ -z "${keep[$b]:-}" ]; then
      log "Retention: removing $b"
      rm -rf "${BACKUP_DIR:?}/${b:?}"
    fi
  done
}

main() {
  mkdir -p "$BACKUP_DIR"
  check_disk_space
  run_backup
  apply_retention
}

main "$@"
