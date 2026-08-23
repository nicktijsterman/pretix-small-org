# Disaster recovery

Recovering from complete loss of the server (hardware failure, cloud
account issue, whatever):

```
New server
    |
    v
Install Docker (or let ./scripts/install.sh do it)
    |
    v
Clone this repository
    |
    v
Restore configuration (.env, pretix.cfg) from your off-server backup
    |
    v
Restore PostgreSQL (pg_restore from postgres.sql.gz)
    |
    v
Restore pretix data volume (pretix-data.tar.zst)
    |
    v
Point DNS at the new server's IP
    |
    v
Start services (docker compose up -d)
    |
    v
./scripts/healthcheck.sh
```

This only works if your backups live somewhere other than the server that
just died — see [backups.md](backups.md#local-backups-are-not-disaster-recovery).
It's worth doing this drill once on a spare/test machine before you need it
for real, so the first time isn't during an actual outage.
