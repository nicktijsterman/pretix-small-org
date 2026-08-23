# Backups

`./scripts/backup.sh` produces a timestamped backup under `BACKUP_DIR`
(default `/opt/pretix/backups`):

```
backups/
└── 2026-08-22T100000Z/
    ├── postgres.sql.gz     # pg_dump, not a raw data-directory copy
    ├── pretix-data.tar.zst # /data volume: uploaded files, invoices, etc.
    ├── config.tar.zst      # .env, pretix.cfg, Caddyfile
    └── manifest.txt
```

Retention is controlled by `BACKUP_RETENTION_DAILY/WEEKLY/MONTHLY` in
`.env` (defaults 7/4/3) and is predictable — it will not silently delete a
backup outside that policy, and warns if disk space looks insufficient for
the next run.

## Local backups are not disaster recovery

A backup stored on the same disk as pretix survives nothing but accidental
deletion. Copy backups off the server to storage you independently own —
OCI Object Storage, S3-compatible storage, Backblaze B2, or similar — and
encrypt them in transit/at rest using an established tool (e.g. `age` or
GPG), not a custom scheme. See [disaster-recovery.md](disaster-recovery.md).

## Automatic backups

`install.sh` installs and enables `pretix-backup.timer` automatically (daily
by default, configurable) — nothing to set up by hand. See
[../deployment/updates.md](../deployment/updates.md) for how this fits into
the update flow, which also takes a backup before every upgrade.

A backup system isn't complete until you've actually restored from it —
see [restore.md](restore.md).
