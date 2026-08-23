# Hosting: Self-hosted hardware

Runs on a Raspberry Pi, mini PC, NUC, old desktop, or old laptop — anything
that can stay powered on and reach the internet reliably.

## Requirements

```
64-bit OS only (no 32-bit ARM)
2+ CPU cores, 4GB+ RAM
SSD/NVMe strongly preferred over microSD for the PostgreSQL volume
Wired Ethernet preferred over Wi-Fi
```

## Hardware notes

- **Raspberry Pi:** Pi 4 or 5, 4GB+ RAM, 64-bit Raspberry Pi OS or Ubuntu
  Server. Boot from and store data on a USB SSD or NVMe hat rather than the
  microSD card — PostgreSQL does a lot of small writes that wear SD cards
  and are slow on them.
- **Old PC/laptop:** an old i5 with 8GB RAM and an SSD is plenty. Prefer a
  desktop/mini-PC over a laptop where you have the choice — laptops need
  extra configuration (see below) and battery degradation is one more
  failure mode.
- For laptops: disable sleep and hibernation, set lid-close behaviour to
  "do nothing," and enable automatic power-on after power loss in BIOS if
  supported.
- Use a UPS if you can — a Pi + SSD + small UPS is a genuinely viable setup.

## Network

Your server needs a **stable LAN IP** — set a DHCP reservation for it in
your router (e.g. `pretix-server -> 192.168.1.50`) before forwarding ports,
otherwise a router reboot can silently break inbound traffic when the
device gets a different address.

Only forward:

```
WAN TCP 80  -> <server-lan-ip>:80
WAN TCP 443 -> <server-lan-ip>:443
```

Never forward 5432 (PostgreSQL), 6379 (Redis), or the Docker API — the
Compose stack doesn't expose them on the host at all, so there's nothing to
forward. Don't put the server in your router's DMZ.

See [../networking/port-forwarding.md](../networking/port-forwarding.md),
[dynamic-ip.md](../networking/dynamic-ip.md),
[cgnat.md](../networking/cgnat.md), and [ipv6.md](../networking/ipv6.md) —
residential ISPs vary a lot here and one of these usually applies to you.

## Reliability expectations

Residential self-hosting means your ISP outage, your router reboot, your
power cut, and your Wi-Fi flakiness are now pretix's downtime too. That's a
reasonable tradeoff for a small event with a tolerant audience; it is not
appropriate if downtime during ticket sales would be a real problem — use a
[paid VPS](paid-vps.md) for that.

## Setup steps

1. Install a 64-bit OS, set a static DHCP reservation, forward 80/443 as
   above.
2. Point your domain's DNS at your home's public IP (or set up Dynamic DNS
   if it's not static — see [dynamic-ip.md](../networking/dynamic-ip.md)).
3. Clone this repository and run the installer:
   ```bash
   git clone https://github.com/nicktijsterman/pretix-small-org.git
   cd pretix-small-org
   ./scripts/install.sh
   ```
4. Test from **outside your LAN** (e.g. phone on mobile data, Wi-Fi off) —
   some routers don't support NAT hairpin/loopback, so it can work
   externally but fail from inside your own network. See
   [../networking/dns.md](../networking/dns.md#hairpin-nat).
