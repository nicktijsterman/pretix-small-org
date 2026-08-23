# Pretix Small Organisation

A self-hosted [pretix](https://pretix.eu) deployment kit for small organisations.

You own the server.
You own the domain.
You own the data.

We provide the deployment recipe.

This is **not** free pretix hosting. It is a deployment kit that lets you run
your own pretix instance, on infrastructure you control, using an
identical Docker Compose stack regardless of where that infrastructure lives.

Built for student associations, university organisations, clubs, small
non-profits, volunteer groups, and small event organisers running occasional
events of roughly 20–500 attendees. It is **not** built for major concerts,
high-volume commercial ticketing, or anything that needs an SLA — for that,
use a properly managed VPS or [hosted pretix](https://pretix.eu/about/en/pretix-hosted).

## Choose your hosting

| | Cost | Best for |
|---|---|---|
| **Oracle Cloud Always Free** | Free | No spare hardware, comfortable with cloud accounts, can tolerate Oracle's non-SLA free tier |
| **Paid VPS** | ~€5–10/mo | Predictable uptime without owning hardware |
| **Self-hosted hardware** | One-time | You already have an always-on Pi/mini-PC/desktop and inbound-capable internet |

See the [hosting decision guide](docs/02-getting-started.md) to pick one, then
the matching guide: [Oracle Free](docs/hosting/oracle-free.md) ·
[Paid VPS](docs/hosting/paid-vps.md) · [Self-hosted](docs/hosting/self-hosted.md).

All three run the exact same Docker Compose stack — only the infrastructure
setup around it differs.

## Ownership model

**The organisation owns:** cloud/VPS account, physical hardware, router,
domain, DNS, SMTP account, payment provider, pretix account, database,
personal data, backups.

**This project provides:** Docker Compose configuration, installer, backup
and restore scripts, health checks, diagnostics, documentation, and optional
paid consulting.

The maintainer has **zero default access** — no cloud credentials, no DNS
credentials, no SMTP credentials, no payment credentials, no pretix admin
credentials, no SSH access, no database access, no customer data. See
[SECURITY.md](SECURITY.md) and [docs/administration/consulting.md](docs/administration/consulting.md).

## Quick start

```bash
git clone https://github.com/nicktijsterman/pretix-small-org.git
cd pretix-small-org
./scripts/install.sh
```

Before running it, you need:

1. A server (Oracle Free / VPS / your own hardware) — see hosting guides above.
2. A domain name pointing at that server's public IP — see [docs/networking/dns.md](docs/networking/dns.md).
3. An SMTP account from a transactional email provider (Brevo, Postmark,
   Mailgun, SES, ...) — pretix will not send confirmation emails without one.
   See [docs/deployment/configuration.md](docs/deployment/configuration.md).

The installer will not touch your router, DNS provider, or cloud account. It
tells you exactly what to configure and waits for you to do it.

## Architecture

```
Internet → Caddy (TLS, :80/:443 only) → pretix (web + worker) → PostgreSQL
                                                                → Redis
```

Five containers, one Docker Compose file, one server. No Kubernetes, no
central database, no central auth, no phone-home telemetry. See
[docs/00-architecture-decisions.md](docs/00-architecture-decisions.md) for the
full design report, including why this project builds its own multi-arch
pretix image instead of using the official (amd64-only) one.

## Status

**All scripts are built, and a fresh `git clone` + one run of
`./scripts/install.sh` is verified to work end to end** — including,
specifically, a genuine clean-room run (isolated from all prior state, DNS
and prompts included) from a completely empty database through hundreds
of real migrations to healthy containers, with zero manual intervention.
See [CHANGELOG.md](CHANGELOG.md) for exactly what that run covered and
what it doesn't (the admin-account prompt needs a real terminal, which a
one-off automated test harness doesn't have — that's the one step you
still do yourself, by design, so your password is never seen by this
installer or by us).

`install.sh`, `backup.sh`, `restore.sh`, `healthcheck.sh`, `update.sh`,
`diagnostics.sh`, `uninstall.sh`, and the full docs tree are all in place.
**As of 2026-08-22, `install.sh` also installs and enables all three
systemd timers itself** (backup, health check, and pretix's own periodic
`cron` task) — this was found missing during a post-install audit of the
live demo (surfaced by pretix's own admin panel warning that its cronjob
component wasn't running) and fixed the same day; note the clean-room
one-shot run described above predates this specific addition, though it's
a small, low-risk, independently-verified append to the same install flow.
Also verified against a live public deployment (`pretix.tijsterman.dev`):
a genuine destroy-and-restore with data confirmed intact, a real Let's
Encrypt certificate independently confirmed trusted (no `-k`/insecure flag
needed), an update cycle with the site and its cert surviving intact, and
diagnostics output checked to contain zero
secret values. 15 real bugs and one security gap were found and fixed
along the way, every one of them by actually running the thing, not by
inspection — see CHANGELOG for the specifics.

**Still open, none of them blocking a normal install:** the CI image
publish workflow (the Dockerfile builds locally on the target host for
now, which works fine, just costs a few extra minutes on first install),
ARM64 testing (every verified run above was AMD64; the design is
architecture-agnostic pip wheels, but it hasn't been run on real ARM64
hardware yet), load testing beyond idle footprint, a *direct-exposure*
HTTP-01 test (every round so far went through a homelab-specific
reverse-proxy passthrough — the more typical straight-to-a-VPS path with
80/443 directly open is architecturally simpler than what's been tested,
not harder, but hasn't been run for real), and `uninstall.sh`'s actual
destructive full-wipe path specifically (its confirmation gates are
tested; the underlying volume-removal mechanism is tested via
`restore.sh`; the two haven't been exercised together).

## Documentation

- [Overview](docs/01-overview.md) · [Getting started](docs/02-getting-started.md)
- Hosting: [Oracle Free](docs/hosting/oracle-free.md) · [Paid VPS](docs/hosting/paid-vps.md) · [Self-hosted](docs/hosting/self-hosted.md)
- Networking: [DNS](docs/networking/dns.md) · [Port forwarding](docs/networking/port-forwarding.md) · [Dynamic IP](docs/networking/dynamic-ip.md) · [CGNAT](docs/networking/cgnat.md) · [IPv6](docs/networking/ipv6.md)
- Operations: [Backups](docs/operations/backups.md) · [Restore](docs/operations/restore.md) · [Monitoring](docs/operations/monitoring.md) · [Disaster recovery](docs/operations/disaster-recovery.md)
- Administration: [Security](docs/administration/security.md) · [GDPR](docs/administration/gdpr.md) · [Consulting](docs/administration/consulting.md)

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Bug reports and security issues: see
[SECURITY.md](SECURITY.md). Support expectations: see [SUPPORT.md](SUPPORT.md).

## License

[MIT](LICENSE) for this deployment kit. pretix itself is Apache-2.0 licensed
by rami.io GmbH and is not modified or redistributed by this project.
