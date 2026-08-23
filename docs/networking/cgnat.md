# CGNAT (Carrier-Grade NAT)

```
Internet
   |
   v
ISP CGNAT
   |
   v
 Router
   |
   v
 pretix
```

Some ISPs (common on mobile/some fixed residential connections) put you
behind Carrier-Grade NAT: your router's "public" IP is actually shared and
private on the ISP's side, and you don't control inbound port forwarding at
all — 80/443 forwarding at your own router won't help, because traffic
never reaches your router from the internet in the first place.

**How to tell:** compare the IP shown on your router's WAN/status page to
what an external "what's my IP" check reports. If they differ, or your
router's WAN IP is in `100.64.0.0/10`, you're likely behind CGNAT.

## Options

- Ask your ISP for a public/static IPv4 address (sometimes a paid add-on).
- Use IPv6 if your ISP provides a real routable IPv6 address to your router
  and your router/firewall permits inbound 80/443 over it — see
  [ipv6.md](ipv6.md). This works for IPv6-only clients but not IPv4-only
  visitors unless you also solve IPv4 separately.
- Move to a [paid VPS](../hosting/paid-vps.md) — the straightforward fix
  when CGNAT makes self-hosting impractical.

This project does not implement a reverse-tunnel/relay as a default
architecture — it adds a dependency the organisation doesn't own or
control, which conflicts with this kit's ownership model. If self-hosting
is too complicated because of ISP restrictions, a VPS is the recommended
path, not a tunnel.
