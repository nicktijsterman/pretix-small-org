#!/usr/bin/env bash
# Pretix Small Organisation diagnostics.
# Writes diagnostics-<timestamp>.txt (system, Docker, container, and
# network facts) to help debug an issue or attach to a bug report. Never
# includes .env/pretix.cfg contents, passwords, secrets, or tokens by
# value — only whether each expected variable is set. Container logs are
# passed through a redaction filter as defense-in-depth in case an error
# message happens to embed a config value.
set -Eeuo pipefail

APP_DIR="${PRETIX_APP_DIR:-/opt/pretix}"
ENV_FILE="$APP_DIR/.env"
OUT_DIR="${1:-.}"
OUT_FILE="$OUT_DIR/diagnostics-$(date -u +%Y%m%d-%H%M%S).txt"

log()  { printf '%s\n' "$*"; }
err()  { printf 'ERROR: %s\n' "$*" >&2; }
die()  { err "$*"; exit 1; }

[ -d "$OUT_DIR" ] || die "Output directory not found: $OUT_DIR"

compose() { (cd "$APP_DIR" && docker compose "$@" 2>&1) || true; }

# Redacts common secret-shaped patterns from arbitrary text (log lines,
# error tracebacks) — belt-and-braces on top of never reading .env/
# pretix.cfg values directly in the first place.
redact() {
  sed -E \
    -e "s/(PASSWORD|SECRET|TOKEN|API_KEY|APIKEY)([[:space:]]*[:=][[:space:]]*[\"']?)[^[:space:],;\"']+/\1\2[REDACTED]/gI" \
    -e 's/(Authorization:[[:space:]]*(Bearer|Basic|token))[[:space:]]+[^[:space:]]+/\1 [REDACTED]/gI' \
    -e 's#(postgres(ql)?://[^:]+:)[^@]+(@)#\1[REDACTED]\3#gI' \
    -e 's#(redis://[^:/]*:)[^@]+(@)#\1[REDACTED]\2#gI'
}

section() { printf '\n=== %s ===\n' "$1"; }

main() {
  {
    echo "Pretix Small Organisation diagnostics"
    echo "Generated: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "Do not share this file publicly without reviewing it first."

    section "System"
    echo "hostname: $(hostname)"
    echo "kernel: $(uname -srmo 2>/dev/null || uname -a)"
    echo "architecture: $(uname -m)"
    if [ -f /etc/os-release ]; then
      # shellcheck disable=SC1091
      . /etc/os-release
      echo "os: ${PRETTY_NAME:-unknown}"
    fi
    echo "cpu cores: $(nproc 2>/dev/null || echo unknown)"
    echo "cpu model: $(awk -F': ' '/model name/{print $2; exit}' /proc/cpuinfo 2>/dev/null || echo unknown)"

    section "Memory"
    free -h 2>/dev/null || echo "free: not available"

    section "Disk"
    df -h / "$APP_DIR" 2>/dev/null || echo "df: not available"

    section "Docker"
    docker version 2>&1 || echo "docker version: not available"
    echo
    docker compose version 2>&1 || echo "docker compose version: not available"

    section "Application directory"
    if [ -f "$ENV_FILE" ]; then
      echo "installed: yes ($APP_DIR)"
      echo "expected variables set (names only, never values):"
      for var in PRETIX_INSTANCE_NAME PRETIX_DOMAIN PRETIX_ADMIN_EMAIL TIMEZONE CURRENCY \
                 PRETIX_SECRET_KEY SMTP_HOST SMTP_PORT SMTP_USERNAME SMTP_PASSWORD SMTP_FROM \
                 SMTP_USE_TLS POSTGRES_DB POSTGRES_USER POSTGRES_PASSWORD BACKUP_DIR \
                 BACKUP_RETENTION_DAILY BACKUP_RETENTION_WEEKLY BACKUP_RETENTION_MONTHLY; do
        if grep -q "^${var}=" "$ENV_FILE" 2>/dev/null; then
          val="$(grep "^${var}=" "$ENV_FILE" | head -1 | cut -d= -f2- | tr -d '"')"
          if [ -n "$val" ]; then echo "  $var: set"; else echo "  $var: EMPTY"; fi
        else
          echo "  $var: MISSING"
        fi
      done
    else
      echo "installed: no ($ENV_FILE not found)"
    fi

    section "Container status"
    compose ps

    section "Container image versions"
    compose images

    section "Networking summary"
    echo "local IP addresses:"
    ip -4 -o addr show scope global 2>/dev/null | awk '{print "  "$2": "$4}' || echo "  ip: not available"
    echo "detected public IPv4: $(curl -fsS --max-time 5 https://api.ipify.org 2>/dev/null || echo unavailable)"
    if [ -f "$ENV_FILE" ]; then
      # shellcheck disable=SC1090
      set -a; source "$ENV_FILE"; set +a
      if [ -n "${PRETIX_DOMAIN:-}" ]; then
        echo "configured domain: $PRETIX_DOMAIN"
        echo "DNS resolution: $(getent hosts "$PRETIX_DOMAIN" 2>/dev/null | awk '{print $1}' | head -1 || echo 'does not resolve')"
        echo "HTTP(S) reachability:"
        echo "  http://$PRETIX_DOMAIN/  -> $(curl -so /dev/null -w '%{http_code}' --max-time 10 "http://$PRETIX_DOMAIN/" 2>/dev/null || echo unreachable)"
        echo "  https://$PRETIX_DOMAIN/healthcheck/ -> $(curl -so /dev/null -w '%{http_code}' -H "Host: $PRETIX_DOMAIN" --max-time 10 "https://$PRETIX_DOMAIN/healthcheck/" 2>/dev/null || echo unreachable)"
      fi
    fi

    if [ -f "$ENV_FILE" ]; then
      for svc in caddy pretix pretix-worker postgres redis; do
        section "Logs: $svc (last 60 lines, redacted)"
        compose logs --tail=60 --no-log-prefix "$svc" 2>&1 | redact
      done
    fi
  } > "$OUT_FILE"

  log "Diagnostics written to: $OUT_FILE"
  log "Review this file before sharing it — it should not contain secrets,"
  log "but you should still check for anything you don't want shared (IP"
  log "addresses, domain, event/customer data that may have leaked into logs)."
}

main "$@"
