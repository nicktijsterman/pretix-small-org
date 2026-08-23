# Security

## What this kit does by default

- Only Caddy publishes host ports (80/443). PostgreSQL, Redis, and the
  Docker API are never exposed to the host or the internet.
- Secrets (`PRETIX_SECRET_KEY`, `POSTGRES_PASSWORD`) are generated with
  `openssl rand`, written to `.env` at mode 600, and never printed or
  logged by the installer.
- Your pretix admin password is typed directly into `pretix
  createsuperuser`'s own prompt — the installer never sees or stores it.
- `pretix-worker` and `pretix` run as a fixed non-root UID inside their
  container (see `docker/pretix.Dockerfile`).

## What remains your responsibility

- SSH keys instead of passwords, no root SSH login, a host firewall
  allowing only SSH/HTTP/HTTPS.
- Keeping the host OS and Docker patched.
- Reviewing who has SSH/sudo access to the server.
- Testing your backups and restores (see
  [../operations/restore.md](../operations/restore.md)).
- Your SMTP and payment provider account security — outside this project's
  scope entirely.

This project does not claim to provide a security guarantee, and does not
add security tooling beyond what a single-server appliance needs. See
[../../SECURITY.md](../../SECURITY.md) for vulnerability reporting.

## Two banners you'll see in the admin panel

These are pretix's own, not something this kit adds or controls:

- **"pretix automatically checks for updates in the background..."** — an
  anonymous phone-home to pretix's own update-check servers, on by
  default since pretix 1.2.0. Click it to disable it or set a
  notification email, if you'd rather not have it on. Your call, not
  this kit's — it's a legitimate privacy/policy choice for your
  organisation to make.
- **License compliance check** — a standard link pretix shows every
  self-hosted install, checking your usage against pretix's own license
  terms. Nothing this project needs to act on.

If you ever see **"the cronjob component of pretix was not executed in
the last hours"**, that one *is* worth checking — see
[../operations/monitoring.md](../operations/monitoring.md#pretixs-own-cronjob-not-executed-warning).
