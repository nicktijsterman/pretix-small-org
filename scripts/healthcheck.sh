#!/usr/bin/env bash
# Pretix Small Organisation health check.
# Prints a PASS/WARN/FAIL line per check. Exit code: 0 all PASS, 1 any WARN
# (no FAIL), 2 any FAIL. Suitable for systemd/pretix-health.timer or manual use.
set -Eeuo pipefail

APP_DIR="${PRETIX_APP_DIR:-/opt/pretix}"
ENV_FILE="$APP_DIR/.env"

WORST=0 # 0=pass 1=warn 2=fail
declare -a RESULTS

result() {
  local name="$1" status="$2" detail="${3:-}"
  RESULTS+=("$(printf '%-18s %-4s %s' "$name" "$status" "$detail")")
  case "$status" in
    WARN) [ "$WORST" -lt 1 ] && WORST=1 ;;
    FAIL) WORST=2 ;;
  esac
}

compose() { (cd "$APP_DIR" && docker compose "$@" 2>/dev/null); }

check_docker() {
  if docker info >/dev/null 2>&1; then
    result "Docker" "PASS"
  else
    result "Docker" "FAIL" "docker daemon not reachable"
  fi
}

check_env() {
  if [ -f "$ENV_FILE" ]; then
    # shellcheck disable=SC1090
    set -a; source "$ENV_FILE"; set +a
    return 0
  fi
  result "Config" "FAIL" "$ENV_FILE not found — is pretix installed?"
  print_results
  exit 2
}

check_containers() {
  local svc
  for svc in postgres redis pretix pretix-worker caddy; do
    local state health
    state="$(compose ps --format '{{.State}}' "$svc" 2>/dev/null || true)"
    health="$(compose ps --format '{{.Health}}' "$svc" 2>/dev/null || true)"
    if [ "$state" != "running" ]; then
      result "$svc" "FAIL" "container not running (state: ${state:-absent})"
    elif [ -n "$health" ] && [ "$health" != "healthy" ]; then
      result "$svc" "WARN" "running but health=$health"
    else
      result "$svc" "PASS"
    fi
  done
}

check_postgres() {
  if compose exec -T postgres pg_isready -U "${POSTGRES_USER:-pretix}" -d "${POSTGRES_DB:-pretix}" >/dev/null 2>&1; then
    result "PostgreSQL" "PASS"
  else
    result "PostgreSQL" "FAIL" "pg_isready failed"
  fi
}

check_redis() {
  if [ "$(compose exec -T redis redis-cli ping 2>/dev/null | tr -d '\r')" = "PONG" ]; then
    result "Redis" "PASS"
  else
    result "Redis" "FAIL" "redis-cli ping failed"
  fi
}

check_https() {
  local domain="${PRETIX_DOMAIN:-}"
  if [ -z "$domain" ]; then
    result "HTTPS" "WARN" "PRETIX_DOMAIN not set"
    return
  fi
  local code
  # curl's -w '%{http_code}' already prints "000" itself on total connection
  # failure — an `|| echo "000"` fallback on top of that duplicated it into a
  # nonsensical "000000" (confirmed by an actual run). But dropping the `||`
  # entirely regressed differently: under `set -e`, curl's own nonzero exit
  # (e.g. 60 for a cert verify failure) then kills this whole script before
  # any result gets reported — confirmed by a second actual run exiting
  # silently with no output at all. `|| true` gets both right: it swallows
  # the fatal exit without printing anything on top of curl's own output.
  code="$(curl -s -o /dev/null -w '%{http_code}' -H "Host: ${domain}" --max-time 10 "https://${domain}/healthcheck/" 2>/dev/null || true)"
  if [ "$code" = "200" ]; then
    result "HTTPS" "PASS"
  elif [ "$code" = "000" ]; then
    result "HTTPS" "FAIL" "unreachable (check DNS/firewall/Caddy cert issuance)"
  else
    result "HTTPS" "FAIL" "unexpected status $code from /healthcheck/"
  fi
}

check_tls() {
  local domain="${PRETIX_DOMAIN:-}"
  [ -z "$domain" ] && return
  local expiry_epoch now_epoch days_left
  expiry_epoch="$(echo | openssl s_client -servername "$domain" -connect "${domain}:443" 2>/dev/null \
    | openssl x509 -noout -enddate 2>/dev/null | cut -d= -f2 | xargs -I{} date -d {} +%s 2>/dev/null || true)"
  if [ -z "$expiry_epoch" ]; then
    result "TLS" "WARN" "could not read certificate"
    return
  fi
  now_epoch="$(date +%s)"
  days_left=$(( (expiry_epoch - now_epoch) / 86400 ))
  if [ "$days_left" -lt 7 ]; then
    result "TLS" "FAIL" "expires in ${days_left}d"
  elif [ "$days_left" -lt 21 ]; then
    result "TLS" "WARN" "expires in ${days_left}d"
  else
    result "TLS" "PASS" "expires in ${days_left}d"
  fi
}

check_disk() {
  local avail_gb total_gb pct_used
  avail_gb="$(df -Pk "$APP_DIR" 2>/dev/null | awk 'NR==2 {print int($4/1024/1024)}')"
  pct_used="$(df -Pk "$APP_DIR" 2>/dev/null | awk 'NR==2 {gsub("%","",$5); print $5}')"
  if [ -z "${pct_used:-}" ]; then
    result "Disk" "WARN" "could not read disk usage"
  elif [ "$pct_used" -ge 90 ]; then
    result "Disk" "FAIL" "${pct_used}% used, ~${avail_gb}GB free"
  elif [ "$pct_used" -ge 80 ]; then
    result "Disk" "WARN" "${pct_used}% used, ~${avail_gb}GB free"
  else
    result "Disk" "PASS" "${pct_used}% used, ~${avail_gb}GB free"
  fi
}

check_backup_age() {
  local backup_dir="${BACKUP_DIR:-$APP_DIR/backups}"
  local latest
  latest="$(find "$backup_dir" -mindepth 1 -maxdepth 1 -type d -name '????????T??????Z' -printf '%f\n' 2>/dev/null | sort | tail -1)"
  if [ -z "$latest" ]; then
    result "Latest backup" "WARN" "no backups found in $backup_dir"
    return
  fi
  local ts_epoch now_epoch age_hours
  ts_epoch="$(date -u -d "${latest:0:8} ${latest:9:2}:${latest:11:2}:${latest:13:2}" +%s 2>/dev/null || echo 0)"
  now_epoch="$(date -u +%s)"
  age_hours=$(( (now_epoch - ts_epoch) / 3600 ))
  if [ "$age_hours" -gt 48 ]; then
    result "Latest backup" "FAIL" "${age_hours}h old ($latest)"
  elif [ "$age_hours" -gt 25 ]; then
    result "Latest backup" "WARN" "${age_hours}h old ($latest)"
  else
    result "Latest backup" "PASS" "${age_hours}h old ($latest)"
  fi
}

print_results() {
  printf '%s\n' "${RESULTS[@]}"
}

main() {
  check_env
  check_docker
  check_containers
  check_postgres
  check_redis
  check_https
  check_tls
  check_disk
  check_backup_age
  print_results
  exit "$WORST"
}

main "$@"
