# Installation

`./scripts/install.sh` runs these stages in order: preflight (OS/arch/
resources/connectivity checks) → Docker install/verify → application
directory (`/opt/pretix` by default) → configuration (prompts, secret
generation, renders `pretix.cfg`/`Caddyfile`, checks DNS) → PostgreSQL →
Redis → pretix (migrations, then prompts you directly for your admin
password) → Caddy → validation → summary.

It is safe to re-run. If it detects an existing installation it offers:
verify only, resume from current state, reconfigure (keep secrets, re-ask
the rest), or abort. It never runs `docker compose down -v` and never
deletes volumes on its own.

Full stage-by-stage design: [../00-architecture-decisions.md](../00-architecture-decisions.md).
Prerequisites and the quick path: [../02-getting-started.md](../02-getting-started.md).

## Uninstalling

`./scripts/uninstall.sh` requires typing `UNINSTALL PRETIX` to proceed at
all, then defaults to keeping your data (database, uploads, backups) —
containers are stopped and removed, but nothing is deleted, and
`./scripts/install.sh --resume` brings it back against the same data. A
full data wipe requires a second, separate typed confirmation
(`DELETE MY DATA`), and backup deletion is asked about independently again
after that — nothing is ever deleted silently.
