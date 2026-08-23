# IPv6

If your ISP and router provide a real, routable IPv6 address, it can let
you accept inbound connections directly even behind [CGNAT](cgnat.md) on
IPv4 — but it comes with its own requirements, not automatic security:

- Your router/firewall must explicitly permit inbound TCP 80/443 over
  IPv6 — IPv6 does not imply "no firewall needed."
- Your DNS needs a correct **AAAA** record pointing at the server's IPv6
  address, alongside (not instead of) an A record for IPv4 visitors — see
  [dns.md](dns.md).
- The address should be stable enough for the deployment — check whether
  your ISP/router gives a static IPv6 prefix or a rotating one (IPv6
  privacy extensions on the host itself can also rotate the address; use a
  static/DHCPv6-reserved address for the server, not a privacy-extension
  address).

IPv6 reachability does not replace testing from outside your network — do
the same external check described in [dns.md](dns.md#hairpin-nat).
