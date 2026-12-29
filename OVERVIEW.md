# Project Overview

## What This Project Does

This project is a self-hosted, containerized email server stack designed to run on a Linux/Ubuntu VPS using Docker Compose. It provides full email sending, receiving, webmail access, and multi-domain user/quota administration without relying on third-party hosted mail providers.

Specifically, the stack combines:

- **PostgreSQL (`postgres:15-alpine`)**: Stores virtual domains, aliases, admin accounts (`admin`, `domain_admins`), and member mailboxes (`mailbox` with per-user `quota` and `SHA512-CRYPT` passwords), plus Roundcube's database (`roundcube`).
- **Postfix**: Handles SMTP mail transport (`25`, `465`, `587`) using PostgreSQL virtual domain/mailbox/alias lookups, Dovecot SASL authentication, LMTP delivery, and OpenDKIM milter signing.
- **Dovecot**: Serves IMAP/IMAPS (`143`, `993`), POP3/POP3S (`110`, `995`), and internal LMTP (`24`), authenticates users against PostgreSQL, enforces per-mailbox storage quotas, and stores messages in Maildir format (`/var/mail/vmail/%d/%n/Maildir`).
- **OpenDKIM**: Signs outbound messages with a 2048-bit RSA DKIM keypair and verifies inbound DKIM signatures via Postfix's milter interface (`8891`).
- **PostfixAdmin**: Provides a web admin panel (`admin.<domain>`) to create domains, domain admins, member mailboxes, aliases, and per-mailbox storage allocations.
- **Roundcube**: Provides a webmail interface (`mail.<domain>`) for members to read, send, and organize email (`Drafts`, `Junk`, `Sent`, `Trash`) with live storage quota display.
- **Nginx**: Terminates HTTPS/TLS via Let's Encrypt (Certbot) and reverse-proxies traffic to Roundcube and PostfixAdmin.

---

## Benefits

- **Full data ownership & privacy**: All emails, user credentials, and databases reside on your own VPS volumes (`postgres_data`, `maildata`) rather than a third-party SaaS inbox.
- **Predictable cost**: No per-user monthly licensing fees (e.g., Google Workspace or Microsoft 365); adding members only consumes your VPS disk and bandwidth.
- **Multi-domain & multi-role administration**: Supports multiple domains (`domain`), superadmins (`admin.superadmin`), per-domain admins (`domain_admins`), aliases (`alias`), and per-member storage quotas (`mailbox.quota`).
- **Portable & reproducible**: Defining the stack in Docker Compose isolates dependencies and simplifies migrating or backing up volumes across servers.
- **Standard protocols**: Works with both webmail (Roundcube) and standard desktop/mobile mail clients over IMAP/POP3/SMTP.

---

## Pros

- **Clean separation of concerns**: Mail transport (Postfix), mail access/storage (Dovecot), database (PostgreSQL), admin UI (PostfixAdmin), webmail (Roundcube), and reverse proxy (Nginx) run as separate services.
- **PostgreSQL-backed virtual users**: No local Linux system accounts needed per email user; adding or disabling a member is a database/UI operation (`active = true/false`).
- **Maildir format**: Stores each message as an individual file, avoiding single-file corruption risks and making incremental backups straightforward.
- **Built-in HTTPS readiness**: Nginx is already structured for Certbot ACME HTTP-01 challenges and TLS 1.2/1.3 termination.

---

## Cons & Trade-offs

- **High operational responsibility**: Self-hosting email requires maintaining OS/container updates, monitoring disk usage, backing up `postgres_data` and `maildata`, and renewing TLS certificates.
- **Deliverability & reputation hurdles**: Cloud/VPS IPs often have poor initial sender reputation or blocked outbound port `25`. Reaching Gmail/Outlook inboxes reliably requires clean rDNS (PTR), SPF, DKIM, DMARC, and IP warm-up.
- **No built-in spam/antivirus filtering yet**: The stack focuses on core authenticated mail transport, DKIM signing, and webmail/admin management; inbound spam/malware filtering (e.g., Rspamd or ClamAV) is not bundled by default.
- **Single-node storage**: Mailboxes and PostgreSQL run on single-host Docker volumes, so regular off-host backups are essential.

---

## When to Use vs. Avoid

- **Good fit**: Internal team mail, custom domain mailboxes with predictable member counts, learning/owning mail infrastructure, or avoiding per-seat SaaS costs.
- **Poor fit**: High-volume transactional/marketing email blasts (better handled by dedicated relays like Amazon SES, Postmark, or Mailgun) or teams without capacity to monitor DNS, IP blacklists, and backups.
