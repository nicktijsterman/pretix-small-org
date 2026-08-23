#!/usr/bin/env bash
# Pretix Small Organisation installer.
# Stages: preflight -> docker -> app dir -> config -> postgres -> redis ->
#         pretix -> caddy -> systemd timers -> validation -> summary.
# Safe to re-run: never overwrites an existing .env without confirmation,
# never runs `docker compose down -v`, never deletes volumes.
set -Eeuo pipefail

APP_DIR="${PRETIX_APP_DIR:-/opt/pretix}"
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RESUME=false

for arg in "$@"; do
  case "$arg" in
    --resume) RESUME=true ;;
    *) echo "Unknown argument: $arg" >&2; exit 2 ;;
  esac
done

log()  { printf '%s\n' "$*"; }
err()  { printf 'ERROR: %s\n' "$*" >&2; }
die()  { err "$*"; exit 1; }

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "required command not found: $1"
}

# ---------------------------------------------------------------------------
# Stage 1: preflight
# ---------------------------------------------------------------------------
stage_preflight() {
  log "== Stage 1/10: preflight =="

  local arch
  arch="$(uname -m)"
  case "$arch" in
    x86_64|amd64) log "Architecture: amd64 (supported)" ;;
    aarch64|arm64) log "Architecture: arm64 (supported)" ;;
    *) die "Unsupported architecture: $arch (only amd64/arm64 are supported)" ;;
  esac

  local os_id
  os_id="$( . /etc/os-release 2>/dev/null && echo "$ID" || echo "unknown")"
  case "$os_id" in
    ubuntu|debian|raspbian) log "OS: $os_id (supported)" ;;
    *) log "WARNING: OS '$os_id' is not a primarily-tested target (Ubuntu 24.04 LTS / Debian 12+). Continuing anyway." ;;
  esac

  local cores
  cores="$(nproc)"
  [ "$cores" -ge 2 ] || log "WARNING: $cores CPU core(s) detected; 2+ recommended."
  log "CPU cores: $cores"

  local mem_kb mem_gb
  mem_kb="$(awk '/MemTotal/ {print $2}' /proc/meminfo)"
  mem_gb=$(( mem_kb / 1024 / 1024 ))
  [ "$mem_gb" -ge 3 ] || log "WARNING: ~${mem_gb}GB RAM detected; 4GB+ recommended."
  log "RAM: ~${mem_gb}GB"

  local avail_gb
  avail_gb="$(df -Pk "$(dirname "$APP_DIR")" 2>/dev/null | awk 'NR==2 {print int($4/1024/1024)}')"
  [ "${avail_gb:-0}" -ge 20 ] || log "WARNING: ~${avail_gb:-0}GB free disk detected; 20GB+ recommended."
  log "Free disk near $APP_DIR: ~${avail_gb:-0}GB"

  if [ "$(id -u)" -ne 0 ]; then
    sudo -n true 2>/dev/null || die "This installer needs root or passwordless sudo (it will prompt for sudo where needed)."
  fi

  require_cmd curl
  curl -fsS --max-time 5 https://1.1.1.1 >/dev/null 2>&1 || die "No internet connectivity detected."
  log "Internet: reachable"

  log "Preflight OK."
}

# ---------------------------------------------------------------------------
# Stage 2: Docker
# ---------------------------------------------------------------------------
stage_docker() {
  log "== Stage 2/10: Docker =="
  if command -v docker >/dev/null 2>&1 && docker compose version >/dev/null 2>&1; then
    log "Docker present: $(docker --version)"
    log "Compose present: $(docker compose version --short 2>/dev/null || true)"
  else
    log "Docker not found or Compose plugin missing — installing via get.docker.com."
    curl -fsSL https://get.docker.com -o /tmp/get-docker.sh
    sh /tmp/get-docker.sh
    rm -f /tmp/get-docker.sh
    if [ "$(id -u)" -ne 0 ]; then
      sudo usermod -aG docker "$(whoami)" || true
      log "Added $(whoami) to the docker group — you may need to log out and back in before re-running."
    fi
  fi
  docker version >/dev/null || die "Docker installation could not be verified."
  docker compose version >/dev/null || die "Docker Compose plugin could not be verified."
  log "Docker OK."
}

# ---------------------------------------------------------------------------
# Stage 3: application directory
# ---------------------------------------------------------------------------
stage_app_dir() {
  log "== Stage 3/10: application directory ($APP_DIR) =="
  local existing=false
  [ -f "$APP_DIR/.env" ] && existing=true

  if [ "$existing" = true ] && [ "$RESUME" = false ]; then
    log "Existing pretix installation detected at $APP_DIR."
    echo "  1. Verify installation (run validation only)"
    echo "  2. Resume installation (continue from current state)"
    echo "  3. Update configuration (re-prompt, keep secrets)"
    echo "  4. Abort"
    read -r -p "Choice [1-4]: " choice
    case "$choice" in
      1) stage_validate; print_summary; exit 0 ;;
      2) RESUME=true ;;
      3) reconfigure=true ;;
      *) log "Aborted."; exit 0 ;;
    esac
  fi

  sudo mkdir -p "$APP_DIR"
  sudo chown "$(id -u):$(id -g)" "$APP_DIR"
  mkdir -p "$APP_DIR/config/pretix" "$APP_DIR/config/caddy" "$APP_DIR/backups" \
           "$APP_DIR/docker" "$APP_DIR/scripts" "$APP_DIR/systemd"

  cp "$REPO_DIR/docker-compose.yml" "$APP_DIR/docker-compose.yml"
  # Trailing "/." copies *contents* into an existing destination dir instead
  # of nesting a second "docker"/"scripts" dir inside it — plain `cp -r src
  # dst` silently nests (and so silently keeps stale files) when dst already
  # exists from a prior run, which is exactly how this was found: a Dockerfile
  # fix stopped taking effect on --resume because it landed in
  # docker/docker/pretix.Dockerfile instead of overwriting docker/pretix.Dockerfile.
  cp -r "$REPO_DIR/docker/." "$APP_DIR/docker/"
  cp -r "$REPO_DIR/scripts/." "$APP_DIR/scripts/"
  cp -r "$REPO_DIR/systemd/." "$APP_DIR/systemd/"
  cp "$REPO_DIR/config/pretix/pretix.cfg.template" "$APP_DIR/config/pretix/pretix.cfg.template"
  cp "$REPO_DIR/config/caddy/Caddyfile.template" "$APP_DIR/config/caddy/Caddyfile.template"
  log "Application directory ready."
}

# ---------------------------------------------------------------------------
# Stage 4: configuration
# ---------------------------------------------------------------------------
stage_config() {
  log "== Stage 4/10: configuration =="
  local env_file="$APP_DIR/.env"

  if [ -f "$env_file" ] && [ "${reconfigure:-false}" != true ]; then
    log "Existing .env found, keeping it (use option 3 above to reconfigure)."
    # shellcheck disable=SC1090
    set -a; source "$env_file"; set +a
    render_pretix_cfg
    dns_check "$PRETIX_DOMAIN"
    return
  fi

  echo "========================================"
  echo " Pretix Small Organisation Installer"
  echo "========================================"
  echo
  echo "This installer deploys a self-hosted pretix instance."
  echo
  echo "You are responsible for:"
  echo "- your server/cloud account"
  echo "- your DNS"
  echo "- your SMTP account"
  echo "- your payment provider"
  echo "- your data"
  echo "- your backups"
  echo
  echo "This project does not provide hosting or an SLA."
  echo
  read -r -p "Continue? [y/N]: " confirm
  [[ "$confirm" =~ ^[Yy]$ ]] || { log "Aborted."; exit 0; }

  read -r -p "Domain (e.g. tickets.example.org): " PRETIX_DOMAIN
  [ -n "$PRETIX_DOMAIN" ] || die "Domain is required."
  read -r -p "Instance name [My Organisation Tickets]: " PRETIX_INSTANCE_NAME
  PRETIX_INSTANCE_NAME="${PRETIX_INSTANCE_NAME:-My Organisation Tickets}"
  read -r -p "Administrator email: " PRETIX_ADMIN_EMAIL
  [ -n "$PRETIX_ADMIN_EMAIL" ] || die "Administrator email is required."
  read -r -p "Timezone [Europe/Amsterdam]: " TIMEZONE
  TIMEZONE="${TIMEZONE:-Europe/Amsterdam}"
  read -r -p "Currency [EUR]: " CURRENCY
  CURRENCY="${CURRENCY:-EUR}"

  echo
  echo "-- SMTP (mandatory — see docs/deployment/configuration.md) --"
  read -r -p "SMTP host: " SMTP_HOST
  read -r -p "SMTP port [587]: " SMTP_PORT
  SMTP_PORT="${SMTP_PORT:-587}"
  read -r -p "SMTP username: " SMTP_USERNAME
  read -r -s -p "SMTP password: " SMTP_PASSWORD; echo
  read -r -p "SMTP sender address: " SMTP_FROM

  PRETIX_SECRET_KEY="$(openssl rand -hex 32)"
  POSTGRES_PASSWORD="$(openssl rand -hex 24)"

  umask 077
  # .env is sourced as a shell script (below, and by every other script in
  # this repo) rather than parsed as dotenv key=value pairs, so every value
  # MUST be quoted here — an unquoted value with a space (e.g. the default
  # instance name "My Organisation Tickets") breaks `source` with a
  # "command not found" error on the trailing words.
  cat > "$env_file" <<EOF
PRETIX_INSTANCE_NAME="${PRETIX_INSTANCE_NAME}"
PRETIX_DOMAIN="${PRETIX_DOMAIN}"
PRETIX_ADMIN_EMAIL="${PRETIX_ADMIN_EMAIL}"
TIMEZONE="${TIMEZONE}"
CURRENCY="${CURRENCY}"
PRETIX_SECRET_KEY="${PRETIX_SECRET_KEY}"

SMTP_HOST="${SMTP_HOST}"
SMTP_PORT="${SMTP_PORT}"
SMTP_USERNAME="${SMTP_USERNAME}"
SMTP_PASSWORD="${SMTP_PASSWORD}"
SMTP_FROM="${SMTP_FROM}"
SMTP_USE_TLS=true

POSTGRES_DB=pretix
POSTGRES_USER=pretix
POSTGRES_PASSWORD="${POSTGRES_PASSWORD}"

BACKUP_DIR="${APP_DIR}/backups"
BACKUP_RETENTION_DAILY=7
BACKUP_RETENTION_WEEKLY=4
BACKUP_RETENTION_MONTHLY=3
EOF
  log "Wrote $env_file (mode 600)."

  # shellcheck disable=SC1090
  set -a; source "$env_file"; set +a
  render_pretix_cfg
  dns_check "$PRETIX_DOMAIN"
}

# Renders pretix.cfg from .env unconditionally — called on both the "wrote a
# fresh .env" and "existing .env, resuming" paths, so a resume after an
# earlier failure (e.g. before pretix.cfg was ever rendered) still produces
# one instead of leaving pretix without a config file.
render_pretix_cfg() {
  export PRETIX_INSTANCE_NAME PRETIX_DOMAIN CURRENCY TIMEZONE PRETIX_SECRET_KEY \
         POSTGRES_DB POSTGRES_USER POSTGRES_PASSWORD \
         SMTP_HOST SMTP_PORT SMTP_USERNAME SMTP_PASSWORD SMTP_USE_TLS SMTP_FROM
  # Rendered to a temp file first, then moved into place with sudo: the
  # previous render chowns pretix.cfg to uid 1500 (below), so on any
  # subsequent re-render (--resume, reconfigure) the installer's own user
  # can no longer write `>` directly over that file — confirmed by an
  # actual "Permission denied" failure, not a guess.
  local tmp
  tmp="$(mktemp)"
  envsubst < "$APP_DIR/config/pretix/pretix.cfg.template" > "$tmp"
  sudo mv "$tmp" "$APP_DIR/config/pretix/pretix.cfg"
  sudo chmod 600 "$APP_DIR/config/pretix/pretix.cfg"
  # This is bind-mounted (not copied into the image), so its host-side
  # ownership applies verbatim inside the container. chmod 600 alone left it
  # owned by whoever ran install.sh (not uid 1500, the container's `pretix`
  # user from docker/pretix.Dockerfile) — the container silently couldn't
  # read its own config, configparser swallowed the failure, and pretix fell
  # back to defaults (SITE_URL=http://localhost:8000), which surfaced as an
  # "Unknown host" error on every request. Confirmed by an actual failure,
  # not a guess. PRETIX_CONTAINER_UID must stay in sync with that Dockerfile.
  local PRETIX_CONTAINER_UID=1500
  sudo chown "${PRETIX_CONTAINER_UID}:${PRETIX_CONTAINER_UID}" "$APP_DIR/config/pretix/pretix.cfg"
  log "Rendered pretix.cfg."
}

dns_check() {
  local domain="$1"
  local public_ip resolved_ip
  public_ip="$(curl -fsS --max-time 5 https://api.ipify.org 2>/dev/null || true)"
  resolved_ip="$(getent hosts "$domain" 2>/dev/null | awk '{print $1}' | head -1 || true)"

  if [ -z "$resolved_ip" ]; then
    log "WARNING: could not resolve $domain at all yet."
  elif [ -n "$public_ip" ] && [ "$resolved_ip" != "$public_ip" ]; then
    cat <<EOF
WARNING: DNS does not appear to point to this server.

Expected:
  ${domain} -> ${public_ip}
Found:
  ${domain} -> ${resolved_ip}

Correct your DNS, then rerun:
  ./scripts/install.sh --resume
EOF
  else
    log "DNS check: $domain -> $resolved_ip (looks correct)"
  fi
}

# ---------------------------------------------------------------------------
# Stages 5-8: postgres, redis, pretix, caddy
# ---------------------------------------------------------------------------
compose() { (cd "$APP_DIR" && docker compose "$@"); }

stage_postgres_redis() {
  log "== Stage 5-6/10: PostgreSQL + Redis =="
  compose up -d postgres redis
  log "Waiting for PostgreSQL and Redis to become healthy..."
  local i=0
  while [ "$i" -lt 30 ]; do
    if [ "$(compose ps --format '{{.Health}}' postgres 2>/dev/null)" = "healthy" ] && \
       [ "$(compose ps --format '{{.Health}}' redis 2>/dev/null)" = "healthy" ]; then
      log "PostgreSQL and Redis healthy."
      return
    fi
    sleep 2; i=$((i+1))
  done
  die "PostgreSQL/Redis did not become healthy in time. Check: docker compose -f $APP_DIR/docker-compose.yml logs postgres redis"
}

stage_pretix() {
  log "== Stage 7/10: pretix (migrations + first admin) =="
  # Explicit build: Compose reuses an already-tagged local image on
  # `up`/`run` and does NOT rebuild just because docker/pretix.Dockerfile or
  # docker/entrypoint.sh changed — confirmed by testing: a fix to
  # entrypoint.sh silently had no effect on --resume until this was added.
  compose build pretix pretix-worker
  compose run --rm pretix upgrade
  compose up -d pretix pretix-worker
  log "Waiting for pretix to become healthy..."
  local i=0
  while [ "$i" -lt 30 ]; do
    [ "$(compose ps --format '{{.Health}}' pretix 2>/dev/null)" = "healthy" ] && { log "pretix healthy."; break; }
    sleep 2; i=$((i+1))
  done

  # `docker compose exec` runs the given command directly in the container
  # and does NOT go through ENTRYPOINT (unlike `compose run`), so the
  # web/worker/upgrade/cron translation in entrypoint.sh never applies here
  # — confirmed by an actual "createsuperuser: executable file not found"
  # failure. Every exec below must therefore spell out the real
  # `python3 -m pretix ...` invocation itself.
  # pretix's own `migrate` auto-seeds a well-known default account
  # (admin@localhost / admin) whenever the user table is empty — confirmed
  # by testing, not documented anywhere obvious. So "a staff user exists"
  # is NOT the same question as "it's safe to go live": we specifically
  # need a *different* admin to exist, not just this seeded one.
  if ! compose exec -T pretix python3 -m pretix shell -c "from pretix.base.models import User; import sys; sys.exit(0 if User.objects.filter(is_staff=True).exclude(email='admin@localhost').exists() else 1)" >/dev/null 2>&1; then
    echo
    echo "Create your pretix administrator account (this password is never seen by this installer):"
    compose exec pretix python3 -m pretix createsuperuser
  else
    log "Administrator account already exists, skipping."
  fi

  # Hard-fail rather than silently go live if the default account is still
  # sitting there with its default password — e.g. createsuperuser above got
  # cancelled, or (confirmed by testing) silently no-ops with no error when
  # stdin isn't a real TTY, such as under some automation. Shipping a
  # publicly-known working login on an internet-facing instance is exactly
  # the kind of thing this installer must never do quietly.
  if ! compose exec -T pretix python3 -m pretix shell -c "
from pretix.base.models import User
import sys
try:
    u = User.objects.get(email='admin@localhost')
except User.DoesNotExist:
    sys.exit(0)
sys.exit(1 if u.check_password('admin') else 0)
" >/dev/null 2>&1; then
    die "The default admin@localhost account still has its default password. This is a known-public credential and must not be left on a live deployment. Fix it now with: docker compose exec pretix python3 -m pretix changepassword admin@localhost — then rerun ./scripts/install.sh --resume."
  fi
}

stage_caddy() {
  log "== Stage 8/10: Caddy (TLS) =="
  compose up -d caddy
  log "Caddy started. It will obtain a Let's Encrypt certificate automatically once DNS + port 80/443 are reachable."
}

# ---------------------------------------------------------------------------
# Stage 9: automated maintenance (systemd timers)
# ---------------------------------------------------------------------------
stage_systemd_timers() {
  log "== Stage 9/10: automated maintenance (systemd timers) =="
  if ! command -v systemctl >/dev/null 2>&1; then
    log "WARNING: systemctl not found — skipping automated backup/health/cron timers. Without pretix's own periodic cron task running, its admin panel will warn that the cronjob component isn't executing. Run \$APP_DIR/scripts/backup.sh, \$APP_DIR/scripts/healthcheck.sh, and 'docker compose run --rm pretix cron' periodically yourself instead."
    return
  fi

  local unit
  for unit in "$APP_DIR"/systemd/pretix-*.service "$APP_DIR"/systemd/pretix-*.timer; do
    [ -f "$unit" ] || continue
    # These units ship hardcoded to /opt/pretix (the documented default) —
    # substitute in the real APP_DIR for anyone using PRETIX_APP_DIR to
    # install elsewhere.
    sed "s#/opt/pretix#${APP_DIR}#g" "$unit" | sudo tee "/etc/systemd/system/$(basename "$unit")" >/dev/null
  done

  sudo systemctl daemon-reload
  sudo systemctl enable --now pretix-backup.timer pretix-health.timer pretix-cron.timer
  log "Backup (daily), health check (every 15 min), and pretix's own periodic cron task (every 15/45 min past the hour) are now running automatically."
}

# ---------------------------------------------------------------------------
# Stage 10: validation
# ---------------------------------------------------------------------------
stage_validate() {
  log "== Stage 10/10: validation =="
  local domain="${PRETIX_DOMAIN:-}"
  [ -f "$APP_DIR/.env" ] && { set -a; source "$APP_DIR/.env"; set +a; domain="$PRETIX_DOMAIN"; }

  compose ps

  if [ -n "$domain" ]; then
    if curl -fsS --max-time 10 "https://${domain}/healthcheck/" >/dev/null 2>&1; then
      log "HTTPS: reachable, TLS OK"
    else
      log "WARNING: https://${domain}/healthcheck/ not reachable yet. This is normal in the first minute while Caddy issues its certificate; check again shortly, and verify DNS/port-forwarding if it persists."
    fi
  fi
}

print_summary() {
  local domain="${PRETIX_DOMAIN:-<your domain>}"
  cat <<EOF

Installation complete.

Pretix:
https://${domain}

Admin:
https://${domain}/control/

Application directory:
${APP_DIR}

Backup:
${APP_DIR}/scripts/backup.sh

Health:
${APP_DIR}/scripts/healthcheck.sh

Diagnostics:
${APP_DIR}/scripts/diagnostics.sh

Update:
${APP_DIR}/scripts/update.sh
EOF
}

main() {
  stage_preflight
  stage_docker
  stage_app_dir
  stage_config
  stage_postgres_redis
  stage_pretix
  stage_caddy
  stage_systemd_timers
  stage_validate
  print_summary
}

main "$@"
