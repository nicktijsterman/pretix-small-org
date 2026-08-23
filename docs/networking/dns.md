# DNS

Point your domain at your server's public IP before running the installer —
Caddy needs this to succeed at issuing a Let's Encrypt certificate.

```
DNS
 |
 v
public IP
 |
 v
router/firewall
 |
 v
80/443
 |
 v
Caddy -> pretix
```

- **A record** (IPv4): `tickets.example.org -> 203.0.113.10`
- **AAAA record** (IPv6, optional, see [ipv6.md](ipv6.md)):
  `tickets.example.org -> 2001:db8::10`

DNS propagation can take minutes to hours depending on your provider and
previous TTL. `./scripts/install.sh` checks resolution and warns (rather
than blindly retrying) if it doesn't match your server's public IP yet —
fix DNS and rerun with `./scripts/install.sh --resume`.

## Hairpin NAT

A domain can work when accessed from outside your network but fail from
inside it, if your router doesn't support NAT hairpin/loopback (common on
consumer routers). This only affects testing from your own LAN — external
visitors are unaffected. Always do your final test from outside your
network, e.g. a phone with Wi-Fi off, on mobile data.
