# Getting started

## 1. Choose your hosting

```
Do you already have suitable always-on hardware?
        |
       YES
        |
        v
Can your ISP accept inbound connections (no CGNAT, can forward 80/443)?
        |
     +--+--+
    YES    NO
     |      |
     v      v
Self-host  Paid VPS
     |
     v
Need predictable uptime?
     |
   YES --> Paid VPS
     |
    NO --> Self-host is fine

No hardware?
     |
     v
Need it free, and okay with Oracle's non-SLA Always Free terms?
     |
   YES --> Oracle Cloud Always Free
     |
    NO --> Paid VPS
```

Guides: [Oracle Free](hosting/oracle-free.md) ·
[Paid VPS](hosting/paid-vps.md) · [Self-hosted](hosting/self-hosted.md).

## 2. Prerequisites before running the installer

1. **A server**, reachable on the public internet on TCP 80 and 443, per the
   hosting guide you picked.
2. **A domain name** whose DNS A/AAAA record points at that server's public
   IP. See [docs/networking/dns.md](networking/dns.md). If you're behind a
   router (self-hosted path), see
   [port-forwarding](networking/port-forwarding.md),
   [dynamic IP](networking/dynamic-ip.md), and
   [CGNAT](networking/cgnat.md) first.
3. **An SMTP account** from a transactional email provider (Brevo, Postmark,
   Mailgun, Amazon SES, ...). pretix cannot send confirmation or ticket
   emails without one — this project does not operate SMTP for you. See
   [deployment/configuration.md](deployment/configuration.md).

## 3. Run the installer

```bash
git clone https://github.com/nicktijsterman/pretix-small-org.git
cd pretix-small-org
./scripts/install.sh
```

It will ask for your domain, admin email, timezone, currency, and SMTP
details, generate secrets, bring up PostgreSQL/Redis/pretix/Caddy in order,
run pretix's migrations, prompt you (directly, not through this installer)
to set your own admin password, and report the URLs when done. Re-running it
is safe — see [deployment/installation.md](deployment/installation.md).

If DNS isn't pointing at the server yet, the installer will tell you and
stop rather than retrying blindly:

```bash
./scripts/install.sh --resume
```

## 4. After install

- [Create a backup](operations/backups.md) and
  [test a restore](operations/restore.md) before you rely on this for a
  real event.
- Set up [external monitoring](operations/monitoring.md) — don't rely only
  on checks running on the same machine.
- Read [security.md](administration/security.md) and
  [gdpr.md](administration/gdpr.md) — both remain your responsibility as the
  operator.
