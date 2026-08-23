# Monitoring

`./scripts/healthcheck.sh` checks Docker, all five containers, PostgreSQL,
Redis, pretix's own `/healthcheck/` endpoint, HTTPS/TLS, disk space, and
the age of the latest backup, reporting PASS/WARN/FAIL per item. Its exit
code reflects the worst result (0/1/2). `install.sh` installs and enables
`pretix-health.timer` automatically, running it every 15 minutes.

This project deliberately does not require Prometheus/Grafana — that's more
than a single-server appliance needs by default.

## pretix's own "cronjob not executed" warning

`install.sh` also installs and enables `pretix-cron.timer`, running
`docker compose run --rm pretix cron` every 15/45 minutes past the hour —
pretix's own periodic housekeeping (expiring unpaid orders, scheduled
emails, webhook retries). If you ever see pretix's admin panel warn that
"the cronjob component was not executed in the last hours," check this
timer first: `systemctl status pretix-cron.timer` and
`systemctl list-timers pretix-cron.timer`. A missing/disabled timer here —
found and fixed 2026-08-22, see `CHANGELOG.md` — was the actual cause the
one time this was seen for real.

## External monitoring

A health check running only on the same machine can't tell you the machine
itself is down. Point an external monitor at
`https://your-domain/healthcheck/` too — e.g. UptimeRobot, Better Stack, or
a self-hosted Uptime Kuma elsewhere. This project doesn't run that
monitoring for you; it's one more thing you own, by design (see the
ownership model in the root [README.md](../../README.md)).
