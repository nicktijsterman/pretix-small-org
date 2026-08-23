# Contributing

Issues and PRs welcome. A few things that keep this project coherent with its
own design goals:

- **No new hard dependencies on centralised infrastructure.** Nothing that
  requires talking to a maintainer-run service, database, or auth provider.
- **Keep it a single-server appliance.** No Kubernetes, Helm, or service-mesh
  additions. Terraform/Ansible may be *documented* as optional alternatives
  but must never become required.
- **Shell scripts:** `#!/usr/bin/env bash` + `set -Eeuo pipefail`, pass
  ShellCheck, quote variables, no `eval`, no `curl | bash`.
- **Docs conflicts with upstream pretix/Oracle docs:** upstream wins. If you
  find this repo's docs or `docker/pretix.Dockerfile` pinning has drifted from
  current official pretix requirements, that's a bug — open an issue or PR
  with the source link.
- **Don't add telemetry, phone-home, or update-check network calls** to the
  installer or scripts.

Run before submitting:

```bash
shellcheck scripts/*.sh
docker compose config -q
```
