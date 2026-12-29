# Custom Mail Server (Docker + Postfix + Dovecot + OpenDKIM + Roundcube + PostfixAdmin)

A production-ready, self-hosted mail server stack for an Ubuntu VPS built with Docker Compose, PostgreSQL, Postfix, Dovecot, OpenDKIM, PostfixAdmin, Roundcube, and Nginx.

## Architecture

| Service | Ports | Role | Config / Path |
| --- | --- | --- | --- |
| **PostgreSQL (`postgres:15-alpine`)** | internal (`5432`) | Stores virtual domains, mailboxes (with per-user `quota`), aliases, admins, and Roundcube state | [postgres/init.sql](postgres/init.sql) |
| **Postfix** | `25`, `465`, `587` | SMTP / Submission MTA, SASL auth via Dovecot, LMTP delivery (`dovecot:24`), OpenDKIM milter signing | [postfix/Dockerfile](postfix/Dockerfile), [postfix/main.cf](postfix/main.cf), [postfix/master.cf](postfix/master.cf) |
| **Dovecot** | `143`, `993`, `110`, `995` (and internal LMTP `24`) | IMAP / POP3 server, SASL authentication provider, Maildir storage (`/var/mail/vmail/%d/%n/Maildir`), per-mailbox storage quota enforcement | [dovecot/Dockerfile](dovecot/Dockerfile), [dovecot/dovecot.conf](dovecot/dovecot.conf), [dovecot/dovecot-sql.conf.ext](dovecot/dovecot-sql.conf.ext) |
| **OpenDKIM** | internal (`8891`) | Signs outbound mail with 2048-bit RSA DKIM keys and verifies inbound DKIM signatures | [opendkim/Dockerfile](opendkim/Dockerfile), [opendkim/opendkim.conf](opendkim/opendkim.conf) |
| **PostfixAdmin (`postfixadmin:latest`)** | via Nginx (`https://admin.<domain>`) | Web admin UI for managing domains, superadmins, domain admins, member mailboxes, aliases, and storage quotas | [postfixadmin/config.local.php](postfixadmin/config.local.php) |
| **Roundcube (`roundcube/roundcubemail`)** | via Nginx (`https://mail.<domain>`) | Webmail UI for members with IMAP quota display and STARTTLS submission | [roundcube/custom.inc.php](roundcube/custom.inc.php) |
| **Nginx (`nginx:alpine`)** | `80`, `443` | Reverse proxy with TLS 1.2/1.3 termination and Certbot ACME HTTP-01 challenge handling | [nginx/nginx.conf](nginx/nginx.conf), [nginx/templates/mail.conf.template](nginx/templates/mail.conf.template) |

## Quick Start (Ubuntu VPS)

```bash
# 1. Generate .env, temporary bootstrap TLS certs, and 2048-bit DKIM keys
./scripts/bootstrap.sh

# 2. Edit .env with your real MAIL_DOMAIN, MAIL_HOSTNAME, ADMIN_HOSTNAME, and LETSENCRYPT_EMAIL,
#    then re-run bootstrap.sh to generate keys/certs for your real domain and print DNS records:
nano .env
./scripts/bootstrap.sh

# 3. Publish the printed DNS records (A, MX, PTR, SPF, DKIM, DMARC), then build & start the stack:
docker compose up -d --build

# 4. Replace the temporary self-signed cert with a Let's Encrypt certificate:
./scripts/obtain-letsencrypt.sh

# 5. Run automated health, TLS handshake, and DNS verification:
./scripts/verify.sh
```

After startup:
- **Admin panel**: Open `https://<ADMIN_HOSTNAME>/setup.php`, enter `POSTFIXADMIN_SETUP_PASSWORD` from `.env` to create your `superadmin` account, then log in to add your domain and member mailboxes with storage quotas.
- **Member webmail**: Open `https://<MAIL_HOSTNAME>/` to log in to Roundcube.

## Documentation

- [OVERVIEW.md](OVERVIEW.md) — What this project does, benefits, pros, cons, and trade-offs.
- [DEPLOYMENT.md](DEPLOYMENT.md) — Step-by-step Ubuntu VPS deployment guide (firewall, DNS, PTR/rDNS, Let's Encrypt auto-renewal, DKIM, admin/member setup, and deliverability testing).
