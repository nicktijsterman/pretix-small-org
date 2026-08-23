# Restore

`./scripts/restore.sh` requires you to type `RESTORE PRETIX` to confirm,
since it can overwrite existing data. Point it at a backup directory
produced by `backup.sh`:

```bash
./scripts/restore.sh /opt/pretix/backups/20260822T100000Z
```

It restores the PostgreSQL dump, the `/data` volume contents, and
configuration, then brings the stack back up and reports where to check
next (`./scripts/healthcheck.sh`).

**Test this before you need it.** A backup you have never restored is not a
backup you can trust for a real event. Verified end-to-end (2026-08-22):
created a test event, backed up, genuinely destroyed the deployment
(`docker compose down -v` — all volumes gone), restored, and confirmed the
event was back via a direct database query, not just a successful exit
code. See [disaster-recovery.md](disaster-recovery.md) for the full
from-scratch recovery procedure.
