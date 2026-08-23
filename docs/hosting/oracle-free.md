# Hosting: Oracle Cloud Always Free

## Current limits (checked 2026-08-22 against Oracle's own docs)

- **Ampere A1 (ARM) compute: 2 OCPUs / 12 GB RAM total**, shape
  `VM.Standard.A1.Flex` — usable as one VM, or split across up to two
  instances. This is comfortably above this kit's minimum (2 CPU / 4GB) and
  matches the recommended tier.
  - Note: this was **4 OCPUs / 24 GB until mid-2026**, when Oracle halved it
    without a public changelog entry. If you see older tutorials citing
    4/24, they're out of date. Oracle can change Always Free terms again —
    treat this as informative, not contractual.
- An AMD shape (`VM.Standard.E2.1.Micro`, 1/8 OCPU + 1 GB RAM, up to 2
  instances) also exists in Always Free but is too small to run this stack
  and is not recommended.
- **Storage:** 200 GB combined boot+block volume allotment (50 GB default
  boot volume, 47 GB minimum).
- **Egress:** 10 TB/month outbound.
- Source: <https://docs.oracle.com/en-us/iaas/Content/FreeTier/freetier_topic-Always_Free_Resources.htm>

**Always Free is not an SLA.** Capacity for new Ampere A1 instances can be
temporarily unavailable in a region. Terms and resource amounts can change,
as they did in 2026. Plan accordingly — if your organisation needs
predictable availability, use a [paid VPS](paid-vps.md) instead.

## Idle reclamation

Oracle may reclaim an Always Free instance if, over a trailing 7-day window,
**all** of these hold: CPU (95th percentile) < 20%, network utilization <
20%, and (for A1 shapes) memory utilization < 20%.

This project does **not** run artificial load to dodge that policy — normal
pretix traffic plus the legitimate scheduled backup/health-check timers this
kit installs are the only load it generates. An organisation actually
selling tickets is very unlikely to ever look idle by this definition; an
instance sitting completely unused between events might. That's an
intentional tradeoff of the free tier, not a bug to work around.

## Setup steps

1. Create an Oracle Cloud account (requires a credit card for identity
   verification even for Always Free — you will not be charged for
   Always Free resources).
2. Create a Compute instance using shape `VM.Standard.A1.Flex`, image
   **Ubuntu 24.04 (ARM64/aarch64)**, with 2 OCPUs / 12 GB RAM (or your full
   Always Free allotment).
3. Add your SSH public key during instance creation.
4. In the instance's VCN/subnet security list (or attach a Network Security
   Group), allow inbound TCP 22 (SSH, ideally restricted to your IP), 80,
   and 443 from `0.0.0.0/0`. Oracle's cloud firewall is separate from the
   instance's own `iptables`/`ufw` — both must allow 80/443, or the
   installer's HTTPS validation stage will fail.
5. Note the instance's public IPv4 address.
6. At your domain registrar/DNS provider, point your domain's A record at
   that public IP. See [../networking/dns.md](../networking/dns.md).
7. SSH into the instance:
   ```bash
   ssh ubuntu@<public-ip>
   ```
8. Clone this repository and run the installer:
   ```bash
   git clone https://github.com/nicktijsterman/pretix-small-org.git
   cd pretix-small-org
   ./scripts/install.sh
   ```

The installer detects `aarch64` and uses the arm64 build of the pretix
image automatically (see
[../00-architecture-decisions.md](../00-architecture-decisions.md) for why a
custom multi-arch image is needed here — the official pretix image is
amd64-only).

## What this project does not do for you

It does not create the Oracle account, does not request or store Oracle API
credentials, and does not automate any part of Oracle account/instance
creation. You remain the owner of the Oracle account and everything in it.
