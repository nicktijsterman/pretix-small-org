# Port forwarding

Only relevant for [self-hosted](../hosting/self-hosted.md) deployments
behind a home router — cloud/VPS instances use a security-group/firewall
console instead (see their hosting doc).

```
WAN TCP 80  -> <server-lan-ip>:80
WAN TCP 443 -> <server-lan-ip>:443
```

Do not forward:

- TCP 5432 (PostgreSQL)
- TCP 6379 (Redis)
- Docker's API/socket
- SSH (22), unless you specifically need remote SSH access — prefer
  LAN-only SSH or a VPN

Do not put the server in your router's DMZ.

The server's LAN IP must stay stable — set a DHCP reservation for it before
configuring the forward, or a router reboot can hand it a different
address and silently break inbound traffic.

This installer never touches your router. It tells you the server's LAN
IP and the exact rules to add; you configure them yourself.
