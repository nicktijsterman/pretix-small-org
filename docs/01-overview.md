# Overview

Pretix Small Organisation is a Docker Compose deployment kit for
[pretix](https://pretix.eu), aimed at small organisations that want to run
their own ticketing instance rather than pay for hosted pretix or build a
one-off setup from scattered tutorials.

## What it is

- A Docker Compose stack: Caddy, pretix (web + worker), PostgreSQL, Redis.
- An installer that turns a bare Linux server into a running, HTTPS pretix
  instance.
- Backup, restore, health-check, and diagnostic scripts.
- Documentation for three hosting models that all run the identical stack.

## What it is not

- Not a hosted pretix service — nobody but you operates your instance.
- Not a fork of pretix — it builds a container image from the official
  `pretix` PyPI package and otherwise treats pretix as an unmodified
  dependency (see [00-architecture-decisions.md](00-architecture-decisions.md)).
- Not built for high-volume commercial ticketing or SLA-bound events.

## Architecture at a glance

```
Internet → Caddy (:80/:443 only) → pretix (web)  ─┐
                                  → pretix-worker ─┼→ PostgreSQL
                                                    └→ Redis
```

Only Caddy publishes host ports. PostgreSQL and Redis are never exposed
outside the internal Docker network. See
[00-architecture-decisions.md](00-architecture-decisions.md) for the full
design report and the current pretix/Oracle facts it's based on.

## Next step

[Getting started](02-getting-started.md) walks through choosing a hosting
model and the prerequisites before running `./scripts/install.sh`.
