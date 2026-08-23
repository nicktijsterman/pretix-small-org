# Dynamic public IP

Many residential ISP connections get a public IP that changes periodically.
If yours does, and DNS doesn't follow it, your instance becomes
unreachable until you notice and update the DNS record.

```
tickets.example.org
        |
        v
   public IP (changes)
        |
        v
     router
        |
        v
     pretix
```

Options, in order of preference:

1. **Ask your ISP for a static IP** — often a small monthly add-on, and the
   most reliable fix.
2. **Dynamic DNS (DDNS)** — a client on your router or server updates your
   DNS record automatically when your IP changes. Many DNS providers offer
   a DDNS API; pick one you trust and configure it yourself. This project
   does not require or integrate a specific DDNS provider, and the
   installer does not manage DDNS accounts for you.
3. If neither is workable, use a [paid VPS](../hosting/paid-vps.md) instead
   — it has a stable IP by default.
