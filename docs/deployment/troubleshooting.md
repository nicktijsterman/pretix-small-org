# Troubleshooting

Start with:

```bash
cd /opt/pretix
docker compose ps
docker compose logs --tail=100 <service>
./scripts/healthcheck.sh
```

## Common issues

**Caddy can't get a certificate** — usually DNS not pointing at this server
yet, or 80/443 not actually reaching it (check the hosting doc's
port-forwarding/security-group section). `docker compose logs caddy` will
show the ACME error.

**`pretix` container unhealthy** — check `docker compose logs pretix`; most
often a `pretix.cfg` value is wrong (re-run install with reconfigure) or
PostgreSQL/Redis weren't healthy yet when it started (`depends_on` with
health conditions should prevent this, but check
`docker compose logs postgres redis` too).

**DNS looks right but the domain doesn't load from inside your own
network** — see [hairpin NAT](../networking/dns.md#hairpin-nat), test from
outside instead.

**Emails not arriving** — check SPF/DKIM on your sending domain and your
SMTP provider's own delivery logs; see
[configuration.md](configuration.md#smtp).

For anything else, `./scripts/diagnostics.sh` produces a redacted system
report (`diagnostics-<timestamp>.txt` in the current directory) to attach
to an issue — review it yourself first; it's built to avoid secrets by
design (never reads `.env`/`pretix.cfg` values, only whether each is set,
and passes container logs through a redaction filter), but "built to avoid"
isn't the same as "guaranteed," so check before sharing.
