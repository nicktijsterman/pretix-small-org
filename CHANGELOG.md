# Changelog

Deployment-kit versions follow semver, independent of the pretix/PostgreSQL/
Redis/Caddy versions they pin (see `.env.example` and
`docker/pretix.Dockerfile` for those).

## [Unreleased]

### Fixed: systemd timers existed in the repo but were never installed (2026-08-22)
Found during a post-close-out audit of the live deployment: `pretix-backup.timer`
and `pretix-health.timer` were built and tested in isolation, but
`install.sh` never actually copied them to `/etc/systemd/system` or enabled
them — they just sat in the repo as artifacts nobody would install unless
they already knew to. The concrete symptom that surfaced this: pretix's own
admin panel warned *"the cronjob component of pretix was not executed in the
last hours"* — because there was no `pretix-cron.timer` at all; that one
had only ever been described as a design decision in the architecture doc,
never actually built.

Fixed properly, not just patched on one VM: added `systemd/pretix-cron.service`
+ `.timer` (runs `docker compose run --rm pretix cron`, matching pretix's own
"15,45 * * * *" guidance), and a new `install.sh` stage that installs and
enables all three timers automatically — `docker-compose.yml`'s `--resume`
path picked this up on a real deployment with zero manual steps, exactly as
the one-shot design intends. Unit files are hardcoded to `/opt/pretix` (the
documented default) but the new stage substitutes in the real `$APP_DIR` for
anyone using `PRETIX_APP_DIR` to install elsewhere. Verified end-to-end: all
three timers active via `systemctl list-timers`, `pretix-cron.service`
manually triggered and confirmed `0/SUCCESS`.

### Verified: genuine clean-room one-shot install (2026-08-22)
Every fix below was verified individually, but all of that testing so far
had been against `/opt/pretix` on `tijs-rnd-ptx01` after 15+ iterative
`--resume` rounds — real proof for each fix, but not proof that a **person
cloning this repo for the first time and running `install.sh` once** gets a
working result. Closed that gap directly: fresh `git clone` into an
isolated directory, `PRETIX_APP_DIR`/`COMPOSE_PROJECT_NAME` overridden so
it couldn't touch the live demo's containers, volumes, or ports, `.env`
deleted beforehand so every interactive prompt (including the ones that
take their bracketed default, like instance name) ran for real, not
pre-seeded.

Result: preflight → Docker → app directory → full interactive
configuration → PostgreSQL/Redis → image build → **the complete, real
pretix migration chain from a genuinely empty database (hundreds of
migrations, not the near-instant no-op of a re-run)** → static rebuild →
containers healthy — all completed cleanly with zero manual intervention.
It then stopped at the admin-account step and reported the exact reason
why (no real TTY in this specific non-interactive test harness) instead of
silently continuing — which is the security fix from earlier in this file
doing exactly its job, not a bug. Torn down afterward
(`docker compose down -v` + directory removal); the live demo was
confirmed unaffected throughout.

### Fixed: /static/ and /media/ both 404'd for every visitor (2026-08-22)
Found while adding demo content with a real logo upload, but affects
*every* deployment, not just uploaded files: pretix's own gunicorn process
never serves `/static/` or `/media/` (its `STATIC_ROOT` lives inside the
image, not the shared volume, and pretix's own docs expect a real web
server in front for both) — Caddy's original blanket `reverse_proxy`
meant CSS/JS/images were broken site-wide, confirmed by an actual 404 on
the presale page's own stylesheet. Fixed: the `upgrade` entrypoint action
now syncs static files onto the shared volume on every run (not just once,
so it can't go stale after a version bump), and Caddy now serves
`/static/*` and `/media/*` directly from a read-only mount of that volume.
Verified end-to-end: both paths return 200, the uploaded demo logo renders
correctly on the live public page. Full rationale in
`docs/00-architecture-decisions.md`.

### Added
- Phase 1 architecture decision report (`docs/00-architecture-decisions.md`),
  based on current official pretix and Oracle Always Free documentation.
- Docker Compose stack: `caddy`, `pretix`, `pretix-worker`, `postgres`, `redis`.
- Custom multi-arch (amd64+arm64) pretix image build
  (`docker/pretix.Dockerfile`) built from the official `pretix` PyPI package,
  pinned to `2026.7.0` — the official `pretix/standalone` image is amd64-only.
- `pretix.cfg` and `Caddyfile` config templates.
- `scripts/install.sh` — preflight, Docker install/verify, app directory,
  interactive configuration + secret generation + DNS check, PostgreSQL/
  Redis/pretix/Caddy startup, `pretix upgrade` + `createsuperuser`, HTTPS
  validation. Idempotent, offers verify/resume/reconfigure/abort on re-run.
- `scripts/backup.sh` — `pg_dump` + zstd-compressed data-volume and config
  backups under `BACKUP_DIR`, with grandfather-father-son retention
  (`BACKUP_RETENTION_DAILY/WEEKLY/MONTHLY`) that never deletes the backup
  just taken and never empties the backup directory entirely.
- `scripts/restore.sh` — restores a `backup.sh` snapshot after a typed
  `RESTORE PRETIX` confirmation; drops/recreates the database, replaces the
  data volume contents, and restores `.env`/config.
- `scripts/healthcheck.sh` — PASS/WARN/FAIL report covering Docker, all 5
  containers, PostgreSQL, Redis, HTTPS + TLS expiry, disk space, and latest
  backup age; exit code reflects worst result for cron/timer use.
- `systemd/pretix-backup.timer` (daily) and `systemd/pretix-health.timer`
  (every 15 min), targeting the scripts as staged into `/opt/pretix/scripts`
  by the installer.
- `scripts/update.sh` — shows current versions, always backs up first,
  pulls base images, rebuilds the pretix image from the currently pinned
  Dockerfile, applies `upgrade`, restarts, and finishes with
  `healthcheck.sh` (whose exit code becomes `update.sh`'s own). Never
  floats to `latest`, never touches volumes.
- `scripts/diagnostics.sh` — writes `diagnostics-<timestamp>.txt` (system,
  Docker, container, and network facts) for bug reports. Never reads
  `.env`/`pretix.cfg` values (only whether each is set), and passes
  container logs through a redaction filter (passwords/secrets/tokens/
  connection-string credentials) as defense-in-depth.
- `scripts/uninstall.sh` — requires typing `UNINSTALL PRETIX`, defaults to
  keeping all data (stops/removes containers only), requires a second
  separate `DELETE MY DATA` confirmation for a real wipe, and asks about
  backup deletion independently again after that. Never deletes anything
  silently.
- Full docs tree with real content (hosting/networking/deployment/
  operations/administration) and CI lint/validate workflow.

### Fixed (found by an actual end-to-end run, 2026-08-22)
First real run of `install.sh` against a live VM (2 CPU/4GB — the project's
stated minimum) turned up and fixed 11 real bugs, none of which `bash -n`
or `docker compose config` could have caught: unquoted `.env` values
breaking `source` on any value with a space; `cp -r` nesting instead of
overwriting on re-runs; `pretix.cfg` never rendered on the `--resume` path;
no standalone `pretix` executable in a pip install (management commands
need `python -m pretix <subcommand>`); "upgrade" isn't a real subcommand
(`migrate --noinput` + `rebuild`, different flags each); `docker compose
exec` bypasses `ENTRYPOINT` so command translation didn't apply there;
`rebuild` needs `gettext` and write access to root-owned `site-packages`;
Compose not rebuilding a changed image on resume; a bind-mounted
`pretix.cfg` unreadable by the container's non-root user (silently fell
back to `SITE_URL=http://localhost:8000`, surfacing as "Unknown host");
empty bash arrays under `set -u` breaking backup retention on the very
first backup; and a duplicated curl status code in `healthcheck.sh`.

Also fixed a genuine **security gap**: pretix's own `migrate` auto-seeds a
well-known default account (`admin@localhost` / `admin`) whenever the user
table is empty. `install.sh` previously only checked "does some staff user
exist," not whether it's this specific known-insecure default — if
`createsuperuser` is ever skipped (confirmed: it silently no-ops with no
error when stdin isn't a real TTY), the installer would continue straight
to bringing the site online with a public, working login. It now hard-fails
instead.

**Verified against a real deployment**: full install completes; organizer +
event creation via the app itself; a genuine destroy (`docker compose down
-v`, removing all volumes) followed by `restore.sh` brought everything back
— data, admin account, and all — confirmed via direct query, not just
"the script exited 0"; `healthcheck.sh` reports cleanly. Idle resource
footprint: ~885MB RAM across all 5 containers (pretix web 436MB, worker
364MB, postgres 62MB, caddy 14MB, redis 9MB) out of the 4GB minimum-spec
VM, <1% aggregate CPU at idle, image size 2.21GB, fresh volumes ~79MB
total — comfortably within the stated minimum spec at rest; not yet tested
under real ticket-sale load.

### Verified: real public-domain Let's Encrypt issuance (2026-08-22)
Second test round against `pretix.tijsterman.dev` (a real public domain),
confirming what the internal-domain test above couldn't. The test host sits
behind an existing Traefik instance that already owns the homelab's public
80/443, so this used an SNI-routed TCP passthrough on 443 (Traefik forwards
raw bytes, no TLS termination — Caddy on the target VM still does its own
real ACME) with port 80 intentionally *not* routed at all, so Caddy was
configured (locally on the test VM only, not a tracked-repo change — a
direct-internet deployment needs neither of these two overrides) to skip
HTTP-01 and use TLS-ALPN-01 instead, which only needs port 443.

Caddy's logs confirm a real production Let's Encrypt account was
registered, TLS-ALPN-01 challenges were served and validated, and a real
certificate was obtained (`issuer=Let's Encrypt CN=YE1`,
`notAfter=2026-11-20`, standard 90-day validity) — verified independently
with a plain `curl`/`openssl s_client` against the public IP with no
`-k`/insecure flag needed. The site was already being crawled by a bot
within seconds of the cert being issued, confirming genuine public
reachability, not just a successful API call.

**Also found one more bug in the process**: `render_pretix_cfg`'s own
`chown` to uid 1500 (from the earlier fix) left the file unwritable by the
installer's own user on any *subsequent* render — confirmed by an actual
"Permission denied" reconfiguring for the new domain. Fixed: render to a
temp file, then `sudo mv` into place, which works regardless of the
destination's current ownership.

### Verified: update.sh, diagnostics.sh, uninstall.sh (2026-08-22)
All three tested end-to-end against the live `pretix.tijsterman.dev`
deployment. `update.sh`: full run (backup → rebuild → migrate/rebuild →
restart) completed, `healthcheck.sh` reported all-PASS afterward including
the existing TLS cert (89 days remaining) and event data both intact.
`diagnostics.sh`: output inspected line-by-line, confirmed zero occurrences
of the real `POSTGRES_PASSWORD` value anywhere in the file. `uninstall.sh`:
confirmation-abort path, the default retain-data path (containers removed,
volumes/data kept, `install.sh --resume` brought it back with data intact),
and declining the destructive second confirmation (correctly fell back to
keeping volumes) were all exercised for real — the actual full-wipe path
was *not* run against the live demo, but exercises the same `compose down
-v` mechanism `restore.sh` already validated.

Found and fixed **one more real bug** in the process: `ask_retain_data()`
returned its answer via a `$(...)` command substitution, but also had a
bare `echo` inside it (meant only as an on-screen spacer) that leaked into
the captured value — `[ "$retain_data" = "true" ]` then never matched even
when the user answered "keep my data," silently falling through to the
destructive-wipe confirmation instead. Confirmed by an actual failed test,
not a guess; fixed by sending the spacer to stderr.

### Not yet implemented
- CI workflow for publishing the multi-arch pretix image (Dockerfile only
  builds locally/on the target host for now).
- Load/traffic testing — only idle resource usage has been measured so far.
- ARM64 testing (Raspberry Pi / Oracle Ampere A1) — every verified run
  above was AMD64 only.
- A **direct-exposure** HTTP-01 test — both real-domain and internal-domain
  runs so far went through a reverse proxy/passthrough of some kind (a
  homelab-specific constraint, not representative of a typical standalone
  self-hoster). The default, most common path — a VPS or Oracle instance
  with 80/443 directly reachable, default Caddyfile, no ALPN override —
  still hasn't been exercised end-to-end.
- `uninstall.sh`'s actual destructive full-wipe path (`DELETE MY DATA` +
  volume removal) — the confirmation gates around it are tested, the
  underlying `compose down -v` mechanism is tested (via `restore.sh`), but
  the two haven't been exercised together as `uninstall.sh` itself.
