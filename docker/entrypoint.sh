#!/usr/bin/env bash
set -Eeuo pipefail

# pretix.cfg is rendered on the host from config/pretix/pretix.cfg.template
# and bind-mounted read-only at /etc/pretix/pretix.cfg — this container never
# sees raw secrets as build-time or image content, only as a mounted file.
if [ ! -f /etc/pretix/pretix.cfg ]; then
  echo "FATAL: /etc/pretix/pretix.cfg not found (expected bind mount)." >&2
  exit 1
fi

cmd="${1:-web}"
shift || true

# There is no standalone `pretix` executable in a pip install (that's a
# wrapper script baked into the official, amd64-only pretix/standalone
# Docker image, not part of the `pretix` PyPI package) — confirmed by
# inspecting the built image: management commands are only reachable via
# `python -m pretix <subcommand>` (Django's manage.py-style dispatch,
# pretix.__main__). "upgrade" isn't a real subcommand either; the official
# image's wrapper expands it to `migrate` + `rebuild` (schema migrations,
# then static/language file rebuild), reproduced explicitly below.
case "$cmd" in
  web)
    exec gunicorn pretix.wsgi \
      --bind 0.0.0.0:80 \
      --workers "${PRETIX_WEB_WORKERS:-2}" \
      --name pretix \
      --max-requests 1200 \
      --max-requests-jitter 50
    ;;
  worker)
    exec celery -A pretix.celery_app worker \
      -c "${PRETIX_CELERY_CONCURRENCY:-2}" \
      -l info
    ;;
  upgrade)
    # rebuild has no --noinput flag (checked via --help; only migrate does) —
    # confirmed by an actual "unrecognized arguments: --noinput" failure.
    python3 -m pretix migrate --noinput
    python3 -m pretix rebuild
    # pretix's STATIC_ROOT is hardcoded inside the package directory
    # (pretix/_base_settings.py), not on the /data volume, and gunicorn
    # doesn't serve /static/ itself — pretix's own official deployment
    # docs expect a real web server to serve /static/ and /media/ directly
    # from disk. Confirmed by an actual test: both 404'd through Caddy's
    # blanket reverse_proxy before this was added. Re-synced on every
    # upgrade (not just once) so it can never go stale after a real
    # version bump — a Docker-volume-auto-population approach would only
    # populate once and silently serve a stale version's assets forever
    # after that.
    rm -rf /data/static
    mkdir -p /data/static
    cp -r "$(python3 -c 'import pretix, os; print(os.path.join(os.path.dirname(pretix.__file__), "static.dist"))')/." /data/static/
    ;;
  cron)
    exec python3 -m pretix runperiodic
    ;;
  *)
    exec python3 -m pretix "$cmd" "$@"
    ;;
esac
