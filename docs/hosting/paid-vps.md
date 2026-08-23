# Hosting: Paid VPS

Any VPS provider works — this project does not hard-code one. Pick one you
trust and can afford.

## Requirements

```
Linux (Ubuntu 24.04 LTS recommended, Debian 12+ supported)
AMD64 or ARM64
2+ CPU cores
4+ GB RAM recommended
20+ GB storage
Public IPv4 (or IPv6 with a route in, see ../networking/ipv6.md)
Inbound TCP 80 and 443 open
```

Choose a paid VPS over Oracle Always Free when uptime matters, Oracle
capacity is inconvenient in your region, your residential connection isn't
suitable for self-hosting, or you want infrastructure whose terms won't
change under you.

## Setup steps

1. Provision a VM matching the requirements above, with SSH key access.
2. Point your domain's DNS A/AAAA record at the VM's public IP — see
   [../networking/dns.md](../networking/dns.md).
3. Ensure the provider's firewall/security-group (if any, separate from the
   VM's own firewall) allows inbound 22, 80, 443.
4. SSH in, clone this repository, and run the installer:
   ```bash
   git clone https://github.com/nicktijsterman/pretix-small-org.git
   cd pretix-small-org
   ./scripts/install.sh
   ```

The same Docker Compose stack runs unmodified regardless of provider — only
this document differs from [oracle-free.md](oracle-free.md) or
[self-hosted.md](self-hosted.md).
