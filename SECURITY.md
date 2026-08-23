# Security

## Reporting a vulnerability

Please open a private security advisory on this repository, or contact the
maintainer directly rather than filing a public issue, if you find a
vulnerability in the deployment kit itself (installer, scripts, container
image build, Compose stack configuration).

For vulnerabilities in pretix itself, report to the pretix project per their
own security policy — this project does not fork or modify pretix.

## What this project does and does not secure

This project provides deployment tooling. It does **not** operate your
infrastructure and has no default access to it (see the Ownership model in
[README.md](README.md)). The organisation running a deployment is responsible
for:

- keeping the host OS and Docker patched
- rotating credentials in their own `.env`
- their own SSH/firewall configuration
- testing their own backups and restores
- their own SMTP and payment provider account security

## Scope

In scope: the Dockerfile/image build, `docker-compose.yml`, config templates,
and the shell scripts under `scripts/` and `systemd/`.

Out of scope: pretix application code, third-party services (Oracle, VPS
providers, SMTP providers, payment providers) the organisation chooses to use.
