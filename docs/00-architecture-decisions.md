# Architecture Decisions

Phase 1 design report, written before any implementation, per the project playbook.
This records what current official sources say, where they conflict with the
original playbook's assumptions, and the concrete engineering decisions made
as a result. Sources checked 2026-08-22.

## A. pretix deployment facts

- Official small-scale Docker guide: https://docs.pretix.eu/self-hosting/installation/docker_smallscale/
- Official manual/pip install guide: https://docs.pretix.eu/self-hosting/installation/manual_smallscale/
- **Official image `pretix/standalone:stable` publishes `linux/amd64` only** — no
  `linux/arm64` manifest on Docker Hub as of 2026-08-22. This directly conflicts
  with the playbook's requirement to support Oracle Ampere A1 and Raspberry Pi
  without modification.
  - **Decision:** do not use `pretix/standalone`. Build our own image from the
    official `pretix` PyPI package (pure Python + pip wheels, arch-agnostic) and
    publish it as a multi-arch (`amd64`+`arm64`) image via `docker buildx` in CI,
    pinned to a specific pretix release. This keeps us on the officially
    documented manual-install code path (not a fork of pretix itself) while
    getting the architecture coverage the playbook requires.
- **PostgreSQL 14+ required.** Decision: pin `postgres:16-alpine`.
- **Redis required** (sessions/cache + Celery broker+backend, on separate
  Redis logical DBs). Decision: pin `redis:7-alpine`, no host port exposed.
- **A separate Celery worker process is mandatory**, not optional — pretix's
  own small-scale guide runs it as a distinct systemd service
  (`pretix-worker.service`) alongside the web process. This means the compose
  stack needs **two services built from the same image** (`pretix` web via
  gunicorn, and `pretix-worker` running `celery worker`), sharing the same
  `/data` volume and `pretix.cfg`. This is one more container than the
  playbook's four (`caddy`, `pretix`, `postgres`, `redis`) — kept to the
  minimum pretix itself requires, not an extra abstraction.
- **No persistent Celery beat daemon.** Periodic maintenance uses Django's
  `runperiodic` management command, invoked externally on a schedule
  (official guide's Docker wrapper exposes this as `pretix cron` via
  crontab — but that wrapper script is baked into the official
  `pretix/standalone` image, not part of the `pretix` PyPI package we
  install, and doesn't exist in our image; confirmed by inspecting the
  built image, see the correction note below). Decision: implement as a
  `pretix-cron.timer` systemd unit calling `docker compose run --rm pretix
  cron` (`run`, not `exec` — `exec` bypasses ENTRYPOINT entirely and would
  try to literally execute a binary named `cron` inside the container,
  confirmed by an actual "executable file not found" failure hit with the
  same mistake elsewhere during testing), where our own entrypoint
  translates `cron` to `python -m pretix runperiodic`.
- **Data directory:** official image uses `/var/pretix-data` (owned by a
  dedicated non-root UID). Decision: our image mounts `/data` owned by a
  fixed non-root UID/GID (1500:1500), one named volume `pretix-data`.
- **Config file (`pretix.cfg`)** sections: `[pretix]` (instance name, `url`,
  `datadir`, `trust_x_forwarded_for`/`trust_x_forwarded_proto`), `[database]`
  (postgresql host/name/user/password), `[mail]` (SMTP), `[redis]`
  (location + `sessions=true`), `[celery]` (backend/broker URLs, separate
  Redis DB indices). Rendered from `.env` on the host by `install.sh`
  (envsubst) before any container starts, then bind-mounted read-only —
  never committed with real values.
- **First-run init:** the official Docker guide describes a single
  idempotent `pretix upgrade` command for both first-run schema creation
  and upgrades. **Correction from live end-to-end testing (2026-08-22):**
  `upgrade` is not a real subcommand of the pip package at all — there is
  no standalone `pretix` executable outside the official image's own
  wrapper script. The pip install only exposes Django's manage.py-style
  dispatch via `python -m pretix <subcommand>` (confirmed: no
  `console_scripts` entry point named `pretix`, no `manage.py`, but a
  `pretix/__main__.py`). What the wrapper's `upgrade` actually does is
  `migrate --noinput` (schema) followed by `rebuild` (rebuilds
  static files and language files) — reproduced explicitly in our own
  `docker/entrypoint.sh`, which maps our own `upgrade` argument to that
  same two-command sequence. No separate "create schema" step exists or is
  needed either way.
- **First admin account:** Django's standard `createsuperuser` (under
  pretix's `auth` app), invoked as `python -m pretix createsuperuser` via
  our entrypoint — a Django-style interactive management command (prompts
  for email + password on the TTY). Decision: the installer invokes this
  interactively so the admin password is typed directly by the
  organisation and never touches `.env`, logs, or the installer process —
  consistent with "maintainer has zero default access" and "never print
  credentials."
- **Reverse proxy requirements:** pretix must be told to trust forwarded
  headers (`trust_x_forwarded_for=on`, `trust_x_forwarded_proto=on` in
  `pretix.cfg`); Caddy's `reverse_proxy` sets `X-Forwarded-For`/`-Proto`/
  `-Host` by default, so no extra Caddy config is needed beyond the domain
  block.
- **Backups:** official guidance is `pg_dump` for the database plus a copy
  of the data directory and `pretix.cfg` — matches the playbook's Section 17
  design as-is, no changes needed.
- Current stable release pinned: **`pretix==2026.7.0`** (PyPI, checked
  2026-08-22).

## B. Oracle Cloud Always Free facts (current as of 2026-08-22)

Source: https://docs.oracle.com/en-us/iaas/Content/FreeTier/freetier_topic-Always_Free_Resources.htm ,
corroborated by https://www.infoq.com/news/2026/07/oracle-cloud-free-tier-limits/

- **Ampere A1 (ARM) compute: 2 OCPUs / 12 GB RAM total**, `VM.Standard.A1.Flex`,
  usable as one VM or split across up to two instances. **This is a mid-2026
  reduction from the previously-documented 4 OCPU/24 GB** — Oracle changed the
  published limit without a formal changelog entry; existing tutorials citing
  4/24 are stale. Our docs must state 2 OCPU/12 GB as current and note the
  precedent that Oracle can and has changed Always Free terms.
- AMD Always Free option still exists: `VM.Standard.E2.1.Micro`, up to 2
  instances, 1/8 OCPU + 1 GB RAM each, 50 Mbps public bandwidth — too small
  for pretix's stack and not recommended (documented as available but
  unsuitable, so users don't mistake it for the pretix target shape).
- **Storage:** 200 GB combined boot+block volume allotment, 50 GB default /
  47 GB minimum boot volume, 5 backups max.
- **Egress:** 10 TB/month outbound.
- **Idle reclamation policy:** an Always Free compute instance may be
  reclaimed if, over a trailing 7-day window, **CPU (95th percentile) < 20%
  AND network utilization < 20% AND (for A1 shapes) memory utilization <
  20%** — all three conditions, not just one. This confirms the playbook's
  instruction (Section 24/56) not to build artificial load to dodge
  reclamation: normal pretix traffic plus our own legitimate backup/health
  timers is very unlikely to ever trip this threshold for an org actually
  using the instance, so no workaround is needed or built.

## C. Concrete docker-compose architecture

Containers (5, all on one internal Docker network `pretix-net`):

```
caddy           — only service publishing host ports 80/443
pretix          — web process (gunicorn), built from ./docker/pretix.Dockerfile
pretix-worker   — celery worker, same image, different command
postgres        — postgres:16-alpine, no published port
redis           — redis:7-alpine, no published port
```

**Static/media file serving:** pretix's own gunicorn process does not
serve `/static/` or `/media/` — its `STATIC_ROOT` is hardcoded inside the
package directory (`pretix/_base_settings.py`), not on the shared data
volume, and pretix's own official deployment docs expect a real web
server in front to serve both directly from disk (invoice/ticket files
under `/media/` use an unguessable secret baked into the filename itself
as their access control, not a Django auth-gated view — confirmed by
reading `pretix/base/models/invoices.py` — so serving them as plain static
files matches pretix's own intended design, not a security shortcut).
**Found by an actual test**, not anticipated in the original design: both
paths 404'd through Caddy's original blanket `reverse_proxy`, breaking
*all* CSS/JS/images for every visitor, not just uploaded logos. Fixed by:
the `upgrade` entrypoint action now copies `STATIC_ROOT`'s contents to
`/data/static` on every run (not just once — a Docker-volume
auto-population approach would only populate an empty volume on first
mount and then silently serve a stale version's assets forever after any
later upgrade); Caddy mounts the `pretix-data` volume read-only at
`/srv/pretix-data` (a different path than its own `/data`, which is
already used for its cert/state storage) and serves `/static/*` and
`/media/*` from it directly via `handle_path` + `file_server`, falling
through to the app for everything else. No `browse` directive, so
directory listing stays off.

Image build: `docker/pretix.Dockerfile`, base `python:3.12-slim-bookworm`,
installs build deps (`curl`, `build-essential`, `libpq-dev`, `libjpeg-dev`,
`libopenjp2-7-dev`, `libxml2-dev`, `libxslt1-dev`, `libffi-dev`,
`zlib1g-dev`, `libssl-dev`, `gettext` — the last needed for `msgfmt`,
without which the `rebuild` step below fails compiling translation files,
found by an actual `CommandError: Can't find msgfmt` during testing) then
`pip install pretix==2026.7.0 gunicorn
psycopg2` — deliberately *not* also pinning `redis`/`celery[redis]`
ourselves; pretix already depends on a specific `kombu[redis]` version and
an independent `redis` pin conflicts with pip's resolver (this is not
theoretical — it's an actual `ResolutionImpossible` build failure hit and
fixed during testing). Non-root user `pretix` (uid 1500). `pretix.cfg` is
rendered on the **host**, by `install.sh`, from
`config/pretix/pretix.cfg.template` via `envsubst`, then bind-mounted
read-only into the container at `/etc/pretix/pretix.cfg` — the image
itself never renders config or sees secrets at build time. The entrypoint
dispatches on `$1`: `web` → gunicorn, `worker` → celery, `upgrade` →
`migrate --noinput` then `rebuild`, `cron` → `runperiodic`,
anything else → passthrough to `python -m pretix <that argument>` (there is
no standalone `pretix` executable to exec — see the correction note in
section A above). Built for `linux/amd64,linux/arm64` via `docker buildx
bake` in CI and pushed to a registry the installer pulls from (GHCR, pinned
by digest in a version-locked compose file — avoids every self-hoster
needing their own CI/buildx setup on constrained hardware like a Raspberry
Pi). **Not yet implemented** — today's `docker-compose.yml` builds the
image locally on the target host instead, which is what every clean
end-to-end test so far has actually exercised.

`.env` → `pretix.cfg` mapping (installer-generated, non-secret shape only):

| .env var | pretix.cfg key |
|---|---|
| `PRETIX_DOMAIN` | `[pretix] url` |
| `PRETIX_ADMIN_EMAIL` | used only for `createsuperuser` prompt default |
| `TIMEZONE` | `[pretix] timezone` |
| `CURRENCY` | `[pretix] currency` |
| `SMTP_*` | `[mail]` section |
| `POSTGRES_*` | `[database]` section |
| (derived) | `[redis] location`, `[celery] backend`/`broker` (fixed internal DNS names, not user-configurable) |

First-boot sequence run by `install.sh` stage 7:

```
1. docker compose up -d postgres redis
2. wait for both healthy
3. docker compose run --rm pretix upgrade      # our entrypoint: migrate --noinput + rebuild
4. docker compose up -d pretix pretix-worker
5. docker compose exec pretix python3 -m pretix createsuperuser  # interactive; `exec` skips ENTRYPOINT, so this must be spelled out in full
6. docker compose up -d caddy
```

Update sequence (`update.sh`) reuses the same `upgrade` entrypoint argument
after a fresh backup, per playbook Section 46 — verified end-to-end
2026-08-22 against a live deployment (rebuild, restart, healthcheck all
passed; existing TLS cert and event data both survived).
