# Updates

```bash
cd /opt/pretix && ./scripts/update.sh
```

Bump the pinned version first — in `docker/pretix.Dockerfile`
(`PRETIX_VERSION` build arg) and/or the base image tags in
`docker-compose.yml` — then run it. `update.sh` never floats to `latest`
and never bumps a version on its own; it applies whatever's currently
pinned in those two files.

What it does, in order: shows current image versions, takes a fresh backup
(via `backup.sh` — always, unconditionally, before touching anything),
pulls the base images (postgres/redis/caddy), rebuilds the pretix image
from the current Dockerfile, runs `docker compose run --rm pretix upgrade`
(our entrypoint's `upgrade` argument — `migrate --noinput` then `rebuild`;
not a real pretix CLI command, see
[../00-architecture-decisions.md](../00-architecture-decisions.md)),
restarts everything, and finishes by running `./scripts/healthcheck.sh` —
its exit code becomes `update.sh`'s own exit code, so a failed update
doesn't silently report success.

Volumes are never deleted during an update. Verified end-to-end
(2026-08-22) against a live deployment: backup taken, image rebuilt,
services restarted, all health checks passed afterward including the
existing TLS certificate and event data — see `CHANGELOG.md`.
