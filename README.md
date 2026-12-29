# Custom Mail Server (Docker + Postfix + Dovecot + Roundcube + PostfixAdmin)

A self-hosted mail server stack designed for an Ubuntu VPS using Docker Compose, PostgreSQL, Postfix, Dovecot, PostfixAdmin, Roundcube, and Nginx.

## Architecture

| Service | Role | Config / Path |
| --- | --- | --- |
| **PostgreSQL (`postgres:15-alpine`)** | Stores virtual domains, mailboxes (with `quota`), aliases, admins, and Roundcube state | [postgres/init.sql](postgres/init.sql) |
| **Postfix** | SMTP / MTA for sending and receiving mail, SASL auth via Dovecot, LMTP delivery | [postfix/main.cf](postfix/main.cf), [postfix/sql/](postfix/sql/) |
| **Dovecot** | IMAP / POP3 server, SASL authentication provider, Maildir storage (`/var/mail/vmail/%d/%n`) | [dovecot/dovecot.conf](dovecot/dovecot.conf), [dovecot/dovecot-sql.conf.ext](dovecot/dovecot-sql.conf.ext) |
| **PostfixAdmin** | Web admin UI for managing domains, admins, member mailboxes, aliases, and storage quotas | `docker-compose.yml` (`postfixadmin`) |
| **Roundcube (`roundcube/roundcubemail`)** | Webmail UI for members | `docker-compose.yml` (`roundcube`) |
| **Nginx (`nginx:alpine`)** | Reverse proxy with TLS termination (`/` -> Roundcube, `/admin` -> PostfixAdmin) and Certbot ACME challenge | [nginx/nginx.conf](nginx/nginx.conf) |

## Repository Review & Current Gaps

Before deploying from this repository as-is, note the following gaps and misconfigurations found in the current config files:

1. **Missing build contexts and config files** referenced in [docker-compose.yml](docker-compose.yml):
   - `postfix/Dockerfile` and `postfix/master.cf` are missing.
   - `dovecot/Dockerfile` and `dovecot/conf.d/` are missing.
   - `postfixadmin/` build context (`Dockerfile`) is missing.
   - `nginx/conf.d/` and `certbot/` directories do not exist yet.
2. **Unexposed mail ports**:
   - `docker-compose.yml` only maps ports `80` and `443` on `nginx`. `postfix` needs `25`, `587` (and optionally `465`), and `dovecot` needs `143`, `993` (and optionally `110`, `995`).
3. **Broken Postfix–Dovecot UNIX socket sharing**:
   - [postfix/main.cf](postfix/main.cf) uses `smtpd_sasl_path = private/auth` and `virtual_transport = lmtp:unix:private/dovecot-lmtp`.
   - [dovecot/dovecot.conf](dovecot/dovecot.conf) defines `unix_listener /var/spool/postfix/private/auth`, but `docker-compose.yml` does not share a volume for `/var/spool/postfix/private` between `postfix` and `dovecot`, and `dovecot.conf` is missing `lmtp` in `protocols` and `service lmtp`.
4. **Dovecot SQL file not mounted**:
   - [dovecot/dovecot-sql.conf.ext](dovecot/dovecot-sql.conf.ext) exists in the repo but is not mounted in `docker-compose.yml`.
5. **Storage allocation (quotas) not wired to Dovecot**:
   - [postgres/init.sql](postgres/init.sql) defines `mailbox.quota bigint DEFAULT 0`, but [dovecot/dovecot.conf](dovecot/dovecot.conf) and [dovecot/dovecot-sql.conf.ext](dovecot/dovecot-sql.conf.ext) do not enable the `quota` plugin or return `quota_rule` in `user_query`.
6. **TLS certificates not mounted into Postfix/Dovecot**:
   - [postfix/main.cf](postfix/main.cf) expects `/etc/postfix/ssl/{cert,key}.pem` and [dovecot/dovecot.conf](dovecot/dovecot.conf) expects `/etc/dovecot/private/dovecot.{pem,key}`, but neither mounts `./certbot/conf`.
   - `smtpd_tls_protocols` in `postfix/main.cf` should also exclude `!TLSv1, !TLSv1.1`.
7. **No DKIM signing**:
   - OpenDKIM (or Rspamd) is not yet included in `docker-compose.yml` or `postfix/main.cf` (`smtpd_milters` / `non_smtpd_milters`).
8. **Placeholder domains & hardcoded passwords**:
   - `mail.example.com` / `example.com` and `mailserver123` are hardcoded across `docker-compose.yml`, `nginx/nginx.conf`, `postfix/main.cf`, `postfix/sql/*.cf`, and `dovecot/dovecot-sql.conf.ext`.

## Documentation

- See [OVERVIEW.md](OVERVIEW.md) for what the project does, benefits, pros, cons, and trade-offs.
- See [DEPLOYMENT.md](DEPLOYMENT.md) for the complete Ubuntu VPS deployment guide, including DNS records (A, MX, PTR, SPF, DKIM, DMARC), Let's Encrypt TLS certificates, OpenDKIM setup, quota wiring, and admin/member management.
